import Foundation
import Testing
import AudiobookCore
import AudiobookEngine

/// The library as the engine keeps it: edits are written into the library folder, another
/// engine reads them back, and Undo and Redo walk through the edits.
@MainActor @Suite struct LibraryKeptByTheEngine {
    private func newRoot() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("engine-\(UUID().uuidString)", isDirectory: true)
    }

    @Test func aTitledBookIsWrittenAndReadBackByAnotherEngine() {
        _ = FakePlatform.installed
        let root = newRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let engine = LibraryEngine(library: Library(root: root))
        #expect(engine.lockHolder == nil)
        engine.edit { d in
            d.books[0].metadata.title = "Seitsemän veljestä"
            d.books[0].metadata.author = "Aleksis Kivi"
        }
        engine.closeLibrary()

        let again = LibraryEngine(library: Library(root: root))
        #expect(again.data.books.map(\.metadata.title) == ["Seitsemän veljestä"])
        #expect(again.data.books.map(\.metadata.author) == ["Aleksis Kivi"])
        #expect(again.data.books[0].folderName != nil)
        again.closeLibrary()
    }

    @Test func undoAndRedoWalkThroughTheEdits() {
        _ = FakePlatform.installed
        let root = newRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let engine = LibraryEngine(library: Library(root: root))
        #expect(!engine.canUndo && !engine.canRedo)
        engine.edit { $0.books[0].metadata.title = "First" }
        engine.edit { $0.books[0].metadata.title = "Second" }
        engine.undo()
        #expect(engine.data.books[0].metadata.title == "First" && engine.canRedo)
        engine.redo()
        #expect(engine.data.books[0].metadata.title == "Second" && !engine.canRedo)
        engine.closeLibrary()
    }

    /// The side panel shows the current book: it is the selected one as soon as a book is
    /// clicked, and after Undo the book the undone change was in is the one selected.
    @Test func theCurrentBookIsAlwaysOneOfTheSelected() {
        _ = FakePlatform.installed
        let root = newRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let engine = LibraryEngine(library: Library(root: root))
        engine.add(books: ["Lantern Road", "Winter Harbour", "Quiet Engines"].map { Book(metadata: Metadata(title: $0)) })
        let ids = engine.data.books.map(\.id)

        engine.selectedBooks = [ids[2]]
        #expect(engine.data.metadata.title == "Quiet Engines")
        engine.selectedBooks = [ids[1], ids[2]]
        #expect(engine.data.metadata.title == "Quiet Engines")
        engine.selectedBooks = [ids[0], ids[1]]
        #expect(engine.data.metadata.title == "Lantern Road")

        engine.selectedBooks = [ids[1]]
        engine.setMetadata { $0.year = 1999 }
        engine.selectedBooks = [ids[2]]
        engine.undo()
        #expect(engine.selectedBooks == [ids[1]])
        #expect(engine.data.metadata.title == "Winter Harbour" && engine.data.metadata.year == nil)
        engine.selectedBooks = [ids[0]]
        engine.redo()
        #expect(engine.data.books[1].metadata.year == 1999)
        #expect(engine.selectedBooks == [engine.data.book.id])
        engine.closeLibrary()
    }

    @Test func aLibraryOpenInAnotherCopyOfTheProgramIsOnlyRead() throws {
        _ = FakePlatform.installed
        let root = newRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let first = LibraryEngine(library: Library(root: root))
        first.edit { $0.books[0].metadata.title = "Kept" }
        first.closeLibrary()
        // Another computer has it open: its lock is fresh, and not this program's.
        let lock = LibraryLock(pid: 1, host: "another-computer", date: Date())
        try JSONEncoder().encode(lock).write(to: Library(root: root).staging.appendingPathComponent("lock.json"))
        let second = LibraryEngine(library: Library(root: root))
        #expect(second.lockHolder?.host == "another-computer" && second.alert != nil)
        second.edit { $0.books[0].metadata.title = "Not kept" }
        second.closeLibrary()
        try FileManager.default.removeItem(at: Library(root: root).staging.appendingPathComponent("lock.json"))
        let third = LibraryEngine(library: Library(root: root))
        #expect(third.data.books.map(\.metadata.title) == ["Kept"])
        third.closeLibrary()
    }

    /// A program that runs on for months (the server) can't wait for its end: a removed book's
    /// audio is deleted once the removal is too old to take back, and no step brings back a
    /// book whose audio is gone.
    @Test func aRemovedBooksAudioIsDeletedOnceItCanNoLongerComeBack() throws {
        _ = FakePlatform.installed
        let root = newRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let engine = LibraryEngine(library: Library(root: root))
        engine.edit { $0.books[0].metadata.title = "Going" }
        engine.writeLibrary()
        let id = engine.data.books[0].id
        let folder = try #require(engine.data.books[0].folderName)
        let fm = FileManager.default
        engine.removeBooks([id])
        engine.writeLibrary()
        engine.settleRemovals(olderThan: 600)
        #expect(fm.fileExists(atPath: folder) && engine.canUndo, "just removed: it can still come back")
        engine.settleRemovals(olderThan: 600, now: Date().addingTimeInterval(601))
        #expect(!fm.fileExists(atPath: folder), "its folder is gone")
        let parked = (try? fm.contentsOfDirectory(atPath: Library(root: root).staging.appendingPathComponent("Removed").path)) ?? []
        #expect(parked.isEmpty, "and not kept somewhere else: \(parked)")
        engine.undo()
        #expect(!engine.data.books.contains { $0.id == id }, "nothing brings back a book without its audio")
        engine.closeLibrary()
    }

    /// The same for the working audio cleared from a made book: deleted once the clearing is
    /// too old to take back, and Undo no longer gives the book audio that is gone.
    @Test func clearedWorkingAudioIsDeletedOnceItCanNoLongerComeBack() throws {
        _ = FakePlatform.installed
        let root = newRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let engine = LibraryEngine(library: Library(root: root))
        engine.edit { $0.books[0].metadata.title = "Cleared" }
        engine.writeLibrary()
        let id = engine.data.books[0].id
        let folder = try #require(engine.data.books[0].folderName)
        let audio = URL(fileURLWithPath: folder).appendingPathComponent("1.mp3").path
        try Data("audio".utf8).write(to: URL(fileURLWithPath: audio))
        let working = AudioFile(name: "1.mp3", storedName: audio, duration: 60, formatID: 0, formatDescriptionCount: 1,
                                bitRate: 64_000, channels: 2, sampleRate: 44_100, originalPath: "/x/1.mp3")
        engine.edit { $0.books[0].chapters = [Chapter(name: "One", files: [working])] }
        var made = working
        made.storedName = "/Volumes/Out/Cleared.m4b"
        engine.keepAsAudiobooks([id: [Chapter(name: "Opening", files: [made])]])
        let fm = FileManager.default
        engine.settleRemovals(olderThan: 600)
        #expect(fm.fileExists(atPath: audio) && engine.clearedAudio[id] == [audio], "just cleared: it can still come back")
        engine.settleRemovals(olderThan: 600, now: Date().addingTimeInterval(601))
        #expect(!fm.fileExists(atPath: audio) && engine.clearedAudio[id] == nil, "the working audio is gone")
        #expect(fm.fileExists(atPath: folder), "the book's own folder stays")
        engine.undo()
        let after = engine.data.books.first { $0.id == id }?.chapters.flatMap(\.files).map(\.storedName) ?? []
        #expect(!after.contains(audio), "nothing gives the book audio that is gone: \(after)")
        engine.closeLibrary()
    }

    @Test func aRemovedBookBroughtBackKeepsItsAudio() throws {
        _ = FakePlatform.installed
        let root = newRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let engine = LibraryEngine(library: Library(root: root))
        engine.edit { $0.books[0].metadata.title = "Back Again" }
        engine.writeLibrary()
        let id = engine.data.books[0].id
        let folder = try #require(engine.data.books[0].folderName)
        engine.removeBooks([id])
        engine.writeLibrary()
        engine.undo()
        engine.writeLibrary()
        engine.settleRemovals(olderThan: 600, now: Date().addingTimeInterval(601))
        #expect(FileManager.default.fileExists(atPath: folder) && engine.data.books.contains { $0.id == id })
        engine.closeLibrary()
    }

    @Test func removedBooksLeaveTheLibraryAndTheirFolderGoesWhenItCloses() {
        _ = FakePlatform.installed
        let root = newRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let engine = LibraryEngine(library: Library(root: root))
        engine.edit { $0.books[0].metadata.title = "Going" }
        engine.writeLibrary()
        let id = engine.data.books[0].id
        let folder = engine.data.books[0].folderName
        #expect(folder.map { FileManager.default.fileExists(atPath: $0) } == true)
        engine.removeBooks([id])
        #expect(!engine.data.books.contains { $0.id == id })
        engine.undo()
        #expect(engine.data.books.contains { $0.id == id })
        engine.closeLibrary()
        #expect(LibraryEngine(library: Library(root: root)).data.books.map(\.metadata.title) == ["Going"])
    }
}

