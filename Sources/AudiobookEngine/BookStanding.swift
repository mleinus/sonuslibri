import Foundation
import AudiobookCore

// Where a book stands in this library, given what the engine is doing with it: the same
// answers for the Mac app's panel and for a page.

extension LibraryEngine {
    package func chapterState(of book: Book) -> ChapterState {
        let hearing = chapterHearing
        let state: ChapterHearingState?
        if hearing.progress[book.id] != nil { state = hearing.current == book.id ? .now : .waiting }
        // Analysed, the catalogues still being asked: ready once, when they have answered.
        else if hearing.toReview.contains(book.id) { state = isLookingUp(book.id) ? .now : .toReview }
        else { state = nil }
        return book.chapterState(hearing: state)
    }

    /// Where a book's chapters stand, in words. A book being prepared by itself says what it
    /// was recognised as and how far it is: "Probably “Quiet Engines” by Tomas Reyes ·
    /// preparing 40 %". Read-only: nothing is filled in before its review.
    package func chapterText(of book: Book) -> String {
        let hearing = chapterHearing
        guard hearing.automatic.contains(book.id), hearing.progress[book.id] != nil || hearing.isHearing(book.id) || isLookingUp(book.id) else {
            return chapterState(of: book).text
        }
        let percent = hearing.fraction(of: book.id).map { " \(Int(($0 * 100).rounded())) %" } ?? ""
        return hearing.probably(book).map { "\($0) · preparing\(percent)" } ?? "Preparing…\(percent)"
    }

    /// The book's one next step: the first thing its checklist still lacks, then the audiobook.
    package func nextStep(of book: Book) -> BookStep? {
        // A book from before the review walk with something found: its review comes first too.
        // Being prepared by itself: analysed, or looked up in the catalogues.
        let preparing = chapterHearing.automatic.contains(book.id) && (chapterHearing.isHearing(book.id) || isLookingUp(book.id))
        let chapters = chapterState(of: book)
        if !preparing, chapters.action != nil, hasReview(book) { return .reviewChapters }
        return book.nextStep(chapterState: chapters, queued: booksWaitingToBeCreated.contains(book.id),
                      canUpdateDetails: canUpdateDetails(book), canUpdateOriginals: originals(of: book).canUpdate,
                      preparing: preparing)
    }

    /// Something found for the book waits to be looked at: it is in the review walk, or (a
    /// library from before the walk) details heard, a catalogue match or a chapter list wait.
    package func hasReview(_ book: Book) -> Bool {
        if booksToReview.contains(book.id) { return true }
        if chapterHearing.isHearing(book.id) || isLookingUp(book.id) || book.preparation?.reviewed == true { return false }
        return heardDetails(for: book) != nil || suggestedBook(for: book) != nil || suggestedChapters(for: book) != nil
    }
}
