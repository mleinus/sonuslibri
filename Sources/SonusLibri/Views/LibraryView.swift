import SwiftUI
import AudiobookCore
import PlatformMac
import ServerPlugins

/// The library window: a sidebar that chooses what is listed (all books, those that still need
/// something, the queue), the library (or one open book, or the queue) in the middle with the
/// play controls under it, and the selected book's details in a side panel. The toolbar has
/// where audio comes from (files, Music, the CD drive) on the left, the status display in the
/// middle, and the queue, Find Chapters and Create Audiobook on the right.
struct LibraryView: View {
    @Bindable var doc: LibraryDocument
    @ViewState private var filter = LibraryFilter.all
    @FocusState private var searching: Bool
    /// The window's width, for a toolbar that takes less room in a narrow window.
    @ViewState private var windowWidth: CGFloat = 2000
    private var compact: Bool { Self.isCompact(windowWidth: windowWidth, panelOpen: doc.bookPanelShown || help.shown) }
    private let help = HelpState.shared

    var body: some View {
        let bookOpen = doc.openBookID.flatMap { doc.data.bookIndex(of: $0) } != nil
        NavigationSplitView {
            LibrarySidebar(doc: doc, filter: $filter)
                .navigationSplitViewColumnWidth(min: 170, ideal: 200, max: 260)
        } detail: {
            Group {
                if doc.showsQueue {
                    QueuePane(doc: doc)
                } else if bookOpen {
                    ChaptersSection(doc: doc, bookMode: true)
                } else {
                    LibraryBrowser(doc: doc, filter: $filter)
                }
            }
            // The play controls stay put at the bottom, whatever the list above shows.
            // On the system's bar, with the bar's own material behind them: its title and
            // numbers are plain text, which cards and rows would otherwise show through.
            .safeAreaBar(edge: .bottom) {
                let selected = bookOpen ? doc.openBook : doc.data.books.first { doc.selectedBooks.contains($0.id) }
                if Self.showsPlayer(hasTarget: selected.map { !$0.chapters.isEmpty } ?? false, loaded: doc.preview.isLoaded) {
                    PlayerBar(player: doc.preview,
                              target: bookOpen ? doc.previewSelection : selected.map { doc.previewTarget(book: $0) },
                              cover: doc.cover(of: selected))
                        .background(.bar)
                        .overlay(alignment: .top) { Divider() }
                }
            }
            // With an id, and one for each item: the toolbar can be customized (View → Customize
            // Toolbar…), and how it was arranged is kept.
            .toolbar(id: "library") {
                sourceItems
                actionItems
            }
        }
        // On the split view, not the middle column, so the panel is a column of the window's own
        // and the toolbar gets a section over it: the middle column's buttons end at the panel's
        // edge instead of running under it. The toggle and the search field (#13) go in that
        // section.
        // The Queue hides the panel without it being closed: the system's own "now hidden" isn't
        // taken as the person closing it, so it is back beside the library.
        // Help takes the panel's place while it shows, beside the Queue too.
        .inspector(isPresented: Binding(get: { help.shown || doc.bookPanelShown }, set: { shown in
            if !shown { help.shown = false }
            if !doc.showsQueue { doc.showBookPanel = shown }
        })) {
            Group {
                if help.shown { HelpReader(navigator: help.navigator) } else { BookDetailsPanel(doc: doc) }
            }
            .inspectorColumnWidth(min: 300, ideal: help.shown ? 360 : 340, max: 460)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) { ServiceIcons(doc: doc) }
                ToolbarItem(placement: .primaryAction) { panelToggle }
                ToolbarItem(placement: .primaryAction) { helpToggle }
            }
        }
        // Help open follows the window to what it shows.
        .onChange(of: HelpTopic.context(doc)) { _, topic in if help.shown { help.navigator.go(topic) } }
        .searchable(text: $doc.librarySearch, placement: .toolbar, prompt: "Title, author, reader, series")
        .searchFocused($searching)
        .onChange(of: doc.searchRequested) {
            if doc.searchRequested { searching = true; doc.searchRequested = false }
        }
        // The CD import starts watching the drive with the window, so a disc is worked out as
        // soon as it goes in, and the next disc of a set is ripped by itself.
        .onAppear { _ = doc.cdImport }
        .onDisappear { doc.preview.stop() }
        .toolbar(removing: .title)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { windowWidth = $0 }
    }

    /// The middle column's narrowest: its toolbar buttons, a short status display and Create
    /// Audiobook as a symbol.
    static let middleMinimum: CGFloat = 660
    /// The middle column's width from which the status display is its full length and Find
    /// Chapters and Create Audiobook carry their titles.
    static let middleRoomy: CGFloat = 990

    /// Whether the play controls show: once a book with audio is selected, or something plays.
    static func showsPlayer(hasTarget: Bool, loaded: Bool) -> Bool { hasTarget || loaded }

    /// Which of the empty library's two ways to start is the tinted one: Import CD when a disc
    /// is in the drive, else Choose Files.
    static func emptyStartsWithCD(discInDrive: Bool) -> Bool { discInDrive }

    /// Whether the toolbar is the compact one: the window is narrower than everything fits in.
    static func isCompact(windowWidth: CGFloat, panelOpen: Bool) -> Bool {
        windowWidth < 200 + middleRoomy + (panelOpen ? 300 : 0)
    }

    /// The window's narrowest: the sidebar, the middle column and, when open, the details panel.
    /// A window narrower than its split view stops AppKit's layout, so this follows the panel.
    static func windowMinimum(panelOpen: Bool) -> CGFloat { 200 + middleMinimum + (panelOpen ? 300 : 0) }

    /// Shows or hides the details panel. In the panel's toolbar section, which keeps it at the
    /// toolbar's end while the panel is closed.
    private var panelToggle: some View {
        Button {
            if help.shown { help.shown = false; doc.showBookPanel = true } else { doc.showBookPanel.toggle() }
        } label: { Label("Book Details", systemImage: "sidebar.trailing") }
            .disabled(doc.showsQueue)
            .help(doc.showsQueue ? "The Queue has no book to show the details of" : "Show or hide the book's details (⌥⌘I)")
    }

    /// Shows or hides help, at what the window shows, in the panel's place.
    private var helpToggle: some View {
        Toggle(isOn: Binding(get: { help.shown }, set: { $0 ? help.open(HelpTopic.context(doc)) : (help.shown = false) })) {
            Label("Help", systemImage: "questionmark")
        }
        .toggleStyle(.button)
        .help("Help for what the window shows (⌘?)")
    }

    /// Back to the library, then where audio comes from.
    @ToolbarContentBuilder
    private var sourceItems: some CustomizableToolbarContent {
        if doc.openBookID != nil, !doc.showsQueue {
            ToolbarItem(id: LibraryToolbar.back.rawValue, placement: .navigation) {
                Button { doc.closeBook() } label: { Label("Library", systemImage: "chevron.backward") }
                    .keyboardShortcut("[", modifiers: [.command, .option])
                    .help("Back to the library (⌘↑)")
            }
            ToolbarSpacer(.fixed, placement: .navigation)
        }
        // Where audio comes from: files and the Music app, then the CD drive.
        ToolbarItem(id: LibraryToolbar.addFiles.rawValue, placement: .navigation) {
            Button { LibraryActions.addFiles(doc) } label: { Label("Add Files", systemImage: "doc.badge.plus") }
                .help("Add audio files or folders: a new book each, or into the open book (⌘O)")
        }
        if let music = doc.musicSource {
            ToolbarItem(id: LibraryToolbar.addMusic.rawValue, placement: .navigation) {
                Button { doc.addAudio(from: music) } label: { Label("Add Music", systemImage: "music.note.list") }
                    .help("Add the tracks selected in Music (⌥⌘M)")
            }
        }
        ToolbarSpacer(.fixed, placement: .navigation)
        ToolbarItem(id: LibraryToolbar.importCD.rawValue, placement: .navigation) {
            ImportCDButton(doc: doc)
        }
        ToolbarItem(id: LibraryToolbar.eject.rawValue, placement: .navigation) {
            EjectButton(doc: doc)
        }
    }

    /// The status display, then the queue, Find Chapters and Create Audiobook.
    @ToolbarContentBuilder
    private var actionItems: some CustomizableToolbarContent {
        // The status display, in the toolbar's own glass like an address field.
        ToolbarItem(id: LibraryToolbar.status.rawValue, placement: .principal) {
            StatusDisplay(doc: doc, compact: compact)
        }
        ToolbarItem(id: LibraryToolbar.queue.rawValue, placement: .primaryAction) {
            QueueButton(doc: doc)
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(id: LibraryToolbar.chapters.rawValue, placement: .primaryAction) {
            let chapterBooks = doc.booksForChapters.count
            let hearing = doc.chapterHearing
            let ready = doc.booksToReview.count
            // Chapters heard and waiting: the button pulses, counts them, and shows them.
            Button {
                if ready > 0 { doc.openReview() } else { doc.findChaptersByListening() }
            } label: {
                // A waveform alone doesn't say Find Chapters, so it carries its words while
                // there is room; the count of books is left to its tooltip.
                Label(ready > 0 ? "\(ready) to Review" : "Find Chapters", systemImage: "waveform")
                    .symbolEffect(.pulse, options: .repeating, isActive: ready > 0)
                    .symbolEffect(.variableColor.iterative, options: .repeating, isActive: ready == 0 && hearing.current != nil)
                    .labelStyle(compact ? AnyLabelStyle(.iconOnly) : AnyLabelStyle(.titleAndIcon))
            }
            .badge(ready)
            .disabled(ready == 0 && chapterBooks == 0)
            .help(ready > 0
                  ? "See what was found for \(Format.counted(ready, "book")) and use it"
                  : chapterBooks > 1 ? "Find where the reader says each chapter heading in the \(chapterBooks) selected books, in the background (⇧⌘L)"
                  : "Find where the reader says each chapter heading in the selected books, in the background (⇧⌘L)")
            .accessibilityLabel(ready > 0 ? "Review \(Format.counted(ready, "book"))" : "Find Chapters")
        }
        // Sending, once a server is set up: a made audiobook's next step, so it sits before
        // Create and stays a plain symbol. One server is a button; several are a menu that
        // asks which.
        let servers = LibraryDocument.readyServers
        if !servers.isEmpty {
            ToolbarSpacer(.fixed, placement: .primaryAction)
            ToolbarItem(id: LibraryToolbar.send.rawValue, placement: .primaryAction) {
                SendButton(doc: doc, servers: servers, compact: compact)
            }
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        // The one thing the window is for, and the only button in the toolbar that is ever
        // tinted: when making the audiobook is the next step for every selected book, and the
        // panel isn't showing that step tinted already. A book that still lacks its details,
        // cover or chapters can be made all the same.
        ToolbarItem(id: LibraryToolbar.create.rawValue, placement: .primaryAction) {
            let books = doc.showsQueue ? [] : doc.booksToCreate
            let create = Button {
                doc.createAudiobooksAsking(books)
            } label: {
                Label(books.count > 1 ? "Create \(books.count) Audiobooks" : "Create Audiobook", systemImage: "books.vertical")
                    .labelStyle(compact ? AnyLabelStyle(.iconOnly) : AnyLabelStyle(.titleAndIcon))
            }
            .disabled(books.isEmpty)
            .accessibilityLabel(books.count > 1 ? "Create \(books.count) Audiobooks" : "Create Audiobook")
            .help(!doc.busy ? "Make the selected books into audiobook files (⌘E)"
                  : "Add the selected books to the queue; they are made when the current work is done (⌘E)")
            if LibraryDocument.toolbarTintsCreate(isNext: doc.createIsNext(for: books), books: books.count, panelShown: doc.bookPanelShown) {
                create.buttonStyle(.glassProminent)
            } else {
                create
            }
        }
    }
}

// MARK: Status display

/// The display in the middle of the toolbar, like iTunes': what is happening now (ripping,
/// creating, adding), how far, how long still, and Stop. When nothing runs, the last thing
/// finished (click to show its files) or the library.
struct StatusDisplay: View {
    let doc: LibraryDocument
    /// Shorter, for a narrow window.
    var compact = false

    /// What is running, as the display shows it: a rip, an audiobook or an addition, else a
    /// book being heard for chapters.
    private struct Running {
        var title: String
        var step: String
        var fraction: Double
        var symbol: String
        var hasBar = true
        var timeLeft: String?
        var stopping = false
        /// Nil for what another machine asked for: it is stopped there.
        var stop: (() -> Void)?
        /// Discs ripping in two drives at once: a line and a bar for each, and Stop asks which.
        var discs: [(step: String, fraction: Double)] = []
        var stopChoices: [(label: String, stop: () -> Void)] = []
        var stops: Bool { stop != nil || !stopChoices.isEmpty }
    }

    /// What others do here: plugins that say what they are at, then what is heard for the server.
    /// The first takes the display when the app has nothing of its own to show; the rest are
    /// small symbols at its end.
    private var others: [Running] {
        doc.pluginWork.map { work in
            Running(title: work.name, step: work.canceled ? "Stopping…" : work.text, fraction: work.fraction ?? 0,
                    symbol: "puzzlepiece.extension", hasBar: work.fraction != nil, stopping: work.canceled, stop: work.stop)
        } + ServerSharing.shared.lent.map { lent in
            Running(title: "Listening for your server", step: lent.name + (lent.fraction.map { " · \(Int(($0 * 100).rounded()))%" } ?? ""),
                    fraction: lent.fraction ?? 0, symbol: "waveform", hasBar: lent.fraction != nil, stop: nil)
        }
    }

    private func running(at date: Date) -> Running? {
        if doc.rips.count > 1 {
            let rips = doc.rips
            let left = rips.compactMap { $0.timeLeft(at: date) }.max()
            var choices: [(label: String, stop: () -> Void)] = rips.map { rip in
                let book = rip.bookID.flatMap { id in doc.data.books.first { $0.id == id } }?.displayTitle
                let name = rip.disc.map { "Disc \($0)" } ?? "Disc"
                return ("Stop \(name)\(book.map { " of “\($0)”" } ?? "")", { rip.canceled = true })
            }
            choices.append(("Stop Both", { for rip in rips { rip.canceled = true } }))
            return Running(title: "Ripping \(rips.count) discs", step: "", fraction: 0, symbol: Activity.Kind.ripping.symbol,
                           timeLeft: left.map { $0 < 30 ? "<1 min" : Format.playTime(seconds: $0) },
                           stopping: rips.allSatisfy(\.canceled), stop: {},
                           discs: rips.map { rip in
                               var step = rip.step.isEmpty ? "Starting…" : rip.step
                               // Two rows share the narrow status display: "Disc 2 of 11 · Track 14 of 18"
                               // becomes "Disc 2 · 14 of 18".
                               if let disc = rip.disc, let dot = step.range(of: " · ") {
                                   step = "Disc \(disc)" + step[dot.lowerBound...].replacingOccurrences(of: "Track ", with: "")
                               }
                               return (rip.canceled ? "Stopping \(rip.disc.map { "disc \($0)" } ?? "")…" : step, rip.fraction ?? 0)
                           },
                           stopChoices: choices)
        }
        if let activity = doc.running.first {
            let symbol = activity.kind.symbol
            return Running(title: activity.canceled ? "Stopping…" : activity.title,
                           step: (activity.step.isEmpty ? "Starting…" : activity.step) + waiting,
                           fraction: activity.fraction ?? 0, symbol: symbol, timeLeft: activity.shortTimeLeft(at: date),
                           stopping: activity.canceled) { activity.canceled = true }
        }
        let hearing = doc.chapterHearing
        guard let id = hearing.current, let book = doc.data.books.first(where: { $0.id == id }) else { return nil }
        var parts: [String] = []
        if let progress = hearing.progress[id], progress.total > 1 {
            parts.append("File \(min(progress.done + 1, progress.total)) of \(progress.total)")
        } else if !hearing.currentFileName.isEmpty {
            parts.append(hearing.currentFileName)
        }
        let headings = hearing.headingsSoFar(in: book).count
        parts.append(headings == 0 ? "no headings yet" : "\(Format.counted(headings, "heading")) so far")
        let more = hearing.waitingBooks.count
        if more > 0 { parts.append("\(Format.counted(more, "more book"))") }
        return Running(title: "Analysing “\(book.displayTitle)” for chapters", step: parts.joined(separator: " · "),
                       fraction: hearing.fraction(of: id) ?? 0, symbol: "waveform") { hearing.stop(id) }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let own = running(at: context.date)
            let others = others
            let run = own ?? others.first
            let aside = own == nil ? Array(others.dropFirst()) : others
            let files = run == nil ? (note?.files ?? []) : []
            Button {
                NSWorkspace.shared.activateFileViewerSelecting(files)
            } label: {
                HStack(spacing: 10) {
                    // Moving while something runs, so a long book whose bar creeps still looks alive.
                    Image(systemName: run?.symbol ?? symbol)
                        .font(.body)
                        .foregroundStyle(.secondaryText)
                        .symbolEffect(.variableColor.iterative, options: .repeat(.continuous), isActive: run?.symbol == "waveform")
                        .symbolEffect(.rotate, options: .repeat(.continuous), isActive: run?.symbol == "opticaldisc")
                        .symbolEffect(.pulse, options: .repeat(.continuous),
                                      isActive: run != nil && run?.symbol != "waveform" && run?.symbol != "opticaldisc")
                        .frame(width: 20)
                        .accessibilityHidden(true)
                    VStack(spacing: 2) {
                        if let run, !run.discs.isEmpty {
                            ForEach(Array(run.discs.enumerated()), id: \.offset) { _, disc in
                                HStack(spacing: 6) {
                                    Text(disc.step)
                                        .font(.caption).monospacedDigit().lineLimit(1).truncationMode(.tail)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    ProgressView(value: min(max(disc.fraction, 0), 1))
                                        .progressViewStyle(.linear)
                                        .controlSize(.mini)
                                        .frame(width: 40)
                                        .accessibilityLabel(disc.step)
                                }
                            }
                        } else {
                        Text(run?.title ?? firstLine).font(.subheadline.weight(.semibold)).lineLimit(1).truncationMode(.tail)
                            .contentTransition(.opacity)
                            .animation(.easeInOut(duration: 0.3), value: run?.title ?? firstLine)
                        if let run {
                            Text(run.step)
                                .font(.caption).foregroundStyle(.secondaryText).monospacedDigit().lineLimit(1).truncationMode(.tail)
                            if run.hasBar {
                                SlimBar(fraction: run.fraction)
                                    .padding(.top, 2)
                                    .accessibilityLabel(run.title)
                            }
                        } else {
                            Text(secondLine).font(.caption).foregroundStyle(.secondaryText).lineLimit(1)
                        }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    if let left = run?.timeLeft, !compact || aside.isEmpty {
                        Text(left)
                            .font(.caption).monospacedDigit().foregroundStyle(.secondaryText)
                            .lineLimit(1)
                            .frame(width: 62, alignment: .trailing)
                            .help("Time left")
                    } else if !files.isEmpty {
                        Image(systemName: "magnifyingglass.circle").foregroundStyle(.secondaryText)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.leading, 12)
                // Room for Stop, which lies over the field rather than inside its button.
                .padding(.trailing, (run?.stops == true ? 34 : 12) + AsideButton.width(for: aside))
                .frame(width: compact ? 200 : 300, height: 40)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .allowsHitTesting(!files.isEmpty)
            .help(files.isEmpty ? "" : "Show the files in the Finder")
            .accessibilityElement(children: .combine)
            .accessibilityHint(files.isEmpty ? "" : "Shows the files in the Finder")
            .overlay(alignment: .trailing) {
                HStack(spacing: 0) {
                if !aside.isEmpty { AsideButton(work: aside) }
                if let run, !run.stopChoices.isEmpty {
                    Menu {
                        ForEach(Array(run.stopChoices.enumerated()), id: \.offset) { _, choice in
                            Button(choice.label, action: choice.stop)
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .frame(width: 24, height: 24)
                            .contentShape(.circle)
                    }
                    .menuStyle(.button)
                    .buttonStyle(.borderless)
                    .menuIndicator(.hidden)
                    .foregroundStyle(.secondaryText)
                    .disabled(run.stopping)
                    .help(run.stopping ? "Stopping…" : "Stop a disc: what is ripped of it is kept")
                    .accessibilityLabel("Stop")
                    .padding(.trailing, 6)
                } else if let run, let stop = run.stop {
                    Button(action: stop) {
                        Image(systemName: "xmark.circle.fill")
                            .frame(width: 24, height: 24)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondaryText)
                    .disabled(run.stopping)
                    .help(run.stopping ? "Stopping…" : "Stop")
                    .accessibilityLabel("Stop")
                    .padding(.trailing, 6)
                }
                }
                .padding(.trailing, run?.stops == true ? 0 : 6)
            }
        }
    }

    /// What goes on besides what the display shows: a small symbol for each kind, and all of it on a click.
    private struct AsideButton: View {
        let work: [Running]
        private var symbols: [String] { Self.symbols(work) }
        private static func symbols(_ work: [Running]) -> [String] {
            work.reduce(into: []) { if !$0.contains($1.symbol) { $0.append($1.symbol) } }
        }
        static func width(for work: [Running]) -> CGFloat { work.isEmpty ? 0 : 6 + 20 * CGFloat(symbols(work).count) }
        @ViewState private var shown = false

        var body: some View {
            Button { shown.toggle() } label: {
                HStack(spacing: 0) {
                    ForEach(symbols, id: \.self) { symbol in
                        Image(systemName: symbol)
                            .symbolEffect(.variableColor.iterative, options: .repeat(.continuous), isActive: symbol == "waveform")
                            .frame(width: 20)
                    }
                }
                .font(.callout)
                .foregroundStyle(.tint)
                .frame(width: Self.width(for: work), height: 24)
                .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .help(work.map { "\($0.title): \($0.step)" }.joined(separator: "\n"))
            .accessibilityLabel("Also going on")
            .accessibilityValue(work.map { "\($0.title), \($0.step)" }.joined(separator: ". "))
            .popover(isPresented: $shown, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(work.enumerated()), id: \.offset) { _, one in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: one.symbol).foregroundStyle(.secondaryText).frame(width: 20).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(one.title).font(.headline)
                                Text(one.step).font(.callout).foregroundStyle(.secondaryText).monospacedDigit().fixedSize(horizontal: false, vertical: true)
                                if one.hasBar { SlimBar(fraction: one.fraction).accessibilityLabel(one.title) }
                                if let stop = one.stop {
                                    Button(one.stopping ? "Stopping…" : "Stop", action: stop).controlSize(.small).disabled(one.stopping).padding(.top, 2)
                                }
                            }
                        }
                    }
                }
                .padding(14)
                .frame(width: 270, alignment: .leading)
            }
        }
    }

    /// The bar under the step. The toolbar draws its field at a fixed height whatever the item
    /// asks for, and a mini ProgressView is taller than it looks: with it the title was clipped
    /// at the top. Three points high, the three lines fit.
    private struct SlimBar: View {
        let fraction: Double

        var body: some View {
            let shown = min(max(fraction, 0), 1)
            Capsule()
                .fill(.quaternary)
                .overlay(alignment: .leading) {
                    GeometryReader { geo in
                        Capsule().fill(.secondary).frame(width: geo.size.width * shown)
                    }
                }
                .frame(height: 3)
                .accessibilityElement()
                .accessibilityValue("\(Int((shown * 100).rounded())) percent")
        }
    }

    /// The CD import's word, when nothing else is going on and nothing was just finished: the
    /// disc in the drive (being worked out, ready, not recognised), or the disc to insert next.
    private var driveLines: (String, String)? {
        guard !doc.busy, note == nil else { return nil }
        return doc.cdImport.driveLines
    }

    /// What was just done, while it is still shown. The display redraws every second, so it
    /// gives way on time.
    private var note: StatusNote? { doc.status.flatMap { $0.isShown(at: Date()) ? $0 : nil } }

    private var symbol: String {
        if driveLines != nil { return "opticaldisc" }
        return note == nil ? "books.vertical" : "checkmark.circle"
    }

    /// " · 2 more to add after this" while files dropped meanwhile wait their turn.
    private var waiting: String {
        let n = doc.queuedAdds.reduce(0) { $0 + $1.urls.count }
        return n == 0 ? "" : " · \(n) more to add after this"
    }

    private var firstLine: String {
        if doc.lockHolder != nil { return "Read only" }
        if let lines = driveLines { return lines.0 }
        return note?.text ?? "Audiobook Library"
    }

    private var secondLine: String {
        if let holder = doc.lockHolder { return "Open in another copy of SonusLibri on \(holder.host)" }
        if let lines = driveLines { return lines.1 }
        let books = doc.data.books.filter { !$0.chapters.isEmpty }
        let hours = Int((books.reduce(0) { $0 + $1.duration } / 3600).rounded())
        let created = books.filter { $0.lastCreated != nil }.count
        var parts = ["\(Format.counted(books.count, "book"))", "\(hours) h"]
        if created > 0 { parts.append("\(created) created") }
        if !doc.booksWaitingToBeCreated.isEmpty { parts.append("\(doc.booksWaitingToBeCreated.count) waiting") }
        if doc.queuePaused { parts.append("queue paused") }
        return parts.joined(separator: " · ")
    }
}

// MARK: Disc drive

/// The audio CDs in the drive, kept up to date as discs come and go.
@MainActor
@Observable
final class DiscDrive {
    static let shared = DiscDrive()
    private(set) var cds: [AudioCD] = []
    /// Counts discs inserted while the app runs, so the window can react to a new one.
    private(set) var insertions = 0
    private var observers: [NSObjectProtocol] = []

    private init() {
        cds = Plugins.discReader.audioDiscs()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let mounted = note.name == NSWorkspace.didMountNotification
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let before = self.cds.count
                    self.cds = Plugins.discReader.audioDiscs()
                    if mounted, self.cds.count > before { self.insertions += 1 }
                }
            })
        }
    }

    var disc: AudioCD? { cds.first }

    func eject() {
        guard let cd = disc else { return }
        try? Plugins.discReader.eject(cd)
    }
}

