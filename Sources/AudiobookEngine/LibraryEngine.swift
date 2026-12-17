import Foundation
import Observation
import AudiobookCore
/// A long-running task (adding files, ripping, creating, sending to a server), shown in the status display.
@Observable
package final class Activity {
    /// What kind of work it is, for its symbol and for what it rules out (no ejecting mid-rip).
    package enum Kind {
        case adding, ripping, creating, sending

        package var symbol: String {
            switch self {
            case .adding: return "arrow.down.circle"
            case .ripping: return "opticaldisc"
            case .creating: return "waveform"
            case .sending: return "arrow.up.circle"
            }
        }
    }

    package let kind: Kind
    package var title: String
    /// A disc rip that continues later when it is stopped by quitting.
    package var resumable = false
    package var step: String = ""
    package var fraction: Double?
    package var canceled = false { didSet { if canceled { stop.set() } } }
    /// The same request for work on other threads (the audio writers).
    package let stop = CancelFlag()
    /// When the work the bar and the time left are about began: the book being made, when
    /// several are made one after another.
    private(set) var started = Date()
    /// For a disc being ripped: the disc (its volume, which tells drives apart even when two
    /// are the same model), its table of contents' key, its number in its set and its book.
    var discURL: URL?
    package var discKey: String?
    package var disc: Int?
    package var bookID: UUID?
    /// The Mac it is done for, when one asked for it over the network: "Studio Mac".
    package var askedBy: String?
    package init(_ kind: Kind, title: String) {
        self.kind = kind
        self.title = title
    }

    /// The next of several books is begun: the bar and the time left are its own.
    package func begin(_ title: String) {
        self.title = title
        fraction = 0
        started = Date()
    }

    /// Seconds still to go, from the pace so far; nil until there is enough to tell.
    package func timeLeft(at now: Date = Date()) -> TimeInterval? {
        guard let f = fraction, f > 0.02, f < 1 else { return nil }
        let elapsed = now.timeIntervalSince(started)
        guard elapsed > 3 else { return nil }
        return elapsed * (1 - f) / f
    }

    /// "<1 min", "4 min", "1 h 05 min", for the status display.
    package func shortTimeLeft(at now: Date = Date()) -> String? {
        guard let left = timeLeft(at: now) else { return nil }
        return left < 30 ? "<1 min" : Format.playTime(seconds: left)
    }
}

