import SwiftUI
import AudiobookCore

/// The Queue button in the toolbar: how much is running or waiting; it shows the queue in the
/// window (and the library again).
struct QueueButton: View {
    let doc: LibraryDocument

    var body: some View {
        let count = doc.queueCount
        Button { doc.showsQueue.toggle() } label: {
            Label("Queue", systemImage: "list.bullet.rectangle")
        }
        .badge(count)
        .help(doc.showsQueue ? "Back to the library" : count > 0 ? "Show the queue: what is being done and what waits its turn"
              : "Show the queue: nothing is waiting")
        .accessibilityLabel(count > 0 ? "Queue, \(count) items" : "Queue")
    }
}

/// The queue, in the window: what runs now (with Stop), and what waits its turn: books to be
/// made into audiobooks, books to be heard for chapters, chapters heard and waiting to be looked
/// at, files to be added, and discs whose rip continues when they go back in. Each entry can be
/// taken out; Pause holds everything that waits, Run lets it go on, Clear takes out what waits.
struct QueuePane: View {
    let doc: LibraryDocument
    @ViewState private var confirmsClear = false

    private var hearing: ChapterHearing { doc.chapterHearing }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if doc.queueIsEmpty {
                ContentUnavailableView {
                    Label("Nothing in the Queue", systemImage: "list.bullet.rectangle")
                } description: {
                    Text("Select books in the library, then Create Audiobook or Find Chapters: several at once are done one after another, and show here.")
                } actions: {
                    Button("Back to the Library") { doc.showsQueue = false }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                entries
            }
        }
    }

    /// The queue's title at the leading edge, Run / Pause in the middle of the pane, under the
    /// toolbar's status display, as the library's Authors / Series / Readers, and Clear by
    /// itself at the trailing edge: it is an action that takes things away, not a third state.
    /// Whether Run and Pause show their colours: not Run's green while nothing runs or waits.
    nonisolated static func tintsControls(empty: Bool, paused: Bool) -> Bool { !empty || paused }

    private var header: some View {
        let waiting = waitingCount
        return SegmentedBar("Queue", selection: Binding(
            get: { doc.queuePaused ? QueueControl.pause : .run },
            set: { control in
                switch control {
                case .run: doc.setQueuePaused(false)
                case .pause: doc.setQueuePaused(true)
                }
            }), options: QueueControl.allCases.map { ($0, $0.title) })
            .with(\.icons, Dictionary(uniqueKeysWithValues: QueueControl.allCases.map { ($0, $0.symbol) }))
            .with(\.tints, Self.tintsControls(empty: doc.queueIsEmpty, paused: doc.queuePaused) ? [.run: .green, .pause: .orange] : [:])
            .help("Run: what waits is done one after another. Pause: the work running now finishes, nothing else starts.")
            .frame(maxWidth: .infinity)
            .overlay(alignment: .trailing) {
                Button("Clear…", systemImage: "xmark") { confirmsClear = true }
                    .disabled(waiting == 0)
                    .help("Take everything that waits out of the queue; what runs now goes on")
            }
            .overlay(alignment: .leading) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Queue").font(.headline)
                    Text(doc.queuePaused ? "Paused: nothing waiting starts" : doc.queueIsEmpty ? "Nothing is running or waiting" : "Done one after another")
                        .font(.detail).foregroundStyle(.secondaryText).lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .confirmationDialog("Take \(Format.counted(waiting, "waiting item")) out of the queue?", isPresented: $confirmsClear) {
                Button("Clear the Queue", role: .destructive) { doc.clearQueue() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("What runs now goes on. Chapters already found stay, waiting for you.")
            }
    }

    private var waitingCount: Int {
        doc.booksWaitingToBeCreated.count + doc.queuedAdds.count + hearing.waitingBooks.count
    }

    private var entries: some View {
        List {
            if !doc.running.isEmpty {
                Section("Now") { ForEach(doc.running.map { (ObjectIdentifier($0), $0) }, id: \.0) { now($0.1) } }
            }
            let toCreate = doc.booksWaitingToBeCreated
            if !toCreate.isEmpty {
                Section("Waiting to Be Created") {
                    ForEach(toCreate, id: \.self) { id in
                        bookLine(id, detail: doc.queuePaused ? "Paused" : "Waiting its turn") {
                            doc.creatingBooks.removeAll { $0 == id && $0 != doc.creatingBooks.first }
                            doc.queuedAudiobooks.removeAll { $0 == id }
                        }
                    }
                    .onMove { from, to in
                        // Only books queued after the batch being made can change places.
                        let batch = doc.creatingBooks.dropFirst().count
                        guard from.allSatisfy({ $0 >= batch }), to >= batch else { return }
                        doc.queuedAudiobooks.move(fromOffsets: IndexSet(from.map { $0 - batch }), toOffset: to - batch)
                    }
                }
            }
            let listening = (hearing.current.map { [$0] } ?? []) + hearing.waitingBooks
            if !listening.isEmpty {
                Section("Being Analysed for Chapters") {
                    ForEach(listening, id: \.self) { id in
                        bookLine(id, detail: listeningDetail(id), progress: hearing.fraction(of: id)) {
                            hearing.stop(id)
                        }
                        if hearing.current == id, let book = doc.data.books.first(where: { $0.id == id }) {
                            heardSoFar(hearing.headingsSoFar(in: book))
                        }
                    }
                }
            }
            if !hearing.toReview.isEmpty {
                Section("Ready to Review") {
                    ForEach(hearing.toReview, id: \.self) { id in
                        bookLine(id, detail: foundDetail(id), action: ("Review…", {
                            doc.openReview(at: id)
                        })) {
                            hearing.turnDown(id)
                        }
                        if let book = doc.data.books.first(where: { $0.id == id }) {
                            let headings = hearing.headingsSoFar(in: book)
                            if !headings.isEmpty { heardSoFar(headings) }
                        }
                    }
                }
            }
            if !doc.queuedAdds.isEmpty {
                Section("Files Waiting to Be Added") {
                    ForEach(Array(doc.queuedAdds.enumerated()), id: \.offset) { index, add in
                        line(symbol: "doc.badge.plus",
                             title: add.urls.count == 1 ? add.urls[0].lastPathComponent : "\(add.urls.count) files and folders",
                             detail: add.urls.count == 1 ? "Added when the work above is done"
                                 : add.urls.prefix(3).map(\.lastPathComponent).joined(separator: ", ") + (add.urls.count > 3 ? " …" : ""),
                             removeHelp: "Don't add them") {
                            doc.removeQueuedAdd(at: index)
                        }
                    }
                }
            }
            // Not the disc ripping now: its journal is kept as it goes, and it shows above.
            if !doc.waitingRips.isEmpty {
                Section("Discs to Continue") {
                    ForEach(doc.waitingRips) { paused in
                        line(symbol: "opticaldisc", title: paused.label,
                             detail: paused.toContinue, removeHelp: RipJournal.throwAwayHelp) {
                            doc.discardPausedRip(paused.discKey)
                        }
                    }
                }
            }
        }
        .listStyle(.inset)
    }

    /// Every heading heard in a book (so far, for the one being listened to): where each chapter
    /// starts, its name and what the reader said there.
    @ViewBuilder private func heardSoFar(_ headings: [HeardChapter]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if headings.isEmpty {
                Text("No chapter headings heard yet. They show here as they are heard.").foregroundStyle(.secondaryText)
            } else {
                ForEach(headings) { heading in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(Format.clock(heading.start)).monospacedDigit().foregroundStyle(.secondaryText).frame(width: 60, alignment: .trailing)
                        Text(heading.name(withSpokenTitle: true)).fontWeight(.medium).frame(width: 220, alignment: .leading).lineLimit(1)
                        Text("“\(heading.heard)”").foregroundStyle(.secondaryText).lineLimit(1).truncationMode(.tail)
                    }
                }
            }
        }
        .font(.detail)
        .padding(.leading, 38)
        .padding(.bottom, 4)
        .animation(.default, value: headings.count)
    }

    /// What runs now: its name, the step it is at, how far, how long still, and Stop.
    private func now(_ activity: Activity) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: 10) {
                Image(systemName: activity.kind.symbol)
                    .font(.title3).foregroundStyle(.secondaryText).frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(activity.canceled ? "Stopping…" : activity.title).fontWeight(.medium).lineLimit(1)
                    ProgressView(value: min(max(activity.fraction ?? 0, 0), 1))
                        .progressViewStyle(.linear)
                        .accessibilityLabel(activity.title)
                    HStack {
                        Text(activity.step.isEmpty ? "Starting…" : activity.step).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 8)
                        Text(activity.shortTimeLeft(at: context.date).map { "\($0) left" } ?? "")
                    }
                    .font(.detail).monospacedDigit().foregroundStyle(.secondaryText)
                }
                Button("Stop", role: .destructive) { activity.canceled = true }
                    .disabled(activity.canceled)
                    .help(activity.resumable ? "Stop ripping; what is ripped is kept, and the disc continues when it is inserted again"
                          : "Stop this work; what is half done is dropped, and books already finished are kept")
            }
            .padding(.vertical, 4)
        }
    }

    /// One book: its cover, title and author, a detail line (and how far), and the ways out.
    private func bookLine(_ id: UUID, detail: String, progress: Double? = nil, action: (String, () -> Void)? = nil,
                          remove: @escaping () -> Void) -> some View {
        let book = doc.data.books.first { $0.id == id }
        return HStack(spacing: 10) {
            CoverThumbnail(doc: doc, book: book).frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(book?.listTitle ?? "A removed book").lineLimit(1)
                HStack(spacing: 8) {
                    if let progress {
                        ProgressView(value: progress).progressViewStyle(.linear).controlSize(.mini).frame(width: 90)
                    }
                    Text(detail).font(.detail).foregroundStyle(.secondaryText).monospacedDigit().lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let action { Button(action.0, action: action.1).controlSize(.small).fixedSize() }
            removeButton(help: "Take “\(book?.displayTitle ?? "it")” out of the queue", action: remove)
        }
        .padding(.vertical, 2)
    }

    private func line(symbol: String, title: String, detail: String, removeHelp: String, remove: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(.secondaryText).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).lineLimit(1).truncationMode(.middle)
                Text(detail).font(.detail).foregroundStyle(.secondaryText).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            removeButton(help: removeHelp, action: remove)
        }
        .padding(.vertical, 2)
    }

    private func removeButton(help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill").frame(width: 24, height: 24).contentShape(.circle)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondaryText)
        .help(help)
        .accessibilityLabel(help)
    }

    private func listeningDetail(_ id: UUID) -> String {
        let now = hearing.current == id
        guard let progress = hearing.progress[id] else { return now ? "Analysing a ripped disc" : "A ripped disc, waiting" }
        let files = "\(progress.done) of \(Format.counted(progress.total, "file")) analysed"
        let percent = now ? " · \(Int(((hearing.fraction(of: id) ?? 0) * 100).rounded())) %" : ""
        return now ? "Analysing · \(files)\(percent)" : (doc.queuePaused ? "Paused" : "Waiting") + " · \(files)"
    }

    private func foundDetail(_ id: UUID) -> String {
        guard let book = doc.data.books.first(where: { $0.id == id }) else { return "" }
        guard let headings = ChapterSpotter.heardInBook(book.chapters)?.headings else {
            let missed = hearing.missed[id]?.count
            return "\(missed.map { "\(Format.counted($0, "file"))" } ?? "Some files") couldn't be analysed · See Results to analyse the rest"
        }
        return headings.isEmpty ? "No chapter headings heard" : "\(Format.counted(headings.count, "heading")) heard"
    }
}

/// The queue's bar: Run and Pause say what it is doing, Clear empties it.
private enum QueueControl: CaseIterable, Hashable {
    case run, pause

    var title: String {
        switch self {
        case .run: return "Run"
        case .pause: return "Pause"
        }
    }

    var symbol: String {
        switch self {
        case .run: return "play.fill"
        case .pause: return "pause.fill"
        }
    }
}
