import SwiftUI
import AudiobookCore

extension ChapterState {
    var symbol: String {
        switch self {
        case .noAudio: return "circle.dashed"
        case .listening: return "waveform"
        case .waitingToListen: return "clock"
        // Waiting for a yes is not the same as missing: its own mark, Review's waveform.
        case .toReview: return "waveform.circle.fill"
        case .notFound: return "exclamationmark.circle.fill"
        case .found: return "checkmark.circle.fill"
        case .perFile: return "circle"
        }
    }

    var tint: Color {
        switch self {
        // Orange says something is missing; what waits for a review is in the accent colour.
        case .toReview: return .accentColor
        case .notFound: return .orange
        case .found: return .green
        default: return .secondary
        }
    }
}

extension BookStep {
    /// The step as a button, named as its menu command is.
    var title: String {
        switch self {
        case .details: return "Fetch Metadata…"
        case .cover: return "Choose Cover…"
        case .findChapters: return "Find Chapters"
        case .reviewChapters: return "Review…"
        case .create: return "Create Audiobook"
        case .updateDetails: return "Update Audiobook Details"
        case .markComplete: return "Mark as Complete…"
        case .updateOriginals: return "Update Original Files…"
        }
    }

    var symbol: String {
        switch self {
        case .details: return "magnifyingglass"
        case .cover: return "photo"
        case .findChapters, .reviewChapters: return "waveform"
        case .create: return "books.vertical"
        case .updateDetails, .updateOriginals: return "arrow.triangle.2.circlepath"
        case .markComplete: return "checkmark.seal"
        }
    }

    var help: String {
        switch self {
        case .details: return "Look the book up in the catalogues and choose which details, cover and chapters to use"
        case .cover: return "Covers of this book from the cover plugins (bookshops, catalogues, libraries), or a picture of your own"
        case .findChapters: return "The Mac analyses the book in the background (nothing is played) and finds where the reader says each chapter heading, then asks before using them"
        case .reviewChapters: return "See what was found for this book (its details, cover and chapters) and use it"
        case .create: return "Make the book into an audiobook file; while other work runs it waits in the queue"
        case .updateDetails: return "Write the details as they are now into the audiobook's files, keeping their audio as it is"
        case .markComplete: return "Write the details into the M4B the book was added from, its audio as it is, and mark it done"
        case .updateOriginals: return "Write the details as they are now into the M4B files the book was added from, keeping their audio as it is"
        }
    }


    /// Steps that write files and so wait while a disc rips or a book is made. Creating
    /// doesn't: it joins the queue.
    var waitsForWork: Bool {
        switch self {
        case .updateDetails, .markComplete, .updateOriginals: return true
        default: return false
        }
    }
}

/// The button for a book's next chapter step, the same in the book list and the details
/// checklist; `short` for the checklist's narrow column.
struct ChapterActionButton: View {
    let doc: LibraryDocument
    let book: Book
    let action: ChapterAction
    var short = false

    var body: some View {
        switch action {
        case .find:
            Button(short ? "Find" : "Find Chapters") { doc.perform(.find, onBook: book.id) }
                .help("Find Chapters: the Mac analyses the book in the background (nothing is played) and finds where the reader says each chapter heading, then asks before using them")
        case .review:
            Button("Review…") { doc.perform(.review, onBook: book.id) }
                .help("See what was found for this book (its details, cover and chapters) and use it")
        case .edit:
            Button(short ? "Edit" : "Edit Chapters") { doc.perform(.edit, onBook: book.id) }
                .help("Open the book to rename, join, split and reorder its chapters (double-click the book)")
        }
    }
}

extension LibraryDocument {
    func issues(of book: Book) -> [BookIssue] { book.issues(chapterState: chapterState(of: book)) }

    /// "Ready to review: details and chapters", naming only what there is.
    func reviewLine(of book: Book) -> String {
        func empty(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }
        let details = heardDetails(for: book) != nil || suggestedBook(for: book) != nil
            || empty(book.metadata.title) || empty(book.metadata.author) || book.coverArtName == nil
        let chapters = suggestedChapters(for: book) != nil
            || (book.headingsSetAside != true && !(ChapterSpotter.heardInBook(book.chapters)?.headings.isEmpty ?? true))
        let parts = (details ? ["details"] : []) + (chapters ? ["chapters"] : [])
        return parts.isEmpty ? "Ready to review" : "Ready to review: \(parts.joined(separator: " and "))"
    }

    /// The book is being prepared by itself: analysed, or looked up in the catalogues.
    func isPreparing(_ id: UUID) -> Bool {
        chapterHearing.automatic.contains(id) && (chapterHearing.isHearing(id) || isLookingUp(id))
    }