@MainActor
@Observable
package final class LibraryEngine {
    /// The library the books are kept in (see Library). It is written by itself shortly after
    /// each change; there is nothing to save.
    package let library: Library
    /// Where added files and pictures wait until their book is written: the library's hidden
    /// staging folder.
    var stagingFolder: URL { library.staging }
    package var data = LibraryData() {
        didSet { if !applyingWrite { scheduleLibraryWrite() } }
    }
    package var selection = Set<UUID>()
    package var showInspector = false
    /// Hears books for chapter headings in the background: each ripped disc while the next one
    /// rips, and the books Find Chapters queues.
    @ObservationIgnored package lazy var chapterHearing = ChapterHearing(doc: self)
    /// Whether the services books are sent to are there.
    package let services = ServiceWatch()
    /// Whether there is a newer version of the program.
    package let updates = UpdateWatch()
    /// Adding files or making audiobooks; discs being ripped are in `rips`. Either one of these
    /// runs, or one or more rips (one per drive), never both.
    package var activity: Activity? {
        didSet { if activity == nil, oldValue != nil { activityEnded() } }
    }
    /// Discs being ripped, one per drive, in the order they started (#16).
    package var rips: [Activity] = [] {
        didSet {
            guard rips.count < oldValue.count else { return }
            if rips.isEmpty, activity == nil { activityEnded() } else { cdSession?.resume() }
        }
    }
    /// Plugins at work that say what they are doing, the longest at it first.
    package var pluginWork: [PluginWork] = []
    /// Everything running now.
    package var running: [Activity] { (activity.map { [$0] } ?? []) + rips }
    package var busy: Bool { activity != nil || !rips.isEmpty }
    /// The rip of a disc in a drive, if it is being ripped.
    package func rip(of cd: AudioCD) -> Activity? { rips.first { $0.discURL == cd.url } }
    func isRipping(into book: UUID) -> Bool { rips.contains { $0.bookID == book } }
    /// The disc numbers of a book being ripped now, so another drive takes the next one.
    package func reservedDiscs(of book: UUID?) -> Set<Int> {
        guard let book else { return [] }
        return Set(rips.filter { $0.bookID == book }.compactMap(\.disc))
    }
    /// Discs left half-ripped, without those ripping now (whose journals are kept as they go).
    package var waitingRips: [RipJournal] {
        let ripping = Set(rips.compactMap(\.discKey))
        return pausedRips.filter { !ripping.contains($0.discKey) }
    }
    package var alert: WindowAlert?
    package var requestedSheet: WindowSheet?
    /// The walk through the books waiting for review, while the Review sheet is up (also
    /// through a detour to Fetch Metadata or Choose Cover).
    package var review: ReviewSession?
    /// The book whose review another sheet was opened from: closing that sheet comes back to it.
    package var reviewReturn: UUID?
    package var requestRemove = false

    // MARK: Library window

    /// The book opened from the library (double-click) to its discs, chapters and files; nil
    /// shows the library.
    package var openBookID: UUID?
    /// Books selected in the library, for Create Audiobook and the side panel. The side panel
    /// shows the current book, so it becomes one of these at once: when the library view made it
    /// so afterwards, in a second change, the panel's top could stay on the earlier book.
    package var selectedBooks = Set<UUID>() {
        didSet {
            guard !selectedBooks.contains(data.book.id),
                  let i = data.books.firstIndex(where: { selectedBooks.contains($0.id) }) else { return }
            selectBook(i)
        }
    }
    /// The side panel with the selected book's details.
    package var showBookPanel = true
    /// What the library list is searched for (#13); empty shows every book.
    package var librarySearch = ""
    /// Set by Find (⌘F) to put the cursor in the search field.
    package var searchRequested = false
    /// How the library list is grouped, kept between runs.
    package var libraryGrouping = LibraryGrouping(rawValue: Platform.settings.string(forKey: "libraryGrouping") ?? "") ?? .authors {
        didSet { Platform.settings.set(libraryGrouping.rawValue, forKey: "libraryGrouping") }
    }
    /// Whether the library shows cards or rows, kept between runs: cards unless rows were chosen.
    package var libraryLayout = LibraryLayout(rawValue: Platform.settings.string(forKey: "libraryLayout") ?? "") ?? .grid {
        didSet { Platform.settings.set(libraryLayout.rawValue, forKey: "libraryLayout") }
    }
    /// The last thing finished, shown in the status display when nothing is running; its
    /// files are shown in the Finder when it is clicked.
    package var status: StatusNote?
    /// Books added, ripped or imported since the app started ("This Session").
    package var sessionBooks = Set<UUID>()
    /// Books waiting to be made into audiobooks after the one being made now.
    package var queuedAudiobooks: [UUID] = []
    /// CD importing: watches the drive and works out each disc as it goes in (see CDImportSession).
    @ObservationIgnored private var cdSession: CDImportSession?
    package var cdImport: CDImportSession {
        if let cdSession { return cdSession }
        let session = CDImportSession(doc: self)
        cdSession = session
        return session
    }
    /// What the front end keeps with this library (the Mac app's player), by type.
    @ObservationIgnored var attached: [ObjectIdentifier: AnyObject] = [:]
    /// This library's own front end; nil uses the program's (`sharedFrontEnd`).
    @ObservationIgnored package var frontEnd: (any FrontEnd)?
    /// The program's front end, installed once when it starts.
    package static var sharedFrontEnd: any FrontEnd = QuietFrontEnd()
    /// Where sounds, notifications and questions for the person go.
    package var front: any FrontEnd { frontEnd ?? Self.sharedFrontEnd }

    /// The thing of this type the front end keeps with the library, made the first time.
    package func attachment<Kept: AnyObject>(_ make: @autoclosure () -> Kept) -> Kept {
        if let kept = attached[ObjectIdentifier(Kept.self)] as? Kept { return kept }
        let kept = make()
        attached[ObjectIdentifier(Kept.self)] = kept
        return kept
    }

    private var undoStack: [LibraryData] = []
    private var redoStack: [LibraryData] = []
    /// Each book as last written to the library, to write only what changed.
    private var written: [UUID: Book] = [:]
    private var writtenState: LibraryState?
    /// Folders of books taken out of the library this session, trashed when it closes.
    private var removedFolders: [UUID: URL] = [:]
    /// The audio in the library that made books had before it was cleared, by book.
    package private(set) var clearedAudio: [UUID: [String]] = [:]
    /// When each book's audio was cleared, for `settleRemovals`.
    private var clearedAt: [UUID: Date] = [:]
    /// What those books listed in their folders: when the same book is added again its folder is
    /// taken, not trashed, and only the files nothing lists any more go.
    private var removedFiles: [UUID: [String]] = [:]
    /// When each removed book left, for `settleRemovals`.
    private var removedAt: [UUID: Date] = [:]
    /// Books taken out with their audio kept on disk: their folders stay when the app quits.
    package private(set) var audioKeptOnRemove: Set<UUID> = []
    /// Audiobooks to go to the Trash when the app quits, by the removed book they belong to.
    private var removedAudiobooks: [UUID: [String]] = [:]
    private var writeTask: Task<Void, Never>?
    /// Set when another copy of the app has the library open: this one only reads it, and
    /// writes nothing into it.
    package private(set) var lockHolder: LibraryLock?
    @ObservationIgnored private var lockRenewal: Task<Void, Never>?
    private var applyingWrite = false

    package var displayName: String { "Audiobook Library" }

    package var importedFolder: URL { library.stagedAudio }
    package var imagesFolder: URL { library.stagedPictures }

    /// The library's books, ready to work on. New files wait in the library's staging folder
    /// until their book is written (`writeLibrary`), which happens by itself after each change.
    package init(library: Library) {
        self.library = library
        library.moveEarlierStagingFolders()
        try? createSubfolders()
        let books = library.books().sorted {
            ($0.metadata.author.lowercased(), $0.displayTitle.lowercased()) < ($1.metadata.author.lowercased(), $1.displayTitle.lowercased())
        }
        let state = library.state()
        knownNames = library.readNames()
        applyingWrite = true
        if !books.isEmpty { data.books = books }
        data.importAudio = state.importAudio
        data.renameOptions = state.renameOptions
        data.discChoices = state.discChoices ?? [:]
        applyingWrite = false
        written = Dictionary(books.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        writtenState = state
        pausedRips = loadPausedRips()
        lockHolder = library.acquireLock()
        if let holder = lockHolder {
            alert = WindowAlert(title: "This library is open in another copy of SonusLibri",
                                 message: "It is open on \(holder.host). This window only shows it: changes made here aren't saved, "
                                     + "and discs can't be imported into it. Quit one copy to work in the other.")
        } else {
            lockRenewal = Task { [weak self] in
                while true {
                    // Stopped (the library closing): no renewal after the lock is let go.
                    do { try await Task.sleep(for: .seconds(LibraryLock.renewal)) } catch { return }
                    self?.library.renewLock()
                }
            }
        }
    }

    private func createSubfolders() throws {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: stagingFolder, withIntermediateDirectories: true)
        } catch { throw MessageError(message: "The library's working folder (.sonuslibri) couldn't be created.") }
        do { try fm.createDirectory(at: importedFolder, withIntermediateDirectories: true) } catch {
            throw MessageError(message: "The library's folder for added audio couldn't be created.")
        }
        do { try fm.createDirectory(at: imagesFolder, withIntermediateDirectories: true) } catch {
            throw MessageError(message: "The library's folder for pictures couldn't be created.")
        }
    }

    // MARK: Library

    /// Changes are written shortly after they are made, a few at a time.
    private func scheduleLibraryWrite() {
        writeTask?.cancel()
        writeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            self?.writeLibrary()
        }
    }

    /// Writes every changed book into its folder and forgets removed ones (their folders go to
    /// the Trash when the library closes, so Undo can bring them back until then). While audio
    /// is being built, writing waits, so no file moves under the work. Rips don't hold it up
    /// (two drives may leave no gap for hours): a disc being ripped is in the staging folder,
    /// which only takes files a book already lists, and its book's folder isn't renamed
    /// until its rips end.
    package func writeLibrary() {
        guard lockHolder == nil else { return }
        writeTask?.cancel()
        writeTask = nil
        if activity != nil {
            writeTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled else { return }
                self?.writeLibrary()
            }
            return
        }
        var books = data.books
        var problems: [String] = []
        var movedFiles: [UUID: String] = [:]
        var movedImages: [String: String] = [:]
        var movedFolders: [String: String] = [:]
        for i in books.indices {
            let book = books[i]
            guard book.isListed, written[book.id] != book else { continue }
            do {
                // The folder follows a change of author or title made here (a folder named by
                // hand isn't renamed just for being written), not while the book is being heard.
                let renamed = written[book.id].map { $0.metadata.title != book.metadata.title || $0.metadata.author != book.metadata.author } ?? false
                let saved = try library.write(book, stagedAudio: importedFolder, stagedImages: imagesFolder,
                                              rename: renamed && !chapterHearing.isHearing(book.id) && !isRipping(into: book.id))
                if let old = book.folderName, let new = saved.folderName, old != new { movedFolders[old] = new }
                for (old, new) in zip(book.chapters.flatMap(\.files), saved.chapters.flatMap(\.files)) where old.storedName != new.storedName {
                    movedFiles[old.id] = new.storedName
                }
                for (old, new) in zip(book.chapters.map(\.artName) + [book.coverArtName], saved.chapters.map(\.artName) + [saved.coverArtName])
                where old != new { if let old, let new { movedImages[old] = new } }
                books[i] = saved
                written[book.id] = saved
                removedFolders[book.id] = nil
                removedFiles[book.id] = nil
                removedAt[book.id] = nil
            } catch {
                problems.append("“\(book.displayTitle)”: \(error.localizedDescription)")
            }
        }
        let kept = Set(books.map(\.id))
        for (id, book) in written where !kept.contains(id) {
            if let folder = book.folderName.map({ URL(fileURLWithPath: $0, isDirectory: true) }) {
                // A folder a book still in the library has taken keeps that book's book.json.
                if !books.contains(where: { $0.folderName == folder.path }) { library.forget(folder: folder) }
                removedFolders[id] = folder
                removedFiles[id] = Library.listedPaths(of: book)
                if removedAt[id] == nil { removedAt[id] = Date() }
            }
            written[id] = nil
        }
        let state = LibraryState(importAudio: data.importAudio, renameOptions: data.renameOptions, discChoices: data.discChoices)
        if state != writtenState {
            do { try library.writeState(state); writtenState = state } catch { problems.append(error.localizedDescription) }
        }
        if books != data.books {
            applyingWrite = true
            data.books = books
            // Undo and Redo keep pointing at the files where they now are.
            if !movedFiles.isEmpty || !movedImages.isEmpty || !movedFolders.isEmpty {
                undoStack = undoStack.map { $0.relocated(files: movedFiles, images: movedImages, folders: movedFolders) }
                redoStack = redoStack.map { $0.relocated(files: movedFiles, images: movedImages, folders: movedFolders) }
            }
            applyingWrite = false
        }
        for (old, new) in movedFolders { relocatePausedRips(from: old, to: new) }
        if !problems.isEmpty {
            alert = WindowAlert(title: "Some books couldn't be saved in the library", message: problems.joined(separator: "\n"))
        }
    }

    /// Ends the session: writes what is left, trashes the folders of books taken out, and
    /// empties the staging folder of files no book uses.
    package func closeLibrary() {
        guard lockHolder == nil else { return }
        lockRenewal?.cancel()
        defer { library.releaseLock() }
        writeLibrary()
        let kept = Set(data.books.map(\.id))
        let listed = Set(data.books.flatMap(Library.listedPaths))
        for (id, folder) in removedFolders where !kept.contains(id) && !audioKeptOnRemove.contains(id) {
            // The folder goes, unless a book added since lives in it: then only what the
            // removed book alone listed.
            if data.books.contains(where: { $0.folderName == folder.path }) {
                library.trash(files: removedFiles[id] ?? [], notIn: listed)
            } else {
                library.trash(folder: folder)
            }
        }
        library.trash(files: audioToTrashAtQuit, notIn: listed)
        for path in audiobooksToTrashAtQuit { try? Trash.move(URL(fileURLWithPath: path)) }
        clearedAudio = [:]
        clearedAt = [:]
        audioKeptOnRemove = []
        removedAudiobooks = [:]
        removedFolders = [:]
        removedFiles = [:]
        removedAt = [:]
        let fm = FileManager.default
        let staged = Set(data.allChapters.flatMap(\.files).map(\.storedName).filter { !$0.hasPrefix("/") })
        for item in fm.subpaths(atPath: importedFolder.path) ?? [] where !staged.contains(item) {
            var isDir: ObjCBool = false
            let url = importedFolder.appendingPathComponent(item)
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue { try? fm.removeItem(at: url) }
        }
        let images = Set((data.allChapters.compactMap(\.artName) + data.books.compactMap(\.coverArtName)).filter { !$0.hasPrefix("/") })
        for item in (try? fm.contentsOfDirectory(atPath: imagesFolder.path)) ?? [] where !images.contains(item) {
            try? fm.removeItem(at: imagesFolder.appendingPathComponent(item))
        }
    }

    /// Where a new book's CDs are ripped: a free Author / Title folder in the library.
    func newCDBookFolder(title: String, author: String) -> String {
        var book = Book()
        book.metadata.title = title.trimmingCharacters(in: .whitespaces).isEmpty ? "Audio CD" : title
        book.metadata.author = author
        return library.newFolder(for: book).path
    }

    // MARK: Undo

    private func checkpoint() {
        undoStack.append(data)
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    /// Lets go of the audio of books removed at least `age` seconds ago and not brought back:
    /// for a program that runs on (the server), where waiting for its end would keep the audio
    /// for months. It is deleted, and the steps that would bring such a book back are forgotten.
    package func settleRemovals(olderThan age: TimeInterval, now: Date = Date()) {
        guard lockHolder == nil else { return }
        settleClearedAudio(olderThan: age, now: now)
        let kept = Set(data.books.map(\.id))
        let due = Set(removedAt.filter { !kept.contains($0.key) && now.timeIntervalSince($0.value) >= age }.keys)
        guard !due.isEmpty else { return }
        let listed = Set(data.books.flatMap(Library.listedPaths))
        let audiobooks = Set(audiobooksToTrashAtQuit)
        for id in due {
            removedAt[id] = nil
            let files = removedFiles.removeValue(forKey: id) ?? []
            for path in removedAudiobooks.removeValue(forKey: id) ?? [] where audiobooks.contains(path) {
                try? Trash.move(URL(fileURLWithPath: path))
            }
            guard let folder = removedFolders.removeValue(forKey: id), audioKeptOnRemove.remove(id) == nil else { continue }
            library.delete(removed: folder, files: files, keeping: listed)
        }
        func bringsBack(_ state: LibraryData) -> Bool { state.books.contains { due.contains($0.id) } }
        undoStack.removeAll(where: bringsBack)
        redoStack.removeAll(where: bringsBack)
    }

    /// The same for the working audio of made books that was cleared (`keepAsAudiobooks`):
    /// what no book lists again is deleted, and the steps that would list it again are forgotten.
    /// Audio Undo brought back stays noted, so a Redo that clears it again lets it go later.
    private func settleClearedAudio(olderThan age: TimeInterval, now: Date) {
        let due = clearedAt.filter { now.timeIntervalSince($0.value) >= age }.keys
        guard !due.isEmpty else { return }
        let listed = Set(data.books.flatMap(Library.listedPaths))
        var gone: Set<String> = []
        for id in due {
            let paths = clearedAudio[id] ?? []
            let going = paths.filter { !listed.contains($0) }
            library.delete(files: going, keeping: listed)
            gone.formUnion(going)
            let staying = paths.filter(listed.contains)
            clearedAudio[id] = staying.isEmpty ? nil : staying
            clearedAt[id] = staying.isEmpty ? nil : now
        }
        guard !gone.isEmpty else { return }
        func bringsBack(_ state: LibraryData) -> Bool { state.books.contains { Library.listedPaths(of: $0).contains(where: gone.contains) } }
        undoStack.removeAll(where: bringsBack)
        redoStack.removeAll(where: bringsBack)
    }

    package var canUndo: Bool { !undoStack.isEmpty }
    package var canRedo: Bool { !redoStack.isEmpty }

    package func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(data)
        data = previous
        selection.removeAll()
        showChangedBook()
    }

    package func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(data)
        data = next
        selection.removeAll()
        showChangedBook()
    }

    /// Undo and Redo bring back the book that was current then, the one the change was in: the
    /// library selects it, so the side panel and the selection show the same book.
    private func showChangedBook() {
        guard openBookID == nil, !selectedBooks.contains(data.book.id) else { return }
        selectedBooks = [data.book.id]
    }

    package func edit(_ change: (inout LibraryData) -> Void) {
        checkpoint()
        change(&data)
        // Books analysed earlier whose headings were never used wait for Review again.
        chapterHearing.showFound(data.books.filter(\.awaitsReview).map(\.id))
    }

    /// Keeps what was heard in a file with it and the other pieces of the same stored file, also
    /// in what Undo and Redo bring back, so undoing an edit doesn't make the file need hearing
    /// again. Not an edit of its own.
    package func keepHeard(_ heard: HeardInFile, likeFile id: UUID) {
        let stored = data.allChapters.lazy.flatMap(\.files).first { $0.id == id }?.storedName
        keepInFiles({ $0.id == id || (stored != nil && $0.storedName == stored) }) { $0.heard = heard }
    }

    /// Notes that a book's headings were turned down (or, with Find Chapters, are wanted again),
    /// also in what Undo and Redo bring back. Not an edit of its own.
    package func keepHeadingsSetAside(_ aside: Bool, inBook id: UUID) {
        func kept(_ data: LibraryData) -> LibraryData {
            var d = data
            if let i = d.books.firstIndex(where: { $0.id == id }) { d.books[i].headingsSetAside = aside ? true : nil }
            return d
        }
        guard data.books.first(where: { $0.id == id })?.headingsSetAside == true || aside else { return }
        data = kept(data)
        undoStack = undoStack.map(kept)
        redoStack = redoStack.map(kept)
    }

    /// Changes what preparing found for a book (its catalogue match, its chapter list), starting
    /// from what it has (`Book.prepared`), also in what Undo and Redo bring back: what the
    /// catalogues said isn't an edit of the person's. Not an edit of its own.
    package func keepPreparation(ofBook id: UUID, _ change: (inout BookPreparation) -> Void) {
        guard let book = data.books.first(where: { $0.id == id }) else { return }
        var found = book.prepared
        change(&found)
        guard found != book.preparation, book.preparation != nil || found != book.prepared else { return }
        func kept(_ data: LibraryData) -> LibraryData {
            var d = data
            if let i = d.books.firstIndex(where: { $0.id == id }) { d.books[i].preparation = found }
            return d
        }
        data = kept(data)
        undoStack = undoStack.map(kept)
        redoStack = redoStack.map(kept)
    }

    /// A picture was scaled down into a file of another kind (Check Library): the books point at
    /// the new file, also in what Undo and Redo bring back. Not an edit of its own.
    package func keepPictureMoved(from old: String, to new: String) {
        func moved(_ name: String?) -> String? { name.map { imageURL($0).path == old ? new : $0 } }
        func kept(_ data: LibraryData) -> LibraryData {
            var d = data
            for b in d.books.indices {
                d.books[b].coverArtName = moved(d.books[b].coverArtName)
                for c in d.books[b].chapters.indices { d.books[b].chapters[c].artName = moved(d.books[b].chapters[c].artName) }
            }
            return d
        }
        data = kept(data)
        undoStack = undoStack.map(kept)
        redoStack = redoStack.map(kept)
    }

    /// Keeps how loud stored files are (by stored name), also in what Undo and Redo bring back.
    /// Not an edit of its own.
    func keepLoudness(_ found: [String: Loudness]) {
        guard !found.isEmpty else { return }
        keepInFiles({ found[$0.storedName] != nil }) { $0.loudness = found[$0.storedName] }
    }

    /// Keeps whether stored files carry one voice twice (by stored name), also in what Undo and
    /// Redo bring back. Not an edit of its own.
    package func keepMonoContent(_ found: [String: Bool]) {
        guard !found.isEmpty else { return }
        keepInFiles({ found[$0.storedName] != nil }) { $0.monoContent = found[$0.storedName] }
    }

    /// Changes the files `picked` chooses, in the library and in the Undo and Redo states: facts
    /// found about the files themselves, which no undo should take back.
    private func keepInFiles(_ picked: (AudioFile) -> Bool, _ change: (inout AudioFile) -> Void) {
        func kept(_ data: LibraryData) -> LibraryData {
            var d = data
            for b in d.books.indices {
                for c in d.books[b].chapters.indices {
                    for f in d.books[b].chapters[c].files.indices where picked(d.books[b].chapters[c].files[f]) {
                        change(&d.books[b].chapters[c].files[f])
                    }
                }
            }
            return d
        }
        data = kept(data)
        undoStack = undoStack.map(kept)
        redoStack = redoStack.map(kept)
    }

    // MARK: Paths

    package func audioURL(_ file: AudioFile) -> URL { Self.audioURL(file.storedName, in: importedFolder) }

    /// Files waiting in the staging Imported folder are found by their place in it; files in a
    /// book's folder in the library by their full path.
    package nonisolated static func audioURL(_ storedName: String, in imported: URL) -> URL {
        storedName.hasPrefix("/") ? URL(fileURLWithPath: storedName) : imported.appendingPathComponent(storedName)
    }
    /// Pictures waiting in the staging Images folder by name; pictures in a book's folder by
    /// their full path.
    package func imageURL(_ name: String) -> URL {
        name.hasPrefix("/") ? URL(fileURLWithPath: name) : imagesFolder.appendingPathComponent(name)
    }


    package func reserveImportedURL(named name: String) -> URL { Library.unique(in: importedFolder, preferred: name) }

    /// A free name inside a folder of the Imported folder (like "Book/CD 2"), made if needed.
    package func reserveImportedURL(named name: String, in subfolder: String) throws -> URL {
        let folder = Self.audioURL(subfolder, in: importedFolder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return Library.unique(in: folder, preferred: name)
    }

    // MARK: Artwork

    /// Keeps a picture (a cover, a chapter picture) for the book, no larger than Settings allows
    /// (see PictureSize). Returns its name in the staging Images folder.
    func storeImage(_ data: Data) -> String? {
        guard let picture = PictureSize.prepared(data, longestSide: AppSettings.shared.largestPicture) else { return nil }
        let url = Library.unique(in: imagesFolder, preferred: "\(UUID().uuidString).\(picture.fileExtension)")
        do { try picture.data.write(to: url) } catch { return nil }
        return url.lastPathComponent
    }

    package func setCoverArt(_ imageData: Data?) {
        let name = imageData.flatMap { storeImage($0) }
        edit { $0.coverArtName = name }
    }

    /// Takes what Find Book Info found, in one step that one Undo takes back: the cover, the
    /// details, the chapters (cut at the catalogue's times, or only their names), and which
    /// catalogue each came from. Nothing changes, and no Undo step is added, when all of it is
    /// what the book has already.
    package func useFoundDetails(cover: Data?, metadata: Metadata, chapters: (marks: [SourceChapter], namesOnly: Bool)?,
                         sources: [BookField: String]) {
        var next = data
        var sources = sources
        if let cover {
            if let name = storeImage(cover) { next.coverArtName = name } else { sources[.cover] = nil }
        }
        next.metadata = metadata
        if let chapters { Self.useMarks(chapters.marks, namesOnly: chapters.namesOnly, in: &next) }
        next.recordSources(sources)
        guard next.books != data.books else { return }
        edit { $0 = next }
        if chapters != nil { selection = [] }
    }

    package func setChapterArt(_ chapterID: UUID, _ imageData: Data?) {
        let name = imageData.flatMap { storeImage($0) }
        edit { d in
            if let i = d.chapters.firstIndex(where: { $0.id == chapterID }) { d.chapters[i].artName = name }
        }
    }

    // MARK: Adding audio

    /// Where added files go.
    package enum AddTarget: Equatable {
        /// The selected book, unless the files clearly hold several books (several book
        /// folders, playlists or album tags); each of those then becomes a book of its own.
        case automatic
        case book(UUID)
        /// Each book found becomes a new book (the selected one is filled first when empty).
        case newBooks
    }

    /// Files added while something else runs (a rip, an audiobook being created), added when it is done (RB-4).
    package struct QueuedAdd {
        package var urls: [URL]
        var insertIndex: Int?
        package var target: AddTarget
    }
    package private(set) var queuedAdds: [QueuedAdd] = []
    /// The queue is paused: what runs now finishes (a batch of books stops after the book being
    /// made), and nothing waiting starts until it is resumed.
    package private(set) var queuePaused = false
    /// The books of the batch being made that are still to come out of it, the one being made
    /// first. One taken out of here is skipped when its turn comes.
    package var creatingBooks: [UUID] = []
    /// The detail side of the window shows the queue instead of the library.
    package var showsQueue = false
    /// Names of authors and readers seen written properly, from the library's `names.json`.
    private(set) var knownNames = KnownNames()
    /// Books whose heard names the catalogues are being asked about now.
    package var namesBeingChecked = Set<UUID>()
    /// Books whose chapter list the catalogues are being asked for now.
    var chaptersBeingLooked = Set<UUID>()
    /// What Find Book Info searches for when it is opened to check details heard by listening.
    package var findInfoQuery: String?

    package func setQueuePaused(_ paused: Bool) {
        queuePaused = paused
        guard !paused else { return }
        chapterHearing.resume()
        if !busy { activityEnded() }
    }

    /// Takes everything that waits out of the queue. What runs now goes on; Stop ends that.
    package func clearQueue() {
        queuedAudiobooks = []
        creatingBooks = Array(creatingBooks.prefix(1))
        queuedAdds = []
        for book in chapterHearing.waitingBooks { chapterHearing.stop(book) }
    }

    package func removeQueuedAdd(at index: Int) {
        if queuedAdds.indices.contains(index) { queuedAdds.remove(at: index) }
    }

    /// The books waiting to be made: the rest of the batch being made, then those queued since.
    package var booksWaitingToBeCreated: [UUID] { Array(creatingBooks.dropFirst()) + queuedAudiobooks }

    /// Nothing runs and nothing waits.
    package var queueIsEmpty: Bool {
        !busy && booksWaitingToBeCreated.isEmpty && queuedAdds.isEmpty && pausedRips.isEmpty
            && chapterHearing.current == nil && chapterHearing.waitingBooks.isEmpty && chapterHearing.toReview.isEmpty
    }

    /// The app is quitting: work that waits (files, books, the next disc) isn't started, and a
    /// disc being ripped stops where it is, to continue when it goes back in.
    package var quitting = false
    /// Discs whose rip was cut short, to continue when they go back in (RipJournal).
    package var pausedRips: [RipJournal] = []

    /// After a rip, an audiobook or an addition: files added meanwhile come in, then books waiting
    /// to be made are made, then a disc of a set waiting in the drive is ripped.
    private func activityEnded() {
        Task { [weak self] in
            guard let self, !self.busy, !self.quitting, !self.queuePaused else { return }
            if !self.queuedAdds.isEmpty {
                let next = self.queuedAdds.removeFirst()
                self.addFiles(next.urls, at: next.insertIndex, into: next.target)
            } else if !self.queuedAudiobooks.isEmpty {
                self.startQueuedAudiobooks()
            } else {
                self.cdSession?.resume()
            }
        }
    }

    /// What `audioFiles(in:)` found: the audio files with the folder or playlist each came from
    /// (which tells books apart), how many identical copies were left out, and the names in the
    /// folders read (for `EarlierRip.find`).
    package struct FoundAudio: Sendable {
        package var files: [(source: String?, url: URL)] = []
        package var copies = 0
        package var listings: [String: [String]] = [:]
        package var stopped = false
    }

    /// The audio files among the files and folders given, leaving out identical copies of a
    /// file in the same folder. Reads folders, so it runs off the main thread; `progress` hears
    /// the number found so far after each folder, and stops the look by answering false.
    package nonisolated static func audioFiles(in urls: [URL], progress: ((Int) -> Bool)? = nil) -> FoundAudio {
        var found = FoundAudio()
        var sources: [(source: String?, url: URL)] = []
        for url in urls where !found.stopped {
            let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            let isPlaylist = BookGrouping.playlistExtensions.contains(url.pathExtension.lowercased())
            let before = sources.count
            let scan = AudioProbe.scan([url], progress: progress.map { report in { report(before + $0) } })
            for file in scan.audio {
                let source = isFolder ? BookGrouping.source(of: file.path, droppedFolder: url.path) : (isPlaylist ? url.path : nil)
                sources.append((source, file))
            }
            found.listings.merge(scan.listings) { _, new in new }
            found.stopped = scan.stopped
        }
        let kept = Set(BookGrouping.withoutCopies(sources.map(\.url)).kept)
        found.files = sources.filter { kept.contains($0.url) }
        found.copies = sources.count - found.files.count
        return found
    }

    package func addFiles(_ urls: [URL], at insertIndex: Int? = nil, into target: AddTarget = .automatic) {
        guard !urls.isEmpty else { return }
        // Busy ripping or creating: the files wait their turn (the status display counts them).
        if busy {
            queuedAdds.append(QueuedAdd(urls: urls, insertIndex: insertIndex, target: target))
            return
        }
        let activity = Activity(.adding, title: "Adding File(s)")
        activity.step = "Looking for audio files…"
        self.activity = activity
        let rules = AppSettings.shared.addingRules
        let useTags = AppSettings.shared.fillFromFileTags
        let stop = activity.stop
        Task {
            // A big folder on a network share takes a while to look through: the count shows
            // the look is getting somewhere, and Cancel stops it.
            let found = await Task.detached {
                Self.audioFiles(in: urls) { count in
                    Task { @MainActor [weak self] in
                        guard let self, let activity = self.activity, activity.stop === stop, !activity.canceled else { return }
                        activity.step = "Looking for audio files… \(count) found"
                    }
                    return !stop.isSet
                }
            }.value
            guard !activity.canceled else {
                self.activity = nil
                return
            }
            let sources = found.files, copies = found.copies
            guard !sources.isEmpty else {
                let what = urls.count == 1 ? "“\(urls[0].lastPathComponent)”" : "the \(urls.count) items added"
                self.activity = nil
                status = StatusNote(text: "No audio files in \(what)")
                return
            }
            // Earlier CD rips among them, by their cue sheets and logs (#18).
            let rips = await Task.detached { EarlierRip.find(among: sources.map(\.url), listings: found.listings) }.value
            var ripOf: [String: (rip: Int, file: Int)] = [:]
            for (r, rip) in rips.enumerated() {
                for (f, url) in rip.files.enumerated() { ripOf[url.standardizedFileURL.path] = (r, f) }
            }
            var ripFiles = rips.map { [(stored: URL, file: AudioFile)?](repeating: nil, count: $0.files.count) }
            var added: [AddedFile] = []
            var errors: [String] = []
            for (i, item) in sources.enumerated() {
                let url = item.url
                if activity.canceled { break }
                activity.step = "Adding \"\(url.lastPathComponent)\"…"
                activity.fraction = Double(i) / Double(sources.count)
                do {
                    var probed = try await AudioProbe.probe(url)
                    var fileRules = rules
                    let place = ripOf[url.standardizedFileURL.path]
                    if let place, let cue = rips[place.rip].cue {
                        // A disc ripped as one file is cut at its tracks; the sheet names the book
                        // when the files' tags don't.
                        if rips[place.rip].isOneFile {
                            probed.chapters = cue.marks(inFile: place.file)
                            fileRules.splitAtFileChapters = true
                        }
                        if probed.tags.album == nil, let title = cue.title {
                            let book = BookGrouping.withoutDisc(title)
                            probed.tags.album = book.isEmpty ? title : book
                        }
                        if probed.tags.artist == nil, let performer = cue.performer { probed.tags.artist = performer }
                        if probed.tags.year == nil { probed.tags.year = cue.year }
                    }
                    let dest = reserveImportedURL(named: url.lastPathComponent)
                    #if canImport(Darwin)
                    let accessing = url.startAccessingSecurityScopedResource()
                    defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                    #endif
                    try await Task.detached { try FileManager.default.copyItem(at: url, to: dest) }.value
                    let chapters = await AudioProbe.libraryChapters(of: url, probed: probed, stored: dest, storedName: dest.lastPathComponent,
                                                                     originalPath: url.path, rules: fileRules)
                    if let place, let file = chapters.first?.files.first {
                        var whole = file
                        whole.clipStart = nil
                        whole.duration = probed.duration
                        ripFiles[place.rip][place.file] = (dest, whole)
                    }
                    // Album and artist tell books apart even when tags don't fill in details.
                    added.append(AddedFile(source: item.source, chapters: chapters, cover: probed.artwork,
                                           tags: useTags ? probed.tags : BookTags(album: probed.tags.album, artist: probed.tags.artist)))
                } catch {
                    errors.append(error.localizedDescription)
                }
            }
            // Each earlier rip whose files all came in is a disc: its key on its files, and its
            // length and checks for the book.
            var discs: [String: AddedDisc] = [:]
            var tocs: [String: DiscTOC] = [:]
            var notes: [String] = []
            for (r, rip) in rips.enumerated() where !activity.canceled {
                let files = ripFiles[r].compactMap { $0 }
                guard files.count == rip.files.count, let toc = rip.toc(fileSeconds: files.map(\.file.duration)) else { continue }
                let label = rips.count == 1 ? "the rip" : "\(rip.files[0].deletingLastPathComponent().lastPathComponent)"
                activity.fraction = Double(r) / Double(rips.count)
                let result = await checkEarlierRip(rip, toc: toc, stored: files.map(\.stored), files: files.map(\.file),
                                                   activity: activity, label: label)
                discs[toc.key] = result.disc
                tocs[toc.key] = toc
                notes += result.notes
                let stored = Set(files.map(\.stored.lastPathComponent))
                for a in added.indices {
                    for c in added[a].chapters.indices {
                        for f in added[a].chapters[c].files.indices where stored.contains(added[a].chapters[c].files[f].storedName) {
                            added[a].chapters[c].files[f].discKey = toc.key
                        }
                    }
                }
            }
            var books = BookGrouping.group(added)
            // A book that nothing names yet is looked up by its first disc, as an inserted CD is.
            if useTags, !activity.canceled {
                let providers = Plugins.registry.enabled((any DiscInfoProvider).self)
                for b in books.indices where books[b].tags.album == nil && !providers.isEmpty {
                    guard let key = books[b].chapters.lazy.flatMap(\.files).compactMap(\.discKey).first, let toc = tocs[key] else { continue }
                    activity.step = "Looking up the disc…"
                    guard let match = await DiscLookup.lookup(toc, providers: providers).matches.first else { continue }
                    if !match.bookTitle.isEmpty { books[b].tags.album = match.bookTitle }
                    if books[b].tags.artist == nil, !match.artist.isEmpty { books[b].tags.artist = match.artist }
                    if books[b].tags.year == nil { books[b].tags.year = match.year }
                }
            }
            if discs.count > 1 {
                let good = discs.values.filter { $0.check?.level == .good }.count
                notes = ["\(discs.count) CD rips, \(good) without problems"]
            }
            let touched = finishAdding(books, at: insertIndex, into: target, useTags: useTags, errors: errors, copies: copies, discs: discs, notes: notes)
            if AppSettings.shared.prepareAddedBooks { prepareAdded(touched) }
        }
    }

    func finishAdding(_ chapters: [Chapter], at insertIndex: Int?, cover: Data?, tags: BookTags = BookTags(),
                      errors: [String]) {
        finishAdding([AddedBook(chapters: chapters, cover: cover, tags: tags)], at: insertIndex, into: .automatic,
                     useTags: true, errors: errors)
    }

    /// Returns the books the files went into.
    @discardableResult
    func finishAdding(_ found: [AddedBook], at insertIndex: Int?, into target: AddTarget, useTags: Bool, errors: [String], copies: Int = 0,
                      discs: [String: AddedDisc] = [:], notes: [String] = []) -> [UUID] {
        var booksAdded: [UUID] = []
        let groups = found.filter { !$0.chapters.isEmpty }
        if !groups.isEmpty {
            // The first files open the book's details in the side panel.
            let wasEmpty = data.allChapters.isEmpty
            defer { if wasEmpty { showBookPanel = true } }
            let separate: Bool
            switch target {
            case .book: separate = false
            case .automatic: separate = groups.count > 1
            case .newBooks: separate = true
            }
            // Which book each group fills (nil makes a new one) and where its chapters go.
            var plan: [(book: UUID?, group: AddedBook, at: Int?)] = []
            if separate {
                for (i, g) in groups.enumerated() {
                    plan.append((i == 0 && data.book.chapters.isEmpty ? data.book.id : nil, g, nil))
                }
            } else {
                var merged = AddedBook(name: groups[0].name)
                for g in groups {
                    merged.chapters += g.chapters
                    if merged.cover == nil { merged.cover = g.cover }
                    if merged.tags.isEmpty { merged.tags = g.tags }
                }
                var id = data.book.id
                if case .book(let wanted) = target, data.bookIndex(of: wanted) != nil { id = wanted }
                plan.append((id, merged, insertIndex))
            }
            let covers: [String?] = plan.map { p in
                let hasCover = p.book.flatMap { data.bookIndex(of: $0) }.flatMap { data.books[$0].coverArtName } != nil
                return hasCover ? nil : p.group.cover.flatMap { storeImage($0) }
            }
            let options = data.audiobookOptions
            var touched: [UUID] = []
            edit { d in
                for (n, p) in plan.enumerated() {
                    let index: Int
                    if let id = p.book, let i = d.bookIndex(of: id) {
                        index = i
                    } else {
                        d.books.append(Book(audiobookOptions: options))
                        index = d.books.count - 1
                    }
                    touched.append(d.books[index].id)
                    let at = min(p.at ?? d.books[index].chapters.count, d.books[index].chapters.count)
                    d.books[index].chapters.insert(contentsOf: Self.numberingDiscs(p.group.chapters, discs: discs, in: &d.books[index]), at: at)
                    if let cover = covers[n] { d.books[index].coverArtName = cover }
                    if useTags { d.books[index].metadata.fillEmpty(from: p.group.tags) }
                    // A new book from a folder is named after it until its details are found.
                    if p.book == nil, d.books[index].metadata.title.isEmpty, let name = p.group.name {
                        d.books[index].metadata.title = name
                    }
                    if n == 0 { d.currentBook = index }
                }
            }
            selection = Set(plan[0].group.chapters.map(\.id))
            sessionBooks.formUnion(touched)
            booksAdded = touched
            if openBookID == nil { selectedBooks = Set(touched) }
            let names = touched.compactMap { id in data.books.first { $0.id == id }?.displayTitle }
            let added = names.count == 1 ? "Added “\(names[0])”" : "Added \(names.count) books"
            let left = copies == 1 ? " · left out 1 identical copy of a file" : " · left out \(copies) identical copies of files"
            status = StatusNote(text: ([copies > 0 ? added + left : added] + notes).joined(separator: " · "))
            front.play(sound: AppSettings.shared.addedSound)
        }
        activity = nil
        if !errors.isEmpty {
            alert = WindowAlert(title: "Some files couldn't be added", message: errors.joined(separator: "\n"))
        }
        return booksAdded
    }

    /// Added chapters with the discs of earlier rips numbered in the book (#18): each disc's
    /// files get its number, and the book its length and checks, as a ripped disc's do.
    private static func numberingDiscs(_ chapters: [Chapter], discs: [String: AddedDisc], in book: inout Book) -> [Chapter] {
        guard !discs.isEmpty else { return chapters }
        var keys: [String] = []
        for key in chapters.flatMap(\.files).compactMap(\.discKey) where discs[key] != nil && !keys.contains(key) { keys.append(key) }
        guard !keys.isEmpty else { return chapters }
        let numbers = AddedDisc.numbers(for: keys, discs: discs, taken: book.importedDiscs)
        var numbered = chapters
        for c in numbered.indices {
            for f in numbered[c].files.indices {
                if let key = numbered[c].files[f].discKey, let n = numbers[key] { numbered[c].files[f].disc = n }
            }
        }
        var lengths = book.discLengths ?? [:], checks = book.discChecks ?? [:]
        for key in keys {
            guard let disc = discs[key], let n = numbers[key] else { continue }
            lengths[String(n)] = disc.length
            if let check = disc.check { checks[String(n)] = check }
            book.discsImported = max(book.discsImported ?? 0, n)
            if let count = disc.count, count >= n { book.discCount = max(book.discCount ?? 0, count) }
        }
        book.discLengths = lengths
        book.discChecks = checks.isEmpty ? nil : checks
        return numbered
    }

    /// Cuts the book at these chapter marks and notes where they came from, in one step that
    /// one Undo takes back.
    package func applyChapterMarks(_ marks: [SourceChapter], source: String) {
        edit { d in
            Self.useMarks(marks, namesOnly: false, in: &d)
            d.recordSources([.chapters: source])
        }
        selection = []
    }

    /// Chapter marks on the current book: renaming its chapters in order when only names are
    /// wanted, otherwise splitting the book at the marks' times.
    private static func useMarks(_ marks: [SourceChapter], namesOnly: Bool, in d: inout LibraryData) {
        if namesOnly {
            for i in d.chapters.indices where i < marks.count { d.chapters[i].name = marks[i].title }
        } else {
            d.chapters = Chapter.rechapter(d.chapters, marks: marks)
        }
    }

    /// Adds the audio an audio source plugin brings (the Music app's selection, …).
    package func addAudio(from source: any AudioSource) {
        Task {
            do {
                let urls = try await atWork(source) { try await source.audioFiles() }
                if urls.isEmpty {
                    alert = WindowAlert(title: "\(source.name): nothing to add",
                                         message: source.id == "music-selection"
                                             ? "Select some downloaded tracks in Music, then try again." : "")
                } else {
                    addFiles(urls)
                }
            } catch is CancellationError {
                status = StatusNote(text: "\(source.menuTitle) stopped")
            } catch {
                alert = WindowAlert(title: "\(source.name) can't be added.", message: error.localizedDescription)
            }
        }
    }

    /// The book a book tool works on: the open book, else the one selected.
    package var toolBook: Book? {
        (openBookID ?? (selectedBooks.count == 1 ? selectedBooks.first : nil))
            .flatMap { data.bookIndex(of: $0) }.map { data.books[$0] }
    }

    /// The books an action on books works on (Find Chapters, Create Audiobook): `ids` when given
    /// (a context menu's rows), else the open book, else those selected; only the ones with
    /// audio, in library order.
    package func booksWithAudio(_ ids: Set<UUID>? = nil) -> [UUID] {
        let wanted = ids ?? openBookID.map { [$0] } ?? selectedBooks
        return data.books.filter { wanted.contains($0.id) && !$0.chapters.isEmpty }.map(\.id)
    }

    package var booksForChapters: [UUID] { booksWithAudio() }

    /// Only with a speech recogniser on: without one nothing that listens is offered.
    package var canFindChapters: Bool { ChapterListener.isOffered && !booksForChapters.isEmpty }

    /// Find Chapters by Listening: the books are heard in the background, one after another, beside
    /// rips and audiobooks being made. The status display and the queue show how far they are
    /// and what is heard; when a book is done it waits for Review (the Find Chapters
    /// button shows it) to be looked at and used. Books already waiting there are shown at once.
    package func findChaptersByListening() {
        let ids = booksForChapters
        guard ChapterListener.isOffered, !ids.isEmpty else { return }
        let hearing = chapterHearing
        if ids.allSatisfy(hearing.toReview.contains) {
            openReview(at: ids.first)
        } else {
            listenForChapters(in: ids.filter { !hearing.toReview.contains($0) })
        }
    }

    /// Queues books to be heard for chapters. The Mac's speech recognition must be told the
    /// language, so a book without one isn't heard in the wrong language: its language is first
    /// told from its sound, among the languages whose speech model is on this Mac, and kept as
    /// the book's language; when none fits, the person is asked.
    package func listenForChapters(in ids: [UUID]) {
        guard ChapterListener.isOffered else { return }
        let unknown = Self.needsLanguage(data.books.filter { ids.contains($0.id) }, guessed: [:])
        chapterHearing.findChapters(inBooks: ids.filter { !unknown.contains($0) })
        guard !unknown.isEmpty else { return }
        Task { chapterHearing.findChapters(inBooks: await settleLanguages(of: unknown)) }
    }


    /// Uses the headings heard in each of these books as its chapter marks (Review), and
    /// fills the details still empty in `details` from what the reader said at the start, all in
    /// one step that Undo takes back. Returns how many books got chapters.
    @discardableResult
    package func useHeardChapters(in ids: [UUID], details: [UUID] = [], spokenTitles: Bool = true) -> Int {
        var changed = 0
        edit { d in
            for id in details {
                guard let i = d.bookIndex(of: id), let opening = ChapterSpotter.opening(inBook: d.books[i].chapters),
                      let fill = opening.filling(d.books[i].metadata) else { continue }
                d.books[i].metadata.fill(from: opening)
                // Where they came from, as Find Book Info notes a catalogue.
                var sources: [BookField: String] = [:]
                if fill.title != nil { sources[.title] = ChapterState.listeningSource }
                if !fill.authors.isEmpty { sources[.author] = ChapterState.listeningSource }
                if !fill.narrators.isEmpty { sources[.narrator] = ChapterState.listeningSource }
                d.books[i].recordSources(sources)
            }
            for id in ids {
                guard let i = d.bookIndex(of: id), useHeadings(in: &d.books[i], spokenTitles: spokenTitles) else { continue }
                changed += 1
            }
        }
        return changed
    }

    /// Cuts a book at the headings heard in it (without those left out, with the names typed
    /// over those heard), and notes that its chapters were found by analysing. False when no
    /// heading is left to use.
    func useHeadings(in book: inout Book, spokenTitles: Bool) -> Bool {
        guard let heard = ChapterSpotter.heardInBook(book.chapters) else { return false }
        let headings = chapterHearing.edits[book.id]?.applied(to: heard.headings) ?? heard.headings
        guard !headings.isEmpty else { return false }
        // The opening is kept with the first file; cutting the book mustn't lose it.
        let marks = ChapterSpotter.marks(headings, bookLength: book.duration,
                                         spokenTitles: spokenTitles && ChapterSpotter.hasSpokenTitles(heard.headings))
        book.chapters = Chapter.rechapter(book.chapters, marks: marks)
        book.recordSources([.chapters: ChapterState.listeningSource])
        return true
    }

    /// How a catalogue's chapter list is used on a book.
    package enum ListUse {
        /// Its names on the chapters heard, where the reader says each heading.
        case onHeard
        /// Its names on the chapters the book has.
        case onOwn
        /// The book cut at its times.
        case cut
    }

    /// Uses a catalogue's chapter list on a book in the way given, and notes where its chapters
    /// are from. A way that needs as many chapters as the list has falls back to cutting the
    /// book at the list's times when there aren't.
    package func use(_ list: CatalogueChapterList, _ way: ListUse, in book: inout Book) {
        let length = book.duration
        let heard = ChapterSpotter.heardInBook(book.chapters).map {
            ChapterSpotter.marks(chapterHearing.edits[book.id]?.applied(to: $0.headings) ?? $0.headings, bookLength: length)
        } ?? []
        if way == .onHeard, heard.count == list.marks.count {
            // Where the reader says each heading is, with the catalogue's names for them.
            let marks = zip(heard, list.marks).map { SourceChapter(title: $1.title, start: $0.start, duration: $0.duration) }
            book.chapters = Chapter.rechapter(book.chapters, marks: marks)
        } else if way == .onOwn, book.chapters.count == list.marks.count {
            for c in book.chapters.indices { book.chapters[c].name = list.marks[c].title }
        } else {
            book.chapters = Chapter.rechapter(book.chapters, marks: list.marks)
        }
        book.recordSources([.chapters: list.source])
    }

    // MARK: Names heard, put right

    /// Keeps the authors and readers of catalogue results in the library's `names.json`.
    package func rememberNames(in results: [BookResult]) {
        var names = knownNames
        let changed = names.remember(authors: results.flatMap { NameMatcher.people(in: $0.author) },
                                     narrators: results.flatMap { NameMatcher.people(in: $0.narrator ?? "") })
        guard changed else { return }
        knownNames = names
        do { try library.writeNames(names) } catch { NSLog("Couldn't write names.json: %@", error.localizedDescription) }
    }

    /// Changes what was heard at the start of a book (kept with its first file).
    private func setOpening(ofBook id: UUID, _ change: (inout HeardOpening) -> Void) {
        guard let book = data.books.first(where: { $0.id == id }), let file = book.chapters.first?.files.first,
              var heard = file.heard, var opening = heard.opening else { return }
        change(&opening)
        guard opening != heard.opening else { return }
        heard.opening = opening
        keepHeard(heard, likeFile: file.id)
    }

    /// Looks up the book whose start was heard, and puts the names heard right as far as they
    /// can be: at once from the names of the library's other books and those seen in the
    /// catalogues before; then, when Settings → Book Info allows, from the catalogues, searched
    /// for the title heard with the author's first name, then for the author (BookSuggestion).
    /// The book they give waits to be used ("Probably …" in the book's details), and its
    /// authors' and readers' spelling is taken where alike in sound. What was heard is kept
    /// beside the spelling, and nothing is filled in by this.
    package func checkHeardNames(inBook id: UUID) {
        guard let book = data.books.first(where: { $0.id == id }), let opening = detectedOpening(of: book),
              opening.namesChecked != true || book.prepared.lookedUp != true, !namesBeingChecked.contains(id),
              !opening.authors.isEmpty || !opening.narrators.isEmpty else { return }
        let others = data.books.filter { $0.id != id }
        let authors = knownNames.authors + others.flatMap { NameMatcher.people(in: $0.metadata.author) }
        let narrators = knownNames.narrators + others.flatMap { NameMatcher.people(in: $0.metadata.narratedBy) }
        let heardAuthors = opening.authorsAsHeard, heardNarrators = opening.narratorsAsHeard
        let spellNames = opening.namesChecked != true
        if spellNames {
            setOpening(ofBook: id) { opening in
                opening.spell(authors: heardAuthors.map { NameMatcher.misspelt($0, among: authors) ?? $0 },
                              narrators: heardNarrators.map { NameMatcher.misspelt($0, among: narrators + authors) ?? $0 },
                              from: "names seen before")
            }
        }
        let title = opening.title ?? book.metadata.title
        let catalogues = AppSettings.shared.searchedCatalogues
        guard AppSettings.shared.checkHeardNames, !title.trimmingCharacters(in: .whitespaces).isEmpty, !catalogues.isEmpty else { return }
        // Names as heard and as spelled from names known: either may be the catalogue's.
        let spelled = data.books.first(where: { $0.id == id }).flatMap { ChapterSpotter.opening(inBook: $0.chapters) } ?? opening
        let anyAuthors = Array(Set(heardAuthors + spelled.authors)), anyNarrators = Array(Set(heardNarrators + spelled.narrators))
        namesBeingChecked.insert(id)
        Task {
            // Declared first, so it runs last: the lookup is over when the review is settled.
            defer { settleReview(ofBook: id) }
            defer { namesBeingChecked.remove(id) }
            var all: [BookResult] = []
            var problems: [String] = []
            var match: BookResult?
            for (n, query) in BookSuggestion.queries(title: title, authors: heardAuthors).enumerated() {
                let found = await BookLookup.search(query, in: catalogues)
                all += found.results
                problems += found.problems
                match = BookSuggestion.best(title: title, authors: anyAuthors, narrators: anyNarrators, among: found.results,
                                            least: n == 0 ? BookSuggestion.closeTitle : BookSuggestion.closeTitleByAuthor)
                if match != nil { break }
            }
            // The book's own editions spell its people: few names, so less likeness is enough.
            // Without a match, the results of this very title (a whole-word prefix too: a title
            // heard aloud may run on into the subtitle).
            func plain(_ text: String) -> String { BookMatch.words(text).joined(separator: " ") }
            let wanted = plain(title)
            let same = match.map { m in all.filter { BookMatch.isSameBook(title: m.title, author: m.author, as: $0) } } ?? all.filter { result in
                let other = plain(result.title)
                return !other.isEmpty && (other == wanted || other.hasPrefix(wanted + " ") || wanted.hasPrefix(other + " "))
            }
            // Names written properly, kept for putting misheard ones right later: this book's only.
            rememberNames(in: same)
            var details = match
            if let found = match, let catalogue = Plugins.catalogue(named: found.source) {
                do { details = try await catalogue.details(for: found) } catch {
                    problems.append("\(found.source): \(error.localizedDescription)")
                }
            } else if let written = BookSuggestion.writtenSearch(title: book.metadata.title, author: book.metadata.author,
                                                                 heardTitle: title, heardAuthors: anyAuthors) {
                // Nothing for what was heard: the book's own title and author, as its tags wrote them.
                let found = await Self.search(title: written.title, author: written.author, in: catalogues)
                details = found.match
                rememberNames(in: found.match.map { [$0] } ?? [])
                if !found.answered { problems.append("the catalogues") }
            }
            details = await withCDSet(details, title: book.metadata.title.isEmpty ? title : book.metadata.title, author: book.metadata.author, inBook: id)
            var source: String?
            // Names a catalogue writes just as they were heard: right, whatever else sounds like them.
            var right = Set<String>()
            // The match as completed (a CD set's reader too) tells as well.
            let telling = same + (details.map { [$0] } ?? [])
            func spelledFrom(_ heard: [String], readers: Bool = false, _ written: (BookResult) -> String) -> [String] {
                heard.map { name in
                    if let result = telling.first(where: { NameMatcher.people(in: written($0)).contains(name) }) {
                        source = source ?? result.source
                        right.insert(name)
                        return name
                    }
                    for result in telling {
                        if let match = NameMatcher.closest(to: name, among: NameMatcher.people(in: written(result)),
                                                                atLeast: readers ? NameMatcher.sameTitleReader : NameMatcher.sameTitle, byLetters: readers) {
                            source = source ?? result.source
                            return match
                        }
                    }
                    return name
                }
            }
            let newAuthors = spelledFrom(heardAuthors) { $0.author }
            let newNarrators = spelledFrom(heardNarrators, readers: true) { $0.narrator ?? "" }
            // Asked and answered: checked, unless a catalogue couldn't be reached and nothing was found.
            let answered = details != nil || problems.isEmpty
            setOpening(ofBook: id) { opening in
                if spellNames, let source {
                    func known(_ name: String, _ names: [String]) -> String { right.contains(name) ? name : NameMatcher.misspelt(name, among: names) ?? name }
                    // A catalogue's spelling for this title outranks a like-sounding name seen before.
                    opening.spellAsHeard()
                    let kept = (opening.authors, opening.narrators)
                    opening.spell(authors: zip(kept.0, newAuthors).map { $1 == $0 ? known($0, authors) : $1 },
                                  narrators: zip(kept.1, newNarrators).map { $1 == $0 ? known($0, narrators + authors) : $1 },
                                  from: source)
                }
                if answered { opening.namesChecked = true }
            }
            keepLookup(details, answered: answered, inBook: id)
            suggestChapters(inBook: id)
        }
    }

    /// The book the catalogues suggest for what was heard at a book's start, while it has
    /// something to add and wasn't set aside.
    package func suggestedBook(for book: Book) -> BookResult? {
        let found = prepared(book)
        guard let result = found.suggested, found.notThisBook != true else { return nil }
        var metadata = book.metadata
        let adds = !metadata.fill(from: result, heard: detectedOpening(of: book) ?? HeardOpening()).isEmpty || (book.coverArtName == nil && result.coverURL != nil)
        return adds ? result : nil
    }

    /// The suggested book isn't the one heard: it isn't offered again.
    package func setSuggestedBookAside(inBook id: UUID) {
        keepPreparation(ofBook: id) { $0.notThisBook = true }
    }

    /// Once a book is complete (every disc of a CD set ripped, every file heard) and the book
    /// suggested for it is the book (its title and author are on it), asks the catalogues that
    /// keep chapter lists for the list of the recording as long as the book (within 2%): the
    /// suggested catalogue's own, else one found for the title and author. It waits beside the
    /// suggestion to be used.
    package func suggestChapters(inBook id: UUID) {
        guard let work = chapterLookup(inBook: id) else { return }
        Task { await work() }
    }

    /// The same, waited for (Search Again in a book's review).
    func lookUpChapters(inBook id: UUID) async {
        await chapterLookup(inBook: id)?()
    }

    /// The lookup of a book's chapter list, when it is due; the book counts as being looked up
    /// from now until the work returned is done.
    private func chapterLookup(inBook id: UUID) -> (() async -> Void)? {
        guard let book = data.books.first(where: { $0.id == id }) else { return nil }
        let found = prepared(book)
        guard let suggested = found.suggested, found.notThisBook != true, found.chaptersLookedUp != true,
              !book.awaitsMoreDiscs, !chapterHearing.isHearing(id), !chaptersBeingLooked.contains(id),
              AppSettings.shared.checkHeardNames else { return nil }
        let listers = AppSettings.shared.searchedCatalogues.filter { $0.offers.contains(.chapters) }
        guard !listers.isEmpty else { return nil }
        // The match's own title and author: the book needn't carry them yet (its review shows the list).
        let seconds = book.duration, title = BookSuggestion.bookTitle(suggested.title), author = BookSuggestion.bookAuthor(suggested.author)
        chaptersBeingLooked.insert(id)
        return { [self] in
            defer { settleReview(ofBook: id) }
            defer { chaptersBeingLooked.remove(id) }
            var problems: [String] = []
            var candidates = listers.contains { $0.catalogue.rawValue == suggested.source } ? [suggested] : []
            let found = await BookLookup.search("\(title) \(author)", in: listers)
            problems += found.problems
            candidates += found.results.filter { $0.id != suggested.id && BookMatch.isSameBook(title: title, author: author, as: $0) }
            var list: CatalogueChapterList?
            for candidate in candidates {
                guard let catalogue = Plugins.catalogue(named: candidate.source) else { continue }
                do {
                    let details = candidate.recordings.isEmpty ? try await catalogue.details(for: candidate) : candidate
                    guard let recording = BookSuggestion.recording(details.recordings, bookSeconds: seconds) else { continue }
                    let marks = try await catalogue.chapters(for: details, recording: recording.id).filter { $0.start < seconds }
                    if !marks.isEmpty {
                        list = CatalogueChapterList(source: candidate.source, recording: recording.label, marks: marks)
                        break
                    }
                } catch {
                    problems.append("\(candidate.source): \(error.localizedDescription)")
                }
            }
            let answered = list != nil || problems.isEmpty
            keepPreparation(ofBook: id) { found in
                // Another book was found for it meanwhile (Search Again): this list isn't its.
                guard found.suggested?.id == suggested.id else { return }
                if let list { found.chapterList = list }
                if answered { found.chaptersLookedUp = true }
            }
        }
    }

    /// The chapter list waiting for a book, while its chapters don't carry it already and it
    /// wasn't set aside.
    package func suggestedChapters(for book: Book) -> CatalogueChapterList? {
        let found = prepared(book)
        guard let list = found.chapterList, found.chapterListSetAside != true, found.notThisBook != true,
              book.chapterSource != list.source else { return nil }
        return list
    }

    /// How a book's chapters stand, for the catalogue's-chapters rule (`CatalogueChapters.suggested`).
    /// A book waiting for its review is judged by the chapters it has, not by those found.
    /// What the book lacks that a catalogue could give: Fetch Metadata ticks, with the book
    /// clicked, the same book from the catalogues that have some of it.
    package func lacking(_ book: Book) -> Set<BookField> {
        book.metadata.lacking(hasCover: book.coverArtName != nil, ownChapters: existingChapters(of: book) == .real)
    }

    package func existingChapters(of book: Book, state: ChapterState? = nil) -> CatalogueChapters.Existing {
        switch state ?? book.chapterState() {
        case .found: return .real
        case .perFile: return .perFile
        default: return .tracks
        }
    }

    /// What was said at the start of a book, unless Settings → Book Info has detecting turned off.
    package func detectedOpening(of book: Book) -> HeardOpening? {
        AppSettings.shared.detectBookDetails ? ChapterSpotter.opening(inBook: book.chapters) : nil
    }

    /// What preparing found for a book: its own record, else what an earlier version kept with
    /// the opening heard (not offered while detecting is turned off).
    package func prepared(_ book: Book) -> BookPreparation {
        book.preparation ?? detectedOpening(of: book).map(BookPreparation.init(from:)) ?? BookPreparation()
    }

    /// The details the reader said at the start of a book that it still lacks.
    package func heardDetails(for book: Book) -> HeardOpening? {
        detectedOpening(of: book)?.filling(book.metadata)
    }

    /// Everything waiting its turn or running, for the Queue button's count.
    package var queueCount: Int {
        let hearing = chapterHearing
        return running.count + booksWaitingToBeCreated.count + queuedAdds.count
            + hearing.waitingBooks.count + (hearing.current == nil ? 0 : 1) + hearing.toReview.count
    }

    /// Runs a book tool plugin on the open or selected book; the change can be undone.
    package func apply(_ tool: any BookTool) {
        guard !busy, let book = toolBook, tool.canApply(to: book) else { return }
        Task {
            do {
                var changed = try await atWork(tool) { try await tool.apply(to: book) }
                changed.id = book.id
                edit { d in if let i = d.bookIndex(of: book.id) { d.books[i] = changed } }
                status = StatusNote(text: "\(tool.menuTitle): “\(book.displayTitle)”")
            } catch is CancellationError {
                status = StatusNote(text: "\(tool.menuTitle) stopped")
            } catch {
                alert = WindowAlert(title: "\(tool.menuTitle) didn't work on “\(book.displayTitle)”", message: error.localizedDescription)
            }
        }
    }

    /// The Music app's selection, when that plugin is on (the toolbar's Add Music).
    package var musicSource: (any AudioSource)? {
        Plugins.shared.enabled((any AudioSource).self).first { $0.id == "music-selection" }
    }

    // MARK: Chapter editing

    package func chapterIndex(containing fileID: UUID) -> Int? {
        data.chapters.firstIndex { $0.files.contains { $0.id == fileID } }
    }

    package var selectedChapters: [Chapter] { data.chapters.filter { selection.contains($0.id) } }

    package var selectedFiles: [(chapter: Int, file: AudioFile)] {
        data.chapters.enumerated().flatMap { ci, ch in
            ch.files.filter { selection.contains($0.id) }.map { (ci, $0) }
        }
    }

    package var canJoin: Bool {
        let chapters = selectedChapters.count
        let files = selectedFiles.filter { !selection.contains(data.chapters[$0.chapter].id) }.count
        return chapters + files >= 2 || (chapters == 0 && files >= 1 && Set(selectedFiles.map(\.chapter)).count > 1)
    }

    package var canSplit: Bool { selectedChapters.contains { $0.files.count > 1 } }
    package var canRemove: Bool { openBookID == nil ? !selectedBooks.isEmpty : !selection.isEmpty }

    /// Joins the selected chapters and files, in list order, into one chapter at the first one's place.
    package func joinSelection() {
        guard canJoin else { return }
        edit { d in
            var gathered: [AudioFile] = []
            var firstChapterIndex: Int?
            var name: String?
            var art: String?
            for (ci, ch) in d.chapters.enumerated() {
                if selection.contains(ch.id) {
                    if firstChapterIndex == nil { firstChapterIndex = ci; name = ch.name; art = ch.artName }
                    gathered.append(contentsOf: ch.files)
                } else {
                    let picked = ch.files.filter { selection.contains($0.id) }
                    if !picked.isEmpty {
                        if firstChapterIndex == nil { firstChapterIndex = ci; name = picked[0].name }
                        gathered.append(contentsOf: picked)
                    }
                }
            }
            guard let first = firstChapterIndex else { return }
            let joined = Chapter(name: name ?? "Untitled Chapter", files: gathered, artName: art)
            let movedIDs = Set(gathered.map(\.id))
            var rebuilt: [Chapter] = []
            for (ci, var ch) in d.chapters.enumerated() {
                if ci == first { rebuilt.append(joined) }
                if selection.contains(ch.id) { continue }
                ch.files.removeAll { movedIDs.contains($0.id) }
                if !ch.files.isEmpty { rebuilt.append(ch) }
            }
            d.chapters = rebuilt
            selection = [joined.id]
        }
    }

    package func splitSelection() {
        guard canSplit else { return }
        edit { d in
            var rebuilt: [Chapter] = []
            var newSelection = Set<UUID>()
            for ch in d.chapters {
                if selection.contains(ch.id) && ch.files.count > 1 {
                    for (i, f) in ch.files.enumerated() {
                        let c = Chapter(name: f.name, files: [f], artName: i == 0 ? ch.artName : nil)
                        rebuilt.append(c); newSelection.insert(c.id)
                    }
                } else {
                    rebuilt.append(ch)
                }
            }
            d.chapters = rebuilt
            selection = newSelection
        }
    }

    /// Chapter `index` of a catalogue's list, when the book's chapters miss it: put in where it
    /// starts, found again from the chapters as they are now (Compare Chapter Names' Add).
    package func addMissingChapter(_ index: Int, of list: [SourceChapter]) {
        guard let chapter = ChapterComparison.missing(index, ours: ChapterComparison.timeline(data.chapters), theirs: list) else { return }
        addChapter(named: chapter.title, at: chapter.start)
    }

    /// A chapter the book's list missed, put in where it starts. Undo takes it back.
    package func addChapter(named name: String, at seconds: Double) {
        guard let chapters = Chapter.addingBreak(to: data.chapters, at: seconds, named: name) else { return }
        edit { $0.chapters = chapters }
        status = StatusNote(text: "Chapter “\(name)” added at \(Format.clock(seconds))")
    }

    package func removeSelection() {
        guard canRemove else { return }
        // In the library list, the selected books; in an open book, its selected rows.
        if openBookID == nil {
            removeBooks(selectedBooks)
            return
        }
        let ids = selection
        edit { $0.remove(ids) }
        selection.removeAll()
    }

    package func renameChapter(_ id: UUID, to name: String) {
        guard let b = data.bookIndex(containing: id),
              let i = data.books[b].chapters.firstIndex(where: { $0.id == id }),
              data.books[b].chapters[i].name != name else { return }
        edit { $0.books[b].chapters[i].name = name }
    }

    package func renameFile(_ id: UUID, to name: String) {
        guard let b = data.bookIndex(containing: id),
              let ci = data.books[b].chapters.firstIndex(where: { $0.files.contains { $0.id == id } }),
              let fi = data.books[b].chapters[ci].files.firstIndex(where: { $0.id == id }),
              data.books[b].chapters[ci].files[fi].name != name else { return }
        edit { $0.books[b].chapters[ci].files[fi].name = name }
    }

    // MARK: Books

    /// Makes a book the current one (the one the chapter list and edits work on).
    package func selectBook(_ index: Int) {
        guard data.books.indices.contains(index), index != data.current else { return }
        data.currentBook = index
        selection.removeAll()
    }


    /// The selected chapters and files become a new book; with nothing selected, an empty
    /// book is added after the selected one, ready for files.
    package func newBook() {
        var trial = data
        if let id = trial.separate(selection) {
            edit { $0 = trial }
            selection = Set(data.books.first { $0.id == id }?.chapters.map(\.id) ?? [])
        } else {
            edit { d in
                let at = d.current + 1
                d.books.insert(Book(audiobookOptions: d.audiobookOptions), at: at)
                d.currentBook = at
            }
            selection.removeAll()
        }
    }

    package func moveBooks(_ ids: [UUID], to position: Int) {
        edit { $0.moveBooks(Set(ids), to: position) }
    }

    /// Renames the selected chapters (or all, when none are selected) with a pattern.
    package func renameChapters(_ options: RenameOptions) {
        let targets = selectedChapters.isEmpty ? data.chapters.map(\.id) : selectedChapters.map(\.id)
        edit { d in
            d.renameOptions = options
            var n = options.startNumber
            let count = targets.count + options.startNumber - 1
            for i in d.chapters.indices where targets.contains(d.chapters[i].id) {
                d.chapters[i].name = ChapterRenamer.name(format: options.format, number: n, count: count,
                                                         name: d.chapters[i].name, title: d.metadata.title,
                                                         options: options)
                n += 1
            }
        }
    }

    /// Cuts the selected chapters' names (or all, when none are selected) at the colon, keeping
    /// the heading ("Chapter 2: It was a cold morning" → "Chapter 2"). Returns how many changed.
    @discardableResult
    package func removeChapterSubtitles() -> Int {
        let targets = Set(selectedChapters.isEmpty ? data.chapters.map(\.id) : selectedChapters.map(\.id))
        var changed = 0
        edit { d in
            for i in d.chapters.indices where targets.contains(d.chapters[i].id) {
                let name = ChapterRenamer.withoutSubtitle(d.chapters[i].name)
                guard name != d.chapters[i].name else { continue }
                d.chapters[i].name = name
                changed += 1
            }
        }
        return changed
    }

    package func moveChapters(_ ids: [UUID], toBook bookID: UUID, at position: Int?) {
        edit { $0.moveChapters(Set(ids), toBook: bookID, at: position) }
    }

    /// Moves files (by id) into a chapter at a position; emptied chapters disappear.
    package func moveFiles(_ ids: [UUID], toChapter chapterID: UUID, at position: Int?) {
        edit { $0.moveFiles(Set(ids), toChapter: chapterID, at: position) }
    }

    package func moveFilesToNewChapter(_ ids: [UUID], inBook bookID: UUID, at position: Int?) {
        edit { $0.moveFilesToNewChapter(Set(ids), inBook: bookID, at: position) }
    }

    package func setMetadata(_ change: (inout Metadata) -> Void) {
        var m = data.metadata
        change(&m)
        guard m != data.metadata else { return }
        edit { $0.metadata = m }
    }

    package func setAudiobookOptions(_ options: AudiobookOptions) {
        options.remember()
        guard options != data.audiobookOptions else { return }
        edit { $0.audiobookOptions = options }
    }

    // MARK: Creating helpers

    package var plannedParts: [PartPlan] { data.plannedParts }

    var canPassthrough: Bool { data.canPassthrough }

    package var effectiveAudioSummary: String {
        let a = data.audiobookOptions.audio
        if data.book.joinsUnchanged { return "Files kept as they are" }
        let summary = a.resolved(for: data.chapters.flatMap(\.files)).numbersSummary
        return data.audiobookOptions.levels ? summary + " · volume levelled" : summary
    }

    package var estimatedOutputBytes: Int64 { data.estimatedOutputBytes }
}