/// Import (record) and Eject in the toolbar, like iTunes'. Import opens the Import CD panel
/// (with the lookups and the choice of book); it also waits there for a disc.
/// The library toolbar's items, each by a name of its own: what a customized toolbar is kept by.
enum LibraryToolbar: String, CaseIterable {
    case back, addFiles, addMusic, importCD, eject, status, queue, chapters, send, create
}

/// Sends the selected books' audiobooks to a home server.
struct SendButton: View {
    let doc: LibraryDocument
    let servers: [HomeServerTarget]
    var compact = false

    var body: some View {
        let selected = doc.booksSelectedToSend
        let made = doc.booksWithAudiobookFiles(selected)
        let help = LibraryDocument.sendHelp(servers: servers.map(\.name), made: made.count, selected: selected.count, busy: doc.busy)
        // A paper plane alone doesn't say where things go, so it carries its word while there
        // is room, as Find Chapters and Create Audiobook do. The tooltip is on the control
        // itself: on a group around it, the toolbar shows none.
        let label = Label("Send", systemImage: "paperplane")
            .labelStyle(compact ? AnyLabelStyle(.iconOnly) : AnyLabelStyle(.titleAndIcon))
        if servers.count == 1 {
            Button { doc.send(books: made, to: servers[0]) } label: { label }
                .disabled(made.isEmpty || doc.busy)
                .help(help)
                .accessibilityLabel(LibraryDocument.sendTitle(server: servers[0].name, made: made.count))
                .accessibilityHint(help)
        } else {
            Menu {
                ForEach(servers, id: \.id) { server in
                    Button(LibraryDocument.sendTitle(server: server.name, made: made.count)) { doc.send(books: made, to: server) }
                }
            } label: {
                label
            }
            .disabled(made.isEmpty || doc.busy)
            .help(help)
            .accessibilityLabel("Send to Server")
            .accessibilityHint(help)
        }
    }
}

