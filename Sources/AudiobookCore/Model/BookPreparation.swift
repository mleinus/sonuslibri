import Foundation

/// What preparing a book found for it, waiting to be reviewed: the book the catalogues gave
/// for it (asked with what was heard at its start, or with its title and author as its files'
/// tags gave them) and the chapter list of the recording as long as it. Nothing here is
/// filled into the book until its review uses it.
package struct BookPreparation: Codable, Hashable, Sendable {
    /// The catalogues were asked for this book.
    package var lookedUp: Bool? = nil
    /// The book they gave, with its details, to be used or set aside ("Not This Book").
    package var suggested: BookResult? = nil
    package var notThisBook: Bool? = nil
    /// The catalogues were asked for the chapter list of the suggested book's recording whose
    /// length is the book's, and the list they gave.
    package var chaptersLookedUp: Bool? = nil
    package var chapterList: CatalogueChapterList? = nil
    package var chapterListSetAside: Bool? = nil
    /// Prepared by itself with something to offer, and not reviewed yet: what the library goes
    /// by when it opens.
    package var awaitsReview: Bool? = nil
    /// The person went through the book's review (used it, or turned its chapters down): what
    /// was offered there isn't a reason to offer a review again. Undo of the review clears it.
    package var reviewed: Bool? = nil

    package init() {}

    /// A library saved before books kept this themselves: it was kept with the opening heard.
    package init(from opening: HeardOpening) {
        lookedUp = opening.lookedUp
        suggested = opening.suggested
        notThisBook = opening.notThisBook
        chaptersLookedUp = opening.chaptersLookedUp
        chapterList = opening.chapterList
        chapterListSetAside = opening.chapterListSetAside
    }
}

extension Book {
    /// What preparing found for the book: its own record, else what an earlier version kept
    /// with the opening heard, else nothing.
    package var prepared: BookPreparation {
        preparation ?? ChapterSpotter.opening(inBook: chapters).map(BookPreparation.init(from:)) ?? BookPreparation()
    }

    /// Whether a review has anything to show for the book: a catalogue match, a chapter list,
    /// chapter headings found (`headings` of them), details heard that it lacks, or a title,
    /// author or cover still missing (to type and search for in the review).
    package func reviewOffers(headings: Int) -> Bool {
        let found = prepared
        if found.suggested != nil, found.notThisBook != true { return true }
        if found.chapterList != nil, found.chapterListSetAside != true { return true }
        if headings > 0 { return true }
        if ChapterSpotter.opening(inBook: chapters)?.filling(metadata) != nil { return true }
        func empty(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }
        return empty(metadata.title) || empty(metadata.author) || coverArtName == nil
    }

    /// The book waits to be reviewed: chapter headings heard in it were never used, or it was
    /// prepared and has something to offer.
    package var awaitsReview: Bool { hasHeadingsWaiting || preparation?.awaitsReview == true }
}

extension CatalogueChapterList {
    /// How long the recording is: where its last chapter ends, when its chapters have lengths.
    package var seconds: Double? {
        guard let end = marks.map({ $0.start + $0.duration }).max(), marks.contains(where: { $0.duration > 0 }) else { return nil }
        return end
    }
}