/// A finished piece of work, for the status display.
package struct StatusNote: Equatable {
    package var text: String
    package var files: [URL] = []
    package var date = Date()

    package init(text: String, files: [URL] = [], date: Date = Date()) {
        self.text = text
        self.files = files
        self.date = date
    }

    /// Whether the status display still shows the note: twenty seconds, long enough to read,
    /// or two minutes while it offers its files in the Finder. After that the display is back
    /// to the library's own line, so an old "Sent…" isn't taken for the state of things.
    package func isShown(at now: Date) -> Bool { now.timeIntervalSince(date) < (files.isEmpty ? 20 : 120) }
}

extension LibraryEngine {
    /// Opens a book from the library to its discs, chapters and files, with one disc's tracks
    /// selected when given.
    package func openBook(_ id: UUID, disc: Int? = nil) {
        guard let i = data.bookIndex(of: id) else { return }
        selectBook(i)
        selectedBooks = [id]
        openBookID = id
        if let disc { selection = Set(data.books[i].chapters.filter { $0.disc == disc }.map(\.id)) }
    }

    package func closeBook() {
        if let id = openBookID { selectedBooks = [id] }
        openBookID = nil
        selection.removeAll()
    }

    /// Makes the book the one the library shows and acts on, closing another book left open.
    /// Nil when it is gone.
    @discardableResult
    package func focusBook(_ id: UUID) -> Int? {
        guard let i = data.bookIndex(of: id) else { return nil }
        if openBookID != nil, openBookID != id { closeBook() }
        selectedBooks = [id]
        selectBook(i)
        return i
    }

