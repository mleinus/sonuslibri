import Foundation
import Hummingbird
import AudiobookCore
import AudiobookEngine

extension EngineServer {
    /// Making audiobooks, the queue, stopping what runs, and answering what the engine asks.
    func addCreatingRoutes(to router: Router<ServerContext>) {
        action(router, "/api/create") { asked in
            let wanted = try asked.ids("books")
            let known = Set(asked.engine.data.books.filter { !$0.chapters.isEmpty }.map(\.id))
            let ids = asked.engine.creatable(wanted.filter(known.contains))
            guard !ids.isEmpty else { throw Asked.cannot("None of these books can be made into an audiobook: they have no audio, or already are one.") }
            asked.engine.alert = nil
            // A book whose own choice of sound can't be made here is made as the nearest thing, and the page told.
            let notes = asked.engine.data.books.filter { ids.contains($0.id) }.compactMap { book in
                BookView(book).audioNote.map { "\(book.listTitle): \($0)" }
            }
            asked.engine.createAudiobooks(ids)
            return ["books": ids.map(\.uuidString), "notes": notes]
        }
        action(router, "/api/books/{id}/update-details") { asked in
            let book = try asked.book()
            guard asked.engine.canUpdateDetails(book) else {
                throw Asked.cannot("Only an audiobook whose details alone changed since it was made, and whose files are where they were made, can have its details updated.")
            }
            guard !asked.engine.busy else { throw Asked.cannot("Something else is being done; try again when it is finished.") }
            asked.engine.updateDetails([book.id])
            return [:]
        }
        action(router, "/api/queue/pause") { asked in
            asked.engine.setQueuePaused(try asked.bool("paused"))
            return [:]
        }
        action(router, "/api/queue/clear") { asked in
            asked.engine.clearQueue()
            return [:]
        }
        action(router, "/api/queue/remove") { asked in
            asked.engine.removeQueuedAdd(at: try asked.int("index"))
            return [:]
        }
        action(router, "/api/activity/stop") { asked in
            guard let activity = asked.engine.activity else { throw Asked.cannot("Nothing is being done that could be stopped.") }
            activity.canceled = true
            return [:]
        }
        action(router, "/api/plugins/stop") { asked in
            let id = try asked.id("id")
            guard let work = asked.engine.pluginWork.first(where: { $0.id == id }) else { throw Asked.missing("That plugin is done already.") }
            work.stop()
            return [:]
        }
        action(router, "/api/alert/dismiss") { asked in
            asked.engine.alert = nil
            return [:]
        }
        action(router, "/api/questions/{id}") { asked in
            guard let id = UUID(uuidString: asked.parameters.get("id") ?? "") else { throw Asked.wrong("That isn't a question's id.") }
            switch asked.server.front.answer(id, choice: try asked.string("choice"), remember: try asked.bool("remember", or: false)) {
            case .taken: return [:]
            case .gone: throw Asked.missing("That question has been answered already.")
            case .notAChoice: throw Asked.wrong("That isn't one of the question's choices.")
            }
        }
    }
}
