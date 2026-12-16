#if canImport(SonusLibriServer)
import Foundation
import Testing
import HummingbirdTesting
import AudiobookCore
import AudiobookEngine
import SonusLibriServer

/// Importing CDs from a page. In the suite of the other disc tests, so that one runs at a
/// time: there is one stand-in drive.
extension RippingDiscs {
    static func discs(_ client: any TestClientProtocol) async throws -> [String: Any] {
        try await client.ask(.get, "/api/state").json["discs"] as? [String: Any] ?? [:]
    }

    /// Empties the drive and lets the session finish what it was working out: the session
    /// counts on its engine being there, as it is for as long as the program runs.
    static func settle(_ engine: LibraryEngine) async {
        FakeDiscReader.shared.holdAt = nil
        FakeDiscReader.shared.removeAll()
        _ = await FakePlatform.wait(seconds: 10) { engine.cdImport.cd == nil && !engine.cdImport.working && engine.rips.isEmpty }
        try? await Task.sleep(for: .milliseconds(300))
        engine.closeLibrary()
    }

    /// A server that watches the stand-in drive. However the test ends, the drive is emptied
    /// and the session settled before the engine goes.
    static func served(_ body: @MainActor @Sendable (any TestClientProtocol, EngineServer) async throws -> Void) async throws {
        try await TestServer.withServer(discs: true) { client, server in
            do {
                try await body(client, server)
            } catch {
                await settle(server.engine)
                throw error
            }
            await settle(server.engine)
        }
    }

    static func session(_ client: any TestClientProtocol) async throws -> [String: Any] {
        try await discs(client)["session"] as? [String: Any] ?? [:]
    }

    @Test func aDiscGoingInReachesThePage() async throws {
        try await Self.served { client, server in
            let before = try await Self.discs(client)
            #expect(before["session"] is NSNull && (before["drives"] as? [[String: Any]]) != nil)
            let stream = server.events.subscribe()
            // The last word on the discs the page is sent, as its bytes.
            let heard = Task { () -> Data? in
                var last: Data?
                for await event in stream where event.name == "discs" { last = event.data }
                return last
            }
            FakeDiscReader.shared.insert(tracks: 3)
            let finished = await FakePlatform.wait(seconds: 10) { server.engine.cdImport.toc != nil && !server.engine.cdImport.working }
            #expect(finished)
            // What changed goes out a tenth of a second after it did; a busy machine may take longer.
            try await Task.sleep(for: .milliseconds(400))
            server.events.sendNow()
            try await Task.sleep(for: .milliseconds(100))
            heard.cancel()
            let told = try #require(await heard.value, "the page is told without asking")
            let object = try JSONSerialization.jsonObject(with: told) as? [String: Any]
            let session = try #require((object?["discs"] as? [String: Any])?["session"] as? [String: Any])
            #expect((session["tracks"] as? [Any])?.count == 3 && session["working"] as? Bool == false)
            #expect(session["canImport"] as? Bool == true && session["importing"] as? Bool == false)
            #expect((session["tracks"] as? [[String: Any]])?.first?["number"] as? Int == 1)
        }
    }

    @Test func lookupThenRipMakesTheBook() async throws {
        try await Self.served { client, server in
            let engine = server.engine
            let none = try await client.ask(.post, "/api/discs/rip")
            #expect(none.status == .conflict && !none.words.isEmpty, "no disc, said in words")
            let disc = FakeDiscReader.shared.insert(tracks: 3)
            #expect(await FakePlatform.wait { engine.cdImport.toc != nil && !engine.cdImport.working })
            let lookup = try await client.ask(.post, "/api/discs/lookup")
            #expect(lookup.status == .ok)
            #expect(await FakePlatform.wait { !engine.cdImport.working })
            // Looking up names the tracks anew, so the person's own names come after it.
            let named = try await client.ask(.post, "/api/discs/session", json: [
                "title": "Levyltä luettu", "author": "Sen kirjoittaja", "tracks": [["number": 2, "name": "Toinen raita"], ["number": 3, "include": false]],
            ])
            #expect(named.status == .ok, "\(named.words)")
            let session = try await Self.session(client)
            #expect(session["title"] as? String == "Levyltä luettu" && session["discLabel"] as? String != nil)
            let odd = try await client.ask(.post, "/api/discs/session", json: ["disc": 0])
            #expect(odd.status == .badRequest)

            let rip = try await client.ask(.post, "/api/discs/rip")
            #expect(rip.status == .ok, "\(rip.words)")
            #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && engine.data.books.contains { $0.metadata.title == "Levyltä luettu" && $0.chapters.count == 2 } })
            let book = try #require(engine.data.books.first { $0.metadata.title == "Levyltä luettu" })
            #expect(book.metadata.author == "Sen kirjoittaja" && book.chapters.map(\.name).contains("Toinen raita"))
            #expect(await FakePlatform.wait { FakeDiscReader.shared.ejected == [disc.url] })
        }
    }