struct ImportCDButton: View {
    let doc: LibraryDocument

    var body: some View {
        // Untinted like the other toolbar symbols: Create Audiobook is the one tinted button.
        Button { doc.cdImport.show() } label: { Label("Import CD", systemImage: "record.circle") }
            .disabled(doc.activity != nil)
            .help(DiscDrive.shared.disc == nil ? "Import a CD (⇧⌘I)" : "Import the CD in the drive (⇧⌘I)")
    }
}

struct EjectButton: View {
    let doc: LibraryDocument

    var body: some View {
        let free = doc.ejectableDisc
        Button { doc.ejectFreeDisc() } label: { Label("Eject", systemImage: "eject") }
            .disabled(free == nil)
            .help(DiscDrive.shared.cds.count > 1 && free != nil ? "Eject the disc that isn't ripping" : "Eject the disc")
    }
}

extension LibraryDocument {
    /// The disc Eject takes out: with two drives, the one that isn't ripping.
    var ejectableDisc: AudioCD? { DiscDrive.shared.cds.first { rip(of: $0) == nil } }

    func ejectFreeDisc() {
        guard let cd = ejectableDisc else { return }
        do { try Plugins.discReader.eject(cd) } catch {
            alert = WindowAlert(title: "The disc couldn't be ejected", message: error.localizedDescription)
        }
    }
}

