#if canImport(SonusLibriServer)
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
import Hummingbird
import HTTPTypes
import HummingbirdTesting
import NIOCore
import AudiobookCore
import AudiobookEngine
import ServerClient
import SonusLibriServer

/// Carries the client's requests to a test server, as the network would.
struct TestCarrier: RemoteCarrier {
    let client: any TestClientProtocol

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        var headers: HTTPFields = [HTTPField.Name("Host")!: request.url?.port.map { "\(request.url?.host ?? ""):\($0)" } ?? request.url?.host ?? ""]
        for (name, value) in request.allHTTPHeaderFields ?? [:] {
            if let field = HTTPField.Name(name) { headers[field] = value }
        }
        var path = request.url?.path ?? "/"
        if let query = request.url?.query { path += "?" + query }
        let answer = try await client.execute(uri: path, method: HTTPRequest.Method(request.httpMethod ?? "GET") ?? .get, headers: headers,
                                              body: request.httpBody.map { ByteBuffer(data: $0) })
        return (Data(buffer: answer.body), Int(answer.status.code))
    }
}

/// A server that can't be reached.
struct NoCarrier: RemoteCarrier {
    func send(_ request: URLRequest) async throws -> (Data, Int) { throw RemoteProblem(status: 0, words: "can't be reached") }
}

/// The Mac app importing CDs with a server's drive. With the other disc tests: one stand-in drive.
extension RippingDiscs {
    @Test func anAddressIsTakenAsPeopleWriteIt() {
        #expect(RemoteServer(address: "mediaserver:8080", token: "")?.base.absoluteString == "http://mediaserver:8080")
        #expect(RemoteServer(address: "  https://kirjat.example/  ", token: "")?.base.absoluteString == "https://kirjat.example")
        // A name out on the internet is asked over https unless said otherwise; a token never
        // goes there in the clear.
        #expect(RemoteServer(address: "kirjat.example.com:8443", token: "abc")?.base.absoluteString == "https://kirjat.example.com:8443")
        #expect(RemoteServer(address: "http://kirjat.example.com", token: "abc") == nil)
        #expect(RemoteServer.whyNot(address: "http://kirjat.example.com", token: "abc")?.contains("https") == true)
        #expect(RemoteServer(address: "http://kirjat.example.com", token: "") != nil, "nothing secret is sent")
        for home in ["192.168.1.20:8080", "172.20.0.4", "nas.local:8080", "nas.lan", "localhost:8080", "[fd00::1]:8080", "http://192.168.1.30:9090"] {
            #expect(RemoteServer(address: home, token: "abc")?.base.scheme == "http", "\(home)")
        }
        #expect(RemoteServer.whyNot(address: "mediaserver:8080", token: "abc") == nil && RemoteServer.whyNot(address: "", token: "") == nil)
        #expect(RemoteServer.whyNot(address: "pal velin", token: "") != nil)
        #expect(RemoteServer(address: "192.168.1.30:9090/", token: "")?.base.absoluteString == "http://192.168.1.30:9090")
        #expect(RemoteServer(address: "", token: "x") == nil && RemoteServer(address: "ftp://palvelin", token: "") == nil)
        #expect(RemoteServer(address: "pal velin", token: "") == nil)
        let asked = RemoteServer(address: "mediaserver:8080", token: " abc ")?.request("POST", "/api/discs/rip", body: ["a": 1])
        #expect(asked?.value(forHTTPHeaderField: "Authorization") == "Bearer abc" && asked?.url?.absoluteString == "http://mediaserver:8080/api/discs/rip")
        #expect(RemoteServer(address: "mediaserver", token: "")?.request("GET", "/api/state").value(forHTTPHeaderField: "Authorization") == nil)
    }

    /// A real server's answer with a disc its databases know: a year comes as a number.
    @Test func aRealServersStateIsRead() throws {
        let said = """
        {"revision":41,"library":{"name":"Library","books":[{"id":"0BF1E7C8-1049-4788-832C-D18C96878E62","title":"Myrskylyhty","chapters":2}]},
         "rips":[{"kind":"ripping","title":"Ripping “Myrskylyhty”","step":"Disc 1 of 11 · Track 1 of 18","fraction":0.05,"timeLeft":"2 min","canceled":false,"resumable":true,"discKey":"agV1","disc":1,"bookID":"0BF1E7C8-1049-4788-832C-D18C96878E62"}],
         "discs":{"drives":[],"lines":null,"waiting":[{"key":"k","label":"Disc 2","progress":"3 of 18 tracks","book":null}],
          "set":{"book":"0BF1E7C8-1049-4788-832C-D18C96878E62","remaining":[2,3],"count":11,"done":[1],"ripping":[]},
          "session":{"disc":"Audio CD","tracks":[{"include":true,"name":"Myrskylyhty CD01.01","number":1}],"working":false,
           "matches":[{"album":"Myrskylyhty CD01","artist":"Aarni Vuorela","discNumber":1,"id":"1A06344A-059F-467F-B4ED-8B02064C36C7","service":"freedb (dBpoweramp)","year":2011},
                      {"album":"Toinen","artist":"","id":"2B","service":"MusicBrainz","year":"2009"},{"album":"Kolmas","artist":"","id":"3C","service":"CD-Text"}],
           "chosen":"1A06344A-059F-467F-B4ED-8B02064C36C7","target":"0BF1E7C8-1049-4788-832C-D18C96878E62","title":"Myrskylyhty","author":"Aarni Vuorela",
           "narrator":"Toivo Rinne","number":1,"discCount":"11","discLabel":"Disc 1 of 11","importing":false,"canImport":true,"askAgain":false,
           "askAgainText":"This disc is in the library already.","editions":[],"audio":{},"music":false}}}
        """
        let state = try JSONDecoder().decode(RemoteState.self, from: Data(said.utf8))
        #expect(state.discs.session?.matches.map(\.year) == ["2011", "2009", nil])
        #expect(state.rips.first?.fraction == 0.05 && state.discs.set?.count == 11 && state.discs.waiting.first?.label == "Disc 2")
        #expect(state.books.first?.title == "Myrskylyhty")
    }

