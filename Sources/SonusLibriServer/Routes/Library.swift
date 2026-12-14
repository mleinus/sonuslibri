import Foundation
import Hummingbird
import AudiobookCore
import AudiobookEngine

extension EngineServer {
    /// Editing the library: books, their details and output choices, chapters and files,
    /// undo and redo. Each is the engine's own action, so each can be undone as on the Mac.
    func addLibraryRoutes(to router: Router<ServerContext>) {
        action(router, "/api/books/{id}/metadata") { asked in
            let book = try asked.book()
            var metadata = try asked.merged(into: book.metadata, skipping: ["year"])
            if asked.has("year") {
                let year = try asked.int("year")
                try Asked.check(year, "year", in: 1...9999)
                metadata.year = year
            } else if asked.body["year"] is NSNull {
                metadata.year = nil
            }
            asked.engine.openBook(book.id)
            asked.engine.setMetadata { $0 = metadata }
            return [:]
        }
        action(router, "/api/books/{id}/options") { asked in
            let book = try asked.book()
            let options = try asked.merged(into: book.audiobookOptions)
            try Asked.check(options.partCount, "partCount", in: 1...999)
            try Asked.check(options.audio.dataRate, "audio.dataRate", in: 0...2_000_000)
            try Asked.check(options.audio.channels, "audio.channels", in: 1...8)
            try Asked.check(options.audio.sampleRate, "audio.sampleRate", in: 8_000...192_000)
            asked.engine.openBook(book.id)
            asked.engine.setAudiobookOptions(options)
            return [:]
        }

        // Books
        action(router, "/api/books") { asked in
            // With a book and a selection: those chapters and files become a book of their own.
            if asked.has("book") { try asked.open(try asked.book(try asked.id("book"))) } else { asked.engine.selection = [] }
            let before = Set(asked.engine.data.books.map(\.id))
            asked.engine.newBook()
            guard let made = asked.engine.data.books.first(where: { !before.contains($0.id) }) else { throw Asked.cannot("No book could be made of that.") }
            return ["book": made.id.uuidString]
        }
        action(router, "/api/books/move") { asked in
            asked.engine.moveBooks(try asked.ids("ids"), to: try asked.int("to"))
            return [:]
        }
        action(router, "/api/books/remove-choices") { asked in
            let choices = asked.engine.removeChoices(for: Set(try asked.ids("ids")))
            return ["working": choices.working, "audiobooks": choices.audiobooks]
        }
        action(router, "/api/books/remove") { asked in
            asked.engine.removeBooks(Set(try asked.ids("ids")), keepingAudio: try asked.bool("keepAudio", or: false),
                                     trashingAudiobooks: try asked.bool("removeAudiobooks", or: false))
            return [:]
        }

        // Chapters and files of one book
        action(router, "/api/books/{id}/chapters/rename") { asked in
            let book = try asked.book(), chapter = try asked.id("chapter")
            guard book.chapters.contains(where: { $0.id == chapter }) else { throw Asked.missing("There is no such chapter in the book.") }
            asked.engine.renameChapter(chapter, to: try asked.string("name"))
            return [:]
        }
        action(router, "/api/books/{id}/chapters/join") { asked in
            try asked.open(try asked.book())
            guard asked.engine.canJoin else { throw Asked.cannot("Select two or more chapters to join.") }
            asked.engine.joinSelection()
            return [:]
        }
        action(router, "/api/books/{id}/chapters/split") { asked in
            try asked.open(try asked.book())
            guard asked.engine.canSplit else { throw Asked.cannot("Select a chapter of more than one file to split.") }
            asked.engine.splitSelection()
            return [:]
        }
        action(router, "/api/books/{id}/chapters/remove") { asked in
            try asked.open(try asked.book())
            guard asked.engine.canRemove, !asked.engine.selection.isEmpty else { throw Asked.cannot("Select what to remove.") }
            asked.engine.removeSelection()
            return [:]
        }
        action(router, "/api/books/{id}/chapters/add") { asked in
            let book = try asked.book(), name = try asked.string("name"), at = try asked.double("at")
            try asked.open(book)
            guard Chapter.addingBreak(to: book.chapters, at: at, named: name) != nil else { throw Asked.cannot("A chapter can't begin there.") }
            asked.engine.addChapter(named: name, at: at)
            return [:]
        }
        action(router, "/api/books/{id}/chapters/renumber") { asked in
            try asked.open(try asked.book())
            let options = try asked.merged(into: asked.engine.data.renameOptions, skipping: ["selection"])
            try Asked.check(options.startNumber, "startNumber", in: 0...100_000)
            try Asked.check(options.digits, "digits", in: 1...10)
            asked.engine.renameChapters(options)
            return [:]
        }
        action(router, "/api/books/{id}/chapters/remove-subtitles") { asked in
            try asked.open(try asked.book())
            return ["changed": asked.engine.removeChapterSubtitles()]
        }
        action(router, "/api/books/{id}/chapters/move") { asked in
            _ = try asked.book()
            asked.engine.moveChapters(try asked.ids("ids"), toBook: try asked.book(try asked.id("toBook")).id, at: try asked.optionalInt("at"))
            return [:]
        }
        action(router, "/api/books/{id}/files/rename") { asked in
            let book = try asked.book(), file = try asked.id("file")
            guard book.chapters.contains(where: { $0.files.contains { $0.id == file } }) else { throw Asked.missing("There is no such file in the book.") }
            asked.engine.renameFile(file, to: try asked.string("name"))
            return [:]
        }
        action(router, "/api/books/{id}/files/move") { asked in
            let book = try asked.book(), chapter = try asked.id("toChapter")
            guard asked.engine.data.books.contains(where: { $0.chapters.contains { $0.id == chapter } }) else { throw Asked.missing("There is no such chapter.") }
            _ = book
            asked.engine.moveFiles(try asked.ids("ids"), toChapter: chapter, at: try asked.optionalInt("at"))
            return [:]
        }
        action(router, "/api/books/{id}/files/new-chapter") { asked in
            asked.engine.moveFilesToNewChapter(try asked.ids("ids"), inBook: try asked.book().id, at: try asked.optionalInt("at"))
            return [:]
        }

        action(router, "/api/undo") { asked in
            guard asked.engine.canUndo else { throw Asked.cannot("There is nothing to undo.") }
            asked.engine.undo()
            return [:]
        }
        action(router, "/api/redo") { asked in
            guard asked.engine.canRedo else { throw Asked.cannot("There is nothing to redo.") }
            asked.engine.redo()
            return [:]
        }
    }
}