    /// Takes a book's next chapter step: Find selects the book and listens to it, Review shows
    /// Review with the book's headings unfolded, Edit opens the book.
    func perform(_ action: ChapterAction, onBook id: UUID) {
        switch action {
        case .find:
            guard focusBook(id) != nil else { return }
            findChaptersByListening()
        case .review:
            openReview(at: id)
        case .edit: openBook(id)
        }
    }

    /// Whether making the audiobook is the next step for every one of these books: what the
    /// toolbar's Create Audiobook is tinted by. Never true for a book that already is an M4B,
    /// whose own steps (Mark as Complete, Update Original Files) are in its panel.
    func createIsNext(for ids: [UUID]) -> Bool {
        let books = data.books.filter { ids.contains($0.id) }
        return !books.isEmpty && books.allSatisfy {
            $0.nextStep(chapterState: chapterState(of: $0), queued: booksWaitingToBeCreated.contains($0.id),
                        canUpdateDetails: canUpdateDetails($0)) == .create
        }
    }

    /// Whether the book panel shows: when it is wanted and the library has a book. An empty
    /// library has one empty state, in the middle of the window, not a second one beside it.
    /// Nor is it beside the Queue, which is about what runs and not about a book.
    nonisolated static func panelShown(wanted: Bool, books: Int, queue: Bool) -> Bool { wanted && books > 0 && !queue }
    var bookPanelShown: Bool { Self.panelShown(wanted: showBookPanel, books: data.books.filter(\.isListed).count, queue: showsQueue) }

    /// Whether the toolbar's Create Audiobook is the tinted one. A window has one tinted
    /// action: while the panel shows the one selected book, its next-step button is that, and
    /// the toolbar's stays plain.
    nonisolated static func toolbarTintsCreate(isNext: Bool, books: Int, panelShown: Bool) -> Bool {
        isNext && !(panelShown && books == 1)
    }

    /// Takes a book's next step, from its checklist or the button under its panel.
    func perform(_ step: BookStep, onBook id: UUID) {
        switch step {
        case .details: if focusBook(id) != nil { requestedSheet = .findInfo }
        case .cover: if focusBook(id) != nil { requestedSheet = .chooseCover }
        case .findChapters: perform(.find, onBook: id)
        case .reviewChapters: perform(.review, onBook: id)
        case .create: createAudiobooksAsking([id])
        case .updateDetails: updateDetails([id])
        case .markComplete: markCompleteAsking([id])
        case .updateOriginals: updateOriginalsAsking([id])
        }
    }

    /// The books the library list shows: those in the filter that match the search.
    func listedBooks(in filter: LibraryFilter) -> [Book] {
        books(in: filter).filter { LibraryBrowsing.matches($0, search: librarySearch) }
    }

    /// Select All (⌘A) in the library: every book the list shows, which is the sidebar's list
    /// narrowed by the search. With none shown the selection stays as it is.
    func selectShown(in filter: LibraryFilter) {
        let shown = listedBooks(in: filter).map(\.id)
        if !shown.isEmpty { selectedBooks = Set(shown) }
    }

    /// Deselect All (⌘D, or a click on the empty space between the books): no book is selected.
    func deselectBooks() { selectedBooks = [] }

    /// Whether there is anything to deselect in the library (not while a book is open).
    var canDeselectBooks: Bool { openBookID == nil && !showsQueue && !selectedBooks.isEmpty }

    func books(in filter: LibraryFilter) -> [Book] {
        data.books.filter { book in
            guard book.isListed else { return false }
            switch filter {
            case .all: return true
            case .session: return sessionBooks.contains(book.id)
            case .audiobooks: return book.lastCreated != nil
            case .toReview: return booksToReview.contains(book.id)
            case .notCreated: return book.lastCreated == nil
            case .noChapters: return chapterState(of: book).needsChapters
            case .missingBasics: return !issues(of: book).filter { $0 != .chapters }.isEmpty
            case .incompleteDetails: return !book.metadata.incompleteDetails.isEmpty
            }
        }
    }