    package var booksToCreate: [UUID] { creatable(booksWithAudio()) }

    /// Those of the books an audiobook can be made from: not the ones that are their own audiobook.
    package func creatable(_ ids: [UUID]) -> [UUID] {
        let own = Set(data.books.filter(\.readsItsAudiobook).map(\.id))
        return ids.filter { !own.contains($0) }
    }

    /// The selected books Mark as Complete can finish: already M4B, with their files still
    /// where they were added from.
    package var booksToMarkComplete: [UUID] {
        let ids = Set(booksWithAudio())
        return data.books.filter { ids.contains($0.id) && OriginalFiles.isAlreadyM4B($0) && originals(of: $0).canUpdate }.map(\.id)
    }


    /// Queues books to be made into audiobooks, one after another; starts at once when nothing
    /// else is being made or ripped.
    package func createAudiobooks(_ ids: [UUID]) {
        for id in creatable(ids) where !queuedAudiobooks.contains(id) { queuedAudiobooks.append(id) }
        startQueuedAudiobooks()
    }


    /// Starts the queued books (all at once: the builder makes them one by one).
    func startQueuedAudiobooks() {
        guard !busy, !quitting, !queuePaused, !queuedAudiobooks.isEmpty else { return }
        let indices = queuedAudiobooks.compactMap { data.bookIndex(of: $0) }
        queuedAudiobooks = []
        AudiobookCreator.create(self, books: indices)
    }

