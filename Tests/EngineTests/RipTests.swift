import Foundation
import Testing
import AudiobookCore
import AudiobookEngine

/// Importing CDs through the engine, with a stand-in drive. One test at a time: there is one drive.
@MainActor @Suite(.serialized) struct RippingDiscs {
    /// How long a rip is waited for. A wait ends as soon as what it waits for is true, so this
    /// costs nothing when all is well; the shared machines the tests also run on are several
    /// times slower than a desk, and 30 seconds was not always enough there.
    static let patience: Double = 120

    @Test func aDiscPutInIsExaminedAndRippedIntoANewBook() async throws {
        let (engine, front, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        let session = engine.cdImport
        #expect(session.cd == nil && !session.canImport)
        let disc = FakeDiscReader.shared.insert(tracks: 3)
        defer { FakeDiscReader.shared.removeAll() }
        // The session hears of the disc from the drive's watcher, reads its table and looks it up.
        #expect(await FakePlatform.wait { session.cd?.url == disc.url && session.toc != nil && !session.working })
        #expect(session.tracks.count == 3)
        session.title = "Ripped Book"
        session.author = "Its Author"
        #expect(session.canImport)
        session.rip()
        #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && engine.data.books.contains { $0.metadata.title == "Ripped Book" && $0.chapters.count == 3 } })
        let book = try #require(engine.data.books.first { $0.metadata.title == "Ripped Book" })
        #expect(book.metadata.author == "Its Author")
        let files = book.chapters.flatMap(\.files)
        #expect(files.allSatisfy { $0.disc == 1 && $0.discKey != nil })
        #expect(files.allSatisfy { FileManager.default.fileExists(atPath: engine.audioURL($0).path) })
        #expect(await FakePlatform.wait { FakeDiscReader.shared.ejected == [disc.url] }, "the disc is ejected once it is in")
        #expect(front.notes.contains { $0.contains("is imported") })
        #expect(engine.waitingRips.isEmpty, "nothing is left to continue")
        engine.closeLibrary()
    }

    /// With ejecting after a rip switched off the disc stays in the drive: it is the disc in
    /// the drive again once its rip ends, so it can be ejected from the window or the page.
    @Test func aDiscLeftInAfterItsRipIsStillTheDiscInTheDrive() async throws {
        let (engine, _, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        let ejects = AppSettings.shared.ejectAfterCD
        AppSettings.shared.ejectAfterCD = false
        defer { AppSettings.shared.ejectAfterCD = ejects }
        let session = engine.cdImport
        let disc = FakeDiscReader.shared.insert(tracks: 2)
        defer { FakeDiscReader.shared.removeAll() }
        #expect(await FakePlatform.wait { session.cd?.url == disc.url && session.toc != nil && !session.working })
        session.title = "Left In"
        session.rip()
        #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && engine.data.books.contains { $0.metadata.title == "Left In" } })
        #expect(FakeDiscReader.shared.ejected.isEmpty)
        #expect(await FakePlatform.wait(seconds: 5) { session.cd?.url == disc.url }, "the disc is still in the drive, and known to be")
        #expect(engine.rips.isEmpty, "and it isn't ripped a second time")
        // The disc left in is being examined again. That work reads the engine when it comes
        // back, so the drive is emptied and the session let finish before the engine goes.
        FakeDiscReader.shared.removeAll()
        _ = await FakePlatform.wait(seconds: 10) { session.cd == nil && !session.working && !session.checkingChannels }
        try? await Task.sleep(for: .milliseconds(300))
        engine.closeLibrary()
    }

    @Test func aSecondDiscOfASetJoinsTheFirst() async throws {
        let (engine, front, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        AppSettings.shared.continueDiscs = true
        let session = engine.cdImport
        defer { session.endSet(); FakeDiscReader.shared.removeAll() }
        let first = FakeDiscReader.shared.insert(tracks: 3, table: 1)
        #expect(await FakePlatform.wait { session.cd?.url == first.url && session.toc != nil && !session.working })
        session.title = "A Set Of Two"
        session.author = "Its Author"
        session.discCountText = "2"
        session.rip()
        #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && FakeDiscReader.shared.ejected == [first.url] })
        #expect(front.notes.contains { $0.contains("Disc 1 of 2 is imported") }, "got \(front.notes)")
        // The next disc goes in by itself, into the same book, as disc 2.
        let second = FakeDiscReader.shared.insert(tracks: 2, table: 2)
        #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && FakeDiscReader.shared.ejected == [first.url, second.url] })
        let books = engine.data.books.filter { $0.metadata.title == "A Set Of Two" }
        let book = try #require(books.first)
        #expect(books.count == 1 && book.chapters.count == 5 && book.discCount == 2)
        #expect(book.chapters.flatMap(\.files).map(\.disc) == [1, 1, 1, 2, 2])
        #expect(book.missingDiscs.isEmpty && session.errorText == nil)
        #expect(front.notes.contains { $0.contains("All 2 discs are imported") }, "got \(front.notes)")
        engine.closeLibrary()
    }

    @Test func aStoppedRipContinuesFromItsJournal() async throws {
        let (engine, _, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        defer { FakeDiscReader.shared.removeAll() }
        let disc = FakeDiscReader.shared.insert(tracks: 3, table: 3)
        let session = engine.cdImport
        #expect(await FakePlatform.wait { session.cd?.url == disc.url && session.toc != nil && !session.working })
        session.title = "Cut Short"
        session.author = "Its Author"
        // The program is quit while the second track is being read.
        FakeDiscReader.shared.holdAt = 2
        session.rip()
        #expect(await FakePlatform.wait(seconds: Self.patience) { FakeDiscReader.shared.isHolding })
        engine.quitting = true
        for rip in engine.rips { rip.canceled = true }
        #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty })
        let journal = try #require(engine.waitingRips.first)
        #expect(journal.title == "Cut Short" && journal.done.map(\.job) == [1], "the first track is kept")
        #expect(FakeDiscReader.shared.ejected.isEmpty, "a paused disc stays in")
        engine.closeLibrary()

        // Opened again with the disc in: it goes on where it stopped, into the same book.
        FakeDiscReader.shared.removeAll()
        let again = LibraryEngine(library: Library(root: root))
        again.frontEnd = RecordingFrontEnd()
        #expect(again.waitingRips.map(\.discKey) == [journal.discKey])
        // The front end asks for the session when it opens the library; that starts the watching.
        _ = again.cdImport
        let back = FakeDiscReader.shared.insert(tracks: 3, table: 3)
        #expect(await FakePlatform.wait(seconds: Self.patience) {
            again.rips.isEmpty && again.waitingRips.isEmpty && again.data.books.contains { $0.metadata.title == "Cut Short" && $0.chapters.count == 3 }
        })
        #expect(FakeDiscReader.shared.reads == [2, 3], "the track already in isn't read again")
        #expect(again.data.books.filter { $0.metadata.title == "Cut Short" }.count == 1)
        #expect(await FakePlatform.wait { FakeDiscReader.shared.ejected == [back.url] })
        again.closeLibrary()
    }

    @Test func unattendedEjectsADiscItCannotPlace() async throws {
        let (engine, _, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        let session = engine.cdImport
        defer { session.unattended = false; FakeDiscReader.shared.removeAll() }
        // Nobody at the window: a disc put in is ripped as it is.
        session.unattended = true
        let disc = FakeDiscReader.shared.insert(tracks: 2, table: 4)
        #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && FakeDiscReader.shared.ejected == [disc.url] })
        #expect(engine.data.books.filter { $0.chapters.count == 2 }.count == 1)
        // The same disc again is in the library already: it comes straight back out.
        let same = FakeDiscReader.shared.insert(tracks: 2, table: 4)
        #expect(await FakePlatform.wait(seconds: Self.patience) { FakeDiscReader.shared.ejected == [disc.url, same.url] })
        #expect(session.errorText?.hasSuffix(": ejected.") == true, "got \(session.errorText ?? "nothing")")
        #expect(FakeDiscReader.shared.reads == [1, 2], "it wasn't read a second time")
        #expect(engine.data.books.flatMap(\.chapters).count == 2 && engine.rips.isEmpty)
        engine.closeLibrary()
    }

    @Test func theDrivesConnectedAreListedForSettings() {
        _ = FakePlatform.installed
        DriveCheck.run()
        #expect(AppSettings.shared.drives.map(\.name) == ["FAKE DRIVE 1.0"])
    }
}
