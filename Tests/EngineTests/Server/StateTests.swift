#if canImport(SonusLibriServer)
import Foundation
import Testing
import HummingbirdTesting
import AudiobookCore
import AudiobookEngine
import SonusLibriServer

@MainActor @Suite struct TheStateAPageGets {
    @Test func stateListsBooksWithWhatTheLibraryShows() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Seitsemän veljestä", to: engine)
            let state = try await client.ask(.get, "/api/state")
            #expect(state.status == .ok)
            let library = try #require(state.json["library"] as? [String: Any])
            let books = try #require(library["books"] as? [[String: Any]])
            let book = try #require(books.first { $0["id"] as? String == id.uuidString })
            #expect(book["title"] as? String == "Seitsemän veljestä" && book["author"] as? String == "Aleksis Kivi")
            #expect(book["chapters"] as? Int == 2 && book["seconds"] as? Double == 1200 && book["created"] as? String == "notCreated")
            #expect(state.json["revision"] as? Int != nil && state.json["activity"] is NSNull)
            #expect(state.json["canUndo"] as? Bool == true, "adding can be undone")
            #expect(state.json["update"] is NSNull, "nothing newer is known")
            engine.updates.picture(NewerVersion(version: "99.0 (9999)", page: URL(string: "https://github.com/mleinus/sonuslibri/releases")!))
            let update = try await client.ask(.get, "/api/state").json["update"] as? [String: Any]
            #expect(update?["version"] as? String == "99.0 (9999)" && update?["page"] as? String == "https://github.com/mleinus/sonuslibri/releases")
            let queue = try #require(state.json["queue"] as? [String: Any])
            #expect(queue["paused"] as? Bool == false && (queue["creating"] as? [String])?.isEmpty == true)
        }
    }

    @Test func aBookComesWithItsChaptersAndWhatFollowsFromThem() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Kalevala", to: engine)
            let answer = try await client.ask(.get, "/api/books/\(id.uuidString)")
            #expect(answer.status == .ok)
            let book = try #require(answer.json["book"] as? [String: Any])
            let chapters = try #require(book["chapters"] as? [[String: Any]])
            #expect(chapters.count == 2 && (book["metadata"] as? [String: Any])?["title"] as? String == "Kalevala")
            #expect(answer.json["created"] as? String == "notCreated" && answer.json["seconds"] as? Double == 1200)
            let none = try await client.ask(.get, "/api/books/\(UUID().uuidString)")
            #expect(none.status == .notFound && none.words.contains("book"))
            let odd = try await client.ask(.get, "/api/books/not-an-id")
            #expect(odd.status == .badRequest || odd.status == .notFound)
        }
    }
}

@MainActor @Suite struct LiveUpdates {
    /// Collects what one page is sent.
    final class Page: @unchecked Sendable {
        private let lock = NSLock()
        private var got: [ServerEvent] = []
        private var over = false
        private var task: Task<Void, Never>?

        init(_ events: AsyncStream<ServerEvent>) {
            task = Task { [weak self] in
                for await event in events { self?.lock.withLock { self?.got.append(event) } }
                self?.lock.withLock { self?.over = true }
            }
        }

        var events: [ServerEvent] { lock.withLock { got } }
        var ended: Bool { lock.withLock { over } }
        func named(_ name: String) -> [[String: Any]] {
            events.filter { $0.name == name }.map { (try? JSONSerialization.jsonObject(with: $0.data)) as? [String: Any] ?? [:] }
        }
    }

    static func server() -> (server: EngineServer, engine: LibraryEngine) {
        let (engine, _, root) = FakePlatform.engine()
        var options = ServerOptions(config: root.appendingPathComponent("config", isDirectory: true))
        options.settings = MemorySettingsStore()
        options.secrets = MemorySecretsStore()
        // One stand-in drive for all the tests: only the disc tests' servers watch it.
        options.discs = false
        return (EngineServer(engine: engine, options: options), engine)
    }

    @Test func aNewPageIsToldEverythingFirst() async throws {
        let (server, engine) = Self.server()
        _ = try await TestServer.addBook("Tuntematon sotilas", to: engine)
        let page = Page(server.events.subscribe())
        #expect(await FakePlatform.wait(seconds: 5) { !page.events.isEmpty })
        let hello = try #require(page.named("hello").first)
        let books = (hello["library"] as? [String: Any])?["books"] as? [[String: Any]]
        #expect(books?.contains { $0["title"] as? String == "Tuntematon sotilas" } == true && hello["revision"] as? Int != nil)
    }