    /// The books among these that have audio inside the library folder.
    private func withWorkingAudio(_ ids: Set<UUID>) -> [Book] {
        let root = library.root.path + "/"
        return data.books.filter { book in
            ids.contains(book.id) && book.chapters.contains { $0.files.contains { !$0.storedName.hasPrefix("/") || $0.storedName.hasPrefix(root) } }
        }
    }

    /// What Remove can ask about these books: how many have audio in the library, and how
    /// many have an audiobook still where it was made.
    package func removeChoices(for ids: Set<UUID>) -> (working: Int, audiobooks: Int) {
        (withWorkingAudio(ids).count, data.books.filter { ids.contains($0.id) && createdFilesInPlace($0) != nil }.count)
    }

    /// The made audiobooks of removed books that go to the Trash at quit: those of books still
    /// out of the library, that no book in it reads or was made into.
    package var audiobooksToTrashAtQuit: [String] {
        let kept = Set(data.books.map(\.id)), known = knownAudiobookPaths
        return removedAudiobooks.filter { !kept.contains($0.key) }.values.flatMap { $0 }.filter { !known.contains($0) }.sorted()
    }

    package nonisolated static func removeQuestion(titles: [String]) -> String {
        titles.count == 1 ? "Remove “\(titles[0])” from the library?" : "Remove \(titles.count) books from the library?"
    }

