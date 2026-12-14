import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking // URLSession on Linux and Windows
#endif
import AudiobookCore

/// The searches of the AudioSilo, Apple Books and Open Library catalogues, and the details
/// each fills in when a result is picked.
extension BookLookup {
    package static func searchAppleBooks(_ query: String) async throws -> [BookResult] {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        // Without a country Apple answers from the US store only; the person's own store also
        // lists books (and translations) sold only there.
        let country = Locale.current.region?.identifier.lowercased() ?? "us"
        components.queryItems = [URLQueryItem(name: "term", value: query), URLQueryItem(name: "media", value: "audiobook"),
                        URLQueryItem(name: "entity", value: "audiobook"), URLQueryItem(name: "limit", value: "15"),
                        URLQueryItem(name: "country", value: country)]
        let json = try await Web.json(from: components.url!)
        let items = json["results"] as? [[String: Any]] ?? []
        return items.compactMap { item in
            guard let title = item["collectionName"] as? String else { return nil }
            let art = item["artworkUrl100"] as? String
            let genre = (item["primaryGenreName"] as? String).map { BookTags.usefulGenres($0) } ?? []
            return BookResult(
                id: "apple-\(item["collectionId"] as? Int ?? title.hashValue)",
                source: "Apple Books", title: title, author: item["artistName"] as? String ?? "",
                year: BookLookup.year(in: item["releaseDate"] as? String),
                genres: genre, description: plainText(item["description"] as? String ?? ""),
                copyright: item["copyright"] as? String ?? "",
                coverURL: art.flatMap { URL(string: $0.replacingOccurrences(of: "100x100bb", with: "1200x1200bb")) },
                thumbnailURL: art.flatMap { URL(string: $0) })
        }
    }

    package static let audioSiloAPI = "https://meta.audiosilo.app/api/v1"

