import SwiftUI
import AppKit
import UniformTypeIdentifiers
import AudiobookCore
import AudiobookEngine
import PlatformMac
import MacPlugins
import ServerPlugins

/// Holds the library the window shows. There is one library at a time: the folder chosen in
/// Settings → General, or `~/Music/SonusLibri`. Choosing another folder opens that one.
@MainActor
@Observable
final class DocumentRegistry {
    static let shared = DocumentRegistry()
    private(set) var library: LibraryDocument

    private init() {
        library = LibraryDocument(library: Self.chosenLibrary())
        library.adoptLooseFolders()
        library.checkStereoFiles()
        library.mendMadeBooks()
    }

    /// Whether the app only shows itself for a picture, with none of the person's things in it.
    static var isForPictures: Bool { DemoBooks.requested || CommandLine.arguments.contains("--screenshot") }
    /// Whether this run has no business asking the person's services anything.
    static var leavesServicesAlone: Bool { isForPictures || CommandLine.arguments.contains("--self-test") }

    /// The library folder from Settings. Pictures (`--screenshot`) and demo books use a fresh
    /// throwaway library, so they never write into the person's.
    static func chosenLibrary() -> Library {
        let args = CommandLine.arguments
        // `--library <folder>` opens another library for a trial run, leaving Settings alone.
        if let i = args.firstIndex(of: "--library"), i + 1 < args.count {
            return Library(root: URL(fileURLWithPath: args[i + 1], isDirectory: true))
        }
        if isForPictures { return Library.throwaway() }
        let path = AppSettings.shared.cdRipFolder
        if path.isEmpty { Library.moveEarlierDefaultFolder() }
        return Library(root: path.isEmpty ? Library.defaultRoot : URL(fileURLWithPath: path, isDirectory: true))
    }

    /// After the library folder changes in Settings: the old library is written and closed,
    /// the new one opened.
    func reopenLibrary() {
        library.closeLibrary()
        library = LibraryDocument(library: Self.chosenLibrary())
        library.adoptLooseFolders()
        library.checkStereoFiles()
        library.mendMadeBooks()
    }
}

/// The window: the library as it is now (a new one after the folder changes in Settings).
struct CurrentLibraryWindow: View {
    var body: some View {
        let doc = DocumentRegistry.shared.library
        LibraryWindow(doc: doc).id(ObjectIdentifier(doc))
    }
}

