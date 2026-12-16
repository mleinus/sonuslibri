import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking // URLSession on Linux and Windows
#endif
import AudiobookCore

/// Suomalainen Kirjakauppa (suomalainen.com), the Finnish bookshop chain. Its web shop sells
/// nearly every Finnish book and audiobook in print or download, each with the publisher's
/// description and a large cover (1400 px and more), which the libraries and Apple Books often
/// lack for Finnish titles.
///
/// The shop runs on Shopify, whose public product search answers in JSON
/// (`/search/suggest.json`), so no web page is parsed. It isn't an official API: the shop
/// limits how often it is asked ("429 local_rate_limited" after a burst), so each lookup is
/// a single request and a refusal is reported rather than retried. Its robots.txt allows
/// product pages and search.
package enum SuomalainenLookup {
    package static let source = "Suomalainen Kirjakauppa"
    package static let shop = "https://www.suomalainen.com"

    /// Books and audiobooks matching the words, audiobooks first.
    package static func search(_ query: String) async throws -> [BookResult] {
        var components = URLComponents(string: "\(shop)/search/suggest.json")!
        components.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "resources[type]", value: "product"),
                        URLQueryItem(name: "resources[limit]", value: "10")]
        guard let url = components.url else { return [] }
        let json = try await Web.json(from: url, service: "The shop")
        let products = ((json["resources"] as? [String: Any])?["results"] as? [String: Any])?["products"] as? [[String: Any]] ?? []
        let results = withSeriesNumbers(products.compactMap(product)).map(\.withoutListAsSeries)
        return results.filter(isAudiobook) + results.filter { !isAudiobook($0) }
    }

    package static func isAudiobook(_ r: BookResult) -> Bool { r.edition?.hasPrefix(Format.audiobook.label) == true }

    /// The best cover and details for a book: its audiobook in the shop, else another edition
    /// of the same work (the shop groups a work's editions), else the same title and author.
    package static func bestMatch(title: String, author: String) async throws -> BookResult? {
        let found = try await search([author, title].filter { !$0.isEmpty }.joined(separator: " "))
            .filter { BookMatch.isSameBook(title: title, author: author, as: $0) }
        return found.first(where: isAudiobook) ?? found.first
    }

    // MARK: Reading products

    /// The shop's product formats ("Tuotemuoto").
    package enum Format: String {
        case audiobook = "Äänikirja", hardback = "Kovakantinen", paperback = "Pehmeäkantinen", ebook = "E-kirja"
        package var label: String {
            switch self {
            case .audiobook: return "Audiobook"
            case .hardback: return "Hardback"
            case .paperback: return "Paperback"
            case .ebook: return "E-book"
            }
        }
    }

    /// One shop product as a result. Testable without the network.
    package static func product(_ p: [String: Any]) -> BookResult? {
        guard let title = p["title"] as? String, let id = p["id"] as? NSNumber else { return nil }
        // Tags hold the book's details as "Name:value"; some names repeat (two readers).
        var tags: [String: [String]] = [:]
        for tag in p["tags"] as? [String] ?? [] {
            guard let colon = tag.firstIndex(of: ":") else { continue }
            tags[String(tag[..<colon]), default: []].append(String(tag[tag.index(after: colon)...]).trimmingCharacters(in: .whitespaces))
        }
        let format = tags["Tuotemuoto"]?.first ?? (p["type"] as? String) ?? ""
        let year = BookLookup.year(in: tags["Vuosi"]?.first)
        let image = p["featured_image"] as? [String: Any]
        let cover = (image?["url"] as? String ?? p["image"] as? String).flatMap { coverURL($0) }
        var book = BookResult(
            id: "suomalainen-\(id)", source: source, title: title,
            author: (tags["Kirjoittaja"] ?? []).joined(separator: ", "),
            narrator: tags["Lukija"].map { $0.joined(separator: ", ") },
            year: year, genres: genres(tags["Thema-luokitus"] ?? []),
            description: BookLookup.plainText(p["body"] as? String ?? ""),
            copyright: [year.map { "℗ \($0)" }, p["vendor"] as? String].compactMap { $0 }.joined(separator: " "),
            coverURL: cover, thumbnailURL: (image?["url"] as? String ?? p["image"] as? String).flatMap { coverURL($0, width: 200) })
        book.language = tags["Kieli"]?.first.flatMap(BookLanguage.code(from:))
        book.isbn = tags["ISBN"]?.first.flatMap(ISBN.normalized)
        book.edition = Format(rawValue: format)?.label ?? (format.isEmpty ? nil : format)
        book.playMinutes = tags["Kesto"]?.first.flatMap(minutes)
        if book.edition == Format.audiobook.label, let m = book.playMinutes {
            book.edition = "\(Format.audiobook.label), \(AudiobookCore.Format.playTime(minutes: m))"
        }
        if let series = tags["Sarja"]?.first?.nilIfEmpty {
            book.series = series
            book.seriesNumber = tags["Sarjanumero"]?.first?.nilIfEmpty
        }
        book.coverSize = (image?["width"] as? Int).flatMap { w in (image?["height"] as? Int).map { PixelSize(width: w, height: $0) } }
        return book
    }

    /// The shop numbers a book in its series ("Sarjanumero") on some editions and not on
    /// others: often the e-book has it and the audiobook doesn't. An edition without a number
    /// takes it from another edition of the same book in the same series.
    package static func withSeriesNumbers(_ results: [BookResult]) -> [BookResult] {
        results.map { r in
            guard let series = r.series, r.seriesNumber == nil else { return r }
            var numbered = r
            numbered.seriesNumber = results.first {
                $0.seriesNumber != nil && $0.series?.caseInsensitiveCompare(series) == .orderedSame
                    && BookMatch.isSameBook(title: r.title, author: r.author, as: $0)
            }?.seriesNumber
            return numbered
        }
    }

    /// The cover on Shopify's image server, at most `width` pixels wide (it scales on request).
    package static func coverURL(_ address: String, width: Int = 1600) -> URL? {
        var text = address.hasPrefix("//") ? "https:" + address : address
        text += (text.contains("?") ? "&" : "?") + "width=\(width)"
        return URL(string: text)
    }

    /// "Kesto:124500" is 12 h 45 min 00 s.
    package static func minutes(_ hhmmss: String) -> Int? {
        guard let n = Int(hhmmss), n > 0 else { return nil }
        return (n / 10_000) * 60 + (n / 100) % 100
    }

    /// Thema subject names that are genres ("Historialliset romaanit"); broad shelf names left out.
    package static func genres(_ thema: [String]) -> [String] {
        let broad: Set<String> = ["moderni kirjallisuus ja nykykirjallisuus", "kaunokirjallisuus", "klassikot"]
        return BookLookup.tidyGenres(thema.filter { !broad.contains($0.trimmingCharacters(in: .whitespaces).lowercased()) })
    }

    // MARK: Completing a library edition

    /// A Finna CD set with what the shop adds: the shop's cover when it is at least 500 px and
    /// larger than the library's (or the library has none, or its size is unknown), and the
    /// publisher's description, genres, reader and series when the library has none.
    package static func complete(_ edition: BookResult, with shop: BookResult?) -> BookResult {
        guard let shop else { return edition }
        var improved = edition
        func short(_ size: PixelSize?) -> Int? { size.map { min($0.width, $0.height) } }
        let shopIsLarge = short(shop.coverSize).map { $0 >= 500 } ?? true
        let libraryIsSmaller = edition.coverURL == nil || short(edition.coverSize).map { $0 < (short(shop.coverSize) ?? .max) } ?? true
        if let url = shop.coverURL, shopIsLarge, libraryIsSmaller {
            improved.coverURL = url
            improved.thumbnailURL = shop.thumbnailURL
            improved.coverSize = shop.coverSize
            improved.borrowed[.cover] = source
        }
        if improved.description.isEmpty, !shop.description.isEmpty { improved.description = shop.description; improved.borrowed[.description] = source }
        if improved.genres.isEmpty, !shop.genres.isEmpty { improved.genres = shop.genres; improved.borrowed[.genres] = source }
        if improved.narrator == nil, let reader = shop.narrator { improved.narrator = reader; improved.borrowed[.narrator] = source }
        if improved.series == nil, let series = shop.series {
            (improved.series, improved.seriesNumber, improved.seriesTotal) = (series, shop.seriesNumber, shop.seriesTotal)
            improved.borrowed[.series] = source
        }
        return improved
    }
}