    @Test func theRowOfDiscsSaysWhereEachStands() {
        let row = DiscDots.row(count: 4, done: [1, 3, 2], now: [2])
        #expect(row.map(\.number) == [1, 2, 3, 4] && row.map(\.state) == [.done, .now, .done, .todo])
        #expect(DiscDots.row(count: nil, done: [2], now: [5]).map(\.number) == [2, 5])
        #expect(DiscDots.row(count: nil, done: [], now: []).isEmpty && DiscDots.row(count: 0, done: [], now: []).isEmpty)
        #expect(DiscDots.row(count: 2_000_000_000, done: [-3, 5000], now: [1]).count == 999)
    }

    /// A disc for a book that has discs already, with no set running: they show at once.
    @Test func theRowShowsABooksDiscsBeforeTheImportStarts() throws {
        let said = """
        {"waiting":[],"set":null,"session":{"disc":"Audio CD","tracks":[],"working":false,"matches":[],"target":"0BF1E7C8-1049-4788-832C-D18C96878E62",
         "title":"Myrskylyhty","author":"","narrator":"","number":5,"done":[1,2,3,4],"ripping":[],"discCount":"6","discLabel":"","importing":false,
         "canImport":true,"askAgain":false,"askAgainText":"","editions":[],"audio":{},"music":false}}
        """
        let discs = try JSONDecoder().decode(RemoteState.Discs.self, from: Data(said.utf8))
        #expect(discs.row.map(\.state) == [.done, .done, .done, .done, .now, .todo])
    }

    @Test func aDiscIsImportedThroughTheClient() async throws {
        try await Self.served { client, server in
            let engine = server.engine
            AppSettings.shared.continueDiscs = true
            let remote = try #require(RemoteServer(address: "localhost:8080", token: ""))
            let carrier = TestCarrier(client: client)
            let empty = try await remote.state(carrier)
            #expect(empty.discs.session == nil && empty.rips.isEmpty)

            let first = FakeDiscReader.shared.insert(tracks: 3, table: 51)
            #expect(await FakePlatform.wait { engine.cdImport.toc != nil && !engine.cdImport.working })
            try await remote.act("discs/session", ["title": "Etäkirja", "author": "Tekijä", "discCount": 2], carrier)
            let found = try #require(try await remote.state(carrier).discs.session)
            #expect(found.title == "Etäkirja" && found.author == "Tekijä" && found.number == 1 && found.discCount == "2")
            #expect(found.tracks.count == 3 && found.canImport && !found.importing)

            let confirmed = try await remote.confirm(mac: "m1", carrier)
            #expect(confirmed == nil, "nothing to ask before this disc is imported")
            #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && FakeDiscReader.shared.ejected == [first.url] })
            let after = try await remote.state(carrier)
            let set = try #require(after.discs.set)
            #expect(set.count == 2 && set.done == [1] && set.ripping.isEmpty && set.remaining == [2])
            #expect(after.books.contains { $0.id == set.book && $0.title == "Etäkirja" })
            #expect(after.discs.lines?.first?.contains("Insert disc 2") == true)
        }
    }