    /// What other books in the library have in a detail, for suggestions while typing.
    func known(_ value: (Metadata) -> String) -> [String] {
        Set(data.books.map { value($0.metadata).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

/// What the library list shows, chosen in the sidebar.
enum LibraryFilter: String, CaseIterable, Identifiable {
    case all, session, audiobooks, toReview, notCreated, noChapters, incompleteDetails
    /// No title, author or cover. Its stored name is from when it was the only details list.
    case missingBasics = "missingDetails"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All Books"
        case .session: return "Added This Session"
        case .audiobooks: return "Audiobooks"
        case .toReview: return "To Review"
        case .notCreated: return "Not Created Yet"
        case .noChapters: return "No Chapters Yet"
        case .missingBasics: return "Missing Basics"
        case .incompleteDetails: return "Missing Details"
        }
    }

    var symbol: String {
        switch self {
        case .all: return "books.vertical"
        case .session: return "clock"
        case .audiobooks: return "headphones"
        case .toReview: return "waveform"
        case .notCreated: return "square.dashed"
        case .noChapters: return "list.bullet.indent"
        case .missingBasics: return "exclamationmark.circle"
        case .incompleteDetails: return "circle.lefthalf.filled"
        }
    }

    /// Why the list is empty under this filter.
    var emptyNote: String {
        switch self {
        case .all: return ""
        case .session: return "Nothing has been added since the app was opened."
        case .audiobooks: return "No book has been made into an audiobook yet."
        case .toReview: return "No book is waiting to be reviewed."
        case .notCreated: return "Every book has been made into an audiobook."
        case .noChapters: return "Every book has its chapters."
        case .missingBasics: return "Every book has a title, an author and a cover."
        case .incompleteDetails: return "Every book has its reader, genres, year and description."
        }
    }
}

/// The sidebar: the whole library, the books that still need something, and the queue.
struct LibrarySidebar: View {
    let doc: LibraryDocument
    @Binding var filter: LibraryFilter

    private enum Item: Hashable {
        case books(LibraryFilter), queue
    }

    var body: some View {
        List(selection: Binding<Item?>(get: { doc.showsQueue ? .queue : .books(filter) }, set: { chosen in
            switch chosen {
            case .queue: doc.showsQueue = true
            case .books(let chosen):
                filter = chosen
                doc.showsQueue = false
                if doc.openBookID != nil { doc.closeBook() }
            case nil: break
            }
        })) {
            Section("Library") {
                row(.all)
                row(.session)
                row(.audiobooks)
            }
            Section("To Do") {
                row(.toReview)
                row(.notCreated)
                row(.noChapters)
                row(.missingBasics)
                row(.incompleteDetails)
            }
            Section("Activity") {
                Label(doc.queuePaused ? "Queue (Paused)" : "Queue", systemImage: doc.queuePaused ? "pause.circle" : "list.bullet.rectangle")
                    .badge(doc.queueCount)
                    .tag(Item.queue)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let newer = doc.updates.newer { UpdateNotice(newer: newer) }
        }
    }

    private func row(_ filter: LibraryFilter) -> some View {
        Label(filter.title, systemImage: filter.symbol)
            .badge(doc.books(in: filter).count)
            .tag(Item.books(filter))
    }
}

/// The foot of the sidebar while there is a newer version: which one, and its page on a click.
struct UpdateNotice: View {
    let newer: NewerVersion
    @Environment(\.openURL) private var openURL
    @ViewState private var hovered = false

    var body: some View {
        Button { openURL(newer.page) } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.up.circle").imageScale(.large).foregroundStyle(.linkText)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Update Available").foregroundStyle(.linkText)
                    Text(verbatim: "\(AppVersion.shown) → \(newer.version)")
                        .font(.detail)
                        .monospacedDigit()
                        .foregroundStyle(.secondaryText)
                }
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(.quaternary.opacity(hovered ? 1 : 0), in: .rect(cornerRadius: 6))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .padding(10)
        .help("SonusLibri \(newer.version) is available. Opens its page, with what is new and the download")
        .accessibilityLabel("Update available: version \(newer.version). You have \(AppVersion.shown)")
        .accessibilityHint("Opens its download page")
    }
}

/// A text field that offers what the library already has (authors, readers, series) while typing.
struct SuggestingField: View {
    let title: String
    @Binding var text: String
    var prompt: String
    var suggestions: [String]

    var body: some View {
        TextField(title, text: $text, prompt: Text(prompt))
            .textInputSuggestions {
                ForEach(matches, id: \.self) { Text($0).textInputCompletion($0) }
            }
    }

    private var matches: [String] { Self.matches(for: text, in: suggestions) }

    /// Up to eight suggestions holding what is typed, those that start with it first.
    static func matches(for text: String, in suggestions: [String]) -> [String] {
        let typed = text.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return Array(suggestions.prefix(8)) }
        let holding = suggestions.filter {
            $0.localizedCaseInsensitiveContains(typed) && $0.caseInsensitiveCompare(typed) != .orderedSame
        }
        let starting = holding.filter { $0.lowercased().hasPrefix(typed.lowercased()) }
        return Array((starting + holding.filter { !starting.contains($0) }).prefix(8))
    }
}