    package static func searchAudioSilo(_ query: String) async throws -> [BookResult] {
        var components = URLComponents(string: "\(audioSiloAPI)/works/search")!
        components.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "limit", value: "15")]
        let json = try await Web.json(from: components.url!)
        let items = json["results"] as? [[String: Any]] ?? []
        return items.compactMap { item in
            guard (item["kind"] as? String ?? "work") == "work", let id = item["id"] as? String,
                  let title = item["title"] as? String else { return nil }
            let cover = (item["cover_url"] as? String).flatMap(URL.init(string:))
            var book = BookResult(
                id: "audiosilo-\(id)", source: "AudioSilo", title: title, author: names(item["authors"]),
                narrator: names(item["narrators"]).nilIfEmpty,
                year: BookLookup.year(in: item["release_date"] as? String),
                genres: [], description: "", copyright: "", coverURL: cover, thumbnailURL: cover, audioSiloWork: id)
            (book.series, book.seriesNumber) = seriesInfo(item["series"])
            book.seriesID = seriesID(item["series"])
            book.language = BookLanguage.code(from: item["language"] as? String)
            return book
        }
    }

    /// The work's genres and recordings.
    package static func audioSiloWork(_ result: BookResult) async throws -> BookResult {
        guard let id = result.audioSiloWork,
              let url = URL(string: "\(audioSiloAPI)/works/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)")
        else { return result }
        let json = try await Web.json(from: url)
        var detailed = result
        detailed.genres = genreNames(json["genres"] as? [String] ?? [])
        let (series, number) = seriesInfo(json["series"])
        if series != nil { (detailed.series, detailed.seriesNumber) = (series, number) }
        if let id = seriesID(json["series"]) ?? detailed.seriesID {
            detailed.seriesID = id
            detailed.seriesTotal = try? await audioSiloSeriesCount(id)
        }
        if let text = json["description"] as? String { detailed.description = plainText(text) }
        if let language = BookLanguage.code(from: json["language"] as? String) { detailed.language = language }
        if let year = BookLookup.year(in: json["first_published"] as? String) { detailed.year = year }
        detailed.recordings = (json["recordings"] as? [[String: Any]] ?? []).compactMap { rec in
            guard let rid = rec["id"] as? String else { return nil }
            return CatalogRecording(id: rid, narrators: (rec["narrators"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String },
                                    minutes: rec["runtime_min"] as? Int,
                                    year: BookLookup.year(in: rec["release_date"] as? String),
                                    publisher: rec["publisher"] as? String ?? "",
                                    chapterCount: rec["chapter_count"] as? Int ?? 0)
        }
        return detailed
    }

    /// One recording's chapter titles and times.
    package static func audioSiloChapters(work: String, recording: String) async throws -> [SourceChapter] {
        func part(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? s }
        guard let url = URL(string: "\(audioSiloAPI)/works/\(part(work))/recordings/\(part(recording))/chapters") else { return [] }
        return chapterList(try await Web.json(from: url))
    }

    /// `{"chapters":[{"title", "start_ms", "length_ms"}]}` as chapters in seconds.
    package static func chapterList(_ json: [String: Any]) -> [SourceChapter] {
        (json["chapters"] as? [[String: Any]] ?? []).enumerated().compactMap { i, ch in
            guard let start = (ch["start_ms"] as? NSNumber)?.doubleValue else { return nil }
            let title = (ch["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return SourceChapter(title: title.isEmpty ? "Chapter \(i + 1)" : title, start: start / 1000,
                                 duration: ((ch["length_ms"] as? NSNumber)?.doubleValue ?? 0) / 1000)
        }
    }

    /// AudioSilo's genre ids as names: "science-fiction-and-fantasy" → "Science Fiction and Fantasy".
    package static func genreNames(_ ids: [String]) -> [String] {
        ids.prefix(5).map { id in
            id.split(separator: "-").map { word in
                ["and", "of", "the"].contains(word) ? String(word) : word.prefix(1).uppercased() + word.dropFirst()
            }.joined(separator: " ")
        }
    }

    /// AudioSilo gives a work's series as one object in search results and as a list on the
    /// work's page: {"name": "The Tidewright Cycle", "position": "1"}.
    package static func seriesInfo(_ value: Any?) -> (String?, String?) {
        let entry = (value as? [String: Any]) ?? (value as? [[String: Any]])?.first
        guard let name = (entry?["name"] as? String)?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return (nil, nil) }
        let position = (entry?["position"] as? String) ?? (entry?["position"] as? NSNumber)?.stringValue
        return (name, position?.trimmingCharacters(in: .whitespaces).nilIfEmpty)
    }

    package static func seriesID(_ value: Any?) -> String? {
        let entry = (value as? [String: Any]) ?? (value as? [[String: Any]])?.first
        return (entry?["id"] as? String)?.nilIfEmpty
    }

    /// How many books the series has: the highest whole-number position on its page, so
    /// in-between stories (2.5) don't count.
    package static func audioSiloSeriesCount(_ id: String) async throws -> String? {
        guard let url = URL(string: "\(audioSiloAPI)/series/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)")
        else { return nil }
        return seriesCount(try await Web.json(from: url))
    }

    package static func seriesCount(_ json: [String: Any]) -> String? {
        let positions = (json["works"] as? [[String: Any]] ?? []).compactMap { work -> Int? in
            let p = (work["position"] as? String) ?? (work["position"] as? NSNumber)?.stringValue ?? ""
            return Int(p.trimmingCharacters(in: .whitespaces))
        }
        return positions.max().map(String.init)
    }

    private static func names(_ list: Any?) -> String {
        (list as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }.prefix(3).joined(separator: ", ")
    }

    package static func searchOpenLibrary(_ query: String) async throws -> [BookResult] {
        var components = URLComponents(string: "https://openlibrary.org/search.json")!
        components.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "limit", value: "15"),
                        URLQueryItem(name: "fields", value: "key,title,author_name,first_publish_year,subject,cover_i,language")]
        let json = try await Web.json(from: components.url!)
        let docs = json["docs"] as? [[String: Any]] ?? []
        return docs.compactMap { doc in
            guard let title = doc["title"] as? String, let key = doc["key"] as? String else { return nil }
            let cover = doc["cover_i"] as? Int
            // A work lists the languages of all its editions; only a single one says which it is.
            let languages = doc["language"] as? [String] ?? []
            var book = BookResult(
                id: "openlibrary-\(key)", source: "Open Library", title: title,
                author: (doc["author_name"] as? [String] ?? []).prefix(2).joined(separator: ", "),
                year: doc["first_publish_year"] as? Int,
                genres: usefulSubjects(doc["subject"] as? [String] ?? []), description: "", copyright: "",
                coverURL: cover.flatMap { URL(string: "https://covers.openlibrary.org/b/id/\($0)-L.jpg") },
                thumbnailURL: cover.flatMap { URL(string: "https://covers.openlibrary.org/b/id/\($0)-M.jpg") },
                workPath: key)
            if languages.count == 1 { book.language = BookLanguage.code(from: languages[0]) }
            return book
        }
    }

    /// Adds what the search list leaves out (AudioSilo's recordings and genres, Open
    /// Library's description).
    package static func details(for result: BookResult) async throws -> BookResult {
        if result.audioSiloWork != nil { return try await audioSiloWork(result) }
        guard let path = result.workPath, result.description.isEmpty,
              let url = URL(string: "https://openlibrary.org\(path).json"),
              let json = try? await Web.json(from: url) else { return result }
        var detailed = result
        if let text = json["description"] as? String {
            detailed.description = plainText(text)
        } else if let obj = json["description"] as? [String: Any], let text = obj["value"] as? String {
            detailed.description = plainText(text)
        }
        return detailed
    }
}