    /// Ripping to this Mac with the server's drive (#204): the disc is ripped there, and its
    /// book comes over into this library with each file as it is.
    @Test func aDiscRippedOnTheServerIsTakenIntoThisLibrary() async throws {
        try await Self.served { client, server in
            let engine = server.engine
            AppSettings.shared.continueDiscs = true
            let remote = try #require(RemoteServer(address: "localhost:8080", token: ""))
            let carrier = TestCarrier(client: client)
            let first = FakeDiscReader.shared.insert(tracks: 3, table: 61)
            #expect(await FakePlatform.wait { engine.cdImport.toc != nil && !engine.cdImport.working })
            try await remote.act("discs/session", ["title": "Kotiin", "author": "Tekijä", "discCount": 2], carrier)
            _ = try await remote.confirm(mac: "m1", carrier)
            #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && FakeDiscReader.shared.ejected.contains(first.url) })
            let set = try #require(try await remote.state(carrier).discs.set)
            let served = try await remote.book(set.book, carrier)
            #expect(served.metadata.title == "Kotiin" && served.discCount == 2 && !served.chapters.isEmpty)
            #expect(!RemoteCopy.isComplete(served, askingForMore: false), "disc 2 is still to come")

            let here = FakePlatform.engine().engine
            defer { here.closeLibrary() }
            let id = try await here.takeRemoteBook(served, existing: nil, audio: { file, url in
                try await remote.download("/api/files/\(file.id.uuidString)/original", to: url, carrier)
            }, cover: { nil })
            let taken = try #require(here.data.books.first { $0.id == id })
            #expect(id != served.id && taken.metadata.title == "Kotiin" && taken.discCount == 2 && taken.chapters.count == served.chapters.count)
            let original = try Data(contentsOf: engine.audioURL(served.chapters[0].files[0]))
            #expect(try Data(contentsOf: here.audioURL(taken.chapters[0].files[0])) == original, "the file comes over as it is")

            // Asked again with nothing new on the server: nothing is brought, nothing changes.
            var asked = 0
            let again = try await here.takeRemoteBook(served, existing: id, audio: { _, _ in asked += 1 }, cover: { nil })
            #expect(again == id && asked == 0 && here.data.books.filter { $0.metadata.title == "Kotiin" }.count == 1)
            // Paths that mean something only on the server don't come along.
            var odd = served
            odd.chapters[0].files[0].storedName = "/srv/library/../.."
            odd.chapters[0].files[0].originalPath = "/home/someone/kirja.mp3"
            let kept = RemoteCopy.local(odd, existing: nil, stored: [:], cover: nil).chapters[0].files[0]
            #expect(kept.storedName == "Untitled" && kept.originalPath == nil)
            #expect(taken.chapters.flatMap(\.files).allSatisfy { $0.originalPath == nil })
            let nowhere = here.importedFolder.appendingPathComponent("nothing.flac")
            await #expect(throws: RemoteProblem.self) { try await remote.download("/api/files/\(UUID().uuidString)/original", to: nowhere, carrier) }
            #expect(!FileManager.default.fileExists(atPath: nowhere.path), "a file the server doesn't have leaves nothing behind")
        }
    }

    @Test func whatTheServerRefusesIsSaidInItsWords() async throws {
        try await Self.served { client, _ in
            let remote = try #require(RemoteServer(address: "localhost:8080", token: ""))
            let carrier = TestCarrier(client: client)
            do {
                try await remote.act("discs/eject", [:], carrier)
                Issue.record("ejecting an empty drive is refused")
            } catch let error as RemoteProblem {
                #expect(error.status == 409 && !error.words.isEmpty && !error.words.contains("{"))
            }
            await #expect(throws: RemoteProblem.self) { try await remote.act("discs/no-such-thing", [:], carrier) }
        }
        // A server with a password and no token sent: said so, not a decoding failure.
        try await TestServer.withServer(listen: "0.0.0.0") { client, _ in
            _ = try await client.ask(.post, "/api/setup/access", json: ["choice": "password", "password": "hyvin pitkä salasana"])
            let remote = try #require(RemoteServer(address: "localhost:8080", token: "wrong"))
            do {
                _ = try await remote.state(TestCarrier(client: client))
                Issue.record("a wrong token is refused")
            } catch let error as RemoteProblem {
                #expect(error.status == 401 && error.words.contains("token"))
            }
        }
    }

    /// The Mac's status icon for the server: is it up, and does it know the token?
    @Test func theServersStandingIsTold() async throws {
        let noon = Date(timeIntervalSince1970: 1_800_000_000)
        try await TestServer.withServer(listen: "0.0.0.0", access: "password") { client, _ in
            let signedIn = try await client.ask(.post, "/api/session", json: ["password": "testien salasana"])
            let made = try await client.ask(.post, "/api/access/token", cookie: try #require(signedIn.cookie))
            let token = try #require(made.json["token"] as? String)
            let known = try #require(RemoteServer(address: "localhost:8080", token: token))
            let up = await known.standing(after: nil, now: noon, TestCarrier(client: client))
            #expect(up.standing == .up && up.words == "Connected" && up.lastSeen == noon, "got \(up)")
            let unknown = try #require(RemoteServer(address: "localhost:8080", token: "wrong"))
            let refused = await unknown.standing(after: up, now: noon.addingTimeInterval(60), TestCarrier(client: client))
            #expect(refused.standing == .trouble && refused.detail.contains("token"), "got \(refused)")
            let gone = await known.standing(after: up, now: noon.addingTimeInterval(60), NoCarrier())
            #expect(gone.standing == .away && gone.words == "Not answering" && gone.lastSeen == noon, "got \(gone)")
        }
        try await TestServer.with { client, _ in
            let here = try #require(RemoteServer(address: "localhost:8080", token: ""))
            let up = await here.standing(after: nil, now: noon, TestCarrier(client: client))
            #expect(up.standing == .up, "a server on this computer only asks for no token: \(up)")
        }
    }
}
#endif