    /// The tick for the audio in the library (`working` of the `total` books have some).
    package nonisolated static func trashAudioChoice(working: Int, of total: Int) -> String {
        if working < total { return "Move the audio of \(Format.counted(working, "book")) to the Trash" }
        return "Move \(total == 1 ? "its" : "their") audio in the library to the Trash"
    }

    /// The tick for the audiobooks made; `alone` when it is the only tick shown.
    package nonisolated static func trashAudiobooksChoice(audiobooks: Int, of total: Int, alone: Bool) -> String {
        let what = audiobooks == 1 && total == 1 ? "the audiobook" : Format.counted(audiobooks, "audiobook")
        return "\(alone ? "Move" : "Also move") \(what) to the Trash"
    }


    /// Takes books out of the library. Their folders go to the Trash when the app quits,
    /// unless their audio is kept on disk (`keepingAudio`); the audiobooks they were made into
    /// stay where they are unless `trashingAudiobooks`.
    package func removeBooks(_ ids: Set<UUID>, keepingAudio: Bool = false, trashingAudiobooks: Bool = false) {
        guard !ids.isEmpty else { return }
        let working = Set(withWorkingAudio(ids).map(\.id))
        audioKeptOnRemove.subtract(ids)
        if keepingAudio { audioKeptOnRemove.formUnion(working) }
        for book in data.books where ids.contains(book.id) {
            removedAudiobooks[book.id] = trashingAudiobooks ? createdFilesInPlace(book)?.map(\.path) : nil
        }
        edit { $0.remove(ids) }
        selectedBooks.subtract(ids)
        if let open = openBookID, ids.contains(open) { openBookID = nil }
    }