    @Test func anEditReachesEveryOpenPage() async throws {
        let (server, engine) = Self.server()
        let id = try await TestServer.addBook("Sinuhe", to: engine)
        let (one, two) = (Page(server.events.subscribe()), Page(server.events.subscribe()))
        engine.edit { library in
            guard let at = library.bookIndex(of: id) else { return }
            library.books[at].metadata.title = "Sinuhe egyptiläinen"
        }
        #expect(await FakePlatform.wait(seconds: 5) { !one.named("book").isEmpty && !two.named("book").isEmpty })
        for page in [one, two] {
            let event = try #require(page.named("book").last)
            let book = event["book"] as? [String: Any]
            #expect(event["id"] as? String == id.uuidString && (book?["metadata"] as? [String: Any])?["title"] as? String == "Sinuhe egyptiläinen")
            let listed = ((page.named("library").last?["library"] as? [String: Any])?["books"] as? [[String: Any]])?.first { $0["id"] as? String == id.uuidString }
            #expect(listed?["title"] as? String == "Sinuhe egyptiläinen")
        }
        #expect(one.named("book").last?["revision"] as? Int == two.named("book").last?["revision"] as? Int)
    }

    @Test func manyQuickChangesArriveAsFew() async throws {
        let (server, engine) = Self.server()
        let id = try await TestServer.addBook("Muumipeikko", to: engine)
        let page = Page(server.events.subscribe())
        #expect(await FakePlatform.wait(seconds: 5) { !page.named("hello").isEmpty })
        for number in 1...100 {
            engine.edit { library in
                guard let at = library.bookIndex(of: id) else { return }
                library.books[at].metadata.title = "Muumipeikko \(number)"
            }
        }
        #expect(await FakePlatform.wait(seconds: 5) {
            ((page.named("book").last?["book"] as? [String: Any])?["metadata"] as? [String: Any])?["title"] as? String == "Muumipeikko 100"
        })
        #expect(page.named("book").count <= 3, "got \(page.named("book").count)")
    }

    @Test func aPageThatStopsReadingIsDropped() async throws {
        let (server, engine) = Self.server()
        let id = try await TestServer.addBook("Hiljainen", to: engine)
        // Never read from: what is sent piles up, and past its allowance the page is let go.
        let silent = server.events.subscribe()
        let reading = Page(server.events.subscribe())
        #expect(server.events.pages == 2)
        for number in 1...(EventHub.allowance + 10) {
            engine.edit { library in
                guard let at = library.bookIndex(of: id) else { return }
                library.books[at].metadata.title = "Hiljainen \(number)"
            }
            server.events.sendNow()
            // The page that reads gets its turn; the silent one never takes any.
            try await Task.sleep(for: .milliseconds(2))
        }
        #expect(server.events.pages == 1, "the page that reads stays")
        #expect(await FakePlatform.wait(seconds: 5) { reading.named("book").count >= EventHub.allowance })
        #expect(!reading.ended)
        withExtendedLifetime(silent) {}
    }

    @Test func progressIsSentWhileABookIsCreated() async throws {
        let (server, engine) = Self.server()
        let id = try await TestServer.addBook("Valmis kirja", to: engine)
        let page = Page(server.events.subscribe())
        engine.createAudiobooks([id])
        // The stand-in writer is done in a moment, sooner than changes are gathered for.
        #expect(engine.activity != nil)
        server.events.sendNow()
        #expect(await FakePlatform.wait { engine.activity == nil && engine.data.books.first { $0.id == id }?.createdState == .upToDate })
        #expect(await FakePlatform.wait(seconds: 5) { page.named("activity").last?["activity"] is NSNull })
        let during = page.named("activity").compactMap { $0["activity"] as? [String: Any] }
        #expect(during.contains { $0["kind"] as? String == "creating" && ($0["title"] as? String)?.isEmpty == false }, "\(during)")
        let listed = ((page.named("library").last?["library"] as? [String: Any])?["books"] as? [[String: Any]])?.first { $0["id"] as? String == id.uuidString }
        #expect(listed?["created"] as? String == "upToDate")
    }

    @Test func aPageThatLeavesIsForgotten() async throws {
        let (server, _) = Self.server()
        let task: Task<Void, Never>
        do {
            let stream = server.events.subscribe()
            task = Task { for await _ in stream {} }
        }
        #expect(server.events.pages == 1)
        // The connection closes: nobody reads the page's events any more.
        task.cancel()
        #expect(await FakePlatform.wait(seconds: 5) { server.events.pages == 0 })
    }
}
#endif
