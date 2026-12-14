import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking // URLSession on Linux and Windows
#endif

/// One book found online.
package struct BookResult: Identifiable, Hashable, Sendable, Codable {
    package var id: String
    package var source: String
    package var title: String
    package var author: String
    package var narrator: String?
    package var year: Int?
    package var genres: [String]
    package var description: String
    package var copyright: String
    package var coverURL: URL?
    package var thumbnailURL: URL?
    /// Open Library keeps descriptions on the work's own page, fetched when the book is picked.
    package var workPath: String?
    /// AudioSilo work id: its recordings (each with its narrators and chapter list) are
    /// fetched when the book is picked.
    package var audioSiloWork: String?
    package var recordings: [CatalogRecording] = []
    package var series: String?
    package var seriesNumber: String?
    package var seriesTotal: String?
    package var seriesID: String?
    /// Language code ("en", "fr").
    package var language: String?
    /// How many audio CDs the edition has, when the catalogue says (a CD set's record).
    package var discCount: Int?
    /// The edition in a few words: "11 CDs, 13 h 41 min", "Online, 12 h 49 min".
    package var edition: String?
    /// The edition's playing time in minutes, when the catalogue says.
    package var playMinutes: Int?
    /// The edition's ISBN (digits only), when the catalogue says: cover plugins find covers by it.
    package var isbn: String?
    /// ISBNs of the book's other editions, tried for a cover when this edition has none.
    package var otherISBNs: [String] = []
    /// The cover's size in pixels (width, height), when the catalogue says.
    package var coverSize: PixelSize?
    /// How many boxes the CD set comes in ("31 CDs in 2 boxes"), when the catalogue says.
    package var boxes: Int?
    /// The box (part) of a set this record describes ("Osa 2/2"), when it describes only one.
    package var volume: String?
    /// The discs in that box, as the record first gives them ("16 CD-äänilevyä" of 31).
    package var boxDiscs: Int?
    /// Details filled in from another catalogue, and which one (a library edition with the
    /// shop's cover and description); the rest come from `source`.
    package var borrowed: [BookField: String] = [:]

    package func source(of field: BookField) -> String { borrowed[field] ?? source }

    /// The book with what its CD set adds: the set's number of discs, edition and ISBNs, and
    /// its reader and cover where the book has none (each marked as the set's).
    package func completed(byCDSet set: BookResult) -> BookResult {
        var book = self
        book.discCount = set.discCount
        book.boxes = set.boxes
        if book.edition == nil { book.edition = set.edition }
        if book.isbn == nil {
            book.isbn = set.isbn
            book.otherISBNs = set.otherISBNs
        }
        if (book.narrator ?? "").trimmingCharacters(in: .whitespaces).isEmpty, let reader = set.narrator, !reader.isEmpty {
            book.narrator = reader
            book.borrowed[.narrator] = set.source(of: .narrator)
        }
        if book.coverURL == nil, let cover = set.coverURL {
            book.coverURL = cover
            book.thumbnailURL = set.thumbnailURL
            book.coverSize = set.coverSize
            book.borrowed[.cover] = set.source(of: .cover)
        }
        return book
    }

    package static func == (a: BookResult, b: BookResult) -> Bool { a.id == b.id }
    package func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// "The Tidewright Cycle, Book 1 of 5".
    package var seriesLine: String {
        Metadata.seriesLine(name: series ?? "", number: seriesNumber ?? "", total: seriesTotal ?? "")
    }

    package init(id: String, source: String, title: String, author: String, narrator: String? = nil, year: Int? = nil, genres: [String], description: String, copyright: String, coverURL: URL? = nil, thumbnailURL: URL? = nil, workPath: String? = nil, audioSiloWork: String? = nil, recordings: [CatalogRecording] = [], series: String? = nil, seriesNumber: String? = nil, seriesTotal: String? = nil, seriesID: String? = nil, language: String? = nil, discCount: Int? = nil, edition: String? = nil, playMinutes: Int? = nil, isbn: String? = nil, otherISBNs: [String] = [], coverSize: PixelSize? = nil, boxes: Int? = nil, volume: String? = nil, boxDiscs: Int? = nil, borrowed: [BookField: String] = [:]) {
        self.id = id
        self.source = source
        self.title = title
        self.author = author
        self.narrator = narrator
        self.year = year
        self.genres = genres
        self.description = description
        self.copyright = copyright
        self.coverURL = coverURL
        self.thumbnailURL = thumbnailURL
        self.workPath = workPath
        self.audioSiloWork = audioSiloWork
        self.recordings = recordings
        self.series = series
        self.seriesNumber = seriesNumber
        self.seriesTotal = seriesTotal
        self.seriesID = seriesID
        self.language = language
        self.discCount = discCount
        self.edition = edition
        self.playMinutes = playMinutes
        self.isbn = isbn
        self.otherISBNs = otherISBNs
        self.coverSize = coverSize
        self.boxes = boxes
        self.volume = volume
        self.boxDiscs = boxDiscs
        self.borrowed = borrowed
    }
}

