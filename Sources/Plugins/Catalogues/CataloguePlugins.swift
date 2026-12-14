import Foundation
import AudiobookCore

// The catalogues Find Book Info searches, each a plugin. Their searching is done by
// BookLookup, AudibleLookup, FinnaLookup and SuomalainenLookup.

package struct AudioSiloPlugin: BookInfoProvider, CoverProvider {
    package init() {}
    package let id = "audiosilo"
    package let name = "AudioSilo"
    package let summary = "Open audiobook data: narrators, recordings, genres and chapter names with times."
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.bookInfo
    package let offers: Set<BookField> = [.title, .author, .narrator, .series, .genres, .year, .language, .description, .cover, .chapters]
    package let preferredFor: [BookField: Int] = [.narrator: 0, .chapters: 0, .cover: 2, .description: 2]
    package func search(_ query: String) async throws -> [BookResult] { try await BookLookup.searchAudioSilo(query) }
    package func details(for result: BookResult) async throws -> BookResult { try await BookLookup.details(for: result) }
    package func chapters(for result: BookResult, recording: String) async throws -> [SourceChapter] {
        guard let work = result.audioSiloWork else { return [] }
        return try await BookLookup.audioSiloChapters(work: work, recording: recording)
    }
    package func covers(for query: CoverQuery) async throws -> [CoverCandidate] {
        CoverSearch.covers(in: try await search(CoverSearch.words(query)), for: query, source: name) { _ in "Audiobook" }
    }
}

/// Audible's catalogue. Off until switched on: it is read from an address Audible doesn't
/// document or offer to other programs (see `AudibleLookup`).
package struct AudiblePlugin: BookInfoProvider, CoverProvider {
    package init() {}
    package let id = "audible"
    package let name = "Audible"
    package let summary = "Audible's audiobooks (unofficial): readers, series numbers, large covers and chapter names with times."
    package let about = """
        Searches Audible's catalogue for audiobooks: title, author, reader, series and the book's number in it, \
        year, genres, description, a cover up to 2400 pixels, and the chapter names and times of Audible's recording. \
        No Audible account is needed. Audible has no Finnish store and very few Finnish books.

        Unofficial: the catalogue is read from the address Audible's own apps use. Audible doesn't document it, \
        and its conditions of use don't provide for other programs reading its listings, so it may change or stop \
        working. It is asked only when you search, with your search words, and for the book you pick.
        """
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.bookInfo
    package let offers: Set<BookField> = [.title, .author, .narrator, .series, .genres, .year, .language, .description, .cover, .chapters]
    package let preferredFor: [BookField: Int] = [.chapters: 1, .narrator: 2, .cover: 3]
    package var settings: [PluginSetting] {
        [PluginSetting(key: "store", title: "Audible store:",
                       help: "Each store has a catalogue of its own; a book sold in only one country is found in that store.",
                       kind: .choice(options: AudibleLookup.stores.map { ($0.value, $0.label) }, default: "us"))]
    }
    package func search(_ query: String) async throws -> [BookResult] {
        try await AudibleLookup.search(query, store: stored.string("store"))
    }
    package func details(for result: BookResult) async throws -> BookResult { await AudibleLookup.details(for: result) }
    package func chapters(for result: BookResult, recording: String) async throws -> [SourceChapter] {
        guard let (store, asin) = AudibleLookup.storeAndASIN(result) else { return [] }
        return try await AudibleLookup.chapters(store: store, asin: asin)
    }
    package func covers(for query: CoverQuery) async throws -> [CoverCandidate] {
        CoverSearch.covers(in: try await search(CoverSearch.words(query)), for: query, source: name) { _ in "Audiobook" }
    }
}

package struct AppleBooksPlugin: BookInfoProvider, CoverProvider {
    package init() {}
    package let id = "apple-books"
    package let name = "Apple Books"
    package let summary = "Audiobooks in Apple Books: large covers, descriptions and publisher copyright."
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.bookInfo
    package let offers: Set<BookField> = [.title, .author, .genres, .year, .description, .cover]
    package let preferredFor: [BookField: Int] = [.cover: 0, .description: 0]
    package func search(_ query: String) async throws -> [BookResult] { try await BookLookup.searchAppleBooks(query) }
    package func covers(for query: CoverQuery) async throws -> [CoverCandidate] {
        // Apple's pictures come at any size asked for; 1200 × 1200 is asked.
        CoverSearch.covers(in: try await search(CoverSearch.words(query)), for: query, source: name) { _ in "Audiobook" }
    }
}

package struct OpenLibraryPlugin: BookInfoProvider, CoverProvider {
    package init() {}
    package let id = "open-library"
    package let name = "Open Library"
    package let summary = "Printed editions: first publishing year, subjects and covers."
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.bookInfo
    package let offers: Set<BookField> = [.title, .author, .genres, .year, .language, .description, .cover]
    package func search(_ query: String) async throws -> [BookResult] { try await BookLookup.searchOpenLibrary(query) }
    package func covers(for query: CoverQuery) async throws -> [CoverCandidate] {
        // By ISBN first (none is a 404, not a blank picture), then the book's printed editions.
        let byISBN = query.isbns.prefix(3).compactMap { isbn in
            URL(string: "https://covers.openlibrary.org/b/isbn/\(isbn)-L.jpg?default=false")
                .map { CoverCandidate(imageURL: $0, source: name, note: "ISBN \(isbn)") }
        }
        let found = CoverSearch.covers(in: (try? await search(CoverSearch.words(query))) ?? [], for: query, source: name) {
            ["Print edition", $0.year.map(String.init)].compactMap { $0 }.joined(separator: ", ")
        }
        return byISBN + found
    }
    package func details(for result: BookResult) async throws -> BookResult { try await BookLookup.details(for: result) }
}
