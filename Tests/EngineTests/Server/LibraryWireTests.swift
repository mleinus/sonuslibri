#if canImport(SonusLibriServer)
import Foundation
import Testing
import HummingbirdTesting
import AudiobookCore
import AudiobookEngine
import SonusLibriServer

/// What the library's list says of each book: enough for the page to show where the book
/// stands and what to do next, without asking for the book in full.
@MainActor @Suite struct WhereABookStands {
    static func summary(_ id: UUID, _ client: any TestClientProtocol) async throws -> [String: Any] {
        let library = try #require(try await client.ask(.get, "/api/state").json["library"] as? [String: Any])
        let books = try #require(library["books"] as? [[String: Any]])
        return try #require(books.first { $0["id"] as? String == id.uuidString })
    }

    @Test func aBookSaysWhatItLacksAndItsNextStep() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Kalevala", to: engine)
            let book = try await Self.summary(id, client)
            #expect(book["issues"] as? [String] == ["cover"])
            let step = try #require(book["nextStep"] as? [String: Any])
            #expect(step["id"] as? String == "cover" && step["title"] as? String == "Choose Cover…")
            #expect(book["chapterText"] as? String == "2 chapters, one per file")
            #expect(book["addedThisSession"] as? Bool == true && book["review"] as? Bool == false)
            #expect(book["genres"] is [String] && book["discs"] as? Int == 0)
            #expect(book["year"] == nil, "a book with no year has no year")
        }
    }

    @Test func theChecklistReadsAsTheMacAppsDoes() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Kalevala", to: engine)
            let lines = try #require(try await Self.summary(id, client)["checklist"] as? [[String: Any]])
            let said = lines.map { "\($0["state"] as? String ?? "?"): \($0["text"] as? String ?? "?")" }
            #expect(said.first == "done: Title and author")
            #expect(said.contains("attention: No cover"))
            #expect(said.contains("todo: 2 chapters, one per file"))
            #expect(said.last == "todo: Not an M4B yet")
            let actions = lines.compactMap { ($0["action"] as? [String: Any])?["id"] as? String }
            // Title and author are there, so the way to the catalogues is on the details line.
            #expect(actions == ["cover", "details", "findChapters", "create"], "got \(actions)")
            #expect(lines.contains { $0["state"] as? String == "part" }, "details not needed to make the book are half done, never a warning")
        }
    }

    @Test func aBookWithNoTitleIsLookedUpFirst() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Kalevala", to: engine)
            _ = try await client.ask(.post, "/api/books/\(id.uuidString)/metadata", json: ["title": "", "genre": "Epic, Poetry", "year": 1835])
            let book = try await Self.summary(id, client)
            #expect(book["issues"] as? [String] == ["title", "cover"])
            #expect((book["nextStep"] as? [String: Any])?["id"] as? String == "details")
            let first = try #require((book["checklist"] as? [[String: Any]])?.first)
            #expect(first["state"] as? String == "attention" && first["text"] as? String == "No title")
            #expect(book["genres"] as? [String] == ["Epic", "Poetry"] && book["year"] as? Int == 1835)
        }
    }

    @Test func aBookWaitingToBeMadeSaysSoAndHasNoStep() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Kalevala", to: engine)
            // A paused queue holds the book where it can be looked at.
            _ = try await client.ask(.post, "/api/queue/pause", json: ["paused": true])
            let asked = try await client.ask(.post, "/api/create", json: ["books": [id.uuidString]])
            #expect(asked.status == .ok, "got \(asked.words)")
            let book = try await Self.summary(id, client)
            #expect(book["queued"] as? Bool == true)
            let last = try #require((book["checklist"] as? [[String: Any]])?.last)
            #expect(last["state"] as? String == "waiting" && last["text"] as? String == "Waiting in the queue to be made into an M4B")
            #expect(last["action"] == nil)
            _ = try await client.ask(.post, "/api/queue/clear", json: [:])
        }
    }

    @Test func aBookSaysWhichDetailsACatalogueGave() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Kalevala", to: engine)
            let index = try #require(engine.data.books.firstIndex { $0.id == id })
            engine.data.books[index].recordSources([.title: "Finna", .author: "Finna"])
            let sources = try #require(try await client.ask(.get, "/api/books/\(id.uuidString)").json["sources"] as? [[String: Any]])
            #expect(sources.count == 1 && sources.first?["source"] as? String == "Finna")
            #expect(sources.first?["fields"] as? [String] == ["Title", "Author"])
            // A detail typed over is no longer the catalogue's.
            _ = try await client.ask(.post, "/api/books/\(id.uuidString)/metadata", json: ["author": "Elias Lönnrot"])
            let after = try #require(try await client.ask(.get, "/api/books/\(id.uuidString)").json["sources"] as? [[String: Any]])
            #expect(after.first?["fields"] as? [String] == ["Title"])
        }
    }

    @Test func detailsCanBeUpdatedOnlyWhenOnlyTheyChanged() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Kalevala", to: engine)
            let answer = try await client.ask(.post, "/api/books/\(id.uuidString)/update-details", json: [:])
            #expect(answer.status == .conflict && answer.words.contains("details"))
            let none = try await client.ask(.post, "/api/books/\(UUID().uuidString)/update-details", json: [:])
            #expect(none.status == .notFound)
        }
    }
}
#endif
