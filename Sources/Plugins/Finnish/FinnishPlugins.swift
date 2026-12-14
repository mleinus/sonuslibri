import Foundation
import AudiobookCore

// Plugins for Finnish books: the libraries' shared catalogue (Finna) and the bookshop
// Suomalainen Kirjakauppa. An add-on for people with Finnish books; switch them off in
// Settings → General → Plugins when not needed.

/// Finnish libraries: a catalogue for Find Book Info, and the CD sets of a book for the CD
/// import (number of discs, reader, playing time, cover).
package struct FinnaPlugin: BookInfoProvider, EditionFinder, CoverProvider {
    package init() {}
    package let id = "finna"
    package let name = "Finna"
    package let summary = "Finnish libraries: each audiobook edition with its reader, number of CDs, playing time, publisher and genres."
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.bookInfo
    package let offers: Set<BookField> = [.title, .author, .narrator, .series, .genres, .year, .language, .description, .cover]
    package let preferredFor: [BookField: Int] = [.narrator: 1]
    package func search(_ query: String) async throws -> [BookResult] { try await FinnaLookup.search(query) }
    package func details(for result: BookResult) async throws -> BookResult { await FinnaLookup.withCover(result) }
    package func findEditions(title: String, author: String) async throws -> [BookResult] {
        try await FinnaLookup.cdEditions(title: title, author: author)
    }
    /// The libraries' covers by ISBN (Finna answers one it hasn't got with a "picture coming"
    /// placeholder, which is left out).
    package func covers(for query: CoverQuery) async throws -> [CoverCandidate] {
        await FinnaLookup.covers(isbns: query.isbns).map {
            CoverCandidate(imageURL: $0.url, size: $0.size, source: name, note: "ISBN \($0.isbn)")
        }
    }
}

/// The Finnish bookshop: a catalogue for Find Book Info, and for the CD import the bookshop's
/// large cover and description added to the CD sets found (or its audiobook when no set is).
package struct SuomalainenPlugin: BookInfoProvider, EditionFinder, CoverProvider {
    package init() {}
    package let id = "suomalainen"
    package let name = "Suomalainen Kirjakauppa"
    package let summary = "Finnish bookshop: large covers, publishers' descriptions and readers of Finnish books and audiobooks."
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.bookInfo
    package let offers: Set<BookField> = [.title, .author, .narrator, .series, .genres, .year, .language, .description, .cover]
    package let preferredFor: [BookField: Int] = [.cover: 1, .description: 1]
    package func search(_ query: String) async throws -> [BookResult] { try await SuomalainenLookup.search(query) }
    package func covers(for query: CoverQuery) async throws -> [CoverCandidate] {
        CoverSearch.covers(in: try await search(CoverSearch.words(query)), for: query, source: name) { $0.edition ?? "" }
    }
    package func improve(_ editions: [BookResult], title: String, author: String) async -> [BookResult] {
        guard let shop = try? await SuomalainenLookup.bestMatch(title: title, author: author) else { return editions }
        // No CD set known, but the shop's audiobook still gives the cover and details.
        if editions.isEmpty { return [shop] }
        return editions.map { SuomalainenLookup.complete($0, with: shop) }
    }
}