/// A picture's size in pixels.
package struct PixelSize: Hashable, Sendable, Codable {
    package var width: Int
    package var height: Int

    package init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

/// A catalogue's name, as results and Settings show it. Each catalogue is a BookInfoProvider
/// plugin.
package struct Catalogue: RawRepresentable, Hashable, Identifiable, Sendable {
    package var rawValue: String
    package init(rawValue: String) { self.rawValue = rawValue }
    package init(_ name: String) { self.rawValue = name }
    package var id: String { rawValue }
}

/// One recorded edition of a book in the AudioSilo catalogue.
/// What Find Book Info does by default with a catalogue's chapter list. A book whose chapters
/// were found (by analysing it, from the files' own marks, or by hand) keeps its cuts: with as
/// many chapters as the list, it takes only the names; with a different number, it keeps its
/// own chapters, and the list stays a choice. A book that is still CD tracks or one long file
/// is cut at the list's times.
package enum CatalogueChapters: Equatable, Sendable {
    /// The list's names, in order, on the book's chapters; their times stay.
    case rename
    /// The book is cut at the list's times.
    case split
    /// The book's own chapters stay unless the list is chosen.
    case keep

    /// How the book's chapters stand.
    package enum Existing: Sendable {
        /// Real chapters: found by analysing, from file marks, from a catalogue, or by hand.
        case real
        /// Files added as they were, a chapter each: they may be the chapters.
        case perFile
        /// CD tracks or one long file: no chapters yet.
        case tracks
    }

    package static func suggested(listCount: Int, chapterCount: Int, existing: Existing) -> CatalogueChapters {
        let same = listCount > 0 && listCount == chapterCount
        switch existing {
        case .real: return same ? .rename : .keep
        case .perFile: return same ? .rename : .split
        case .tracks: return .split
        }
    }
}

package struct CatalogRecording: Identifiable, Hashable, Sendable, Codable {
    package var id: String
    package var narrators: [String]
    package var minutes: Int?
    package var year: Int?
    package var publisher: String
    package var chapterCount: Int

    package var label: String {
        var parts = [narrators.isEmpty ? "Unknown narrator" : narrators.joined(separator: ", ")]
        if let minutes { parts.append(Format.playTime(minutes: minutes)) }
        if let year { parts.append(String(year)) }
        if chapterCount > 0 { parts.append("\(chapterCount) chapters") }
        return parts.joined(separator: " · ")
    }

    package init(id: String, narrators: [String], minutes: Int? = nil, year: Int? = nil, publisher: String, chapterCount: Int) {
        self.id = id
        self.narrators = narrators
        self.minutes = minutes
        self.year = year
        self.publisher = publisher
        self.chapterCount = chapterCount
    }
}

/// Looks books up in three free public catalogues that need no account or key: AudioSilo
/// (open audiobook data with narrators, recordings and chapter times), Apple's iTunes Search
/// (audiobooks in Apple Books) and Open Library. Only the search words are sent.
package enum BookLookup {
    /// The catalogues to take a detail from when the person hasn't chosen one: those that rank
    /// themselves for it (`BookInfoProvider.preferredFor`), best first.
    package static func preferred(_ field: BookField, among providers: [any BookInfoProvider]) -> [Catalogue] {
        providers.compactMap { p in p.preferredFor[field].map { (rank: $0, catalogue: p.catalogue) } }
            .sorted { $0.rank < $1.rank }.map(\.catalogue)
    }

    /// The chosen catalogues at once, results listed in the catalogues' order; a catalogue that
    /// fails is reported and the others' results are kept.
    package static func search(_ query: String, in providers: [any BookInfoProvider]) async -> (results: [BookResult], problems: [String]) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !providers.isEmpty else { return ([], []) }
        let outcomes = await withTaskGroup(of: (Int, Result<[BookResult], Error>).self) { group in
            for (i, provider) in providers.enumerated() {
                group.addTask { (i, await Result { try await provider.search(q) }) }
            }
            var all: [Int: Result<[BookResult], Error>] = [:]
            for await (i, outcome) in group { all[i] = outcome }
            return all
        }
        var results: [BookResult] = []
        var problems: [String] = []
        for (i, provider) in providers.enumerated() {
            switch outcomes[i] {
            case .success(let found): results += found
            case .failure(let error): problems.append("\(provider.catalogue.rawValue): \(error.localizedDescription)")
            case nil: break
            }
        }
        return (results, problems)
    }

    package static func bestRecording(_ recordings: [CatalogRecording], bookSeconds: Double) -> CatalogRecording? {
        let timed = recordings.filter { $0.chapterCount > 0 }
        return (timed.isEmpty ? recordings : timed).min {
            abs(Double($0.minutes ?? 0) * 60 - bookSeconds) < abs(Double($1.minutes ?? 0) * 60 - bookSeconds)
        }
    }

    /// Open Library subjects mix genres with library bookkeeping; keep a few short real ones.
    package static func usefulSubjects(_ subjects: [String]) -> [String] {
        let skip = ["accessible book", "protected daisy", "in library", "lending library", "large type", "open library",
                    "nyt:", "=", "reading level", "fiction, general", "translations"]
        // "Series:Harry_Potter", "nyt:…": catalogue bookkeeping, not genres.
        return tidyGenres(subjects.filter { s in
            s.count <= 30 && !s.contains(":") && !s.contains("_") && !skip.contains { s.lowercased().contains($0) }
        })
    }

    /// Genre names as a catalogue's results show them: trimmed, each once whatever its case,
    /// the first letter capitalised, at most `limit`.
    package static func tidyGenres(_ names: [String], limit: Int = 4) -> [String] {
        var out: [String] = []
        for name in names {
            let term = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty, !out.contains(where: { $0.lowercased() == term.lowercased() }) else { continue }
            out.append(term.prefix(1).uppercased() + term.dropFirst())
            if out.count == limit { break }
        }
        return out
    }

    /// The year in a catalogue's date or year field: "2004-05-01", "[2004]", "c2004", "p2004."
    /// all give 2004. Nil when there is no year from 1000 to 2099 in it.
    package static func year(in text: String?) -> Int? {
        guard let text, let r = text.range(of: #"(?<!\d)(1\d|20)\d\d(?!\d)"#, options: .regularExpression) else { return nil }
        return Int(text[r])
    }

    /// Catalogue descriptions can hold HTML and Markdown links; keep readable text.
    package static func plainText(_ html: String) -> String {
        var s = html.replacingOccurrences(of: #"(?i)<br\s*/?>|</p>"#, with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
        for (entity, char) in [("&amp;", "&"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&lt;", "<"),
                               ("&gt;", ">"), ("&nbsp;", " "), ("&#8217;", "’"), ("&#8220;", "“"), ("&#8221;", "”")] {
            s = s.replacingOccurrences(of: entity, with: char)
        }
        s = s.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension BookResult {
    /// The result without a "series" that isn't one. Shops and libraries also file a book
    /// under its publisher's list ("Otavan äänikirja", "Minerva Crime", "WSOY äänikirja") or
    /// under its author's name, in the field a series goes in. Left out are: a series named as
    /// the author is; one that names the kind of product ("äänikirja", "pokkari"); and one
    /// without a number that has the publisher's name in it. A numbered series with the
    /// publisher's name stays: publishers don't number their lists by story.
    package var withoutListAsSeries: BookResult {
        guard let name = series, BookResult.isListNotSeries(name, numbered: seriesNumber != nil, author: author, publisher: publisher) else { return self }
        var plain = self
        plain.series = nil
        plain.seriesNumber = nil
        plain.seriesTotal = nil
        plain.seriesID = nil
        return plain
    }

    /// The publisher in the copyright line: "℗ 2018 Otava" → "Otava".
    package var publisher: String {
        copyright.replacingOccurrences(of: #"^[℗©]?\s*\d{4}\s*"#, with: "", options: .regularExpression)
    }

    package static func isListNotSeries(_ series: String, numbered: Bool, author: String, publisher: String) -> Bool {
        let words = BookMatch.words(series)
        guard !words.isEmpty else { return true }
        let authors = author.components(separatedBy: CharacterSet(charactersIn: ",&;")).map { Set(BookMatch.words($0)) }
        if authors.contains(where: { !$0.isEmpty && Set(words).isSubset(of: $0) }) { return true }
        let products = ["äänikirj", "aanikirj", "audiobook", "ljudb", "pokkari", "pocket", "e-kirj", "ekirj"]
        if words.contains(where: { w in products.contains { w.hasPrefix($0) } }) { return true }
        guard !numbered else { return false }
        // "Otavan" is Otava's; words every publisher has don't tell one from another.
        let common: Set<String> = ["kustannus", "kustannusosakeyhtiö", "kustannusosakeyhtio", "kirjat", "books", "publishing", "förlag", "forlag", "förlaget", "forlaget", "bokförlaget", "bokforlaget", "group", "media"]
        let house = BookMatch.words(publisher).filter { $0.count >= 4 && !common.contains($0) }
        return words.contains { w in house.contains { w.hasPrefix($0) } }
    }
}

extension String {
    package var nilIfEmpty: String? { isEmpty ? nil : self }
}

extension Result where Failure == Error {
    package init(catching body: () async throws -> Success) async {
        do { self = .success(try await body()) } catch { self = .failure(error) }
    }
}
