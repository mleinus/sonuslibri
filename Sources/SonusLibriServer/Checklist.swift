import Foundation
import AudiobookCore
import AudiobookEngine

/// Something the page can do for a book, by a name the page knows and the words on its button.
struct BookAction: Encodable {
    var id: String
    var title: String

    init(id: String, title: String) {
        self.id = id
        self.title = title
    }

    /// A book's next step, named as the Mac app's button for it is.
    init(_ step: BookStep) {
        let title: String
        switch step {
        case .details: title = "Fetch Metadata…"
        case .cover: title = "Choose Cover…"
        case .findChapters: title = "Find Chapters"
        case .reviewChapters: title = "Review…"
        case .create: title = "Create Audiobook"
        case .updateDetails: title = "Update Audiobook Details"
        case .markComplete: title = "Mark as Complete…"
        case .updateOriginals: title = "Update Original Files…"
        }
        self.init(id: String(describing: step), title: title)
    }

    init(_ action: ChapterAction) {
        switch action {
        case .find: self.init(id: "findChapters", title: "Find Chapters")
        case .review: self.init(id: "reviewChapters", title: "Review…")
        case .edit: self.init(id: "editChapters", title: "Edit Chapters")
        }
    }
}

/// One line of a book's checklist: what it has or still lacks, and the way to put it right.
/// The lines and their words are the Mac app's (the book panel's Checklist).
struct ChecklistLine: Encodable {
    /// How the line's mark reads.
    enum State: String, Encodable {
        case done, attention, part, todo, waiting, busy, review
    }

    var state: State
    var text: String
    var action: BookAction?

    @MainActor static func lines(of book: Book, in engine: LibraryEngine) -> [ChecklistLine] {
        let chapters = engine.chapterState(of: book)
        let issues = book.issues(chapterState: chapters)
        let named = [BookIssue.title, .author].filter(issues.contains)
        let lacking = book.metadata.incompleteDetails
        let fetch = BookAction(.details)
        // One way to the catalogues: on the first line, or on the details line when only
        // those are missing.
        let fetchBelow = named.isEmpty && !lacking.isEmpty
        var lines = [
            ChecklistLine(state: named.isEmpty ? .done : .attention,
                          text: named.isEmpty ? "Title and author" : named.map(\.rawValue).joined(separator: ", "),
                          action: fetchBelow ? nil : fetch),
            ChecklistLine(state: book.coverArtName == nil ? .attention : .done, text: book.coverArtName == nil ? "No cover" : "Cover",
                          action: book.coverArtName == nil ? BookAction(.cover) : nil),
            // Not needed to make the book, so never a warning.
            ChecklistLine(state: lacking.isEmpty ? .done : .part, text: book.metadata.detailsLine, action: fetchBelow ? fetch : nil),
            ChecklistLine(state: mark(chapters), text: engine.chapterText(of: book),
                          action: chapters.action.map(BookAction.init)),
        ]
        if let ripped = book.discsRippedText, !book.importedDiscs.isEmpty {
            lines.append(ChecklistLine(state: book.missingDiscs.isEmpty ? .done : .attention, text: ripped))
        }
        lines.append(made(book, in: engine))
        return lines
    }

    private static func mark(_ chapters: ChapterState) -> State {
        switch chapters {
        case .noAudio, .perFile: return .todo
        case .listening: return .busy
        case .waitingToListen: return .waiting
        case .toReview: return .review
        case .notFound: return .attention
        case .found: return .done
        }
    }

    /// The last line: whether the book is an audiobook yet, and how to make it one.
    @MainActor private static func made(_ book: Book, in engine: LibraryEngine) -> ChecklistLine {
        let kind = book.audiobookOptions.format.fileExtension.uppercased()
        let alreadyM4B = OriginalFiles.isAlreadyM4B(book)
        if engine.booksWaitingToBeCreated.contains(book.id) {
            return ChecklistLine(state: .waiting, text: "Waiting in the queue to be made into an \(kind)")
        }
        guard let built = book.lastCreated else {
            if alreadyM4B {
                return ChecklistLine(state: .done, text: "Already an M4B",
                                     action: engine.originals(of: book).canUpdate ? BookAction(id: "markComplete", title: "Mark as Complete…") : nil)
            }
            return ChecklistLine(state: .todo, text: "Not an \(kind) yet", action: book.chapters.isEmpty ? nil : BookAction(id: "create", title: "Create"))
        }
        let again = BookAction(id: "create", title: "Create Again")
        switch book.createdState {
        case .detailsChanged:
            let action: BookAction? = alreadyM4B
                ? (engine.originals(of: book).canUpdate ? BookAction(id: "updateOriginals", title: "Update…") : nil)
                : (engine.canUpdateDetails(book) ? BookAction(id: "updateDetails", title: "Update") : again)
            return ChecklistLine(state: .attention, text: book.changedLine ?? "", action: action)
        case .audioChanged:
            return ChecklistLine(state: .attention, text: book.changedLine ?? "", action: again)
        default:
            let when = built.formatted(date: .abbreviated, time: .shortened)
            return ChecklistLine(state: .done, text: alreadyM4B ? "Complete · \(when)" : "\(kind) made \(when)")
        }
    }
}