    /// A Mac that imports with this drive is named beside the rip, and beside those of the same
    /// set; an import from the server's own page is nobody else's.
    @Test func aRipForAMacSaysWhoseItIs() async throws {
        try await Self.served { client, server in
            let engine = server.engine
            AppSettings.shared.continueDiscs = true
            _ = try await client.ask(.post, "/api/mac/hello", json: ["mac": "m1", "name": "Studio Mac", "version": "1.9 (29)"])
            @MainActor func rip(_ table: Int, asked: Bool = true, mac: String? = nil) async throws -> String? {
                FakeDiscReader.shared.holdAt = 1
                FakeDiscReader.shared.insert(tracks: 3, table: table)
                #expect(await FakePlatform.wait { engine.cdImport.toc != nil && !engine.cdImport.working || !engine.rips.isEmpty })
                if asked {
                    _ = try await client.ask(.post, "/api/discs/session", json: ["title": "Levy \(table)", "author": "Tekijä", "discCount": table == 31 ? 2 : 1])
                    let confirm = if let mac { try await client.ask(.post, "/api/discs/confirm", json: ["mac": mac]) }
                        else { try await client.ask(.post, "/api/discs/confirm") }
                    #expect(confirm.status == .ok, "\(confirm.words)")
                }
                #expect(await FakePlatform.wait { !engine.rips.isEmpty })
                let name = (try await client.ask(.get, "/api/state").json["rips"] as? [[String: Any]])?.first?["askedBy"] as? String
                FakeDiscReader.shared.holdAt = nil
                #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty })
                return name
            }
            #expect(try await rip(31, mac: "m1") == "Studio Mac")
            #expect(try await rip(32, asked: false) == "Studio Mac", "the set's next disc, ripped by itself")
            #expect(try await rip(33) == nil, "this one was asked for on the server's page")
            #expect(try await rip(34, mac: "m2") == "your Mac", "one that hasn't said its name")
        }
    }

    /// A count sent as text is held to the same numbers as one sent as a number.
    @Test func aDiscCountAsTextIsANumberNoSetCouldNotHave() async throws {
        try await Self.served { client, server in
            let engine = server.engine
            FakeDiscReader.shared.insert(tracks: 2, table: 77)
            #expect(await FakePlatform.wait { engine.cdImport.toc != nil && !engine.cdImport.working })
            for bad in ["9999", "1e3", "0", "-4", "x"] {
                let answer = try await client.ask(.post, "/api/discs/session", json: ["discCount": bad])
                #expect(answer.status == .badRequest, "\(bad): \(answer.words)")
            }
            let good = try await client.ask(.post, "/api/discs/session", json: ["discCount": " 12 "])
            let none = try await client.ask(.post, "/api/discs/session", json: ["discCount": ""])
            #expect(good.status == .ok && none.status == .ok && engine.cdImport.discCountText == "")
        }
    }

    @Test func aSecondDiscJoinsTheSet() async throws {
        try await Self.served { client, server in
            let engine = server.engine
            AppSettings.shared.continueDiscs = true
            let first = FakeDiscReader.shared.insert(tracks: 3, table: 11)
            #expect(await FakePlatform.wait { engine.cdImport.toc != nil && !engine.cdImport.working })
            _ = try await client.ask(.post, "/api/discs/session", json: ["title": "Kahden levyn kirja", "author": "Tekijä", "discCount": 2])
            let confirm = try await client.ask(.post, "/api/discs/confirm")
            #expect(confirm.status == .ok && confirm.json["askAgain"] as? Bool == false, "\(confirm.words)")
            #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && FakeDiscReader.shared.ejected == [first.url] })
            // No disc in the drive now: the set still says which book waits for which discs.
            let between = try await Self.discs(client)
            let set = between["set"] as? [String: Any]
            #expect(between["session"] is NSNull && set?["book"] as? String != nil && set?["remaining"] as? [Int] == [2])
            // Every disc of the set and where it stands, for the row of discs the page shows.
            #expect(set?["count"] as? Int == 2 && set?["done"] as? [Int] == [1] && set?["ripping"] as? [Int] == [])
            #expect((between["lines"] as? [String])?.first?.contains("Insert disc 2") == true)

            let second = FakeDiscReader.shared.insert(tracks: 2, table: 12)
            #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && FakeDiscReader.shared.ejected == [first.url, second.url] })
            let book = try #require(engine.data.books.first { $0.metadata.title == "Kahden levyn kirja" })
            #expect(book.chapters.count == 5 && book.chapters.flatMap(\.files).map(\.disc) == [1, 1, 1, 2, 2])
            let ended = try await client.ask(.post, "/api/discs/end-set")
            let after = try await Self.discs(client)
            #expect(ended.status == .ok && after["set"] is NSNull)
        }
    }

