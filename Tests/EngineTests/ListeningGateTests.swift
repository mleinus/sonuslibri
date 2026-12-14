import Foundation
import Testing
import AudiobookCore
import AudiobookEngine

/// With no speech recogniser on (the tests' platform has none), nothing that listens is offered
/// or queued, and nobody is asked a book's language for it.
@MainActor @Suite struct ListeningWithoutARecogniser {
    @Test func nothingIsQueuedOrAsked() async throws {
        // Said outright: another suite lends the program a stand-in recogniser while it runs.
        try await ChapterListener.with(recogniser: nil) {
            let (engine, front, root) = FakePlatform.engine()
            defer { try? FileManager.default.removeItem(at: root) }
            let folder = try FakePlatform.audioFolder("Unheard", files: ["unheard-1.mp3", "unheard-2.mp3"])
            engine.addFiles([folder])
            #expect(await FakePlatform.wait { engine.activity == nil && engine.data.books.first?.chapters.count == 2 })
            let book = engine.data.books[0]
            #expect(!ChapterListener.isOffered)
            engine.selectedBooks = [book.id]
            #expect(!engine.canFindChapters, "Find Chapters isn't offered")
            engine.findChaptersByListening()
            engine.listenForChapters(in: [book.id])
            engine.chapterHearing.findChapters(inBooks: [book.id])
            engine.chapterHearing.hear(book.chapters.flatMap(\.files).map(\.id), ofBook: book.id)
            try await Task.sleep(for: .milliseconds(200))
            #expect(!engine.chapterHearing.isHearing(book.id) && engine.chapterHearing.waitingBooks.isEmpty)
            #expect(front.languageQuestions == 0, "no language is asked for listening that can't happen")
            engine.closeLibrary()
        }
    }
}