    /// After audiobooks are made: what they were made from, as Settings → General says. The
    /// library is a working place (ripped CDs, copies of added files), so once a book is made
    /// its audio there can go, and with it, when wanted, the files it was added from. Asks
    /// unless told otherwise; the answer can be kept as the setting.
    package func cleanUpSources(of ids: [UUID]) {
        let books = data.books.filter { ids.contains($0.id) && $0.createdState == .upToDate }
        guard !books.isEmpty else { return }
        let originals = OriginalFiles.addedFrom(books, outside: library.root.path)
            .filter { FileManager.default.fileExists(atPath: $0) }
        switch AppSettings.shared.sourceCleanup {
        case .keep: return
        case .removeFromLibrary: clearSources(books, trashing: [])
        case .removeAndTrashOriginals: clearSources(books, trashing: originals)
        case .ask: front.askAboutSources(books, originals: originals, in: self)
        }
    }


    /// Clears the made books' working audio: each stays in the library as the audiobook it was
    /// made into, read where it is, and the audio it was made from goes to the Trash when the
    /// app quits. A book whose audiobook isn't where it was made is left as it is. `trashing`,
    /// the files the cleared books were added from, go to the Trash now.
    package func clearSources(_ books: [Book], trashing: [String]) {
        Task {
            var kept: [UUID: [Chapter]] = [:]
            for book in books {
                guard let files = createdFilesInPlace(book), let chapters = await Self.audiobookChapters(of: files) else { continue }
                kept[book.id] = chapters
            }
            keepAsAudiobooks(kept)
            let cleared = books.filter { kept[$0.id] != nil }
            let theirs = Set(OriginalFiles.addedFrom(cleared, outside: library.root.path))
            var failed: [String] = []
            var trashed = 0
            for path in trashing where theirs.contains(path) {
                do {
                    try Trash.move(URL(fileURLWithPath: path))
                    trashed += 1
                } catch {
                    failed.append("\((path as NSString).lastPathComponent): \(error.localizedDescription)")
                }
            }
            status = StatusNote(text: Self.clearedNote(cleared: cleared.map(\.displayTitle), left: books.count - cleared.count, trashed: trashed))
            if !failed.isEmpty {
                alert = WindowAlert(title: "Some added files couldn't be moved to the Trash", message: failed.joined(separator: "\n"))
            }
        }
    }

