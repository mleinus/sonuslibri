import Foundation

/// The words of a book's row in the library and of the details panel when several books are
/// selected.
package enum LibraryRowText {
    /// What a book still lacks, kept to one quiet line: the first thing missing, and how many
    /// more (the details panel's checklist lists them all). Nil when nothing is missing.
    package static func issueLine(_ issues: [BookIssue]) -> String? {
        guard let first = issues.first else { return nil }
        return issues.count == 1 ? first.rawValue : "\(first.rawValue) and \(issues.count - 1) more"
    }

    /// The details that would complete a book ("No reader or year"), said on its row only when
    /// nothing it needs is missing: one quiet line a row.
    package static func detailsLine(issues: [BookIssue], missing: [BookField]) -> String? {
        issues.isEmpty && !missing.isEmpty ? Metadata.detailsLine(missing: missing) : nil
    }

    /// Who wrote and read the book and its series, leaving out the one the list is grouped by
    /// (its group header already says it).
    package static func byline(author: String, reader: String, series: String, groupedBy: LibraryGrouping?) -> String {
        var parts: [String] = []
        if groupedBy != .authors, !author.isEmpty { parts.append(author) }
        if groupedBy != .readers, !reader.isEmpty { parts.append("read by \(reader)") }
        if groupedBy != .series, !series.isEmpty { parts.append(series) }
        return parts.joined(separator: " · ")
    }

    /// The letter shown on a book that has no cover: the title's first letter, so books without
    /// covers still look different from each other. Nil when the title has no letter.
    package static func placeholderLetter(for title: String) -> String? {
        title.first(where: \.isLetter).map { String($0).uppercased() }
    }

    /// Said in the details panel when several books are selected.
    package static func selectionNote(count: Int) -> String {
        "\(count) books are made one after another; the Queue button in the toolbar shows them."
    }
}

extension Book {
    /// The letter on this book's stand-in cover: from the title it really has, so an untitled
    /// book shows the book symbol rather than the "U" of "Untitled Book".
    package var coverLetter: String? { LibraryRowText.placeholderLetter(for: metadata.title) }
}
