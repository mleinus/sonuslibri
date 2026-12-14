import Foundation
import Testing
import AudiobookCore
import AudiobookEngine

/// Editing a book's chapters through the engine, each step one Undo takes back.
@MainActor @Suite struct ChapterEditing {
    private func file(_ name: String) -> AudioFile {
        AudioFile(name: name, storedName: "/nowhere/\(name).mp3", duration: 600, formatID: AudioFormat.mp3, formatDescriptionCount: 1, bitRate: 64_000,
                  channels: 1, sampleRate: 44_100)
    }

    private func engineWithThreeChapters() -> (LibraryEngine, URL) {
        let (engine, _, root) = FakePlatform.engine()
        engine.edit { d in
            d.books[0].metadata.title = "Chapters"
            d.books[0].chapters = ["One", "Two", "Three"].map { Chapter(name: $0, files: [file($0)]) }
        }
        return (engine, root)
    }

    @Test func joiningTwoChaptersKeepsTheirFilesInOrderUnderTheFirstName() {
        let (engine, root) = engineWithThreeChapters()
        defer { try? FileManager.default.removeItem(at: root) }
        engine.selection = Set(engine.data.chapters.prefix(2).map(\.id))
        #expect(engine.canJoin)
        engine.joinSelection()
        #expect(engine.data.chapters.map(\.name) == ["One", "Three"])
        #expect(engine.data.chapters[0].files.map(\.name) == ["One", "Two"])
        #expect(engine.selection == [engine.data.chapters[0].id])
        engine.undo()
        #expect(engine.data.chapters.map(\.name) == ["One", "Two", "Three"])
        engine.closeLibrary()
    }

    @Test func splittingAChapterGivesOnePerFileNamedAfterTheFile() {
        let (engine, root) = engineWithThreeChapters()
        defer { try? FileManager.default.removeItem(at: root) }
        engine.selection = Set(engine.data.chapters.map(\.id))
        engine.joinSelection()
        #expect(engine.data.chapters.count == 1 && engine.canSplit)
        engine.splitSelection()
        #expect(engine.data.chapters.map(\.name) == ["One", "Two", "Three"])
        #expect(engine.data.chapters.allSatisfy { $0.files.count == 1 })
        engine.closeLibrary()
    }

    @Test func aChapterIsRenamedAndUndoBringsTheOldNameBack() {
        let (engine, root) = engineWithThreeChapters()
        defer { try? FileManager.default.removeItem(at: root) }
        engine.renameChapter(engine.data.chapters[1].id, to: "Toinen luku")
        #expect(engine.data.chapters.map(\.name) == ["One", "Toinen luku", "Three"])
        engine.undo()
        #expect(engine.data.chapters[1].name == "Two")
        engine.closeLibrary()
    }

    @Test func aCataloguesChapterListRenamesTheChaptersTheBookHas() {
        let (engine, root) = engineWithThreeChapters()
        defer { try? FileManager.default.removeItem(at: root) }
        let marks = ["Ensimmäinen", "Toinen", "Kolmas"].enumerated().map { SourceChapter(title: $1, start: Double($0) * 600, duration: 600) }
        engine.applyChapterMarks(marks, source: "Audible")
        #expect(engine.data.chapters.map(\.name) == ["Ensimmäinen", "Toinen", "Kolmas"])
        #expect(engine.data.chapters.map(\.duration) == [600, 600, 600])
        engine.closeLibrary()
    }

    @Test func marksAtOtherTimesCutTheBookThere() {
        let (engine, root) = engineWithThreeChapters()
        defer { try? FileManager.default.removeItem(at: root) }
        let marks = [SourceChapter(title: "First Half", start: 0, duration: 900), SourceChapter(title: "Second Half", start: 900, duration: 900)]
        engine.applyChapterMarks(marks, source: "Audible")
        #expect(engine.data.chapters.map(\.name) == ["First Half", "Second Half"])
        #expect(engine.data.chapters.map(\.duration) == [900, 900])
        engine.closeLibrary()
    }
}