/// Books that are their own audiobook are put right once for each library (`mendMadeBooks`):
/// the settings list the libraries that are done.
@MainActor @Suite struct MadeBooksMendedOncePerLibrary {
    private let detailsKey = "madeDetailsReadFor", stateKey = "madeStateCheckedFor"

    /// Pictures and demo books open a fresh library at every run. Remembered, each run would
    /// add a folder that is soon gone to the lists.
    @Test func aThrowawayLibraryLeavesTheListsAlone() async {
        _ = FakePlatform.installed
        let kept = ["/Volumes/Shelf/Audiobooks"]
        let store = MemorySettingsStore([detailsKey: kept, stateKey: kept])
        let library = Library.throwaway()
        defer { try? FileManager.default.removeItem(at: library.root) }
        #expect(library.isThrowaway)
        let engine = LibraryEngine(library: library)
        await engine.mendMadeBooks(settings: store)?.value
        #expect(store.stringArray(forKey: detailsKey) == kept && store.stringArray(forKey: stateKey) == kept)
        engine.closeLibrary()
    }

    /// The person's library is mended once and remembered, so not again. Throwaway libraries
    /// remembered before they were told apart drop out of the lists, gone or not.
    @Test func aLibraryIsMendedOnceAndThrowawayOnesAreForgotten() async {
        _ = FakePlatform.installed
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("engine-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let gone = Library.throwaway(), still = Library.throwaway()
        try? FileManager.default.removeItem(at: gone.root)
        defer { try? FileManager.default.removeItem(at: still.root) }
        let elsewhere = "/Volumes/Shelf/Audiobooks"
        let store = MemorySettingsStore([detailsKey: [gone.root.path, elsewhere, still.root.path], stateKey: [still.root.path]])
        let engine = LibraryEngine(library: Library(root: root))
        #expect(!engine.library.isThrowaway)
        let mending = engine.mendMadeBooks(settings: store)
        #expect(mending != nil)
        await mending?.value
        #expect(store.stringArray(forKey: detailsKey) == [elsewhere, engine.library.root.path])
        #expect(store.stringArray(forKey: stateKey) == [engine.library.root.path])
        #expect(engine.mendMadeBooks(settings: store) == nil)
        engine.closeLibrary()
    }
}

@MainActor @Suite struct DriveChecks {
    /// A lookup takes a while. What it found is shown with the offsets as they are stored when
    /// it ends, not as they were when it began.
    @Test func anOffsetSetWhileALookupRanIsKept() {
        let looked = [ConnectedDrive(name: "HAND SET", offset: nil, state: .notListed),
                      ConnectedDrive(name: "FOUND", offset: 6, state: .found),
                      ConnectedDrive(name: "NOT LISTED", offset: 102, state: .notListed),
                      ConnectedDrive(name: "UNKNOWN", offset: nil, state: .unreachable)]
        let shown = DriveCheck.settled(looked, stored: ["HAND SET": 667, "FOUND": 6, "NOT LISTED": 102])
        #expect(shown == [ConnectedDrive(name: "HAND SET", offset: 667, state: .remembered), looked[1], looked[2], looked[3]])
    }
}