    /// A disc put in for a book that has discs already, with no set running (the book was left
    /// and come back to): the row of discs shows those it has before the import starts.
    @Test func aDiscForABookSaysWhichDiscsTheBookHas() async throws {
        try await Self.served { client, server in
            let engine = server.engine
            AppSettings.shared.continueDiscs = false
            let first = FakeDiscReader.shared.insert(tracks: 3, table: 11)
            #expect(await FakePlatform.wait { engine.cdImport.toc != nil && !engine.cdImport.working })
            _ = try await client.ask(.post, "/api/discs/session", json: ["title": "Kolmen levyn kirja", "author": "Tekijä", "discCount": 3])
            _ = try await client.ask(.post, "/api/discs/confirm")
            #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && FakeDiscReader.shared.ejected == [first.url] })
            _ = try await client.ask(.post, "/api/discs/end-set")
            let book = try #require(engine.data.books.first { $0.metadata.title == "Kolmen levyn kirja" })

            FakeDiscReader.shared.insert(tracks: 2, table: 12)
            #expect(await FakePlatform.wait { engine.cdImport.toc != nil && !engine.cdImport.working })
            _ = try await client.ask(.post, "/api/discs/session", json: ["target": book.id.uuidString, "disc": 2])
            let discs = try await Self.discs(client), session = try await Self.session(client)
            #expect(discs["set"] is NSNull && session["target"] as? String == book.id.uuidString)
            #expect(session["done"] as? [Int] == [1] && session["ripping"] as? [Int] == [], "got \(session["done"] ?? "nothing")")
            #expect(session["number"] as? Int == 2, "the number chosen is the disc's")
            let new = try await client.ask(.post, "/api/discs/session", json: ["target": CDImportSession.newBook])
            #expect(new.status == .ok)
            #expect(try await Self.session(client)["done"] as? [Int] == [], "a new book has no discs yet")
        }
    }

