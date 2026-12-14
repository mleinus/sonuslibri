import Foundation
import Testing
import AudiobookCore
import AudiobookEngine

/// Adding files and folders: what becomes a book, what is kept of it, and what waits.
@MainActor @Suite struct AddingAudio {
    @Test func aFolderOfFilesBecomesOneBookWithItsFilesCopiedIn() async throws {
        let (engine, front, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try FakePlatform.audioFolder("Sinuhe egyptiläinen", files: ["01 Alku.mp3", "02 Loppu.mp3"])
        engine.addFiles([folder])
        #expect(await FakePlatform.wait { engine.activity == nil && engine.data.books[0].chapters.count == 2 })
        #expect(engine.data.books.count == 1)
        let book = engine.data.books[0]
        // The files say nothing of the book and it filled the empty book there was: its title is still to be given.
        #expect(book.metadata.title == "" && book.chapters.map(\.name) == ["01 Alku", "02 Loppu"])
        #expect(book.chapters.flatMap(\.files).map(\.duration) == [600, 600])
        // The files are the library's own copies; the ones added are still where they were.
        for file in book.chapters.flatMap(\.files) {
            #expect(FileManager.default.fileExists(atPath: engine.audioURL(file).path))
            #expect(engine.audioURL(file).path.hasPrefix(engine.library.root.path))
        }
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("01 Alku.mp3").path))
        #expect(engine.status?.text == "Added “\(book.displayTitle)”")
        #expect(front.sounds == [AppSettings.shared.addedSound])
        #expect(engine.sessionBooks == [book.id])
        engine.closeLibrary()
    }

    @Test func twoAlbumsAddedTogetherBecomeTwoBooks() async throws {
        let (engine, _, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try FakePlatform.audioFolder("A", files: ["two-albums-a1.mp3", "two-albums-a2.mp3"])
        let second = try FakePlatform.audioFolder("B", files: ["two-albums-b1.mp3"])
        for name in ["two-albums-a1.mp3", "two-albums-a2.mp3"] {
            FakeAudioEngine.shared.script(name, tags: BookTags(album: "Tuntematon sotilas", artist: "Väinö Linna"))
        }
        FakeAudioEngine.shared.script("two-albums-b1.mp3", tags: BookTags(album: "Täällä Pohjantähden alla", artist: "Väinö Linna"))
        engine.addFiles([first, second])
        #expect(await FakePlatform.wait { engine.activity == nil && engine.data.books.count == 2 })
        #expect(Set(engine.data.books.map(\.metadata.title)) == ["Tuntematon sotilas", "Täällä Pohjantähden alla"])
        #expect(engine.data.books.allSatisfy { $0.metadata.author == "Väinö Linna" })
        #expect(engine.data.books.first { $0.metadata.title == "Tuntematon sotilas" }?.chapters.count == 2)
        #expect(engine.status?.text.hasPrefix("Added 2 books") == true)
        engine.closeLibrary()
    }

    @Test func aCoverCarriedByTheFilesIsKeptWithTheBook() async throws {
        let (engine, _, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try FakePlatform.audioFolder("With Cover", files: ["covered-1.mp3"])
        FakeAudioEngine.shared.script("covered-1.mp3", tags: BookTags(album: "With Cover"), cover: Data("a picture".utf8))
        engine.addFiles([folder])
        #expect(await FakePlatform.wait { engine.activity == nil && engine.data.books[0].coverArtName != nil })
        let name = try #require(engine.data.books[0].coverArtName)
        #expect(try Data(contentsOf: engine.imageURL(name)) == Data("a picture".utf8))
        engine.closeLibrary()
    }

    @Test func filesAddedWhileSomethingRunsWaitTheirTurn() async throws {
        let (engine, _, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try FakePlatform.audioFolder("Waiting", files: ["waiting-1.mp3"])
        engine.activity = Activity(.creating, title: "Something else")
        engine.addFiles([folder])
        #expect(engine.queuedAdds.count == 1 && engine.data.books[0].chapters.isEmpty)
        engine.activity = nil
        #expect(await FakePlatform.wait { engine.queuedAdds.isEmpty && engine.activity == nil && !engine.data.books[0].chapters.isEmpty })
        #expect(engine.data.books[0].chapters.map(\.name) == ["waiting-1"])
        engine.closeLibrary()
    }

    @Test func aFolderWithNoAudioAddsNothingAndSaysSo() async throws {
        let (engine, front, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try FakePlatform.audioFolder("Papers", files: ["notes.txt"])
        engine.addFiles([folder])
        #expect(await FakePlatform.wait { engine.activity == nil && engine.status != nil })
        #expect(engine.status?.text == "No audio files in “Papers”")
        #expect(engine.data.books[0].chapters.isEmpty && front.sounds.isEmpty)
        engine.closeLibrary()
    }
}
