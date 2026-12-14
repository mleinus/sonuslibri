#if canImport(SonusLibriServer)
import Foundation
import Testing
import HummingbirdTesting
import AudiobookCore
import AudiobookEngine
import SonusLibriServer

@MainActor @Suite struct ActingThroughTheAPI {
    static func book(_ id: UUID, in engine: LibraryEngine) throws -> Book {
        try #require(engine.data.books.first { $0.id == id })
    }

    @Test func detailsAreChangedAndUndone() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Alastalon salissa", to: engine)
            let answer = try await client.ask(.post, "/api/books/\(id)/metadata",
                                              json: ["title": "Alastalon salissa I", "narratedBy": "Lasse Kuusela", "seriesName": "Alastalo", "year": 1933])
            #expect(answer.status == .ok && answer.json["revision"] as? Int != nil, "\(answer.words)")
            var book = try Self.book(id, in: engine)
            #expect(book.metadata.title == "Alastalon salissa I" && book.metadata.narratedBy == "Lasse Kuusela")
            #expect(book.metadata.seriesName == "Alastalo" && book.metadata.year == 1933 && book.metadata.author == "Aleksis Kivi", "what wasn't named is kept")
            // null takes a value away.
            _ = try await client.ask(.post, "/api/books/\(id)/metadata", json: ["seriesName": NSNull()])
            #expect(try Self.book(id, in: engine).metadata.seriesName == nil)
            _ = try await client.ask(.post, "/api/undo")
            _ = try await client.ask(.post, "/api/undo")
            book = try Self.book(id, in: engine)
            #expect(book.metadata.title == "Alastalon salissa" && book.metadata.narratedBy.isEmpty)
            _ = try await client.ask(.post, "/api/redo")
            #expect(try Self.book(id, in: engine).metadata.title == "Alastalon salissa I")
            let odd = try await client.ask(.post, "/api/books/\(id)/metadata", json: ["title": 12])
            #expect(odd.status == .badRequest && !odd.words.isEmpty)
            let none = try await client.ask(.post, "/api/books/\(UUID())/metadata", json: ["title": "x"])
            #expect(none.status == .notFound)
        }
    }

    @Test func aBooksOutputChoicesAreChanged() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Asetukset", to: engine)
            let before = try Self.book(id, in: engine).audiobookOptions
            let answer = try await client.ask(.post, "/api/books/\(id)/options", json: ["levelVolume": !before.levels])
            #expect(answer.status == .ok, "\(answer.words)")
            #expect(try Self.book(id, in: engine).audiobookOptions.levels == !before.levels)
            // What a book would be made into follows from them.
            let shown = try await client.ask(.get, "/api/books/\(id)")
            #expect((shown.json["parts"] as? [[String: Any]])?.count == 1 && (shown.json["audio"] as? String)?.isEmpty == false)
            #expect(shown.json["estimatedBytes"] as? Int != nil)
        }
    }

    @Test func chaptersAreRenamedJoinedSplitAddedAndRemoved() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Luvut", to: engine)
            var chapters = try Self.book(id, in: engine).chapters
            let renamed = try await client.ask(.post, "/api/books/\(id)/chapters/rename", json: ["chapter": chapters[0].id.uuidString, "name": "Prologi"])
            #expect(renamed.status == .ok, "\(renamed.words)")
            #expect(try Self.book(id, in: engine).chapters[0].name == "Prologi")

            _ = try await client.ask(.post, "/api/books/\(id)/chapters/join", json: ["selection": chapters.map(\.id.uuidString)])
            chapters = try Self.book(id, in: engine).chapters
            #expect(chapters.count == 1 && chapters[0].files.count == 2)

            _ = try await client.ask(.post, "/api/books/\(id)/chapters/split", json: ["selection": [chapters[0].id.uuidString]])
            #expect(try Self.book(id, in: engine).chapters.count == 2)

            _ = try await client.ask(.post, "/api/books/\(id)/chapters/add", json: ["name": "Keskellä", "at": 300])
            chapters = try Self.book(id, in: engine).chapters
            #expect(chapters.count == 3 && chapters[1].name == "Keskellä")

            let file = chapters[0].files[0]
            _ = try await client.ask(.post, "/api/books/\(id)/files/rename", json: ["file": file.id.uuidString, "name": "Ensimmäinen"])
            #expect(try Self.book(id, in: engine).chapters[0].files[0].name == "Ensimmäinen")

            _ = try await client.ask(.post, "/api/books/\(id)/chapters/remove", json: ["selection": [chapters[2].id.uuidString]])
            #expect(try Self.book(id, in: engine).chapters.count == 2)

            _ = try await client.ask(.post, "/api/books/\(id)/chapters/renumber", json: ["format": "Luku {number}", "startNumber": 5])
            #expect(try Self.book(id, in: engine).chapters.map(\.name) == ["Luku 5", "Luku 6"])
            let lost = try await client.ask(.post, "/api/books/\(id)/chapters/rename", json: ["chapter": UUID().uuidString, "name": "x"])
            #expect(lost.status == .notFound)
        }
    }

    @Test func numbersNoBookCouldHaveAreRefused() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Rajat", to: engine)
            let names = try Self.book(id, in: engine).chapters.map(\.name)
            for odd: [String: Any] in [["startNumber": Int.max], ["startNumber": -1], ["digits": 4_000_000_000], ["digits": 0]] {
                let answer = try await client.ask(.post, "/api/books/\(id)/chapters/renumber", json: odd)
                #expect(answer.status == .badRequest && !answer.words.isEmpty, "\(odd)")
            }
            #expect(try Self.book(id, in: engine).chapters.map(\.name) == names)
            for odd: [String: Any] in [["partCount": 0], ["partCount": Int.max], ["audio": ["dataRate": -5]], ["audio": ["channels": 40]], ["audio": ["sampleRate": 1e12]]] {
                let answer = try await client.ask(.post, "/api/books/\(id)/options", json: odd)
                #expect(answer.status == .badRequest && !answer.words.isEmpty, "\(odd)")
            }
            let fine = try await client.ask(.post, "/api/books/\(id)/options", json: ["partCount": 3])
            #expect(fine.status == .ok && engine.data.books.first { $0.id == id }?.audiobookOptions.partCount == 3)
            let year = try await client.ask(.post, "/api/books/\(id)/metadata", json: ["year": 123_456_789])
            #expect(year.status == .badRequest)
        }
    }

    @Test func booksAreMadeMovedAndRemoved() async throws {
        try await TestServer.with { client, engine in
            let first = try await TestServer.addBook("Ensimmäinen", to: engine)
            let second = try await TestServer.addBook("Toinen", to: engine)
            let move = try await client.ask(.post, "/api/books/move", json: ["ids": [second.uuidString], "to": 0])
            #expect(move.status == .ok, "\(move.words)")
            let odd = try await client.ask(.post, "/api/books/move", json: ["ids": [second.uuidString], "to": true])
            #expect(odd.status == .badRequest, "true is not a place")
            #expect(engine.data.books.map(\.id).firstIndex(of: second)! < engine.data.books.map(\.id).firstIndex(of: first)!)

            // The second chapter of a book becomes a book of its own.
            let chapter = try Self.book(first, in: engine).chapters[1]
            let made = try await client.ask(.post, "/api/books", json: ["book": first.uuidString, "selection": [chapter.id.uuidString]])
            let new = try #require(UUID(uuidString: made.json["book"] as? String ?? ""))
            let moved = try Self.book(new, in: engine).chapters.map(\.id), left = try Self.book(first, in: engine).chapters.count
            #expect(moved == [chapter.id] && left == 1)

            let choices = try await client.ask(.post, "/api/books/remove-choices", json: ["ids": [second.uuidString]])
            #expect(choices.json["working"] as? Int != nil && choices.json["audiobooks"] as? Int == 0)
            _ = try await client.ask(.post, "/api/books/remove", json: ["ids": [second.uuidString]])
            #expect(!engine.data.books.contains { $0.id == second })
            _ = try await client.ask(.post, "/api/undo")
            #expect(engine.data.books.contains { $0.id == second })
        }
    }

    @Test func twoPagesEditingOneBookBothLand() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Kaksi sivua", to: engine)
            async let one = client.ask(.post, "/api/books/\(id)/metadata", json: ["title": "Kaksi sivua, yksi kirja"])
            async let two = client.ask(.post, "/api/books/\(id)/metadata", json: ["narratedBy": "Toinen sivu"])
            let (a, b) = try await (one, two)
            #expect(a.status == .ok && b.status == .ok && a.json["revision"] as? Int != b.json["revision"] as? Int)
            let book = try Self.book(id, in: engine)
            #expect(book.metadata.title == "Kaksi sivua, yksi kirja" && book.metadata.narratedBy == "Toinen sivu")
        }
    }

    @Test func createMakesTheBookAndTheQueueCanWait() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Tehtävä kirja", to: engine)
            _ = try await client.ask(.post, "/api/queue/pause", json: ["paused": true])
            #expect(engine.queuePaused)
            _ = try await client.ask(.post, "/api/queue/pause", json: ["paused": false])
            let answer = try await client.ask(.post, "/api/create", json: ["books": [id.uuidString]])
            #expect(answer.status == .ok, "\(answer.words)")
            #expect(await FakePlatform.wait { engine.activity == nil && engine.data.books.first { $0.id == id }?.createdState == .upToDate })
            let empty = try await client.ask(.post, "/api/create", json: ["books": [UUID().uuidString]])
            #expect(empty.status == .conflict && !empty.words.isEmpty, "nothing that can be made")
        }
    }

    @Test func workIsStoppedAndAnAlertPutAway() async throws {
        try await TestServer.with { client, engine in
            let work = Activity(.adding, title: "Adding File(s)")
            engine.activity = work
            _ = try await client.ask(.post, "/api/activity/stop")
            #expect(work.canceled)
            engine.activity = nil
            engine.alert = WindowAlert(title: "Couldn't add", message: "The folder is empty.")
            let shown = try await client.ask(.get, "/api/state")
            #expect((shown.json["alert"] as? [String: Any])?["title"] as? String == "Couldn't add")
            _ = try await client.ask(.post, "/api/alert/dismiss")
            #expect(engine.alert == nil)
        }
    }

    @Test func aQuestionWaitsForAPageAndItsAnswerIsUsed() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Kysymys", to: engine)
            let book = try Self.book(id, in: engine)
            let asked = Task { await ChapterListener.with(recogniser: FakeRecogniser()) { await engine.front.askLanguage(of: [book], in: engine) } }
            var question: [String: Any]?
            for _ in 0..<200 where question == nil {
                question = (try await client.ask(.get, "/api/state").json["questions"] as? [[String: Any]])?.first
                if question == nil { try await Task.sleep(for: .milliseconds(10)) }
            }
            let found = try #require(question)
            #expect(found["kind"] as? String == "language" && (found["books"] as? [String]) == [id.uuidString])
            let choices = try #require(found["choices"] as? [[String: Any]])
            #expect(choices.contains { $0["id"] as? String == "fi" } && choices.contains { $0["id"] as? String == "skip" })

            // An unanswered question holds up nothing else.
            let edit = try await client.ask(.post, "/api/books/\(id)/metadata", json: ["title": "Kysymys odottaa"])
            #expect(edit.status == .ok && engine.data.books.contains { $0.metadata.title == "Kysymys odottaa" })

            let wrong = try await client.ask(.post, "/api/questions/\(found["id"] as? String ?? "")", json: ["choice": "klingon"])
            #expect(wrong.status == .badRequest)
            let answer = try await client.ask(.post, "/api/questions/\(found["id"] as? String ?? "")", json: ["choice": "fi"])
            #expect(answer.status == .ok)
            #expect(await asked.value == "fi")
            let waiting = try await client.ask(.get, "/api/state").json["questions"] as? [[String: Any]]
            #expect(waiting?.isEmpty == true)
            let again = try await client.ask(.post, "/api/questions/\(found["id"] as? String ?? "")", json: ["choice": "fi"])
            #expect(again.status == .notFound, "answered once")
        }
    }

    @Test func whatBecomesOfSourcesIsAskedWithItsChoices() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Lähteet", to: engine)
            let book = try Self.book(id, in: engine)
            engine.front.askAboutSources([book], originals: ["/input/Lähteet/01.mp3"], in: engine)
            let asked = try await client.ask(.get, "/api/state").json["questions"] as? [[String: Any]]
            let question = try #require(asked?.first)
            #expect(question["kind"] as? String == "sources" && (question["title"] as? String)?.contains("Lähteet") == true)
            let choices = (question["choices"] as? [[String: Any]])?.compactMap { $0["id"] as? String }
            #expect(choices == ["clear", "clearAndTrash", "keep"])
            let answer = try await client.ask(.post, "/api/questions/\(question["id"] as? String ?? "")", json: ["choice": "keep"])
            let left = try await client.ask(.get, "/api/state").json["questions"] as? [[String: Any]]
            #expect(answer.status == .ok && left?.isEmpty == true)
            #expect(try Self.book(id, in: engine).chapters.count == 2, "kept as it was")
        }
    }
}
#endif
