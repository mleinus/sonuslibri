import Foundation
import Testing
import AudiobookCore
import AudiobookEngine

/// Making audiobooks: what is written, where, what the library notes, the queue, stopping,
/// and handing the files to the output plugins.
@MainActor @Suite struct CreatingAudiobooks {
    /// A library with one book of two ten-minute files, by an author no other test uses.
    private func engineWithABook(_ title: String, author: String) async throws -> (LibraryEngine, RecordingFrontEnd, URL) {
        let (engine, front, root) = FakePlatform.engine()
        try await add(title, author: author, to: engine)
        return (engine, front, root)
    }

    @discardableResult
    private func add(_ title: String, author: String, to engine: LibraryEngine) async throws -> UUID {
        let key = UUID().uuidString.prefix(8)
        let names = ["\(key)-1.mp3", "\(key)-2.mp3"]
        let folder = try FakePlatform.audioFolder(title, files: names)
        for name in names { FakeAudioEngine.shared.script(name, tags: BookTags(album: title, artist: author)) }
        let before = Set(engine.data.books.map(\.id))
        engine.addFiles([folder], into: .newBooks)
        #expect(await FakePlatform.wait { engine.activity == nil && engine.data.books.contains { $0.metadata.title == title && $0.chapters.count == 2 } })
        return try #require(engine.data.books.first { $0.metadata.title == title && !before.subtracting([$0.id]).contains($0.id) }?.id)
    }

    private func folder(of author: String) -> URL { FakePlatform.output.appendingPathComponent(author, isDirectory: true) }

    @Test func aBookIsWrittenWithItsDetailsAndChaptersAndNotedAsMade() async throws {
        let author = "Author \(UUID().uuidString.prefix(6))"
        let (engine, front, root) = try await engineWithABook("Made Once", author: author)
        defer { try? FileManager.default.removeItem(at: root) }
        let id = engine.data.books[0].id
        engine.createAudiobooks([id])
        #expect(await FakePlatform.wait { engine.activity == nil && engine.data.books[0].createdState == .upToDate })
        let jobs = FakeAudioEngine.shared.written(under: folder(of: author))
        #expect(jobs.count == 1)
        let job = try #require(jobs.first)
        #expect(job.chapters.map(\.start) == [0, 600] && job.chapters.map(\.duration) == [600, 600])
        #expect(job.segments.count == 2)
        #expect(job.metadata.contains { "\($0)".contains("Made Once") } && job.metadata.contains { "\($0)".contains(author) })
        let files = try #require(engine.createdFilesInPlace(engine.data.books[0]))
        #expect(files.map(\.lastPathComponent) == ["Made Once.m4b"])
        #expect(files[0].path.hasPrefix(folder(of: author).path), "the audiobook is in its author's folder in the output folder")
        #expect(engine.status?.text == "Created “Made Once”: 1 file" && engine.status?.files == files)
        #expect(front.sounds.last == AppSettings.shared.createdSound && front.notes == ["Made Once is ready"])
        // The files are handed over just after the book is noted as made.
        #expect(await FakePlatform.wait { FakeTarget.shared.delivered("Made Once") != nil })
        #expect(FakeTarget.shared.delivered("Made Once") == files, "the output plugin that is on gets the files")
        engine.closeLibrary()
    }

    @Test func aChangeAfterMakingShowsAsDetailsChanged() async throws {
        let author = "Author \(UUID().uuidString.prefix(6))"
        let (engine, _, root) = try await engineWithABook("Changed Later", author: author)
        defer { try? FileManager.default.removeItem(at: root) }
        engine.createAudiobooks([engine.data.books[0].id])
        #expect(await FakePlatform.wait { engine.activity == nil && engine.data.books[0].createdState == .upToDate })
        engine.edit { $0.books[0].metadata.narratedBy = "A New Reader" }
        #expect(engine.data.books[0].createdState == .detailsChanged)
        engine.closeLibrary()
    }

    @Test func stoppingLeavesNoFileAndSaysSo() async throws {
        let author = "Author \(UUID().uuidString.prefix(6))"
        let (engine, front, root) = try await engineWithABook("Slow Book", author: author)
        defer { try? FileManager.default.removeItem(at: root) }
        engine.createAudiobooks([engine.data.books[0].id])
        #expect(await FakePlatform.wait { !FakeAudioEngine.shared.written(under: folder(of: author)).isEmpty })
        engine.activity?.canceled = true
        #expect(await FakePlatform.wait { engine.activity == nil })
        #expect(engine.status?.text == "Creating “Slow Book” was stopped")
        let left = (try? FileManager.default.contentsOfDirectory(atPath: folder(of: author).appendingPathComponent("Slow Book").path)) ?? []
        #expect(left.isEmpty && engine.data.books[0].createdState == .notCreated)
        #expect(!front.sounds.contains(AppSettings.shared.createdSound))
        engine.closeLibrary()
    }