    /// What the status display says after working audio is cleared.
    nonisolated static func clearedNote(cleared: [String], left: Int, trashed: Int) -> String {
        var parts: [String] = []
        if !cleared.isEmpty {
            let what = cleared.count == 1 ? "“\(cleared[0])”" : "\(cleared.count) books"
            parts.append("Cleared the working audio of \(what); \(cleared.count == 1 ? "it stays" : "they stay") under Audiobooks")
        }
        if trashed > 0 { parts.append("\(Format.counted(trashed, "added file")) moved to the Trash") }
        if left > 0 { parts.append("\(Format.counted(left, "book")) left as \(left == 1 ? "it is" : "they are"): the audiobook isn't where it was made") }
        return parts.joined(separator: " · ")
    }

    /// An audiobook's files as a book's chapters, read where they are: each file cut at its
    /// own chapter marks. Nil when a file can't be read.
    nonisolated static func audiobookChapters(of files: [URL]) async -> [Chapter]? {
        var chapters: [Chapter] = []
        for url in files {
            guard let probed = try? await AudioProbe.probe(url) else { return nil }
            chapters += await AudioProbe.libraryChapters(of: url, probed: probed, stored: url, storedName: url.path, originalPath: url.path,
                                                         rules: AddingRules(nameFromTitleTag: true, splitAtFileChapters: true))
        }
        return chapters.isEmpty ? nil : chapters
    }

    /// Gives made books the audiobook they were made into as their audio (`chapters`, by
    /// book), in one step that Undo takes back. The audio they had in the library is noted
    /// (`clearedAudio`) and goes to the Trash when the app quits, unless a book lists it again;
    /// the server lets it go sooner (`settleRemovals`).
    package func keepAsAudiobooks(_ chapters: [UUID: [Chapter]]) {
        guard !chapters.isEmpty else { return }
        let root = library.root.path + "/"
        for book in data.books where chapters[book.id] != nil {
            clearedAudio[book.id, default: []] += Library.listedPaths(of: book).filter { path in
                path.hasPrefix(root) && book.chapters.contains { $0.files.contains { $0.storedName == path } }
            }
            clearedAt[book.id] = Date()
        }
        edit { d in
            for i in d.books.indices {
                guard let made = chapters[d.books[i].id] else { continue }
                d.books[i].chapters = made
                // Made, and unchanged since: what it is now is what was made.
                d.books[i].createdAs = d.books[i].createdKey
            }
        }
    }

    /// The cleared audio no book lists any more: what goes to the Trash when the app quits.
    package var audioToTrashAtQuit: [String] {
        let listed = Set(data.books.flatMap(Library.listedPaths))
        return clearedAudio.values.flatMap { $0 }.filter { !listed.contains($0) }
    }

    /// Notes a book as made into an audiobook: when, its files, and what the book was then
    /// (`key`, nil when the files were only partly updated). Not an edit to undo.
    package func markCreated(_ bookID: UUID, files: [URL], key: CreatedKey?) {
        guard let i = data.bookIndex(of: bookID) else { return }
        data.books[i].createdFiles = files.map(\.path)
        guard let key else { return }
        data.books[i].lastCreated = Date()
        data.books[i].createdAs = key
    }

    /// Every audiobook file the library's books were made into or read from.
    package var knownAudiobookPaths: Set<String> {
        Set(data.books.flatMap { ($0.createdFiles ?? []) + $0.chapters.flatMap(\.files).map(\.storedName).filter { $0.hasPrefix("/") } })
    }

    /// Lists audiobooks made earlier (Audiobook → Add Made Audiobooks…): each file is read
    /// where it is, cut at its own chapter marks, with the details and cover it carries, and
    /// the book counts as made. Nothing is copied into the library. Files of folders are taken
    /// when they are M4B; files a book already has are left out.
    package func addMadeAudiobooks(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard !busy else {
            alert = WindowAlert(title: "Made audiobooks can be added once this is done", message: "")
            return
        }
        let activity = Activity(.adding, title: "Adding Audiobooks")
        activity.step = "Looking for audiobooks…"
        self.activity = activity
        let known = knownAudiobookPaths
        Task {
            let found = await Task.detached { () -> [URL] in
                urls.flatMap { url -> [URL] in
                    let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                    let audio = AudioProbe.scan([url]).audio
                    return isFolder ? audio.filter { $0.pathExtension.lowercased() == "m4b" } : audio
                }
            }.value
            let files = found.filter { !known.contains($0.path) }
            var added: [AddedFile] = []
            var made: [String: Date] = [:]
            var errors: [String] = []
            for (i, url) in files.enumerated() {
                if activity.canceled { break }
                activity.step = "Reading \"\(url.lastPathComponent)\"…"
                activity.fraction = Double(i) / Double(files.count)
                do {
                    var probed = try await AudioProbe.probe(url)
                    // A file that names no book is one by itself, called what the file is.
                    if (probed.tags.album ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
                        probed.tags.album = url.deletingPathExtension().lastPathComponent
                    }
                    let chapters = await AudioProbe.libraryChapters(of: url, probed: probed, stored: url, storedName: url.path, originalPath: url.path,
                                                                     rules: AddingRules(nameFromTitleTag: true, splitAtFileChapters: true))
                    added.append(AddedFile(chapters: chapters, cover: probed.artwork, tags: probed.tags))
                    made[url.path] = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
                } catch {
                    errors.append("\(url.lastPathComponent): \(error.localizedDescription)")
                }
            }
            guard !activity.canceled else {
                self.activity = nil
                return
            }
            let listed = listAudiobooks(added, made: made, errors: errors)
            if listed.isEmpty {
                let had = found.count - files.count
                status = StatusNote(text: had > 0 ? "\(Format.counted(had, "audiobook")) already in the library" : "No audiobooks found in what was chosen")
            }
        }
    }

    /// Makes books of audiobook files that were read (`made`: when each file was written, by
    /// its path) and notes them as made. Returns the new books.
    @discardableResult
    package func listAudiobooks(_ added: [AddedFile], made: [String: Date], errors: [String] = []) -> [UUID] {
        let books = finishAdding(BookGrouping.group(added), at: nil, into: .newBooks, useTags: true, errors: errors)
        for id in books {
            guard let i = data.bookIndex(of: id) else { continue }
            var paths: [String] = []
            for path in data.books[i].chapters.flatMap(\.files).map(\.storedName) where !paths.contains(path) { paths.append(path) }
            data.books[i].createdFiles = paths
            data.books[i].lastCreated = paths.compactMap { made[$0] }.max() ?? Date()
            data.books[i].createdAs = data.books[i].createdKey
        }
        if !books.isEmpty {
            status = StatusNote(text: books.count == 1 ? "Added “\(data.books.first { $0.id == books[0] }?.displayTitle ?? "")”" : "Added \(books.count) audiobooks")
        }
        return books
    }

    /// The book's created files, when every one is still where it was written.
    package func createdFilesInPlace(_ book: Book) -> [URL]? {
        guard let paths = book.createdFiles, !paths.isEmpty else { return nil }
        let urls = paths.map { URL(fileURLWithPath: $0) }
        return urls.allSatisfy { FileManager.default.fileExists(atPath: $0.path) } ? urls : nil
    }

    /// The files the book was added from, as Update Original Files would rewrite them.
    package func originals(of book: Book) -> OriginalsPlan {
        OriginalFiles.plan(book) { FileManager.default.fileExists(atPath: $0) }
    }

    /// The books among these whose original files can be updated.
    func booksWithUpdatableOriginals(_ ids: [UUID]) -> [UUID] {
        ids.filter { id in data.books.first { $0.id == id }.map { originals(of: $0).canUpdate } ?? false }
    }



    /// Update Details for these books (those whose details alone changed since created).
    package func updateDetails(_ ids: [UUID]) {
        AudiobookCreator.updateDetails(self, books: ids)
    }

    /// Whether Update Details can rewrite the book's files: only its details changed since it
    /// was created, and its files are still there, one per part, each an audiobook file of
    /// the book's format (the old ones go to the Trash, so nothing else is ever touched).
    package func canUpdateDetails(_ book: Book) -> Bool {
        guard book.createdState == .detailsChanged, let files = createdFilesInPlace(book), files.count == book.plannedParts.count else { return false }
        let ext = book.audiobookOptions.format.fileExtension
        return files.allSatisfy { $0.pathExtension.lowercased() == ext }
    }
}

package struct WindowAlert: Identifiable {
    package let id = UUID()
    package var title: String
    package var message: String
    /// A disc's report for each disc it tells of, for a page that draws it track by track.
    package var discs: [DiscReport]

    package init(title: String, message: String, discs: [DiscReport] = []) {
        self.title = title
        self.message = message
        self.discs = discs
    }
}

/// The sheets a window shows over the library, asked for by name so the engine can open one
/// (Review after preparing) without knowing how a front end draws it.
package enum WindowSheet: String, Identifiable {
    case moreInfo, findInfo, fetchChapters, audiobookOptions, rename, importCD, chooseCover, review, pauses, checkup
    package var id: String { rawValue }
}

/// Whether the library shows cards or rows.
package enum LibraryLayout: String, CaseIterable, Identifiable {
    case grid, list
    package var id: String { rawValue }

    package var title: String { self == .grid ? "Grid" : "List" }
    package var menuTitle: String { self == .grid ? "as Grid" : "as List" }
    package var symbol: String { self == .grid ? "square.grid.2x2" : "list.bullet" }
}
