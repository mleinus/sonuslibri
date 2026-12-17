import AppKit
import UniformTypeIdentifiers
import AudiobookCore
import ServerPlugins
import PlatformMac

/// The library as the Mac app's windows know it. The class itself is the engine's
/// (`LibraryEngine`, shared with the Linux program); what follows is the Mac's own: pictures
/// as AppKit draws them, the player, the disc window's session, and the questions asked in
/// alerts.
typealias LibraryDocument = LibraryEngine

/// The Mac app as the engine's front end: its sounds, notifications, alerts and panels.
final class MacFrontEnd: FrontEnd {
    // No app object in a command-line mode: nobody is away to be notified.
    var isInFront: Bool { NSApp?.isActive ?? true }
    func play(sound name: String) { AppSettings.shared.play(name) }
    func notify(title: String, body: String) { Notifier.shared.post(title: title, body: body) }
    func askLanguage(of books: [Book], in engine: LibraryEngine) async -> String? { await engine.askLanguage(of: books) }
    func askAboutSources(_ books: [Book], originals: [String], in engine: LibraryEngine) {
        engine.askAboutSources(books, originals: originals)
    }
    func askToReplace(_ titles: [String], on server: String) async -> Bool {
        let words = LibraryEngine.replaceWords(titles, on: server)
        let alert = NSAlert()
        alert.messageText = words.title
        alert.informativeText = words.message
        // Return leaves the server's copy alone: what is written over there can't be brought back.
        alert.addButton(withTitle: words.skip).keyEquivalent = "\r"
        alert.addButton(withTitle: words.replace).hasDestructiveAction = true
        return await withCheckedContinuation { continuation in
            LibraryEngine.show(alert) { continuation.resume(returning: $0 == .alertSecondButtonReturn) }
        }
    }

    func chooseOutputFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Choose an Output Location"
        panel.prompt = "Choose"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }
}

extension LibraryEngine {
    /// Listening to a book, disc or tracks before making the audiobook; one player for the
    /// window, so playing goes on from the library into the open book.
    var preview: PreviewPlayer { attachment(PreviewPlayer()) }

    /// A picture of the library, read once and kept while its file is unchanged: views ask for
    /// covers on every redraw.
    func image(named name: String?) -> NSImage? {
        guard let name else { return nil }
        let url = imageURL(name)
        let changed = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
        let key = "\(url.path)|\(changed)" as NSString
        if let kept = Self.pictures.object(forKey: key) { return kept }
        guard let image = NSImage(contentsOf: url) else { return nil }
        Self.pictures.setObject(image, forKey: key)
        return image
    }