    /// Stop drops the book being made; a book made before it in the same run stays made.
    @Test func stoppingKeepsTheBooksAlreadyMade() async throws {
        let author = "Author \(UUID().uuidString.prefix(6))"
        let (engine, _, root) = try await engineWithABook("Made Before", author: author)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = engine.data.books[0].id
        let second = try await add("Slow After", author: author, to: engine)
        engine.createAudiobooks([first, second])
        #expect(await FakePlatform.wait { FakeAudioEngine.shared.written(under: folder(of: author)).count == 2 })
        engine.activity?.canceled = true
        #expect(await FakePlatform.wait { engine.activity == nil })
        let made = try #require(engine.data.books.first { $0.id == first })
        let files = try #require(engine.createdFilesInPlace(made))
        #expect(made.createdState == .upToDate && files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        #expect(engine.data.books.first { $0.id == second }?.createdState == .notCreated)
        let left = (try? FileManager.default.contentsOfDirectory(atPath: folder(of: author).appendingPathComponent("Slow After").path)) ?? []
        #expect(left.isEmpty, "the stopped book leaves nothing: \(left)")
        #expect(engine.status?.text == "Creating “Slow After” was stopped; “Made Before” was made before it")
        #expect(await FakePlatform.wait { FakeTarget.shared.delivered("Made Before") == files }, "the made book is still handed on")
        engine.closeLibrary()
    }

    @Test func booksQueuedWhileOneIsMadeAreMadeAfterIt() async throws {
        let author = "Author \(UUID().uuidString.prefix(6))"
        let (engine, _, root) = try await engineWithABook("Queue One", author: author)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = engine.data.books[0].id
        let second = try await add("Queue Two", author: author, to: engine)
        engine.activity = Activity(.adding, title: "Busy")
        engine.createAudiobooks([first])
        engine.createAudiobooks([second])
        #expect(engine.queuedAudiobooks == [first, second] && engine.booksWaitingToBeCreated == [first, second])
        engine.activity = nil
        #expect(await FakePlatform.wait { engine.activity == nil && engine.data.books.allSatisfy { $0.createdState == .upToDate } })
        #expect(FakeAudioEngine.shared.written(under: folder(of: author)).count == 2 && engine.queuedAudiobooks.isEmpty)
        #expect(engine.status?.text == "Created 2 audiobooks: 2 files")
        engine.closeLibrary()
    }

    @Test func aBookWithoutAudioIsNotMadeAndTheReasonIsShown() {
        let (engine, _, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        engine.edit { $0.books[0].metadata.title = "Empty" }
        AudiobookCreator.create(engine, books: [0])
        #expect(engine.activity == nil && engine.alert?.title == "Nothing to create")
        engine.closeLibrary()
    }

    @Test func anOutputPluginThatFailsIsReportedAndTheBookIsStillMade() async throws {
        let author = "Author \(UUID().uuidString.prefix(6))"
        let (engine, _, root) = try await engineWithABook("Never Arrives", author: author)
        defer { try? FileManager.default.removeItem(at: root) }
        engine.createAudiobooks([engine.data.books[0].id])
        #expect(await FakePlatform.wait { engine.alert != nil })
        #expect(engine.alert?.title == "Fake Shelf didn't get “Never Arrives”" && engine.alert?.message == "The shelf is full.")
        #expect(engine.data.books[0].createdState == .upToDate && FakeTarget.shared.delivered("Never Arrives") == nil)
        engine.closeLibrary()
    }

    @Test func aRemovedBooksAudiobookStaysUnlessItIsToGoToo() async throws {
        let author = "Author \(UUID().uuidString.prefix(6))"
        let (engine, _, root) = try await engineWithABook("Kept File", author: author)
        defer { try? FileManager.default.removeItem(at: root) }
        let id = engine.data.books[0].id
        engine.createAudiobooks([id])
        #expect(await FakePlatform.wait { engine.activity == nil && engine.data.books[0].createdState == .upToDate })
        let files = try #require(engine.createdFilesInPlace(engine.data.books[0]))
        #expect(engine.removeChoices(for: [id]) == (working: 1, audiobooks: 1))
        engine.removeBooks([id])
        #expect(engine.audiobooksToTrashAtQuit.isEmpty)
        engine.closeLibrary()
        #expect(FileManager.default.fileExists(atPath: files[0].path))
    }
}
