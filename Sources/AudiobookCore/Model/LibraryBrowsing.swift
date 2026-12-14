import Foundation

/// How the library list is grouped (#13).
package enum LibraryGrouping: String, CaseIterable, Identifiable, Sendable {
    case authors, series, readers
    package var id: String { rawValue }

    package var title: String {
        switch self {
        case .authors: return "Authors"
        case .series: return "Series"
        case .readers: return "Readers"
        }
    }

    /// "By Author", in the View menu.
    package var menuTitle: String {
        switch self {
        case .authors: return "By Author"
        case .series: return "By Series"
        case .readers: return "By Reader"
        }
    }
}

/// One heading of the library list and its books, with a note beside the heading ("book 3
/// missing" for a series with a gap).
package struct BookGroup: Sendable {
    package var title: String
    package var books: [Book]
    package var note: String?

    package init(title: String, books: [Book], note: String? = nil) {
        self.title = title
        self.books = books
        self.note = note
    }
}

package enum LibraryBrowsing {
    /// Heading for books of no series, and for books with no reader, in those groupings.
    package static let noSeries = "Not in a Series"
    package static let unknownReader = "Unknown Reader"

    /// Whether a book matches what was typed in the search field: every word is found in its
    /// title, author, reader, series or description, whatever the case and accents.
    package static func matches(_ book: Book, search: String) -> Bool {
        let words = search.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return true }
        let m = book.metadata
        let text = [m.title, m.author, m.narratedBy, m.series, m.description].joined(separator: "\n")
        return words.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// A person's name as it is filed: surname first ("Oskari Vehmas" is "Vehmas Oskari",
    /// "Ursula K. Le Guin" stays under G, "Pieter van Dalsum" is "van Dalsum Pieter"). Of
    /// several people ("A & B", "A, B") the first counts; "Vehmas, Oskari" is already filed.
    package static func filedName(_ name: String) -> String {
        let people = name.components(separatedBy: CharacterSet(charactersIn: ",&;"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let first = people.first else { return name }
        let words = first.split(separator: " ").map(String.init)
        // "Vehmas, Oskari": one word before the comma, and one name after it.
        if words.count == 1, people.count == 2, name.contains(",") { return "\(first) \(people[1])" }
        guard words.count > 1 else { return first }
        var start = words.count - 1
        while start > 1, let letter = words[start - 1].first, letter.isLowercase { start -= 1 }
        return (words[start...] + words[..<start]).joined(separator: " ")
    }

    /// The books under their headings: A–Z with the unknown heading last, people by surname;
    /// within a heading by series and place in it, then title.
    package static func groups(_ books: [Book], by grouping: LibraryGrouping) -> [BookGroup] {
        let unknown: String
        let heading: (Book) -> String
        switch grouping {
        case .authors:
            unknown = Book.unknownAuthor
            heading = \.displayAuthor
        case .series:
            unknown = noSeries
            heading = { b in
                let s = b.metadata.series.trimmingCharacters(in: .whitespaces)
                return s.isEmpty ? noSeries : s
            }
        case .readers:
            unknown = unknownReader
            heading = { b in
                let r = b.metadata.narratedBy.trimmingCharacters(in: .whitespaces)
                return r.isEmpty ? unknownReader : r
            }
        }
        // Headings differing only in case or accents are one ("The Far Reach", "the far reach").
        var titles: [String: String] = [:]
        var grouped: [String: [Book]] = [:]
        for book in books {
            let h = heading(book)
            let key = h.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            titles[key] = titles[key] ?? h
            grouped[key, default: []].append(book)
        }
        return grouped.keys.sorted { a, b in
            let ta = titles[a]!, tb = titles[b]!
            if ta == unknown || tb == unknown { return tb == unknown && ta != unknown }
            if grouping == .series { return ta.localizedStandardCompare(tb) == .orderedAscending }
            let order = filedName(ta).localizedStandardCompare(filedName(tb))
            return order == .orderedSame ? ta.localizedStandardCompare(tb) == .orderedAscending : order == .orderedAscending
        }.map { key in
            let title = titles[key]!
            let sorted = grouped[key]!.sorted(by: inSeriesOrder)
            let note = grouping == .series && title != noSeries ? missingNote(sorted) : nil
            return BookGroup(title: title, books: sorted, note: note)
        }
    }

    /// By series (none last), place in it, then title.
    package static func inSeriesOrder(_ x: Book, _ y: Book) -> Bool {
        let sx = x.metadata.series.lowercased(), sy = y.metadata.series.lowercased()
        if sx != sy { return sx.isEmpty ? false : (sy.isEmpty ? true : sx < sy) }
        let px = position(x) ?? 0, py = position(y) ?? 0
        if px != py { return px < py }
        return x.displayTitle.localizedStandardCompare(y.displayTitle) == .orderedAscending
    }

    /// The books of a series not in the library, by number: from 1 to the last one there, or to
    /// the series' size when a book gives it. Half numbers (novellas, "19.5") are never missed.
    package static func missingNumbers(_ books: [Book]) -> [Int] {
        let have = Set(books.compactMap(position).filter { $0 >= 1 && $0 <= 1000 }.compactMap { Int(exactly: $0) })
        let total = books.compactMap { Int($0.metadata.seriesTotal.trimmingCharacters(in: .whitespaces)) }.max() ?? 0
        let last = max(have.max() ?? 0, total)
        // A series given as books 2001 and 2010 (years) isn't counted from 1.
        guard last > 0, last <= 100 else { return [] }
        return (1...last).filter { !have.contains($0) }
    }

    /// "book 3 missing", "books 3 and 5 missing", "books 3–5, 8 missing".
    package static func missingNote(_ books: [Book]) -> String? {
        let missing = missingNumbers(books)
        guard !missing.isEmpty else { return nil }
        var runs: [ClosedRange<Int>] = []
        for n in missing {
            if let last = runs.last, last.upperBound == n - 1 { runs[runs.count - 1] = last.lowerBound...n } else { runs.append(n...n) }
        }
        let parts = runs.map { $0.count == 1 ? "\($0.lowerBound)" : $0.count == 2 ? "\($0.lowerBound), \($0.upperBound)" : "\($0.lowerBound)–\($0.upperBound)" }
        let list = missing.count == 2 ? "\(missing[0]) and \(missing[1])" : parts.joined(separator: ", ")
        return (missing.count == 1 ? "book " : "books ") + list + " missing"
    }

    /// A book's place in its series; nil when it isn't a number (tags can hold anything, such as
    /// "1e400", which reads as infinity).
    private static func position(_ book: Book) -> Double? {
        Double(book.metadata.seriesPosition.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
            .flatMap { $0.isFinite ? $0 : nil }
    }
}