    /// Whole pictures: only the book panel and the chapter artwork well show them, one at a
    /// time, so few are kept (a 1500-pixel cover is 9 MB once drawn).
    private static let pictures: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 6
        return cache
    }()

    /// A small copy of a picture of the library for its cards, rows and the player bar
    /// (`BookCover.pixels` on its longest side for the sharpest display connected, never larger
    /// than the picture), made in memory
    /// once and kept while the file is unchanged. The file is only read: a library of covers
    /// drawn whole took 9 MB each.
    func thumbnail(named name: String?, scale: CGFloat = BookCover.screenScale) -> NSImage? {
        guard let name else { return nil }
        let url = imageURL(name)
        let changed = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
        let pixels = BookCover.pixels(scale: scale)
        let key = "\(url.path)|\(changed)|\(pixels)" as NSString
        if let kept = Self.thumbnails.object(forKey: key) { return kept }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceShouldCacheImmediately: true,
                                        kCGImageSourceThumbnailMaxPixelSize: pixels]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = NSImage(cgImage: small, size: NSSize(width: small.width, height: small.height))
        Self.thumbnails.setObject(image, forKey: key)
        return image
    }

    private static let thumbnails = NSCache<NSString, NSImage>()

    var coverImage: NSImage? { image(named: data.coverArtName) }

    /// Asks which language a book is read in, when its sound fits none of the languages this Mac
    /// has a speech model for: those first, then the others it can listen to (which download
    /// their model first). Nil when the person cancels.
    func askLanguage(of books: [Book]) async -> String? {
        guard let book = books.first else { return nil }
        let languages = await ChapterListener.languages()
        func codes(_ list: [ChapterListener.Language]) -> [String] {
            ChapterListener.codes(of: list).sorted { BookLanguage.name($0).localizedCaseInsensitiveCompare(BookLanguage.name($1)) == .orderedAscending }
        }
        let installed = codes(languages.filter(\.installed))
        let others = codes(languages).filter { !installed.contains($0) }
        let alert = NSAlert()
        alert.messageText = books.count == 1 ? "Which language is “\(book.displayTitle)” read in?"
                                             : "Which language are these \(books.count) books read in?"
        alert.informativeText = installed.isEmpty
            ? "The Mac's speech recognition has to be told the language to analyse the book for chapters. It downloads the language's speech model first."
            : "It doesn't sound like \(Format.either(installed.map(BookLanguage.name))), the "
              + "language\(installed.count == 1 ? "" : "s") this Mac has a speech model for. Choosing another downloads its model first."
              + (books.count == 1 ? "" : " A book read in another language can be put right in its Language menu.")
        let menu = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 26), pullsDown: false)
        for code in installed {
            menu.addItem(withTitle: BookLanguage.label(code))
            menu.lastItem?.representedObject = code
        }
        if !installed.isEmpty, !others.isEmpty { menu.menu?.addItem(.separator()) }
        for code in others {
            menu.addItem(withTitle: BookLanguage.label(code))
            menu.lastItem?.representedObject = code
        }
        let own = Locale.current.language.languageCode?.identifier
        if let item = menu.itemArray.first(where: { $0.representedObject as? String == own }) { menu.select(item) }
        menu.setAccessibilityLabel("Language")
        alert.accessoryView = menu
        alert.addButton(withTitle: "Analyse")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else {
            status = StatusNote(text: books.count == 1 ? "“\(book.displayTitle)” wasn't analysed: no language chosen"
                                                       : "\(books.count) books weren't analysed: no language chosen")
            return nil
        }
        return menu.selectedItem?.representedObject as? String
    }

    /// Mark as Complete, after asking: a book that already is an M4B isn't made again. Its
    /// details (and chapters, when wanted) are written into its own files, their audio copied
    /// as it is, and it counts as made. Create Audiobook is for encoding it again.
    func markCompleteAsking(_ ids: [UUID]) {
        let books = data.books.filter { ids.contains($0.id) && OriginalFiles.isAlreadyM4B($0) && originals(of: $0).canUpdate }
        guard !books.isEmpty else { return }
        let files = books.flatMap { originals(of: $0).files }.map { URL(fileURLWithPath: $0.path) }
        let alert = NSAlert()
        alert.messageText = books.count == 1 ? "Mark “\(books[0].displayTitle)” as complete?" : "Mark \(books.count) books as complete?"
        let listed = files.prefix(4).map { "• \($0.lastPathComponent)" } + (files.count > 4 ? ["and \(files.count - 4) more"] : [])
        alert.informativeText = "\(books.count == 1 ? "It is" : "They are") already M4B, so nothing is encoded again: the details and cover as they are now are written into \(books.count == 1 && files.count == 1 ? "its file" : "the files"), the audio copied as it is (the old \(files.count == 1 ? "file goes" : "files go") to the Trash).\n\n"
            + listed.joined(separator: "\n")
            + "\n\nTo encode \(books.count == 1 ? "it" : "them") again (another quality, one file per chapter), use Create Audiobook instead."
        alert.addButton(withTitle: "Write Details and Chapters")
        alert.addButton(withTitle: "Write Details Only")
        alert.addButton(withTitle: "Cancel")
        let readyIDs = books.map(\.id)
        Self.show(alert) { [weak self] response in
            guard let self else { return }
            switch response {
            case .alertFirstButtonReturn: AudiobookCreator.updateOriginals(self, books: readyIDs, chapters: true)
            case .alertSecondButtonReturn: AudiobookCreator.updateOriginals(self, books: readyIDs, chapters: false)
            default: break
            }
        }
    }

    /// Create Audiobook from the window and menus: a CD set with discs still to rip is made only
    /// when the person says so, so a book isn't made half-ripped by mistake. Waiting for the
    /// discs leaves out only those sets: the other books asked for are made.
    func createAudiobooksAsking(_ ids: [UUID]) {
        let unfinished = data.books.filter { ids.contains($0.id) && !$0.missingDiscs.isEmpty }
        guard !unfinished.isEmpty else { return createAudiobooks(ids) }
        let ready = ids.filter { id in !unfinished.contains { $0.id == id } }
        let alert = NSAlert()
        if unfinished.count == 1, let book = unfinished.first, let ripped = book.discsRippedText {
            alert.messageText = "“\(book.displayTitle)” is still missing discs"
            alert.informativeText = "\(ripped). An audiobook made now leaves them out."
        } else {
            alert.messageText = "\(unfinished.count) books are still missing discs"
            alert.informativeText = unfinished.map { "\($0.displayTitle): still to go \(CDRip.discList($0.missingDiscs))" }
                .joined(separator: "\n") + "\n\nAudiobooks made now leave those discs out."
        }
        if !ready.isEmpty {
            alert.informativeText += "\n\n" + (ready.count == 1 ? "The other book is made either way."
                                                : "The other \(ready.count) books are made either way.")
        }
        alert.addButton(withTitle: "Wait for the Discs")
        alert.addButton(withTitle: "Create Anyway")
        let answered: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            if response == .alertSecondButtonReturn {
                self?.createAudiobooks(ids)
            } else if response == .alertFirstButtonReturn, !ready.isEmpty {
                self?.createAudiobooks(ready)
            }
        }
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            alert.beginSheetModal(for: window, completionHandler: answered)
        } else {
            answered(alert.runModal())
        }
    }

    /// Remove from Library, after asking what happens to the files. A book's audio in the
    /// library goes to the Trash unless unticked; an audiobook that was made stays on disk
    /// unless ticked. Files go when the app quits, so Undo brings everything back until then.
    func removeBooksAsking(_ ids: Set<UUID>) {
        let books = data.books.filter { ids.contains($0.id) }
        guard !books.isEmpty else { return }
        let choices = removeChoices(for: ids)
        let alert = NSAlert()
        alert.messageText = Self.removeQuestion(titles: books.map(\.displayTitle))
        alert.informativeText = "Files go to the Trash when you quit SonusLibri. Until then, Undo brings \(books.count == 1 ? "the book" : "the books") back."
        var audio: NSButton?, audiobooks: NSButton?
        if choices.working > 0 {
            audio = NSButton(checkboxWithTitle: Self.trashAudioChoice(working: choices.working, of: books.count), target: nil, action: nil)
            audio?.state = .on
        }
        if choices.audiobooks > 0 {
            audiobooks = NSButton(checkboxWithTitle: Self.trashAudiobooksChoice(audiobooks: choices.audiobooks, of: books.count, alone: audio == nil),
                                  target: nil, action: nil)
            audiobooks?.state = .off
        }
        let ticks = [audio, audiobooks].compactMap { $0 }
        if !ticks.isEmpty {
            // Laid out by hand: an alert takes its accessory's frame as it is given.
            let gap: CGFloat = 6
            let sizes = ticks.map(\.fittingSize)
            let box = NSView(frame: NSRect(x: 0, y: 0, width: sizes.map(\.width).max() ?? 0,
                                           height: sizes.map(\.height).reduce(0, +) + gap * CGFloat(ticks.count - 1)))
            var top = box.frame.height
            for (tick, size) in zip(ticks, sizes) {
                top -= size.height
                tick.frame = NSRect(origin: NSPoint(x: 0, y: top), size: size)
                box.addSubview(tick)
                top -= gap
            }
            alert.accessoryView = box
        }
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        Self.show(alert) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            self?.removeBooks(ids, keepingAudio: audio?.state == .off, trashingAudiobooks: audiobooks?.state == .on)
        }
    }

    func askAboutSources(_ books: [Book], originals: [String]) {
        let alert = NSAlert()
        let one = books.count == 1
        alert.messageText = one ? "“\(books[0].displayTitle)” is made. Clear what it was made from?"
                                : "\(books.count) audiobooks are made. Clear what they were made from?"
        // Short, and no button explained (alerts.md › Anatomy, Buttons): what stays, what goes, where the added files are.
        var info = "\(one ? "The book stays" : "The books stay") in the library under Audiobooks. \(one ? "Its" : "Their") working audio in the library goes to the Trash when SonusLibri quits."
        if !originals.isEmpty {
            info += "\n\nYou added \(OriginalFiles.placesSummary(of: originals, home: NSHomeDirectory())). Those can go to the Trash now as well."
        }
        alert.informativeText = info
        alert.addButton(withTitle: "Clear Working Audio")
        if !originals.isEmpty {
            // The files the person added are theirs, outside the library: marked as the destructive choice.
            alert.addButton(withTitle: "Clear and Trash Added Files").hasDestructiveAction = true
        }
        alert.addButton(withTitle: "Keep Everything")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Do this every time (Settings → General)"
        Self.show(alert) { [weak self] response in
            guard let self else { return }
            let choice: SourceCleanup = switch response {
            case .alertFirstButtonReturn: .removeFromLibrary
            case .alertSecondButtonReturn where !originals.isEmpty: .removeAndTrashOriginals
            default: .keep
            }
            if alert.suppressionButton?.state == .on { AppSettings.shared.sourceCleanup = choice }
            switch choice {
            case .removeFromLibrary: clearSources(books, trashing: [])
            case .removeAndTrashOriginals: clearSources(books, trashing: originals)
            case .keep, .ask: break
            }
        }
    }

    /// Update Original Files, after asking: details and chapters, or details alone (each file
    /// keeping its own chapter marks). Says why when none of the books can be.
    func updateOriginalsAsking(_ ids: [UUID]) {
        let books = data.books.filter { ids.contains($0.id) }
        let ready = books.filter { originals(of: $0).canUpdate }
        let alert = NSAlert()
        guard !ready.isEmpty else {
            alert.messageText = books.count == 1 ? "The original files of “\(books[0].displayTitle)” can't be updated"
                                                 : "None of these books' original files can be updated"
            alert.informativeText = books.compactMap { book in originals(of: book).problem.map { books.count == 1 ? $0 : "\(book.displayTitle): \($0)" } }
                .joined(separator: "\n")
            Self.show(alert) { _ in }
            return
        }
        let files = ready.flatMap { originals(of: $0).files }.map { URL(fileURLWithPath: $0.path) }
        alert.messageText = ready.count == 1 ? "Update the original files of “\(ready[0].displayTitle)”?"
                                             : "Update the original files of \(ready.count) books?"
        let listed = files.prefix(4).map { "• \($0.lastPathComponent)" } + (files.count > 4 ? ["and \(files.count - 4) more"] : [])
        var info = "The files the book was added from get its details and cover as they are now. Their audio is copied as it is; "
            + "the old files go to the Trash.\n\n" + listed.joined(separator: "\n")
        let skipped = books.count - ready.count
        if skipped > 0 { info += "\n\n\(Format.counted(skipped, "book")) can't be: not added from MPEG-4 audio files that are still there." }
        alert.informativeText = info
        alert.addButton(withTitle: "Update Details and Chapters")
        alert.addButton(withTitle: "Update Details Only")
        alert.addButton(withTitle: "Cancel")
        let readyIDs = ready.map(\.id)
        Self.show(alert) { [weak self] response in
            guard let self else { return }
            switch response {
            case .alertFirstButtonReturn: AudiobookCreator.updateOriginals(self, books: readyIDs, chapters: true)
            case .alertSecondButtonReturn: AudiobookCreator.updateOriginals(self, books: readyIDs, chapters: false)
            default: break
            }
        }
    }

    /// Shows an alert over the window, or on its own when there is none.
    fileprivate static func show(_ alert: NSAlert, answered: @escaping (NSApplication.ModalResponse) -> Void) {
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            alert.beginSheetModal(for: window, completionHandler: answered)
        } else {
            answered(alert.runModal())
        }
    }

    /// Asks for audiobook files and sends them (see `sendFiles`).
    func chooseFilesToSend(to target: HomeServerTarget) {
        let panel = NSOpenPanel()
        panel.message = "Choose the audiobooks to send to \(target.name)."
        panel.prompt = "Send"
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [UTType(filenameExtension: "m4b") ?? .mpeg4Audio, .mpeg4Audio]
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        sendFiles(panel.urls, to: target)
    }
}
