#if canImport(SonusLibriServer)
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
import Hummingbird
import HTTPTypes
import HummingbirdTesting
import AudiobookCore
import AudiobookEngine
import ServerClient
import SonusLibriServer

/// What the server and a Mac lend each other: each decides for what is its own.
@MainActor @Suite struct SharingWithAMac {
    typealias Client = any TestClientProtocol

    /// A server on the network with a password; the page's cookie, and how to make a token.
    private static func withPage(clock: TestClock? = nil, _ body: @MainActor @Sendable (Client, EngineServer, String) async throws -> Void) async throws {
        try await TestServer.withServer(listen: "0.0.0.0", access: "password", clock: clock) { client, server in
            let signedIn = try await client.ask(.post, "/api/session", json: ["password": "testien salasana"])
            try await body(client, server, try #require(signedIn.cookie))
        }
    }

    private static func token(_ client: Client, _ cookie: String) async throws -> String {
        try #require(try await client.ask(.post, "/api/access/token", cookie: cookie).json["token"] as? String)
    }

    private nonisolated static func hello(_ listening: Bool = true, mac: String = "m1") -> [String: Any] {
        var hello: [String: Any] = ["mac": mac, "name": "Testikone", "version": "1.7 (27)"]
        if listening {
            hello["listening"] = ["hears": "mac-speech Mac", "listeners": 2, "languages": [["id": "fi_FI", "name": "suomi", "installed": true]]]
        }
        return hello
    }

    @Test func aNewTokenGivesNoDriveUntilItIsShared() async throws {
        try await Self.withPage { client, _, cookie in
            let token = try await Self.token(client, cookie)
            for path in ["/api/discs/recheck", "/api/discs/eject", "/api/rips/x/stop"] {
                let refused = try await client.ask(.post, path, json: [:], bearer: token)
                #expect(refused.status == .forbidden && refused.words.contains("isn't shared"), "\(path): \(refused.status) \(refused.words)")
            }
            #expect(try await client.ask(.get, "/api/drives", bearer: token).status == .forbidden)
            #expect(try await client.ask(.get, "/api/state", bearer: token).status == .ok, "the library is still there for it")
            #expect(try await client.ask(.get, "/api/drives", cookie: cookie).status == .ok, "the server's own page uses its own drive")

            let shared = try await client.ask(.put, "/api/access/sharing", cookie: cookie, json: ["drive": true])
            #expect(shared.status == .ok, "\(shared.words)")
            #expect(try await client.ask(.get, "/api/drives", bearer: token).status == .ok)
            // A new token is for the same programs: what is shared stays as chosen.
            let another = try await Self.token(client, cookie)
            #expect(try await client.ask(.get, "/api/drives", bearer: another).status == .ok)
        }
    }

    /// A Mac connected before there was anything to choose keeps the drive it has been using.
    @Test func aTokenFromBeforeSharingKeepsTheDrive() async throws {
        try await Self.withPage { client, server, cookie in
            let token = try await Self.token(client, cookie)
            server.options.settings.set(nil, forKey: "share.drive")
            #expect(try await client.ask(.get, "/api/drives", bearer: token).status == .ok)
            let view = try await client.ask(.get, "/api/access/sharing", cookie: cookie)
            #expect(view.json["drive"] as? Bool == true, "and the page shows it as shared: \(view.json)")
        }
    }

    @Test func onlyThePageChoosesWhatIsShared() async throws {
        try await Self.withPage { client, _, cookie in
            let token = try await Self.token(client, cookie)
            #expect(try await client.ask(.put, "/api/access/sharing", json: ["drive": true], bearer: token).status == .forbidden)
        }
    }

    @Test func aMacSaysHelloAndIsShownUntilItIsSilent() async throws {
        let clock = TestClock()
        try await Self.withPage(clock: clock) { client, server, cookie in
            let token = try await Self.token(client, cookie)
            let answer = try await client.ask(.post, "/api/mac/hello", json: Self.hello(), bearer: token)
            #expect(answer.json["drive"] as? Bool == false && answer.json["wantsListening"] as? Bool == false, "got \(answer.json)")
            _ = try await client.ask(.put, "/api/access/sharing", cookie: cookie, json: ["drive": true, "listening": true])
            let again = try await client.ask(.post, "/api/mac/hello", json: Self.hello(), bearer: token)
            #expect(again.json["drive"] as? Bool == true && again.json["wantsListening"] as? Bool == true, "got \(again.json)")

            func shown() async throws -> [String: Any]? {
                try await (client.ask(.get, "/api/state", cookie: cookie).json["services"] as? [[String: Any]])?.first
            }
            let up = try #require(try await shown())
            #expect(up["name"] as? String == "Testikone" && up["standing"] as? String == "up", "got \(up)")
            clock.advance(by: 61)
            server.lookAtMacs()
            let away = try #require(try await shown())
            #expect(away["standing"] as? String == "away" && away["words"] as? String == "Not answering", "got \(away)")
        }
    }

    /// The Mac as the server sees it: asks for something to hear, fetches it, says what it heard.
    @Test func whatTheServerWantsHeardIsHeardByTheMac() async throws {
        try await Self.withPage { client, server, cookie in
            let token = try await Self.token(client, cookie)
            _ = try await client.ask(.put, "/api/access/sharing", cookie: cookie, json: ["listening": true])
            #expect(server.mac.recogniser(here: nil) == nil, "no Mac has lent its listening yet")
            _ = try await client.ask(.post, "/api/mac/hello", json: Self.hello(), bearer: token)
            let borrowed = try #require(server.mac.recogniser(here: FakeRecogniser()))
            #expect(borrowed.hears.contains("mac-speech Mac") && borrowed.listeners == 2)
            #expect(await borrowed.languages().map(\.id) == ["fi_FI"])

            let sound = try FakePlatform.audioFolder("Harmaakortteli", files: ["01.mp3"]).appendingPathComponent("01.mp3")
            let heardSoFar = Heard()
            let hearing = Task {
                try await borrowed.words(in: sound, name: "01", locale: Locale(identifier: "fi_FI"), range: (10, 60),
                                         onHeard: { heardSoFar.add("\(Int($0))") }, onWords: { heardSoFar.add($0.map(\.text).joined(separator: " ")) })
            }
            let next = try await client.ask(.post, "/api/mac/next", json: ["mac": "m1"], bearer: token)
            let job = try #require(next.json["job"] as? [String: Any], "got \(next.json)")
            let id = try #require(job["id"] as? String)
            #expect(job["locale"] as? String == "fi_FI" && job["start"] as? Double == 10 && job["seconds"] as? Double == 60 && job["fileExtension"] as? String == "mp3")
            let audio = try await client.ask(.get, "/api/mac/jobs/\(id)/audio", bearer: token)
            #expect(try Data(buffer: audio.body) == Data(contentsOf: sound))
            let word: [String: Any] = ["text": "Luku", "start": 1.0, "end": 1.5], second: [String: Any] = ["text": "yksi", "start": 1.6, "end": 2.0]
            let partly = try await client.ask(.post, "/api/mac/heard", json: ["mac": "m1", "job": id, "words": [word], "upTo": 5.0], bearer: token)
            #expect(partly.json["wanted"] as? Bool == true, "got \(partly.json)")
            _ = await FakePlatform.wait { heardSoFar.all.contains("5") }
            let done = try await client.ask(.post, "/api/mac/heard", json: ["mac": "m1", "job": id, "words": [word, second], "end": "heard"], bearer: token)
            #expect(done.status == .ok)
            #expect(try await hearing.value.map(\.text) == ["Luku", "yksi"])
            #expect(heardSoFar.all == ["Luku", "5"])
            let late = try await client.ask(.post, "/api/mac/heard", json: ["mac": "m1", "job": id, "words": [], "end": "heard"], bearer: token)
            #expect(late.json["wanted"] as? Bool == false, "a job that is done is wanted no more")
            #expect(try await client.ask(.get, "/api/mac/jobs/\(id)/audio", bearer: token).status == .notFound)
        }
    }

    /// The Mac goes to sleep in the middle of it: the server listens itself, or waits, as chosen.
    @Test func whenTheMacGoesAwayTheServerListensItselfOrWaits() async throws {
        let clock = TestClock()
        try await Self.withPage(clock: clock) { client, server, cookie in
            let token = try await Self.token(client, cookie)
            _ = try await client.ask(.put, "/api/access/sharing", cookie: cookie, json: ["listening": true])
            _ = try await client.ask(.post, "/api/mac/hello", json: Self.hello(), bearer: token)
            let here = FakeRecogniser(words: spoken("Luku kaksi"))
            let sound = try FakePlatform.audioFolder("Harmaakortteli 2", files: ["01.mp3"]).appendingPathComponent("01.mp3")
            let finnish = Locale(identifier: "fi_FI")
            func hear(_ recogniser: any SpeechRecogniser) -> Task<[String], any Error> {
                Task { try await recogniser.words(in: sound, name: "01", locale: finnish, range: nil, onHeard: { _ in }, onWords: { _ in }).map(\.text) }
            }
            let first = hear(try #require(server.mac.recogniser(here: here)))
            let taken = try await client.ask(.post, "/api/mac/next", json: ["mac": "m1"], bearer: token)
            #expect(taken.json["job"] is [String: Any])
            clock.advance(by: 61)
            #expect(try await first.value == ["Luku", "kaksi"], "heard here once the Mac is gone")
            #expect(server.mac.recogniser(here: here)?.id == "fake-speech", "and so is what comes after")

            _ = try await client.ask(.put, "/api/access/sharing", cookie: cookie, json: ["waits": true])
            server.mac.waitsFor(folder: sound.deletingLastPathComponent())
            let second = hear(try #require(server.mac.recogniser(here: here)))
            try await Task.sleep(for: .milliseconds(400))
            #expect(here.asked.all == ["whole"], "told to wait, it doesn't listen itself")
            _ = try await client.ask(.post, "/api/mac/hello", json: Self.hello(), bearer: token)
            let next = try await client.ask(.post, "/api/mac/next", json: ["mac": "m1"], bearer: token)
            let id = try #require((next.json["job"] as? [String: Any])?["id"] as? String, "the Mac is back and goes on")
            _ = try await client.ask(.post, "/api/mac/heard", json: ["mac": "m1", "job": id, "words": [["text": "Luku", "start": 0, "end": 1]], "end": "heard"], bearer: token)
            #expect(try await second.value == ["Luku"])

            // What isn't a book's audio (a disc just put in, waiting to be told apart) never waits.
            clock.advance(by: 61)
            server.mac.waitsFor(folder: URL(fileURLWithPath: "/elsewhere"))
            await #expect(throws: SpeechFailure.self) { try await hear(try #require(server.mac.recogniser(here: here))).value }
        }
    }

    /// The Mac app's own part, against the server: it says hello, fetches the sound once,
    /// listens and sends the words back.
    @Test func theMacHearsWhatTheServerAsksFor() async throws {
        try await Self.withPage { client, server, cookie in
            let remote = try #require(RemoteServer(address: "localhost:8080", token: try await Self.token(client, cookie)))
            let carrier = CountingCarrier(inner: TestCarrier(client: client))
            let lender = Lender(server: remote, mac: "m1", name: "Testikone", carrier: carrier)
            defer { Task { await lender.close() } }
            let ears = FakeRecogniser(words: spoken("Luku yksi") + spoken("Luku kaksi", from: 100))
            #expect(try await lender.hello(lending: ears) == Sharing.Welcome(drive: false, driveInUse: false, wantsListening: false))
            _ = try await client.ask(.put, "/api/access/sharing", cookie: cookie, json: ["listening": true])
            #expect(try await lender.hello(lending: ears).wantsListening)

            let borrowed = try #require(server.mac.recogniser(here: nil))
            let sound = try FakePlatform.audioFolder("Myrskylyhty", files: ["01.mp3"]).appendingPathComponent("01.mp3")
            server.mac.waitsFor(folder: sound.deletingLastPathComponent())
            let finnish = Locale(identifier: "fi_FI")
            let whole = Task { try await borrowed.words(in: sound, name: "01", locale: finnish, range: nil, onHeard: { _ in }, onWords: { _ in }).map(\.text) }
            let told = Told()
            #expect(try await lender.hearNext(with: ears) { told.add($0) })
            #expect(told.all.first?.name == "01" && told.all.first?.fraction == 0)
            // The stand-in's files are ten minutes; the last word is heard at 100.63 s.
            #expect(abs((told.all.last?.fraction ?? 0) - 100.63 / 600) < 0.001, "\(told.all)")
            #expect(try await whole.value == ["Luku", "yksi", "Luku", "kaksi"])
            let stretch = Task { try await borrowed.wordsAlone(in: sound, name: "01", locale: finnish, from: 90, seconds: 30)?.map(\.text) }
            let toldOfStretch = Told()
            #expect(try await lender.hearNext(with: ears) { toldOfStretch.add($0) })
            #expect(toldOfStretch.all.map(\.fraction) == [90.0 / 600] && toldOfStretch.all.first?.file == told.all.first?.file)
            #expect(try await stretch.value == ["Luku", "kaksi"])
            #expect(ears.asked.all == ["whole", "alone 90+30"])
            #expect(carrier.downloads.all.count == 1, "the file comes over once: \(carrier.downloads.all)")

            // What the Mac can't hear is said, not waited for.
            let deaf = Task { try await borrowed.words(in: sound, name: "01", locale: finnish, range: nil, onHeard: { _ in }, onWords: { _ in }) }
            #expect(try await lender.hearNext(with: DeafRecogniser()))
            await #expect(throws: SpeechFailure.self) { try await deaf.value }
        }
    }

    /// A book taken out of the queue on the server: the Mac stops listening to it.
    @Test func theMacStopsWhenNobodyWaitsAnyMore() async throws {
        try await Self.withPage { client, server, cookie in
            let remote = try #require(RemoteServer(address: "localhost:8080", token: try await Self.token(client, cookie)))
            let lender = Lender(server: remote, mac: "m1", name: "Testikone", carrier: TestCarrier(client: client), reporting: .milliseconds(50))
            defer { Task { await lender.close() } }
            _ = try await client.ask(.put, "/api/access/sharing", cookie: cookie, json: ["listening": true])
            let slow = FakeRecogniser(words: spoken("Luku yksi"), takes: 30)
            _ = try await lender.hello(lending: slow)
            let borrowed = try #require(server.mac.recogniser(here: nil))
            let sound = try FakePlatform.audioFolder("Myrskylyhty 2", files: ["01.mp3"]).appendingPathComponent("01.mp3")
            let whole = Task { try await borrowed.words(in: sound, name: "01", locale: Locale(identifier: "fi_FI"), range: nil, onHeard: { _ in }, onWords: { _ in }) }
            let began = Date()
            async let heard = lender.hearNext(with: slow)
            _ = await FakePlatform.wait { slow.asked.all == ["whole"] }
            whole.cancel()
            #expect(try await heard)
            #expect(Date().timeIntervalSince(began) < 10)
        }
    }

    /// Nothing here can listen and no Mac has connected: what to do is said, in the page's
    /// state and when chapters are asked for all the same.
    @Test func withoutTheMacThePageSaysToOpenIt() async throws {
        try await Self.withPage { client, server, cookie in
            _ = try await Self.token(client, cookie)
            _ = try await client.ask(.put, "/api/access/sharing", cookie: cookie, json: ["listening": true])
            let state = try await client.ask(.get, "/api/state", cookie: cookie).json
            let why = try #require((state["finding"] as? [String: Any])?["whyNot"] as? String)
            #expect(why.contains("Open SonusLibri on it"))
            let detail = (state["services"] as? [[String: Any]])?.first?["detail"] as? String
            #expect(detail?.contains("Settings → Services") == true, "where the Mac's switch is: \(detail ?? "nothing")")
            let refused = try await client.ask(.post, "/api/listen", cookie: cookie, json: ["books": [String]()])
            #expect(refused.words == why)
        }
    }

    /// A Mac that comes while this computer is hearing a file: the page says where that file is
    /// heard, not where the next one will be.
    @Test func thePageSaysWhereAFileIsReallyHeard() async throws {
        try await Self.withPage { client, server, cookie in
            let token = try await Self.token(client, cookie)
            _ = try await client.ask(.put, "/api/access/sharing", cookie: cookie, json: ["listening": true])
            let whisper = FakeRecogniser(words: spoken("Luku yksi"), takes: 30)
            let sound = try FakePlatform.audioFolder("Myrskylyhty 3", files: ["01.mp3"]).appendingPathComponent("01.mp3")
            let here = try #require(server.mac.recogniser(here: whisper))
            let hearing = Task { try await here.words(in: sound, name: "01", locale: Locale(identifier: "fi_FI"), range: nil, onHeard: { _ in }, onWords: { _ in }) }
            _ = await FakePlatform.wait { whisper.asked.all == ["whole"] }
            #expect(server.mac.whereHeard(here: whisper) == "Your Mac is away, using \(whisper.name) here")
            _ = try await client.ask(.post, "/api/mac/hello", json: Self.hello(), bearer: token)
            #expect(server.mac.whereHeard(here: whisper) == "Using \(whisper.name) here until this file is done")
            hearing.cancel()
            _ = await hearing.result
            #expect(server.mac.whereHeard(here: whisper) == "Listening on your Mac")
        }
    }

    final class CountingCarrier: RemoteCarrier {
        let inner: TestCarrier
        let downloads = Heard()
        init(inner: TestCarrier) { self.inner = inner }
        func send(_ request: URLRequest) async throws -> (Data, Int) {
            if let path = request.url?.path, path.hasSuffix("/audio") { downloads.add(path) }
            return try await inner.send(request)
        }
    }

    private struct DeafRecogniser: SpeechRecogniser {
        let id = "deaf", name = "Deaf", summary = "", version = "1.0.0", author = "Tests"
        let section = SettingsSection.general
        func languages() async -> [SpeechLanguage] { [] }
        func prepare(locale: Locale, name: String, progress: @escaping @Sendable (Double) -> Void) async throws {}
        func words(in url: URL, name: String, locale: Locale, range: (start: Double, seconds: Double)?, onHeard: @escaping @Sendable (Double) -> Void,
                   onWords: @escaping @Sendable ([HeardWord]) -> Void) async throws -> [HeardWord] { throw SpeechFailure.unreadable(name, "no sound") }
        func wordsAlone(in url: URL, name: String, locale: Locale, from start: Double, seconds: Double) async throws -> [HeardWord]? { nil }
    }

    final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [String] = []
        func add(_ what: String) { lock.withLock { list.append(what) } }
        var all: [String] { lock.withLock { list } }
    }
}

/// What a Mac says of the files it hears for a server.
private final class Told: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [Lender.Progress] = []
    func add(_ progress: Lender.Progress) { lock.withLock { list.append(progress) } }
    var all: [Lender.Progress] { lock.withLock { list } }
}
#endif