// MARK: Library browser

/// The library: books by author, each with its cover, length, what it still lacks and whether
/// it has been made into an audiobook. Clicking a book shows its details in the side panel and
/// its chapters (or discs and tracks) indented under it; a double-click opens it for editing.
struct LibraryBrowser: View {
    @Bindable var doc: LibraryDocument
    @Binding var filter: LibraryFilter
    /// Books whose chapters show under them.
    @ViewState private var expanded: Set<UUID> = []
    /// Set while the first book is selected at the start, which shouldn't open it.
    @ViewState private var selectingQuietly = false

    var body: some View {
        let groups = LibraryBrowsing.groups(doc.listedBooks(in: filter), by: doc.libraryGrouping)
        Group {
            if groups.isEmpty {
                emptyLibrary
            } else if doc.libraryLayout == .grid {
                HeldStill { LibraryGrid(doc: doc, groups: groups) }
            } else {
                List(selection: $doc.selectedBooks) {
                    ForEach(groups, id: \.title) { group in
                        Section {
                            ForEach(group.books) { book in
                                BookRow(doc: doc, book: book, expanded: Binding(
                                    get: { expanded.contains(book.id) },
                                    set: { open in expanded = open ? expanded.union([book.id]) : expanded.subtracting([book.id]) }))
                                    .tag(book.id)
                                if expanded.contains(book.id) {
                                    BookContents(doc: doc, book: book)
                                }
                            }
                        } header: {
                            HStack(alignment: .firstTextBaseline) {
                                Text(group.title)
                                if let note = group.note {
                                    Text(note).font(.detail).foregroundStyle(.warningText)
                                }
                            }
                        }
                    }
                }
                .listStyle(.inset)
                // Rows never show through the toolbar's buttons.
                .scrollEdgeEffectStyle(.hard, for: .top)
                .contextMenu(forSelectionType: UUID.self) { ids in
                    BookMenu(doc: doc, ids: ids)
                } primaryAction: { ids in
                    if ids.count == 1, let id = ids.first { doc.openBook(id) }
                }
                .onDeleteCommand { if !doc.selectedBooks.isEmpty { doc.requestRemove = true } }
            }
        }
        // ⌘A wherever the focus is in the library: the grid has no selection of its own to
        // answer Edit → Select All, and a click on the sidebar or toolbar takes the focus off
        // the list. A text field being typed in, or a list that takes several rows, still
        // gets the key: this unseen button passes it on to them.
        .background {
            Button("Select All Books") {
                let focused = NSApp.keyWindow?.firstResponder
                if let text = focused as? NSText {
                    text.selectAll(nil)
                } else if let table = focused as? NSTableView, table.allowsMultipleSelection {
                    table.selectAll(nil)
                } else {
                    doc.selectShown(in: filter)
                }
            }
                .keyboardShortcut("a", modifiers: .command)
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            // Centred over the list; the search count sits at the trailing edge without moving it.
            SegmentedBar("Group by", selection: $doc.libraryGrouping) { $0.title }
            .help("List the books by author, by series (with the books a series is missing) or by reader")
            .frame(maxWidth: .infinity)
            .overlay(alignment: .trailing) {
                HStack(spacing: 10) {
                    if !doc.librarySearch.trimmingCharacters(in: .whitespaces).isEmpty {
                        Text(Format.counted(groups.reduce(0) { $0 + $1.books.count }, "book") + " found")
                            .font(.callout).foregroundStyle(.secondaryText).monospacedDigit()
                    }
                    SegmentedBar("Show as", selection: $doc.libraryLayout,
                                 symbols: Dictionary(uniqueKeysWithValues: LibraryLayout.allCases.map { ($0, $0.symbol) })) { $0.title }
                        .help("Show the books as cards with their covers, or as a list")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .onChange(of: doc.selectedBooks) {
            // One book clicked: its chapters show under it, and the last one's close.
            if selectingQuietly {
                selectingQuietly = false
            } else if doc.selectedBooks.count == 1, doc.libraryLayout == .list {
                withAnimation(.snappy(duration: 0.2)) { expanded = doc.selectedBooks }
            }
        }
        // Start with a book selected, so its details show (also once the first books arrive).
        .onChange(of: groups.isEmpty, initial: true) {
            if doc.selectedBooks.isEmpty, let first = groups.first?.books.first {
                selectingQuietly = true
                doc.selectedBooks = [first.id]
            }
        }
        .onAppear {
            // Pictures of the disc rows (`--demo-books discs`): the set shown open.
            if DemoBooks.mode == "discs" { expanded = doc.selectedBooks }
        }
    }

    @ViewBuilder private var emptyLibrary: some View {
        let search = doc.librarySearch.trimmingCharacters(in: .whitespaces)
        if !search.isEmpty, !doc.books(in: filter).isEmpty {
            ContentUnavailableView.search(text: search)
        } else if filter == .all {
            ContentUnavailableView {
                Label("Your Audiobook Library", systemImage: "books.vertical")
            } description: {
                Text("Insert an audio CD, drag audio files or folders here (each folder becomes a book), or add the tracks selected in Music. Books are kept in the library folder by author and title.")
            } actions: {
                let files = Button("Choose Files…") { LibraryActions.addFiles(doc) }
                let disc = Button("Import CD…") { doc.cdImport.show() }
                if LibraryView.emptyStartsWithCD(discInDrive: DiscDrive.shared.disc != nil) {
                    files
                    disc.buttonStyle(.borderedProminent)
                } else {
                    files.buttonStyle(.borderedProminent)
                    disc
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView {
                Label("No Books Here", systemImage: filter.symbol)
            } description: {
                Text(filter.emptyNote)
            } actions: {
                Button("Show All Books") { filter = .all }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// What can be done with the books selected in the library, the same in the list and the grid.
struct BookMenu: View {
    let doc: LibraryDocument
    let ids: Set<UUID>

    var body: some View {
        Button("Edit Chapters") { if let id = ids.first { doc.openBook(id) } }.disabled(ids.count != 1)
        let withAudio = doc.booksWithAudio(ids)
        let creatable = doc.creatable(withAudio)
        Button(creatable.count > 1 ? "Create \(creatable.count) Audiobooks" : "Create Audiobook") {
            doc.createAudiobooksAsking(creatable)
        }
        .disabled(creatable.isEmpty)
        Button(withAudio.count > 1 ? "Update Original Files of \(withAudio.count) Books…" : "Update Original Files…") {
            doc.updateOriginalsAsking(withAudio)
        }
        .disabled(withAudio.isEmpty || doc.busy)
        Button("Fetch Metadata…") { if let id = ids.first, doc.focusBook(id) != nil { doc.requestedSheet = .findInfo } }.disabled(ids.count != 1)
        Button("More Info…") { if let id = ids.first, doc.focusBook(id) != nil { doc.requestedSheet = .moreInfo } }
            .disabled(ids.count != 1)
            .help("Copyright, comments and the other details kept in the audiobook's tags")
        Button(withAudio.count > 1 ? "Find Chapters in \(withAudio.count) Books" : "Find Chapters") {
            doc.listenForChapters(in: withAudio)
        }
        .disabled(withAudio.isEmpty)
        Button("Show in Finder") {
            let folders = doc.data.books.filter { ids.contains($0.id) }.compactMap(\.folderName).map { URL(fileURLWithPath: $0) }
            NSWorkspace.shared.activateFileViewerSelecting(folders)
        }
        let servers = LibraryDocument.readyServers
        if !servers.isEmpty {
            let made = doc.booksWithAudiobookFiles(ids)
            Divider()
            ForEach(servers, id: \.id) { server in
                Button(LibraryDocument.sendTitle(server: server.name, made: made.count)) {
                    doc.send(books: made, to: server)
                }
                .disabled(made.isEmpty || doc.busy)
            }
        }
        Divider()
        Button("Remove from Library…", role: .destructive) { doc.selectedBooks = ids; doc.requestRemove = true }
    }
}

/// One book in the library list: a triangle that shows its chapters, the cover, title and
/// details, what it still lacks, how far its set is ripped, the length and where it stands.
struct BookRow: View {
    let doc: LibraryDocument
    let book: Book
    @Binding var expanded: Bool

    var body: some View {
        HStack(spacing: 8) {
            Button { withAnimation(.snappy(duration: 0.2)) { expanded.toggle() } } label: {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .rotationEffect(.degrees(expanded ? 90 : 0))
                    .frame(width: 16, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondaryText)
            .opacity(book.chapters.isEmpty ? 0 : 1)
            .disabled(book.chapters.isEmpty)
            .help(expanded ? "Hide the chapters" : "Show the chapters")
            .accessibilityLabel(expanded ? "Hide chapters" : "Show chapters")
            CoverThumbnail(doc: doc, book: book)
                .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(book.displayTitle).font(.headline).lineLimit(1)
                let byline = LibraryRowText.byline(author: book.metadata.author, reader: book.metadata.narratedBy,
                                                   series: book.metadata.seriesLine, groupedBy: doc.libraryGrouping)
                if !byline.isEmpty {
                    Text(byline).font(.callout).foregroundStyle(.secondaryText).lineLimit(1)
                }
                HStack(spacing: 8) {
                    Text(doc.contentsLine(of: book)).font(.detail).foregroundStyle(.secondaryText).lineLimit(1)
                    if let progress = book.ripProgress, let count = book.discCount {
                        // How far the set is: a book shouldn't be made into an audiobook half-ripped.
                        HStack(spacing: 6) {
                            ProgressView(value: progress)
                                .progressViewStyle(.linear)
                                .controlSize(.mini)
                                .frame(width: 100)
                            Text("\(count - book.missingDiscs.count) of \(count) discs")
                                .font(.caption2).monospacedDigit().foregroundStyle(.secondaryText)
                        }
                        .help(book.discsRippedText ?? "")
                    }
                }
                let issues = doc.issues(of: book)
                // Found before the review walk and still waiting; a book in the walk says so at the right.
                let detected = doc.hasReview(book) && doc.chapterState(of: book) != .toReview
                if let line = LibraryRowText.issueLine(issues) {
                    HStack(spacing: 8) {
                        // Quiet text with an orange mark: colour on every row would mean nothing.
                        Label {
                            Text(line).foregroundStyle(.secondaryText)
                        } icon: {
                            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.warningText)
                        }
                        .help("Still missing: \(issues.map(\.rawValue).joined(separator: ", ")). Select the book to put it right in the side panel.")
                        if detected {
                            // Details the reader said at the start wait in the side panel to be filled in.
                            Button { doc.openReview(at: book.id) } label: { Label("To review", systemImage: "waveform") }
                                .buttonStyle(.borderless)
                                .foregroundStyle(.tint)
                                .help("Details found for this book wait for your review")
                        }
                    }
                    .font(.detail)
                    .lineLimit(1)
                } else if let line = LibraryRowText.detailsLine(issues: issues, missing: book.metadata.incompleteDetails) {
                    // Nothing the book needs is missing: what would complete it, in grey.
                    Label(line, systemImage: "circle.lefthalf.filled")
                        .foregroundStyle(.secondaryText)
                        .font(.detail)
                        .lineLimit(1)
                        .help("\(line). Fetch Metadata can fill it in; the book can be made without.")
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(Format.clock(book.duration)).font(.detail).monospacedDigit().foregroundStyle(.secondaryText)
                switch doc.chapterState(of: book) {
                case .listening:
                    Label("Analysing", systemImage: "waveform").font(.detail).foregroundStyle(.secondaryText)
                case .waitingToListen:
                    Label("Waiting to be analysed", systemImage: "clock").font(.detail).foregroundStyle(.secondaryText)
                case .toReview:
                    Button { doc.openReview(at: book.id) } label: {
                        Label("Review…", systemImage: "waveform").font(.detail)
                            .symbolEffect(.pulse, options: .repeating)
                    }
                    .buttonStyle(.borderless)
                    .help("See what was found for this book (its details, cover and chapters) and use it")
                default:
                    EmptyView()
                }
                if doc.booksWaitingToBeCreated.contains(book.id) {
                    Label("Waiting", systemImage: "clock").font(.detail).foregroundStyle(.secondaryText)
                } else if let built = book.lastCreated {
                    if book.createdState == .upToDate {
                        Label("Created \(built.formatted(date: .abbreviated, time: .omitted))", systemImage: "checkmark.circle.fill")
                            .font(.detail).foregroundStyle(.doneText)
                    } else {
                        Label(book.changedLine ?? "Changed", systemImage: "exclamationmark.circle.fill")
                            .font(.detail).foregroundStyle(.warningText)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

extension LibraryDocument {
    /// A book's discs and chapters (or files) in a few words: "11 CDs · 24 chapters".
    func contentsLine(of book: Book) -> String { contentsParts(of: book).joined(separator: " · ") }

    /// What a book holds, a part at a time: its discs, then its chapters or files.
    func contentsParts(of book: Book) -> [String] {
        var parts: [String] = []
        let discs = book.importedDiscs.sorted()
        if !discs.isEmpty {
            if let count = book.discCount {
                parts.append(book.missingDiscs.isEmpty ? "\(count) CDs" : "CDs \(CDRip.discList(discs)) of \(count)")
            } else {
                parts.append(discs.count == 1 ? "CD \(discs[0])" : "CDs \(CDRip.discList(discs))")
            }
        }
        switch chapterState(of: book) {
        case .found(let count, _), .perFile(let count): parts.append("\(Format.counted(count, "chapter"))")
        case .noAudio: parts.append("No audio yet")
        default:
            if discs.isEmpty { parts.append("\(Format.counted(book.fileCount, "file"))") }
        }
        return parts
    }
}

/// What is in a book, indented under it in the library list: a line on where its chapters
/// stand (with the way to find or edit them), then its chapters, under a row per disc for a
/// CD set.
struct BookContents: View {
    let doc: LibraryDocument
    let book: Book

    enum Line: Identifiable {
        case disc(Int, run: Int)
        case chapter(Int, Chapter)
        var id: String {
            switch self {
            case .disc(let disc, let run): return "disc \(disc) \(run)"
            case .chapter(_, let chapter): return chapter.id.uuidString
            }
        }
    }

    /// The chapters in the book's order, with a disc row wherever the disc changes.
    static func lines(of book: Book) -> [Line] {
        var lines: [Line] = []
        var last: Int?
        var runs = 0
        for (i, chapter) in book.chapters.enumerated() {
            if let disc = chapter.disc, disc != last {
                lines.append(.disc(disc, run: runs))
                runs += 1
            }
            last = chapter.disc
            lines.append(.chapter(i, chapter))
        }
        return lines
    }

    var body: some View {
        let state = doc.chapterState(of: book)
        HStack(spacing: 8) {
            Label { Text(doc.chapterText(of: book)) } icon: { Image(systemName: state.symbol).foregroundStyle(state.tint) }
                .lineLimit(1)
            Spacer(minLength: 8)
            if let action = state.action, action != .edit { ChapterActionButton(doc: doc, book: book, action: action) }
            ChapterActionButton(doc: doc, book: book, action: .edit)
        }
        .font(.detail)
        .controlSize(.small)
        .padding(.leading, 72)
        .selectionDisabled()
        ForEach(Self.lines(of: book)) { line in
            switch line {
            case .disc(let disc, _):
                DiscRow(doc: doc, book: book, disc: disc)
            case .chapter(let index, let chapter):
                ChapterRow(doc: doc, book: book, index: index, chapter: chapter)
            }
        }
    }
}

/// One chapter (or track) of a book, under it in the library list: a play button that listens
/// from there, its number, name and length. A double-click opens the book at it.
struct ChapterRow: View {
    let doc: LibraryDocument
    let book: Book
    let index: Int
    let chapter: Chapter
    /// How far in the row starts: under the book's title in the list, at the edge in the grid's panel.
    var inset: CGFloat = 72

    var body: some View {
        let tracks = book.chapters[index...].map { doc.previewTrack($0.name, $0.files) }
        let playing = doc.preview.isPlaying(tracks)
        HStack(spacing: 8) {
            Button { doc.preview.toggle(tracks, title: book.displayTitle, cover: doc.cover(of: book)) } label: {
                Image(systemName: playing ? "pause.circle.fill" : "play.circle")
                    .frame(width: 20, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .foregroundStyle(playing ? Color.accentColor : .secondary)
            .help(playing ? "Pause" : "Listen from here")
            .accessibilityLabel(playing ? "Pause" : "Listen from \(chapter.name)")
            Text("\(index + 1)").monospacedDigit().foregroundStyle(.secondaryText).frame(minWidth: 22, alignment: .trailing)
            Text(chapter.name).lineLimit(1)
            Spacer(minLength: 8)
            Text(Format.clock(chapter.duration)).monospacedDigit().foregroundStyle(.secondaryText)
        }
        .font(.detail)
        .padding(.leading, chapter.disc == nil ? inset : inset + 20)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            doc.openBook(book.id)
            doc.selection = [chapter.id]
        }
        .selectionDisabled()
    }
}

/// One disc of a book, under it in the library list when the book's triangle is open: a play
/// button, its traffic light (how the rip checks went), tracks and length (and the disc's own
/// length when it differs). Clicking opens the book at the disc.
struct DiscRow: View {
    let doc: LibraryDocument
    let book: Book
    let disc: Int
    var inset: CGFloat = 72

    var body: some View {
        let check = book.check(ofDisc: disc)
        let tracks = book.chapters.filter { $0.disc == disc }.count
        let ripped = book.rippedLength(ofDisc: disc)
        let listen = doc.previewTarget(book: book, disc: disc)
        let playing = doc.preview.isPlaying(listen.tracks)
        HStack(spacing: 8) {
            Button { doc.preview.toggle(listen.tracks, title: listen.title, cover: doc.cover(of: book)) } label: {
                Image(systemName: playing ? "pause.circle.fill" : "play.circle")
                    .font(.body)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .foregroundStyle(playing ? Color.accentColor : .secondary)
            .help(playing ? "Pause" : "Listen to this disc from its first track")
            .accessibilityLabel(playing ? "Pause disc \(disc)" : "Play disc \(disc)")
            DiscLight(check: check)
            Text(CDRip.discName(disc, of: book.discCount)).fontWeight(.medium)
            Text("\(Format.counted(tracks, "track"))").foregroundStyle(.secondaryText)
            if let first = check?.notes.first {
                Text(first).foregroundStyle(.secondaryText).lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: 8)
            Text(DiscRow.lengthText(book, disc: disc, ripped: ripped)).monospacedDigit().foregroundStyle(.secondaryText)
        }
        .font(.detail)
        .padding(.leading, inset)
        .padding(.vertical, 1)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { doc.openBook(book.id, disc: disc) }
        .selectionDisabled()
        .help((check.map { $0.summary + "\n" } ?? "") + "Double-click to edit the disc's tracks.")
    }

    /// "1:12:05", or "1:11:50 of 1:12:05" when the tracks are shorter or longer than the disc.
    static func lengthText(_ book: Book, disc: Int, ripped: Double) -> String {
        guard let total = book.length(ofDisc: disc), abs(total - ripped) > 2 else { return Format.clock(ripped) }
        return "\(Format.clock(ripped)) of \(Format.clock(total))"
    }
}

/// A disc's traffic light: green when the rip checks found nothing, yellow for a few doubtful
/// tracks, red when sound is missing; the plain disc for discs ripped before checks were kept.
struct DiscLight: View {
    let check: DiscCheck?

    var body: some View {
        Image(systemName: "opticaldisc.fill")
            .foregroundStyle(check.map { Color(nsColor: $0.level.color) } ?? Color.secondary)
            .accessibilityLabel(check?.level.word ?? "Not checked")
    }
}

extension DiscCheck.Level {
    var color: NSColor {
        switch self {
        case .good: return .systemGreen
        case .minor: return .systemYellow
        case .severe: return .systemRed
        }
    }

    var word: String {
        switch self {
        case .good: return "Ripped without problems"
        case .minor: return "A few doubtful tracks"
        case .severe: return "Sound missing or unreadable"
        }
    }
}

extension DiscCheck {
    /// What the checks found, a line each, or how the rip went when they found nothing; an
    /// earlier rip's log after it.
    var summary: String { ([notes.isEmpty ? level.word : notes.joined(separator: "\n")] + [ripLog].compactMap { $0 }).joined(separator: "\n") }
}

/// A book's cover, small.
struct CoverThumbnail: View {
    let doc: LibraryDocument
    let book: Book?

    var body: some View {
        CoverArt(doc.cover(of: book))
    }
}

/// A book's cover as it is drawn: its picture, or for a book without one the letter shown in
/// its place (nil for an untitled book, which gets the book symbol).
struct BookCover {
    var image: NSImage?
    var letter: String?

    /// The longest side of the copy cards and rows draw from: the widest card (220 pt) at the
    /// display's sharpness, with a little to spare. 480 on a Retina display, 240 on a plain
    /// one, where the larger copy took four times the memory for nothing seen.
    nonisolated static func pixels(scale: CGFloat) -> Int {
        Int((240 * min(max(scale, 1), 3)).rounded(.up))
    }

    /// The sharpest display connected: a window can be moved to it at any time.
    @MainActor static var screenScale: CGFloat { NSScreen.screens.map(\.backingScaleFactor).max() ?? 2 }

    @MainActor static var pixels: Int { pixels(scale: screenScale) }
}

extension LibraryDocument {
    func cover(of book: Book?) -> BookCover {
        BookCover(image: thumbnail(named: book?.coverArtName), letter: book?.coverLetter)
    }

    /// The book open in the list, if one is.
    var openBook: Book? { openBookID.flatMap { id in data.books.first { $0.id == id } } }
}

/// A cover filling its square, or the title's first letter on a plain square without one.
struct CoverArt: View {
    let image: NSImage?
    var letter: String? = nil
    var corner = Corner.small

    init(_ cover: BookCover?, corner: CGFloat = Corner.small) {
        image = cover?.image
        letter = cover?.letter
        self.corner = corner
    }

    var body: some View {
        GeometryReader { size in
            Group {
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Rectangle()
                        .fill(.quaternary)
                        .overlay {
                            if let letter {
                                Text(letter)
                                    .font(.system(size: size.size.height * 0.5, design: .serif))
                                    .foregroundStyle(.secondaryText)
                            } else {
                                // As large as a title's first letter would be.
                                Image(systemName: "book.closed")
                                    .font(.system(size: size.size.height * 0.4))
                                    .foregroundStyle(.secondaryText)
                            }
                        }
                }
            }
            .frame(width: size.size.width, height: size.size.height)
        }
        .clipShape(.rect(cornerRadius: corner))
        .accessibilityHidden(true)
    }
}

// MARK: Book details panel

/// The selected book's details, edited in place, with its discs and how it is made into an
/// audiobook.
struct BookDetailsPanel: View {
    @Bindable var doc: LibraryDocument

    var body: some View {
        let many = doc.openBookID == nil && doc.selectedBooks.count > 1
        let hasBook = doc.openBookID != nil || !doc.selectedBooks.isEmpty
        Group {
            if many {
                ContentUnavailableView {
                    Label("\(doc.selectedBooks.count) Books Selected", systemImage: "books.vertical")
                } description: {
                    Text(doc.booksToCreate.isEmpty ? "These are audiobooks already; there is nothing to make."
                                                   : LibraryRowText.selectionNote(count: doc.selectedBooks.count))
                } actions: {
                    VStack(spacing: 8) {
                        if !doc.booksToCreate.isEmpty {
                            Button { doc.createAudiobooksAsking(doc.booksToCreate) } label: {
                                Text(doc.booksToCreate.count == 1 ? "Create 1 Audiobook" : "Create \(doc.booksToCreate.count) Audiobooks").frame(maxWidth: .infinity)
                            }
                        }
                        Button { doc.findChaptersByListening() } label: {
                            Text("Find Chapters in \(doc.booksForChapters.count) Books").frame(maxWidth: .infinity)
                        }
                        .disabled(doc.booksForChapters.isEmpty)
                    }
                    .controlSize(.large)
                    .frame(maxWidth: 220)
                }
            } else if !hasBook {
                ContentUnavailableView("No Book Selected", systemImage: "book.closed",
                                       description: Text("Select a book in the library to see and edit its details."))
            } else {
                details
            }
        }
    }

    private var details: some View {
        let d = doc.data
        let book = d.book
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // Which book this is, without reading the form: its cover, title, author and size.
                VStack(spacing: 4) {
                    ArtworkWell(image: doc.coverImage, placeholder: "Drag a Cover Here\nor Double-Click\nto Choose a File",
                                onChange: { doc.setCoverArt($0) },
                                onOtherFiles: { urls in doc.addFiles(urls, into: .book(book.id)) },
                                onChoose: { doc.requestedSheet = .chooseCover })
                        .frame(width: 200, height: 200)
                        .padding(.bottom, 6)
                    Text(book.displayTitle)
                        .font(.title3.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    if !d.metadata.author.isEmpty {
                        Text(d.metadata.author).font(.callout).foregroundStyle(.secondaryText).lineLimit(1)
                    }
                    Text(headerSummary(book))
                        .font(.detail)
                        .monospacedDigit()
                        .foregroundStyle(.secondaryText)
                }
                .frame(maxWidth: .infinity)
                // What the book still needs, straight under the cover that says which book it is.
                section("Checklist") {
                    EmptyView()
                } content: {
                    checklist(d, book)
                }
                reviewLine(book)
                section("Details") {
                    EmptyView()
                } content: {
                    bookFields
                    TextEditor(text: binding(\.description))
                        .font(.callout)
                        .frame(minHeight: 80)
                        .scrollContentBackground(.hidden)
                        .padding(4)
                        // Filled like the fields above it, not a white box of its own.
                        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: Corner.small))
                        .overlay(alignment: .topLeading) {
                            if d.metadata.description.isEmpty {
                                Text("Description").font(.callout).foregroundStyle(.secondaryText)
                                    .padding(.horizontal, 9).padding(.vertical, 4)
                                    .allowsHitTesting(false)
                            }
                        }
                        .accessibilityLabel("Description")
                    let found = d.foundDetails
                    if !found.isEmpty {
                        Text(found.map { "\($0.fields.map(\.rawValue).joined(separator: ", ")) from \($0.source == ChapterState.listeningSource ? "analysing the book" : $0.source)" }.joined(separator: " · "))
                            .font(.detail)
                            .foregroundStyle(.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                discs(book)
                section("Audiobook") {
                    Button("Options…") { doc.requestedSheet = .audiobookOptions }
                        .help("Quality, format and how a long book is cut into parts")
                } content: {
                    let parts = doc.plannedParts
                    Form {
                        LabeledContent("Length:", value: Format.clock(d.duration))
                        LabeledContent("Files:", value: parts.count == 1 ? "1 file" : "\(parts.count) of about \(Format.clock(parts.first?.duration ?? 0))")
                        LabeledContent("Quality:", value: doc.effectiveAudioSummary)
                        LabeledContent("Size:", value: "about " + Format.bytes(doc.estimatedOutputBytes))
                    }
                    .formStyle(.columns)
                    .monospacedDigit()
                    let step = doc.nextStep(of: book)
                    if step != .markComplete, step != .updateOriginals, doc.originals(of: book).canUpdate {
                        Button("Update Original Files…") { doc.updateOriginalsAsking([book.id]) }
                            .controlSize(.small)
                            .disabled(doc.busy)
                            .help("Write the details (and, if you like, the chapters) into the files the book was added from, keeping their audio as it is")
                    }
                }
            }
            .padding(16)
        }
        .safeAreaInset(edge: Self.nextStepEdge, spacing: 0) { nextStepBar(book) }
    }

    /// Where the next step is pinned: the panel's top. A window is often moved so that its
    /// bottom edge is off the screen, and the one button that matters shouldn't go with it.
    static let nextStepEdge: VerticalEdge = .top

    /// The book's next step, kept in view however far the panel is scrolled, and the panel's
    /// only tinted button: Review for a book with something found, else the first thing its
    /// checklist still lacks, then Create Audiobook. Nothing is shown when there is nothing to
    /// do (the book is finished, being prepared or analysed, or waiting in the queue).
    @ViewBuilder private func nextStepBar(_ book: Book) -> some View {
        if let step = doc.nextStep(of: book) {
            VStack(spacing: 0) {
                Button {
                    doc.perform(step, onBook: book.id)
                } label: {
                    Label(step.title, systemImage: step.symbol)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(doc.busy && step.waitsForWork)
                .help(step.help)
                .padding(12)
                Divider()
            }
            .background(.bar)
        }
    }

    /// Under the checklist, for a book from before the review walk: what was found for it
    /// (details heard, a catalogue match, a chapter list) waits in Review, with the way in.
    /// Nothing is filled in from here; Review does that.
    @ViewBuilder private func reviewLine(_ book: Book) -> some View {
        // A book in the review walk, or still being prepared, says so in its checklist.
        if doc.hasReview(book), doc.chapterState(of: book) != .toReview {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Label { Text(doc.reviewLine(of: book)) } icon: { Image(systemName: "waveform").foregroundStyle(.tint) }
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button("Review…") { doc.openReview(at: book.id) }
                    .buttonStyle(.linkTarget)
                    .help("See what was found for this book (its details, cover and chapters) and use it")
            }
            .font(.callout)
            // Books heard before the catalogues were asked are looked up when their details are
            // looked at, and complete ones get their chapter list looked for.
            .task(id: book.id) {
                doc.checkHeardNames(inBook: book.id)
                doc.suggestChapters(inBook: book.id)
            }
        }
    }

    private var bookFields: some View {
        Form {
            TextField("Title:", text: binding(\.title), prompt: Text("Untitled"))
            LabeledContent("Author:") {
                SuggestingField(title: "Author", text: binding(\.author), prompt: "No Author", suggestions: doc.known(\.author))
                    .labelsHidden()
            }
            LabeledContent("Read by:") {
                SuggestingField(title: "Read by", text: binding(\.narratedBy), prompt: "Narrator", suggestions: doc.known(\.narratedBy))
                    .labelsHidden()
            }
            LabeledContent("Series:") {
                HStack(spacing: 4) {
                    SuggestingField(title: "Series", text: binding(\.series), prompt: "None", suggestions: doc.known(\.series))
                    TextField("Number in the series", text: binding(\.seriesPosition), prompt: Text("#")).frame(width: 34)
                    Text("of").foregroundStyle(.secondaryText)
                    TextField("Books in the series", text: binding(\.seriesTotal), prompt: Text("#")).frame(width: 34)
                }
                .labelsHidden()
            }
            LabeledContent("Genres:") {
                GenreTagsField(genres: Binding(get: { doc.data.metadata.genres },
                                               set: { value in doc.setMetadata { $0.genres = value } }),
                               suggestions: knownGenres)
            }
            TextField("Year:", text: Binding(
                get: { doc.data.metadata.year.map(String.init) ?? "" },
                set: { text in
                    let year = Int(text.trimmingCharacters(in: .whitespaces))
                    doc.setMetadata { $0.year = year }
                }), prompt: Text("Year"))
                .frame(maxWidth: 120)
            LabeledContent("Language:") {
                LanguagePopUp(selection: Binding(get: { doc.data.metadata.language },
                                                 set: { value in doc.setMetadata { $0.language = value } }))
            }
            Picker("Edition:", selection: Binding(get: { doc.data.metadata.edition },
                                                  set: { value in doc.setMetadata { $0.edition = value } })) {
                Text("Not Set").tag(Edition?.none)
                ForEach(Edition.allCases) { Text($0.rawValue).tag(Edition?.some($0)) }
            }
        }
        .formStyle(.columns)
    }

    /// Genres the library's books have, then the common ones.
    private var knownGenres: [String] {
        var genres: [String] = []
        for genre in doc.data.books.flatMap(\.metadata.genres) + Metadata.suggestedGenres
        where !genres.contains(where: { $0.caseInsensitiveCompare(genre) == .orderedSame }) {
            genres.append(genre)
        }
        return genres
    }

    /// A part of the panel: a heading with the buttons that belong to it at its right, always in
    /// the same place, and what it holds under it.
    private func section<Actions: View, Content: View>(_ title: String, @ViewBuilder actions: () -> Actions,
                                                       @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                actions()
            }
            // Section actions read as secondary; each checklist line keeps its own button.
            .buttonStyle(.linkTarget)
            .font(.callout)
            content()
        }
    }

    /// "2:48:00 · 4 chapters · 2 CDs" under the book's name.
    private func headerSummary(_ book: Book) -> String {
        var parts = [Format.clock(doc.data.duration)]
        if !book.chapters.isEmpty { parts.append(Format.counted(book.chapters.count, "chapter")) }
        let discs = book.importedDiscs.count
        if discs > 0 { parts.append(discs == 1 ? "1 CD" : "\(discs) CDs") }
        return parts.joined(separator: " · ")
    }

    // MARK: Checklist

    /// What the book has and what it still lacks, line by line, each with the way to put it
    /// right as a quiet link at its end. The one to take next is the tinted button under the
    /// panel (`nextStepBar`).
    @ViewBuilder private func checklist(_ d: LibraryData, _ book: Book) -> some View {
        let issues = doc.issues(of: book)
        let chapters = doc.chapterState(of: book)
        VStack(alignment: .leading, spacing: 8) {
            let named = [BookIssue.title, .author].filter(issues.contains)
            let lacking = book.metadata.incompleteDetails
            let fetchBelow = Self.fetchOnDetailsLine(namesMissing: !named.isEmpty, detailsMissing: !lacking.isEmpty)
            check(named.isEmpty ? "Title and author" : named.map(\.rawValue).joined(separator: ", "),
                  symbol: named.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle.fill", tint: named.isEmpty ? .green : .orange) {
                if !fetchBelow {
                    Button("Fetch Metadata…") { doc.perform(.details, onBook: book.id) }
                        .help(BookStep.details.help)
                }
            }
            check(book.coverArtName == nil ? "No cover" : "Cover",
                  symbol: book.coverArtName == nil ? "exclamationmark.circle.fill" : "checkmark.circle.fill",
                  tint: book.coverArtName == nil ? .orange : .green) {
                if book.coverArtName == nil {
                    Button("Choose Cover…") { doc.perform(.cover, onBook: book.id) }
                        .help(BookStep.cover.help)
                }
            }
            // Not needed to make the book, so never orange: grey and half-filled until all are there.
            check(book.metadata.detailsLine, symbol: Self.detailsMark(missing: lacking), tint: lacking.isEmpty ? .green : .secondary) {
                if fetchBelow {
                    Button("Fetch Metadata…") { doc.perform(.details, onBook: book.id) }
                        .help(BookStep.details.help)
                }
            }
            check(chapters == .toReview ? doc.reviewLine(of: book) : doc.chapterText(of: book), symbol: chapters.symbol, tint: chapters.tint) {
                if let action = chapters.action { ChapterActionButton(doc: doc, book: book, action: action, short: true) }
            }
            if let ripped = book.discsRippedText, !book.importedDiscs.isEmpty {
                let missing = book.missingDiscs
                check(ripped, symbol: missing.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle.fill",
                      tint: missing.isEmpty ? .green : .orange) { EmptyView() }
            }
            let kind = book.audiobookOptions.format.fileExtension.uppercased()
            let alreadyM4B = OriginalFiles.isAlreadyM4B(book)
            if doc.booksWaitingToBeCreated.contains(book.id) {
                check("Waiting in the queue to be made into an \(kind)", symbol: "clock", tint: .secondary) { EmptyView() }
            } else if let built = book.lastCreated {
                switch book.createdState {
                case .detailsChanged:
                    check(book.changedLine ?? "", symbol: "exclamationmark.circle.fill", tint: .orange) {
                        if alreadyM4B {
                            if doc.originals(of: book).canUpdate { made(.updateOriginals, "Update…", book) }
                        } else if doc.canUpdateDetails(book) {
                            made(.updateDetails, "Update", book)
                        } else {
                            made(.create, "Create Again", book)
                        }
                    }
                case .audioChanged:
                    check(book.changedLine ?? "", symbol: "exclamationmark.circle.fill", tint: .orange) {
                        made(.create, "Create Again", book)
                    }
                default:
                    let when = built.formatted(date: .abbreviated, time: .shortened)
                    check(alreadyM4B ? "Complete · \(when)" : "\(kind) made \(when)", symbol: "checkmark.circle.fill", tint: .green) { EmptyView() }
                }
            } else if alreadyM4B {
                check("Already an M4B", symbol: "checkmark.circle.fill", tint: .green) {
                    if doc.originals(of: book).canUpdate { made(.markComplete, "Mark as Complete…", book) }
                }
            } else {
                check("Not an \(kind) yet", symbol: "circle", tint: .secondary) {
                    if !book.chapters.isEmpty { made(.create, "Create", book) }
                }
            }
        }
    }

    /// The link at the end of the checklist's last line: make the audiobook, or bring it up to date.
    private func made(_ step: BookStep, _ title: String, _ book: Book) -> some View {
        Button(title) { doc.perform(step, onBook: book.id) }
            .disabled(doc.busy && step.waitsForWork)
            .help(step.help)
    }

    /// The mark of the checklist's details line: a tick when all are there, half a circle otherwise.
    nonisolated static func detailsMark(missing: [BookField]) -> String { missing.isEmpty ? "checkmark.circle.fill" : "circle.lefthalf.filled" }

    /// The checklist has one Fetch Metadata link: on the first line while the title or author
    /// is missing (or nothing is), on the details line when only those are.
    nonisolated static func fetchOnDetailsLine(namesMissing: Bool, detailsMissing: Bool) -> Bool { !namesMissing && detailsMissing }

    /// What VoiceOver says for a checklist line's mark, which is otherwise only seen.
    nonisolated static func stateSaid(symbol: String) -> String {
        switch symbol {
        case "checkmark.circle.fill": return "Done"
        case "exclamationmark.circle.fill": return "Needs attention"
        case ChapterState.toReview.symbol: return "Waiting for you"
        case "circle.lefthalf.filled": return "Some missing"
        case "clock": return "Waiting"
        case "waveform": return "Being analysed"
        default: return "Not done"
        }
    }

    private func check<Action: View>(_ text: String, symbol: String, tint: Color, @ViewBuilder action: () -> Action) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: symbol).foregroundStyle(tint).frame(width: 16).accessibilityHidden(true)
                Text(text).font(.callout).monospacedDigit()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(text), \(Self.stateSaid(symbol: symbol))")
            .accessibilityAddTraits(.isStaticText)
            Spacer(minLength: 8)
            action()
                .buttonStyle(.linkTarget)
                .font(.callout)
                .fixedSize()
        }
    }

    @ViewBuilder private func discs(_ book: Book) -> some View {
        let discs = book.importedDiscs.sorted()
        if !discs.isEmpty {
            section("Discs") {
                EmptyView()
            } content: {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(discs, id: \.self) { disc in
                        let check = book.check(ofDisc: disc)
                        let loudness = book.loudness(ofDisc: disc)
                        Button { doc.openBook(book.id, disc: disc) } label: {
                            HStack(spacing: 6) {
                                DiscLight(check: check)
                                Text(CDRip.discName(disc, of: book.discCount))
                                if let note = check?.notes.first ?? check?.ripLog {
                                    Text(note).foregroundStyle(.secondaryText).lineLimit(1)
                                }
                                Spacer()
                                if let loudness, loudness.lufs > Loudness.silence {
                                    Text(String(format: "%.0f LUFS", loudness.lufs)).monospacedDigit().foregroundStyle(.secondaryText)
                                }
                                Text(DiscRow.lengthText(book, disc: disc, ripped: book.rippedLength(ofDisc: disc)))
                                    .monospacedDigit().foregroundStyle(.secondaryText)
                            }
                            .font(.detail)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help([check?.summary ?? "Ripped before rip checks were kept",
                               loudness.map { String(format: "Loudness %.1f LUFS, loudest moment %.1f dB", $0.lufs, $0.peak) }]
                            .compactMap { $0 }.joined(separator: "\n"))
                    }
                }
            }
        }
    }

    private func binding(_ key: WritableKeyPath<Metadata, String>) -> Binding<String> {
        Binding(get: { doc.data.metadata[keyPath: key] },
                set: { value in doc.setMetadata { $0[keyPath: key] = value } })
    }
}

/// Either of two label styles, chosen while the view is built.
private struct AnyLabelStyle: LabelStyle {
    private let make: (Configuration) -> AnyView
    init<S: LabelStyle>(_ style: S) { make = { AnyView(style.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}
