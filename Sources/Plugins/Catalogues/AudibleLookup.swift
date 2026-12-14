import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking // URLSession on Linux and Windows
#endif
import AudiobookCore

/// Audible's catalogue, read from the address its own apps use. It answers without an account,
/// but Audible doesn't document it or offer it to other programs, so it can change or stop;
/// the plugin is off until the person switches it on. Only the search words, and the Audible
/// ID of a book that is picked, are sent.
package enum AudibleLookup {
    package static let source = "Audible"

    /// Audible's stores, each with a catalogue of its own: (stored value, name, address ending).
    package static let stores: [(value: String, label: String, domain: String)] = [
        ("us", "United States", "com"), ("uk", "United Kingdom", "co.uk"), ("ca", "Canada", "ca"),
        ("au", "Australia", "com.au"), ("in", "India", "in"), ("de", "Germany", "de"), ("fr", "France", "fr"),
        ("it", "Italy", "it"), ("es", "Spain", "es"), ("br", "Brazil", "com.br"), ("jp", "Japan", "co.jp"),
    ]

    package static func api(_ store: String) -> String {
        "https://api.audible.\(stores.first { $0.value == store }?.domain ?? "com")/1.0"
    }

    package static func search(_ query: String, store: String) async throws -> [BookResult] {
        var components = URLComponents(string: "\(api(store))/catalog/products")!
        components.queryItems = [
            URLQueryItem(name: "keywords", value: query), URLQueryItem(name: "num_results", value: "15"),
            URLQueryItem(name: "products_sort_by", value: "Relevance"),
            URLQueryItem(name: "response_groups", value: "contributors,series,product_desc,product_attrs,product_extended_attrs,media,category_ladders"),
            URLQueryItem(name: "image_sizes", value: "500,2400"),
        ]
        let json = try await Web.json(from: components.url!, service: source)
        return (json["products"] as? [[String: Any]] ?? []).compactMap { product($0, store: store) }
    }

    /// One book of a search answer. Podcasts and their episodes are left out.
    package static func product(_ item: [String: Any], store: String) -> BookResult? {
        guard let asin = item["asin"] as? String, let title = (item["title"] as? String)?.nilIfEmpty,
              (item["content_type"] as? String ?? "Product") == "Product" else { return nil }
        let images = item["product_images"] as? [String: String] ?? [:]
        let minutes = (item["runtime_length_min"] as? NSNumber)?.intValue
        let abridged = (item["format_type"] as? String) == "abridged"
        var book = BookResult(
            id: "audible-\(store)-\(asin)", source: source, title: title, author: names(item["authors"]),
            narrator: names(item["narrators"]).nilIfEmpty,
            year: BookLookup.year(in: item["release_date"] as? String),
            genres: genres(item["category_ladders"]),
            description: BookLookup.plainText(item["publisher_summary"] as? String ?? ""), copyright: "",
            coverURL: (images["2400"] ?? images["500"]).flatMap(URL.init(string:)),
            thumbnailURL: (images["500"] ?? images["2400"]).flatMap(URL.init(string:)))
        (book.series, book.seriesNumber) = series(item["series"])
        book.language = BookLanguage.code(from: item["language"] as? String)
        book.playMinutes = minutes
        book.edition = [abridged ? "Abridged audiobook" : "Audiobook", minutes.map { Format.playTime(minutes: $0) }]
            .compactMap { $0 }.joined(separator: ", ")
        return book
    }

    /// The store and Audible ID in a result's id ("audible-us-B0Q4N7XW2K").
    package static func storeAndASIN(_ result: BookResult) -> (store: String, asin: String)? {
        let parts = result.id.split(separator: "-", maxSplits: 2).map(String.init)
        guard parts.count == 3, parts[0] == "audible", !parts[2].isEmpty else { return nil }
        return (parts[1], parts[2])
    }

    /// An Audible book is one recording; picking it adds that recording with its chapter count,
    /// so Fetch Metadata can offer its chapters. A book without a chapter list keeps its details.
    package static func details(for result: BookResult) async -> BookResult {
        guard result.recordings.isEmpty, let (store, asin) = storeAndASIN(result),
              let chapters = try? await chapters(store: store, asin: asin), !chapters.isEmpty else { return result }
        var detailed = result
        detailed.recordings = [CatalogRecording(
            id: asin, narrators: result.narrator.map { $0.components(separatedBy: ", ") } ?? [],
            minutes: result.playMinutes, year: result.year, publisher: "", chapterCount: chapters.count)]
        return detailed
    }

    package static func chapters(store: String, asin: String) async throws -> [SourceChapter] {
        let id = asin.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? asin
        guard let url = URL(string: "\(api(store))/content/\(id)/metadata?response_groups=chapter_info") else { return [] }
        return chapterList(try await Web.json(from: url, service: source))
    }

    /// `{"content_metadata": {"chapter_info": {"chapters": [{"title", "start_offset_ms", "length_ms"}]}}}`
    /// as chapters in seconds. A part ("Book One") holds its chapters in a list of its own; where
    /// the part and its first chapter start together they are one chapter, "Book One: Chapter 1".
    package static func chapterList(_ json: [String: Any]) -> [SourceChapter] {
        let info = (json["content_metadata"] as? [String: Any])?["chapter_info"] as? [String: Any]
        var out: [SourceChapter] = []
        func add(_ list: [[String: Any]], under part: (title: String, start: Double)?) {
            for (i, ch) in list.enumerated() {
                guard let start = (ch["start_offset_ms"] as? NSNumber)?.doubleValue else { continue }
                var title = (ch["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if i == 0, let part, part.start == start, !part.title.isEmpty {
                    title = title.isEmpty ? part.title : "\(part.title): \(title)"
                }
                let inner = ch["chapters"] as? [[String: Any]] ?? []
                let startsWithInner = (inner.first?["start_offset_ms"] as? NSNumber)?.doubleValue == start
                if !startsWithInner {
                    out.append(SourceChapter(title: title.isEmpty ? "Chapter \(out.count + 1)" : title, start: start / 1000,
                                             duration: ((ch["length_ms"] as? NSNumber)?.doubleValue ?? 0) / 1000))
                }
                add(inner, under: startsWithInner ? (title, start) : nil)
            }
        }
        add(info?["chapters"] as? [[String: Any]] ?? [], under: nil)
        return out
    }

    /// Audible lists a book under every series it belongs to, a shared world ("The Ninefold",
    /// no number) beside the series proper ("The Tidewright Cycle", 1): the numbered one is
    /// the book's series.
    package static func series(_ value: Any?) -> (String?, String?) {
        let entries = (value as? [[String: Any]] ?? []).compactMap { entry -> (String, String?)? in
            guard let name = (entry["title"] as? String)?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return nil }
            return (name, (entry["sequence"] as? String)?.trimmingCharacters(in: .whitespaces).nilIfEmpty)
        }
        guard let best = entries.first(where: { $0.1 != nil }) ?? entries.first else { return (nil, nil) }
        return best
    }

    /// Up to three names. Audible lists translators and editors among the authors, marked
    /// after a dash ("Hanna Lind - translator"); those are left out.
    package static func names(_ list: Any?) -> String {
        (list as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
            .filter { $0.range(of: #"\s[-–—]\s*\p{L}+$"#, options: .regularExpression) == nil }
            .prefix(3).joined(separator: ", ")
    }

    /// The genres of Audible's category paths ("Science Fiction & Fantasy › Fantasy › Epic"),
    /// the broad ones first.
    package static func genres(_ value: Any?) -> [String] {
        let ladders = (value as? [[String: Any]] ?? []).map { ladder in
            (ladder["ladder"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
        }
        let depth = ladders.map(\.count).max() ?? 0
        return BookLookup.tidyGenres((0..<depth).flatMap { level in ladders.compactMap { $0.indices.contains(level) ? $0[level] : nil } })
    }
}