@main
struct SonusLibriApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    init() {
        EarlierNames.moveAll()
        // The engine's plugins are this app's, before anything of the engine is used.
        EnginePlugins.install(BuiltInPlugins.registry, discReader: MacDiscReader())
        LibraryEngine.sharedFrontEnd = MacFrontEnd()
        // The Mac's audio engine for Core, before anything reads audio.
        Platform.install(audio: MacAudioEngine())
        Platform.install(pictures: MacPictureTools(), sound: MacSoundReader())
        Platform.install(textLanguage: MacTextLanguage())
        // Whatever listens (chapter headings, a book's opening) uses the Whisper model chosen in
        // Settings → AI Models while it is on this Mac, else Apple's speech recognition.
        ChapterListener.install { MacWhisper.chosen ?? BuiltInPlugins.registry.enabled((any SpeechRecogniser).self).first }
        // Server keys stay in the keychain, where they have always been.
        Platform.install(secrets: MacSecretsStore())
        if CommandLine.arguments.contains("--self-test") { exit(SelfTest.run()) }
        if CommandLine.arguments.contains("--try-create") { exit(TryCreate.run(CommandLine.arguments)) }
        if CommandLine.arguments.contains("--try-remote-cd") { exit(TryRemoteCD.run(CommandLine.arguments)) }
        if CommandLine.arguments.contains("--try-disc-lookup") { exit(TryDiscLookup.run(CommandLine.arguments)) }
        if CommandLine.arguments.contains("--try-send") { exit(TrySend.run(CommandLine.arguments)) }
        if CommandLine.arguments.contains("--try-book-lookup") { exit(TryBookLookup.run(CommandLine.arguments)) }
        if CommandLine.arguments.contains("--try-suggest") { exit(TrySuggest.run(CommandLine.arguments)) }
        if CommandLine.arguments.contains("--try-accuraterip") { exit(TryAccurateRip.run(CommandLine.arguments)) }
        if CommandLine.arguments.contains("--try-earlier-rip") { exit(TryEarlierRip.run(CommandLine.arguments)) }
        if CommandLine.arguments.contains("--try-pauses") { exit(TryPauses.run(CommandLine.arguments)) }
        if CommandLine.arguments.contains("--try-checkup") { exit(TryCheckup.run(CommandLine.arguments)) }
        if CommandLine.arguments.contains("--try-ctdb-repair") { exit(TryCTDBRepair.run(CommandLine.arguments)) }
        if CommandLine.arguments.contains("--try-import-cd") { exit(TryImportCD.run(CommandLine.arguments)) }
        if CommandLine.arguments.contains("--try-covers") { exit(TryCovers.run(CommandLine.arguments)) }
        if CommandLine.arguments.contains("--try-listen") { exit(TryListen.run(CommandLine.arguments)) }
        if CommandLine.arguments.contains("--try-language") { exit(TryLanguage.run(CommandLine.arguments)) }
        if CommandLine.arguments.contains("--try-lend") { exit(TryLend.run(CommandLine.arguments)) }
        // Started by another copy (the drive watcher, or the app with its window): that one has
        // the library open until it ends.
        DriveWatcher.waitForEarlierCopy()
    }

    var body: some Scene {
        Window("SonusLibri", id: "library") {
            CurrentLibraryWindow()
        }
        .defaultSize(width: 1080, height: 680)
        .windowToolbarStyle(.unified)
        // The drive watcher has no window; it lives in the menu bar.
        .defaultLaunchBehavior(DriveWatcher.requested ? .suppressed : .automatic)
        .commands { AppCommands() }

        Settings {
            SettingsView()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var screenshotPath: String?
    private var frames = 0
    /// Frames drawn before the picture: about two seconds, or `--screenshot-wait <seconds>`.
    private var screenshotFrames: Int {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--screenshot-wait"), i + 1 < args.count, let s = Double(args[i + 1]) else { return 120 }
        return max(120, Int(s * 60))
    }
    /// Picture mode's own window, used when the system doesn't open one (it skips the first
    /// window of a second copy while the app is already open).
    private var fallbackWindow: NSWindow?
    /// Lists the drives again when one is plugged in or out (DriveCheck).
    private var driveWatch: DriveWatch?

    func applicationWillFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--screenshot"), i + 1 < args.count {
            screenshotPath = args[i + 1]
        }
        // `--appearance light|dark` for pictures and demo books only; the person's own
        // appearance setting is never changed.
        if let i = args.firstIndex(of: "--appearance"), i + 1 < args.count, screenshotPath != nil || DemoBooks.requested {
            NSApp.appearance = NSAppearance(named: args[i + 1] == "light" ? .aqua : .darkAqua)
        }
        // A bare executable starts as a background process; give it a Dock icon and menus. The
        // drive watcher only has its menu bar disc.
        NSApp.setActivationPolicy(DriveWatcher.requested ? .accessory : .regular)
        UserDefaults.standard.set(false, forKey: "NSQuitAlwaysKeepsWindows")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // `--settings-tab <tab>` with `--screenshot`: pictures that Settings tab instead.
        let settingsTab = CommandLine.arguments.firstIndex(of: "--settings-tab").flatMap {
            $0 + 1 < CommandLine.arguments.count ? CommandLine.arguments[$0 + 1] : nil
        }
        if let settingsTab { UserDefaults.standard.set(settingsTab, forKey: "settingsTab") }
        // `--help-topic <file.md#section>` with `--screenshot`: help open in the side panel.
        if screenshotPath != nil, let i = CommandLine.arguments.firstIndex(of: "--help-topic"), i + 1 < CommandLine.arguments.count {
            HelpState.shared.open(CommandLine.arguments[i + 1])
        }
        if screenshotPath != nil {
            // Never take focus in screenshot mode; keep drawing while inactive.
            Task {
                while frames < screenshotFrames {
                    try? await Task.sleep(for: .seconds(1.0 / 60.0))
                    frames += 1
                    if frames == 20, settingsTab != nil { openSettingsForPicture() }
                    if frames == 30, !NSApp.windows.contains(where: { $0.isVisible && !($0 is NSPanel) }) {
                        openFallbackWindow()
                    }
                    if frames == 40 { narrowForPicture() }
                    if let w = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil && !($0 is NSPanel) }) {
                        w.contentView?.needsDisplay = true
                    }
                }
                saveScreenshot()
            }
        } else if DriveWatcher.requested {
            for window in NSApp.windows where window.isVisible { window.close() }
            Notifier.shared.start()
            DriveCheck.run()
            driveWatch = DriveWatch { DriveCheck.run() }
            DriveWatcher.shared.start()
        } else {
            NSApp.activate()
            // The window can come up late (when the app starts in the background): wait for it.
            if DemoBooks.requested {
                Task {
                    for _ in 0..<60 where !NSApp.windows.contains(where: { $0.isVisible && !($0 is NSPanel) }) {
                        try? await Task.sleep(for: .seconds(0.5))
                    }
                    try? await Task.sleep(for: .seconds(0.5))
                    narrowForPicture()
                }
            }
            Notifier.shared.start()
            // Drives can change between starts, or while the app is open: a new one's read
            // offset is looked up when it appears.
            DriveCheck.run()
            driveWatch = DriveWatch { DriveCheck.run() }
        }
    }

    /// Closing the window quits, as for any app that does nothing without its window (a rip
    /// in progress asks first). The drive watcher has no window and keeps running.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !DriveWatcher.requested }

    /// Quitting while a disc rips or a book is made asks first. Quitting then stops the work as
    /// Stop does (a disc stopped halfway is dropped, a part made halfway removed) and waits for
    /// that before the app quits, so no half-written files are left behind.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let doc = DocumentRegistry.shared.library
        guard let activity = doc.running.first, screenshotPath == nil else { return .terminateNow }
        let alert = NSAlert()
        if doc.rips.count > 1 {
            // Discs in two drives: each keeps what is done, with its own journal.
            let discs = doc.rips.compactMap(\.disc).sorted().map(String.init)
            alert.messageText = "Quit while ripping \(doc.rips.count) discs?"
            alert.informativeText = discs.count == doc.rips.count
                ? "What is ripped of discs \(discs.joined(separator: " and ")) is kept. Each continues where it stopped when you insert it again."
                : "What is ripped of each disc is kept. Each continues where it stopped when you insert it again."
            alert.addButton(withTitle: "Quit")
            alert.addButton(withTitle: "Keep Ripping")
            guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        } else if activity.resumable {
            // A disc being ripped keeps what is done and continues when it goes back in.
            alert.messageText = "Quit while \(activity.title.prefix(1).lowercased() + activity.title.dropFirst())?"
            alert.informativeText = "What is ripped so far is kept. The disc continues where it stopped when you insert it again."
            alert.addButton(withTitle: "Quit")
            alert.addButton(withTitle: "Keep Ripping")
            guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        } else {
            alert.messageText = "\(activity.title) isn't finished"
            alert.informativeText = "Quit and stop it? A book can be created again."
            alert.addButton(withTitle: "Keep Working")
            alert.addButton(withTitle: "Stop and Quit").hasDestructiveAction = true
            guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        }
        doc.quitting = true
        for running in doc.running { running.canceled = true }
        Task {
            for _ in 0..<300 where doc.busy { try? await Task.sleep(for: .milliseconds(100)) }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// The library is written as it changes; what is left is written now, and the folders of
    /// books taken out this session go to the Trash.
    func applicationWillTerminate(_ notification: Notification) {
        DocumentRegistry.shared.library.closeLibrary()
    }

    @MainActor
    private func openFallbackWindow() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 600),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "SonusLibri"
        window.contentViewController = NSHostingController(rootView: CurrentLibraryWindow())
        window.setContentSize(NSSize(width: 640, height: 600))
        window.isReleasedWhenClosed = false
        window.center()
        window.orderFront(nil)
        fallbackWindow = window
    }

    /// The Settings view in a window of its own, for `--settings-tab` pictures (the app never
    /// becomes active in screenshot mode, so the Settings menu item can't open it).
    private func openSettingsForPicture() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 620),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Settings"
        window.contentViewController = NSHostingController(rootView: SettingsView())
        window.isReleasedWhenClosed = false
        window.center()
        window.orderFront(nil)
        fallbackWindow = window
    }

    /// `--window-width <points>` with `--screenshot` or `--demo-books`: the window as narrow as that
    /// (or as narrow as it lets itself be), to see how the toolbar fits a small window.
    @MainActor
    private func narrowForPicture() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--window-width"), i + 1 < args.count, let width = Double(args[i + 1]),
              let window = NSApp.windows.first(where: { $0.isVisible && !($0 is NSPanel) && $0.sheetParent == nil }) else { return }
        var frame = window.frame
        frame.size.width = max(width, window.minSize.width)
        window.setFrame(frame, display: true)
    }

    @MainActor
    private func saveScreenshot() {
        guard let path = screenshotPath else { return }
        let url = URL(fileURLWithPath: path)
        // An open sheet is pictured instead of the window under it.
        let wantsSettings = CommandLine.arguments.contains("--settings-tab")
        let settings = NSApp.windows.first { $0.isVisible && $0.title == "Settings" }
        guard let main = (wantsSettings ? settings : nil)
                ?? NSApp.windows.first(where: { $0.isVisible && !($0 is NSPanel) && $0.contentView != nil && $0.sheetParent == nil }),
              case let window = main.attachedSheet ?? main,
              let view = window.contentView?.superview ?? window.contentView else {
            let seen = NSApp.windows.map { "\(type(of: $0)) visible=\($0.isVisible) \($0.frame)" }.joined(separator: "; ")
            FileHandle.standardError.write(Data("No window to capture (windows: \(seen))\n".utf8))
            exit(1)
        }
        let bounds = view.bounds
        guard let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { exit(1) }
        view.cacheDisplay(in: bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            try png.write(to: url)
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("Could not save screenshot: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
}

// MARK: Focused document for menu commands

struct FocusedDocumentKey: FocusedValueKey {
    typealias Value = LibraryDocument
}

extension FocusedValues {
    var libraryDocument: LibraryDocument? {
        get { self[FocusedDocumentKey.self] }
        set { self[FocusedDocumentKey.self] = newValue }
    }
}

/// Sheets a menu command can open in the focused window.
struct AppCommands: Commands {
    @FocusedValue(\.libraryDocument) private var doc
    @FocusedValue(\.settingsTab) private var settingsTab
    @Environment(\.openWindow) private var openWindow

    /// Help in the library window's side panel, at `topic`; the window comes to the front.
    private func showHelp(_ topic: String) {
        HelpState.shared.open(topic)
        openWindow(id: "library")
    }

    var body: some Commands {
        // The guide, at what is in front: the library window's view or a Settings tab.
        CommandGroup(replacing: .help) {
            Button("SonusLibri Help") {
                if let settingsTab { showHelp(HelpTopic.settings(settingsTab)) }
                else if doc != nil, HelpState.shared.shown { HelpState.shared.shown = false }
                else { showHelp(doc.map(HelpTopic.context) ?? HelpTopic.library) }
            }
            .keyboardShortcut("?", modifiers: .command)
            Button("Keyboard Shortcuts") { showHelp(HelpTopic.shortcuts) }
            Button("Troubleshooting") { showHelp(HelpTopic.troubleshooting) }
        }
        CommandGroup(replacing: .newItem) {
            Button("Show Library") { openWindow(id: "library") }
                .keyboardShortcut("l", modifiers: [.command, .option])
            Button("New Book") { doc?.newBook() }
                .keyboardShortcut("n")
            Divider()
            // Read only while nothing is ripped or made: files being written aren't listed yet.
            Button("Check Library…") { doc?.requestedSheet = .checkup }
                .disabled(doc == nil || doc?.busy == true)
                .help("List missing files, half-ripped discs, duplicates, books out of date, large pictures and leftover files")
        }
        // The library is saved as it changes; Save only writes at once what is waiting.
        CommandGroup(replacing: .saveItem) {
            Button("Save") { doc?.writeLibrary() }
                .keyboardShortcut("s")
                .disabled(doc == nil)
        }
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { doc?.undo() }
                .keyboardShortcut("z")
                .disabled(!(doc?.canUndo ?? false))
            Button("Redo") { doc?.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!(doc?.canRedo ?? false))
        }
        // Showing and hiding parts of the window belongs in the View menu.
        // View → Show/Hide Sidebar and Customize Toolbar…: everything in the toolbar is in the menus too.
        SidebarCommands()
        ToolbarCommands()
        CommandGroup(after: .sidebar) {
            Button((doc?.showBookPanel ?? false) ? "Hide Book Details" : "Show Book Details") { doc?.showBookPanel.toggle() }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(doc == nil)
            Button((doc?.showInspector ?? false) ? "Hide Chapter Details" : "Show Chapter Details") { doc?.showInspector.toggle() }
                .keyboardShortcut("i")
                .disabled(doc?.openBookID == nil)
            Button((doc?.showsQueue ?? false) ? "Hide Queue" : "Show Queue") { doc?.showsQueue.toggle() }
                .keyboardShortcut("u", modifiers: [.command, .option])
                .disabled(doc == nil)
            Divider()
            ForEach(Array(LibraryLayout.allCases.enumerated()), id: \.element) { i, layout in
                Toggle(layout.menuTitle, isOn: Binding(get: { doc?.libraryLayout == layout },
                                                       set: { if $0 { doc?.libraryLayout = layout } }))
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [.command, .option])
                    .disabled(doc == nil)
            }
            Divider()
            // The library list by author, series or reader (#13).
            ForEach(Array(LibraryGrouping.allCases.enumerated()), id: \.element) { i, grouping in
                Toggle(grouping.menuTitle, isOn: Binding(get: { doc?.libraryGrouping == grouping },
                                                             set: { if $0 { doc?.libraryGrouping = grouping } }))
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [.command, .control])
                    .disabled(doc == nil)
            }
            Divider()
        }
        CommandGroup(after: .pasteboard) {
            Button("Deselect All") { doc?.deselectBooks() }
                .keyboardShortcut("d")
                .disabled(doc?.canDeselectBooks != true)
        }
        // Find searches the library.
        CommandGroup(replacing: .textEditing) {
            Button("Find in Library") {
                guard let doc else { return }
                doc.showsQueue = false
                if doc.openBookID != nil { doc.closeBook() }
                doc.searchRequested = true
            }
            .keyboardShortcut("f")
            .disabled(doc == nil)
        }
        CommandMenu("Audiobook") {
            Button("Add Files…") { if let doc { LibraryActions.addFiles(doc) } }
                .keyboardShortcut("o")
            Button("Add Made Audiobooks…") { if let doc { LibraryActions.addMadeAudiobooks(doc) } }
                .disabled(doc == nil)
            ForEach(Plugins.shared.enabled((any AudioSource).self), id: \.id) { source in
                Button(source.menuTitle) { doc?.addAudio(from: source) }
                    .keyboardShortcut(source.id == "music-selection" ? KeyboardShortcut("m", modifiers: [.command, .option]) : nil)
                    .disabled(doc == nil)
            }
            Button("Import CD…") { doc?.cdImport.show() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Button("Eject") { doc?.ejectFreeDisc() }
                .disabled(doc?.ejectableDisc == nil)
            let tools = Plugins.shared.enabled((any BookTool).self)
            if !tools.isEmpty {
                Menu("Book Tools") {
                    ForEach(tools, id: \.id) { tool in
                        Button(tool.menuTitle) { doc?.apply(tool) }
                            .disabled(!(doc?.toolBook.map(tool.canApply) ?? false))
                    }
                }
            }
            Divider()
            Button("Open Book") { if let doc, let id = doc.selectedBooks.first { doc.openBook(id) } }
                .keyboardShortcut(.downArrow, modifiers: .command)
                .disabled(doc?.openBookID != nil || doc?.selectedBooks.count != 1)
            Button("Back to Library") { doc?.closeBook() }
                .keyboardShortcut(.upArrow, modifiers: .command)
                .disabled(doc?.openBookID == nil)
            Button("Make Selection a New Book") { doc?.newBook() }
                .keyboardShortcut("b", modifiers: [.command, .shift])
            Divider()
            Button("Join") { doc?.joinSelection() }
                .keyboardShortcut("j")
                .disabled(!(doc?.canJoin ?? false))
            Button("Split") { doc?.splitSelection() }
                .keyboardShortcut("j", modifiers: [.command, .shift])
                .disabled(!(doc?.canSplit ?? false))
            // ⌘⌫, not plain Delete: a menu shortcut on Delete would catch Backspace in text
            // fields. The library and the chapter list take plain Delete themselves.
            Button("Remove…") { doc?.requestRemove = true }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(!(doc?.canRemove ?? false))
            Button("Rename…") { doc?.requestedSheet = .rename }
                .disabled(doc?.openBookID == nil || (doc?.data.chapters.isEmpty ?? true))
            let chapterBooks = doc?.booksForChapters.count ?? 0
            Button(chapterBooks > 1 ? "Find Chapters in \(chapterBooks) Books" : "Find Chapters") { doc?.findChaptersByListening() }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(chapterBooks == 0)
            Button("Review…") { doc?.openReview() }
                .disabled(doc?.booksToReview.isEmpty ?? true)
            Button("Find Chapters from Pauses…") { doc?.requestedSheet = .pauses }
                .disabled(doc?.openBookID == nil || (doc?.data.chapters.isEmpty ?? true))
            Button("Fetch Chapters…") { doc?.requestedSheet = .fetchChapters }
                .disabled(doc?.openBookID == nil || (doc?.data.chapters.isEmpty ?? true))
            Divider()
            Button("More Info…") { doc?.requestedSheet = .moreInfo }
            Button("Fetch Metadata…") { doc?.requestedSheet = .findInfo }
                .keyboardShortcut("f", modifiers: [.command, .shift])
            Button("Audiobook Options…") { doc?.requestedSheet = .audiobookOptions }
            Divider()
            let selected = doc?.booksToCreate ?? []
            Button(selected.count > 1 ? "Create \(selected.count) Audiobooks" : "Create Audiobook") { doc?.createAudiobooksAsking(selected) }
                .keyboardShortcut("e")
                .disabled(selected.isEmpty)
            // For books that already are M4B: their details written into their own files, nothing
            // encoded again.
            let complete = doc?.booksToMarkComplete ?? []
            Button(complete.count > 1 ? "Mark \(complete.count) as Complete…" : "Mark as Complete…") { doc?.markCompleteAsking(complete) }
                .disabled(complete.isEmpty || doc?.busy == true)
            let updatable = selected.filter { id in doc?.data.books.first { $0.id == id }.map { doc?.canUpdateDetails($0) ?? false } ?? false }
            Button(updatable.count > 1 ? "Update Details of \(updatable.count) Audiobooks" : "Update Details") { doc?.updateDetails(updatable) }
                .disabled(updatable.isEmpty || doc?.busy == true)
            Button(selected.count > 1 ? "Update Original Files of \(selected.count) Books…" : "Update Original Files…") {
                doc?.updateOriginalsAsking(selected)
            }
            .disabled(selected.isEmpty || doc?.busy == true)
            Button("Create All Not Yet Created") {
                if let doc { doc.createAudiobooksAsking(doc.data.books.filter { !$0.chapters.isEmpty && $0.lastCreated == nil }.map(\.id)) }
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(!(doc?.data.books.contains { !$0.chapters.isEmpty && $0.lastCreated == nil } ?? false))
            Divider()
            Menu("Send to Server") {
                let made = doc?.booksWithAudiobookFiles(Set(selected)) ?? []
                let _ = Plugins.shared.revision
                ForEach(Plugins.registry.plugins(HomeServerTarget.self), id: \.id) { server in
                    Section(server.isReady ? server.name : "\(server.name): not set up yet") {
                        Button(made.count > 1 ? "Send \(made.count) Audiobooks" : "Send Selected Audiobook") { doc?.send(books: made, to: server) }
                            .disabled(!server.isReady || made.isEmpty || doc?.busy == true)
                        Button("Send Audiobook Files…") { doc?.chooseFilesToSend(to: server) }
                            .disabled(!server.isReady || doc == nil || doc?.busy == true)
                    }
                }
                Divider()
                SettingsLink { Text("Set Up Servers…") }
            }
        }
    }
}

@MainActor
enum LibraryActions {
    static func addMadeAudiobooks(_ doc: LibraryDocument) {
        let panel = NSOpenPanel()
        panel.title = "Add Made Audiobooks"
        panel.message = "Choose audiobooks you made earlier, or the folder they are in. They are listed under Audiobooks and stay where they are."
        panel.prompt = "Add"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.audio, .folder]
        if panel.runModal() == .OK { doc.addMadeAudiobooks(panel.urls) }
    }

    static func addFiles(_ doc: LibraryDocument) {
        let panel = NSOpenPanel()
        panel.title = "Add Files"
        panel.prompt = "Add"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = [.audio, .folder, .m3uPlaylist] + ["m3u8", "pls"].compactMap { UTType(filenameExtension: $0) }
        if panel.runModal() == .OK {
            doc.addFiles(panel.urls, into: doc.addTarget)
        }
    }
}
