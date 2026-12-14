import Foundation

/// Whether a catalogue's result is a given book: the one rule for every catalogue, the cover
/// search and Find Book Info. The same title once case, accents, punctuation, articles and
/// subtitles are set aside, and a surname in common when both name an author.
package enum BookMatch {
    /// Lowercased words without accents or punctuation: "Väinö Linna" → ["vaino", "linna"].
    package static func words(_ text: String) -> [String] {
        text.lowercased().folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }

    private static let articles: Set<String> = ["the", "a", "an"]

    /// The title in comparable form, without its subtitle (what follows ":", " / ", "(" or
    /// "[") and articles: "The Hobbit: or There and Back Again" and "Hobbit" give "hobbit".
    package static func titleKey(_ title: String) -> String {
        var main = title
        for mark in [":", " / ", "(", "["] {
            if let r = main.range(of: mark) { main = String(main[..<r.lowerBound]) }
        }
        let kept = words(main).filter { !articles.contains($0) }
        return (kept.isEmpty ? words(title) : kept).joined(separator: " ")
    }

    /// The surnames in an author line: the last word of each name ("Aarni Vuorela & Toivo
    /// Rinne" → vuorela, rinne); a library's "Vuorela, Aarni" gives both words, so it still
    /// shares "vuorela" with "Aarni Vuorela".
    package static func surnames(_ author: String) -> Set<String> {
        Set(author.components(separatedBy: CharacterSet(charactersIn: ",&;")).compactMap { words($0).last })
    }

    /// The same title, and a surname in common when both name an author.
    package static func isSameBook(title: String, author: String, as other: (title: String, author: String)) -> Bool {
        let key = titleKey(title)
        guard !key.isEmpty, titleKey(other.title) == key else { return false }
        let mine = surnames(author), theirs = surnames(other.author)
        return mine.isEmpty || theirs.isEmpty || !mine.isDisjoint(with: theirs)
    }

    package static func isSameBook(title: String, author: String, as result: BookResult) -> Bool {
        isSameBook(title: title, author: author, as: (result.title, result.author))
    }

    /// The result and, from each other catalogue, the first result that is the same book:
    /// matching title (ignoring case, punctuation, articles and subtitles) and a shared author
    /// surname when both name one. Find Book Info ticks them together, to combine their details.
    package static func sameBook(as book: BookResult, in results: [BookResult]) -> [BookResult] {
        var out = [book]
        for r in results where r.source != book.source && !out.contains(where: { $0.source == r.source })
            && isSameBook(title: book.title, author: book.author, as: r) {
            out.append(r)
        }
        return out
    }

    /// `sameBook`, split by what the open book lacks: with the result clicked, the same book
    /// is ticked from each catalogue that has something the book is missing, and the others
    /// are left for the person to tick. A book that lacks nothing ticks them all, to choose
    /// among for replacing what it has.
    package static func sameBook(as book: BookResult, in results: [BookResult], lacking missing: Set<BookField>)
        -> (ticked: [BookResult], others: [BookResult]) {
        let same = sameBook(as: book, in: results)
        guard !missing.isEmpty else { return (same, []) }
        let rest = same.dropFirst()
        return ([book] + rest.filter { $0.fills(missing) }, rest.filter { !$0.fills(missing) })
    }
}

extension BookResult {
    /// Whether the result has something for the detail: a reader of its own or of one of its
    /// recordings, a cover, chapter lists (its recordings).
    package func has(_ field: BookField) -> Bool {
        func given(_ text: String?) -> Bool { !(text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        switch field {
        case .title: return given(title)
        case .author: return given(author)
        case .narrator: return given(narrator) || recordings.contains { !$0.narrators.isEmpty }
        case .series: return given(seriesLine)
        case .genres: return !genres.isEmpty
        case .year: return year != nil
        case .language: return language != nil
        case .description: return given(description)
        case .cover: return coverURL != nil
        case .chapters: return !recordings.isEmpty
        }
    }

    /// Whether it has something for any of these details.
    package func fills(_ missing: Set<BookField>) -> Bool { missing.contains(where: has) }
}

extension Metadata {
    /// What a catalogue could give the book: the details it has nothing for, and chapters
    /// when it has none of its own (only its files or a disc's tracks).
    package func lacking(hasCover: Bool, ownChapters: Bool) -> Set<BookField> {
        var missing = missingDetails(hasCover: hasCover)
        if !ownChapters { missing.insert(.chapters) }
        return missing
    }

    /// The book's ISBNs, in order.
    package var isbnList: [String] {
        get { isbns ?? [] }
        set {
            var seen = Set<String>()
            let list = newValue.compactMap(ISBN.normalized).filter { seen.insert($0).inserted }
            isbns = list.isEmpty ? nil : list
        }
    }

    /// Adds an edition's ISBNs (its own, then its other editions') after those the book has.
    package mutating func addISBNs(of result: BookResult) {
        isbnList += [result.isbn].compactMap { $0 } + result.otherISBNs
    }
}

/// ISBNs in the one form they are compared and sent in.
package enum ISBN {
    /// "978-951-0-12345-4 kovakantinen" → "9789510123454"; an old ten-digit ISBN
    /// ("951-0-12345-5") becomes the same thirteen digits, so both forms of one product match.
    /// Nil when the text isn't an ISBN ("1 CD").
    package static func normalized(_ raw: String) -> String? {
        let digits = (raw.split(separator: " ").first ?? "").filter { $0.isNumber || $0 == "X" || $0 == "x" }.uppercased()
        if digits.count == 13 { return digits }
        guard digits.count == 10 else { return nil }
        let body = "978" + digits.prefix(9)
        let sum = body.enumerated().reduce(0) { $0 + (Int(String($1.element)) ?? 0) * ($1.offset % 2 == 0 ? 1 : 3) }
        return body + String((10 - sum % 10) % 10)
    }
}
