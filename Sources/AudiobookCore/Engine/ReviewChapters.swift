import Foundation

/// What a book's review can do about its chapters.
package enum ReviewChapterChoice: String, CaseIterable, Sendable {
    /// The chapters found by analysing the book, named as the catalogue names them.
    case analysedWithNames
    /// The chapters found by analysing the book, named as the reader says them.
    case analysed
    /// The catalogue's names on the chapters the book has; their times stay.
    case namesOnOwn
    /// The book cut at the catalogue's times, with its names.
    case catalogue
    case keep

    /// The choice in the review's menu; `source` is the catalogue the chapter list is from.
    package func title(source: String?, headings: Int, listCount: Int) -> String {
        let catalogue = source.map { "\($0)'s" } ?? "The catalogue's"
        switch self {
        case .analysedWithNames: return "\(catalogue) names on the \(Format.counted(headings, "chapter")) found by analysing"
        case .analysed: return "The \(Format.counted(headings, "chapter")) found by analysing"
        case .namesOnOwn: return "\(catalogue) names on your chapters"
        case .catalogue: return "\(catalogue) \(Format.counted(listCount, "chapter")), times and names"
        case .keep: return "Keep the chapters as they are"
        }
    }
}

/// The chapters part of a book's review: what can be used, and how the catalogue's recording
/// compares with the book.
package enum ReviewChapters {
    /// A recording within this many seconds of the book is as long as the book.
    package static let sameLength = 15.0

    /// What applies to a book, the best first: the first is what Return uses.
    /// `headings` chapter headings were found by analysing it, the catalogue's list has
    /// `listCount` chapters (nil without a list), the book has `chapterCount` now.
    /// A book that has chapters of its own keeps them unless the catalogue's names fit them one
    /// to one; headings that carry a warning (`concerns`) are never what Return uses.
    package static func choices(headings: Int, listCount: Int?, chapterCount: Int,
                                existing: CatalogueChapters.Existing, concerns: Bool) -> [ReviewChapterChoice] {
        var found: [ReviewChapterChoice] = []
        if headings > 0, listCount == headings { found.append(.analysedWithNames) }
        if headings > 0 { found.append(.analysed) }
        var own: [ReviewChapterChoice] = []
        if let listCount, CatalogueChapters.suggested(listCount: listCount, chapterCount: chapterCount, existing: existing) == .rename {
            own.append(.namesOnOwn)
        }
        let list: [ReviewChapterChoice] = listCount.map { $0 > 0 ? [.catalogue] : [] } ?? []
        var order: [ReviewChapterChoice]
        if existing == .real {
            order = own + [.keep] + found + list
        } else {
            // The catalogue's names on the chapters found are placed by the reader's own headings;
            // on the book's files only when nothing better was found.
            order = found.contains(.analysedWithNames) ? found + list + [.keep] : found + own + list + [.keep]
        }
        if concerns {
            order.removeAll { $0 == .keep }
            order.insert(.keep, at: 0)
        }
        return order
    }

    /// How a catalogue's recording compares with the book: "same length" within `sameLength`
    /// seconds, else how much longer or shorter it is ("3 min 12 s longer").
    /// What analysing a book gave, for the review's chapters line: how many chapters were
    /// found, that they were put away, that no heading was heard, or that it wasn't analysed.
    package static func heardNote(found: Int, analysed: Bool, putAway: Bool) -> String {
        if found > 0 { return "\(Format.counted(found, "chapter")) found by analysing" }
        if putAway { return "the chapters found were put away" }
        return analysed ? "no chapter headings heard" : "not analysed for chapters yet"
    }

    package static func lengthNote(bookSeconds: Double, recordingSeconds: Double) -> (text: String, same: Bool) {
        let difference = (recordingSeconds - bookSeconds).rounded()
        guard abs(difference) > sameLength else { return ("same length", true) }
        let seconds = Int(abs(difference))
        let (h, m, s) = (seconds / 3600, seconds % 3600 / 60, seconds % 60)
        let length = h > 0 ? "\(h) h \(m) min" : m > 0 ? "\(m) min \(s) s" : "\(s) s"
        return ("\(length) \(difference > 0 ? "longer" : "shorter")", false)
    }
}