    /// Rips the disc in the drive until its second track, then stops as the program does when
    /// it is told to end: what is done is kept. The disc's key.
    static func cutShort(_ title: String, _ client: any TestClientProtocol, _ engine: LibraryEngine) async throws -> String {
        _ = try await client.ask(.post, "/api/discs/session", json: ["title": title, "author": "Tekijä"])
        FakeDiscReader.shared.holdAt = 2
        _ = try await client.ask(.post, "/api/discs/rip")
        _ = await FakePlatform.wait(seconds: Self.patience) { FakeDiscReader.shared.isHolding }
        let key = engine.rips.first?.discKey ?? ""
        engine.quitting = true
        for rip in engine.rips { rip.canceled = true }
        _ = await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty }
        engine.quitting = false
        FakeDiscReader.shared.holdAt = nil
        return key
    }

    @Test func stoppingARipDropsTheDisc() async throws {
        try await Self.served { client, server in
            let engine = server.engine
            FakeDiscReader.shared.insert(tracks: 3, table: 21)
            #expect(await FakePlatform.wait { engine.cdImport.toc != nil && !engine.cdImport.working })

            // Stop drops the disc, as on the Mac: half a disc would leave a gap in the set.
            _ = try await client.ask(.post, "/api/discs/session", json: ["title": "Kesken jäänyt", "author": "Tekijä"])
            FakeDiscReader.shared.holdAt = 2
            _ = try await client.ask(.post, "/api/discs/rip")
            #expect(await FakePlatform.wait(seconds: Self.patience) { FakeDiscReader.shared.isHolding })
            let running = try await client.ask(.get, "/api/state").json["rips"] as? [[String: Any]]
            let key = try #require(running?.first?["discKey"] as? String)
            let stop = try await client.ask(.post, "/api/rips/\(key)/stop")
            #expect(stop.status == .ok, "\(stop.words)")
            #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty })
            #expect(engine.waitingRips.isEmpty && !engine.data.books.contains { $0.metadata.title == "Kesken jäänyt" && !$0.chapters.isEmpty })
            let early = try await client.ask(.post, "/api/rips/\(key)/continue")
            #expect(early.status == .notFound)
        }
    }

    @Test func aDiscCutShortIsContinuedFromThePage() async throws {
        try await Self.served { client, server in
            let engine = server.engine
            FakeDiscReader.shared.insert(tracks: 3, table: 22)
            #expect(await FakePlatform.wait { engine.cdImport.toc != nil && !engine.cdImport.working })
            // The program ending keeps what is done; the disc is continued from the page.
            let key = try await Self.cutShort("Kesken jäänyt", client, engine)
            #expect(!key.isEmpty)
            let waiting = try await Self.discs(client)["waiting"] as? [[String: Any]]
            #expect(waiting?.first?["key"] as? String == key && (waiting?.first?["label"] as? String)?.contains("Kesken jäänyt") == true)
            let go = try await client.ask(.post, "/api/rips/\(key)/continue")
            #expect(go.status == .ok, "\(go.words)")
            #expect(await FakePlatform.wait(seconds: Self.patience) {
                engine.rips.isEmpty && engine.waitingRips.isEmpty && engine.data.books.contains { $0.metadata.title == "Kesken jäänyt" && $0.chapters.count == 3 }
            })
            #expect(FakeDiscReader.shared.reads.suffix(2) == [2, 3], "the track already in isn't read again")
            let none = try await client.ask(.post, "/api/rips/\(key)/continue")
            let lost = try await client.ask(.post, "/api/rips/eiole/discard")
            #expect(none.status == .notFound && lost.status == .notFound)
        }
    }

    @Test func theProgramEndingKeepsWhatIsRipped() async throws {
        try await Self.served { client, server in
            let engine = server.engine
            FakeDiscReader.shared.insert(tracks: 3, table: 41)
            #expect(await FakePlatform.wait { engine.cdImport.toc != nil && !engine.cdImport.working })
            _ = try await client.ask(.post, "/api/discs/session", json: ["title": "Sammutettu kesken", "author": "Tekijä"])
            FakeDiscReader.shared.holdAt = 2
            _ = try await client.ask(.post, "/api/discs/rip")
            #expect(await FakePlatform.wait(seconds: Self.patience) { FakeDiscReader.shared.isHolding })
            let began = Date()
            await endWork(of: engine)
            #expect(engine.rips.isEmpty && Date().timeIntervalSince(began) < 8, "wound up in the time a container is given")
            #expect(engine.waitingRips.first?.title == "Sammutettu kesken" && engine.waitingRips.first?.done.map(\.job) == [1])
            engine.quitting = false
        }
    }

    @Test func aHalfRippedDiscIsThrownAway() async throws {
        try await Self.served { client, server in
            let engine = server.engine
            FakeDiscReader.shared.insert(tracks: 3, table: 31)
            #expect(await FakePlatform.wait { engine.cdImport.toc != nil && !engine.cdImport.working })
            let key = try await Self.cutShort("Hylättävä", client, engine)
            #expect(engine.waitingRips.map(\.discKey) == [key])
            let discard = try await client.ask(.post, "/api/rips/\(key)/discard")
            #expect(discard.status == .ok && engine.waitingRips.isEmpty, "\(discard.words)")
            #expect(!engine.data.books.contains { $0.metadata.title == "Hylättävä" }, "the disc was all the book had")
            let eject = try await client.ask(.post, "/api/discs/eject")
            #expect(eject.status == .ok && FakeDiscReader.shared.ejected.count == 1, "\(eject.status) \(eject.words) \(engine.cdImport.cd == nil) \(engine.cdImport.importing)")
        }
    }

    @Test func aDriveTheAccountCannotOpenSaysWhy() async throws {
        try await Self.served { client, server in
            let drives = try await client.ask(.get, "/api/drives").json["drives"] as? [[String: Any]]
            #expect(drives?.count == 2)
            #expect(drives?.first?["device"] as? String == "/dev/sr0" && drives?.first?["canOpen"] as? Bool == true && drives?.first?["name"] as? String == "FAKE DRIVE 1.0")
            #expect(drives?.last?["canOpen"] as? Bool == false && (drives?.last?["why"] as? String)?.contains("/dev/sr1") == true)
        }
    }
}
#endif
