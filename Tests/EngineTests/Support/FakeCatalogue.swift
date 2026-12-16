import Foundation
import AudiobookCore
import AudiobookEngine

/// A catalogue that knows the books a test gave it: a search finds those whose title or author
/// has every word asked for. `unreachable` makes it fail as a catalogue that can't be reached.
final class FakeCatalogue: BookInfoProvider, @unchecked Sendable {
    static let shared = FakeCatalogue()
    let id = "fake-catalogue", name = "Fake Catalogue", summary = "Knows what tests told it.", version = "1.0.0", author = "Tests"
    let section = SettingsSection.general
    let offers = Set(BookField.allCases)
    private let lock = NSLock()
    private var books: [BookResult] = []
    private var lists: [String: [SourceChapter]] = [:]
    private var fuller: [String: BookResult] = [:]
    private var down = false
    private var sets: [BookResult] = []
    private var setsAsked: [[String]] = []
    private var albums: [DiscMatch] = []

    struct Unreachable: LocalizedError {
        var errorDescription: String? { "the catalogue didn't answer" }
    }

    var unreachable: Bool {
        get { lock.withLock { down } }
        set { lock.withLock { down = newValue } }
    }

    /// A book with one recording of `minutes`, whose chapter list is `marks`.
    func know(_ title: String, by author: String, narrator: String? = nil, year: Int? = nil, minutes: Int = 20, marks: [SourceChapter] = [], cover: URL? = nil) -> BookResult {
        let recordings = marks.isEmpty ? [] : [CatalogRecording(id: "rec-\(title)", narrators: narrator.map { [$0] } ?? [], minutes: minutes, publisher: "Tests", chapterCount: marks.count)]
        var book = BookResult(id: "fake-\(title)", source: name, title: title, author: author, narrator: narrator, year: year, genres: ["Kaunokirjallisuus"],
                              description: "Kirja nimeltä \(title).", copyright: "", recordings: recordings, language: "fi")
        book.coverURL = cover
        lock.withLock { [book] in
            books.removeAll { $0.id == book.id }
            books.append(book)
            lists[book.id] = marks
        }
        return book
    }

    /// A book the search finds with only its title and author, under `source` (another
    /// catalogue's name, when given); `details` is what picking it loads, when it has more.
    func knowBare(_ title: String, by author: String, source: String? = nil, details: BookResult? = nil) -> BookResult {
        let book = BookResult(id: "bare-\(source ?? name)-\(title)", source: source ?? name, title: title, author: author,
                              genres: [], description: "", copyright: "")
        lock.withLock {
            books.removeAll { $0.id == book.id }
            books.append(book)
            if let details { fuller[book.id] = details }
        }
        return book
    }

    func forgetAll() { lock.withLock { books = []; lists = [:]; fuller = [:]; down = false } }

    func details(for result: BookResult) async throws -> BookResult {
        lock.withLock { fuller[result.id] ?? result }
    }

    func search(_ query: String) async throws -> [BookResult] {
        try lock.withLock {
            if down { throw Unreachable() }
            let words = query.lowercased().split(separator: " ")
            return books.filter { book in
                let text = (book.title + " " + book.author).lowercased()
                return words.allSatisfy { text.contains($0) }
            }
        }
    }

    func chapters(for result: BookResult, recording: String) async throws -> [SourceChapter] {
        lock.withLock { lists[result.id] ?? [] }
    }

    /// The CD sets it lists (none at first), and what it was asked for them: title, author.
    var cdSets: [BookResult] {
        get { lock.withLock { sets } }
        set { lock.withLock { sets = newValue; setsAsked = [] } }
    }
    var cdSetsAsked: [[String]] { lock.withLock { setsAsked } }

    /// What it takes every disc put in for (nothing at first).
    var discs: [DiscMatch] {
        get { lock.withLock { albums } }
        set { lock.withLock { albums = newValue } }
    }
}

extension FakeCatalogue: DiscInfoProvider {
    func lookUp(_ toc: DiscTOC, trying: @escaping @Sendable (String) async -> Void) async -> DiscLookupResult {
        DiscLookupResult(matches: discs, attempts: [])
    }
}

extension FakeCatalogue: EditionFinder {
    func findEditions(title: String, author: String) async throws -> [BookResult] {
        lock.withLock {
            setsAsked.append([title, author])
            return sets.filter { DiscMatch.titleKey($0.title) == DiscMatch.titleKey(title) }
        }
    }
}
