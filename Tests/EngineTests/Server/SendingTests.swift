#if canImport(SonusLibriServer)
import Foundation
import Testing
import HTTPTypes
import HummingbirdTesting
import AudiobookCore
import AudiobookEngine
import PlatformTools
import ServerPlugins
import SonusLibriServer

/// Sending audiobooks already made to a home server, when the page asks for it.
@MainActor @Suite(.serialized) struct SendingToAHomeServer {
    /// The home server set up to take books into a folder, for as long as `work` runs.
    static func withShelf(_ work: (HomeServerTarget, URL) async throws -> Void) async throws {
        let shelf = try #require(Plugins.registry.plugin(id: "audiobookshelf") as? HomeServerTarget)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("shelf-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        shelf.stored.set(ShelfMethod.folder.rawValue, "method")
        shelf.setFolder(folder.path)
        defer {
            shelf.stored.set("", "method")
            shelf.setFolder("")
            try? FileManager.default.removeItem(at: folder)
        }
        try await work(shelf, folder)
    }

    /// Here, not with the other settings: the services added decide which servers are offered,
    /// so this runs one at a time with the tests that send.
    @Test func aServiceIsAddedAndRemoved() async throws {
        try await TestServer.with { client, _ in
            let key = "services.added", kept = Platform.settings.object(forKey: key)
            let shelf = try #require(Plugins.registry.plugin(id: "audiobookshelf"))
            let wasOn = Plugins.registry.isOn(shelf)
            defer {
                Platform.settings.set(kept, forKey: key)
                Plugins.shared.setOn(shelf, wasOn)
            }
            Platform.settings.set([String](), forKey: key)
            let listed = try await client.ask(.get, "/api/settings")
            #expect(SettingsThroughTheAPI.plugin("audiobookshelf", in: listed)?["added"] as? Bool == false)
            #expect(SettingsThroughTheAPI.plugin("speech-command", in: listed)?["added"] == nil, "a speech program isn't a place books are sent")

            let added = try await client.ask(.put, "/api/plugins/audiobookshelf/added", json: ["added": true])
            #expect(added.status == .ok && added.json["added"] as? Bool == true && added.json["on"] as? Bool == true, "\(added.words)")
            #expect(Plugins.addedServices.map(\.id) == ["audiobookshelf"])
            let removed = try await client.ask(.put, "/api/plugins/audiobookshelf/added", json: ["added": false])
            #expect(removed.status == .ok && removed.json["added"] as? Bool == false && !Plugins.registry.isOn(shelf))
            #expect(Plugins.addedServices.isEmpty)

            let notAService = try await client.ask(.put, "/api/plugins/speech-command/added", json: ["added": true])
            let noSuch = try await client.ask(.put, "/api/plugins/no-such/added", json: ["added": true])
            #expect(notAService.status == .conflict && noSuch.status == .notFound)

            try await Self.withShelf { ready, _ in
                Plugins.shared.addService(ready)
                #expect(LibraryEngine.readyServers.map(\.id) == ["audiobookshelf"])
                Plugins.shared.removeService(ready)
                #expect(LibraryEngine.readyServers.isEmpty, "a removed service isn't offered for sending, though its settings are kept")
                #expect(ready.isReady)
            }

            // Before anything was added or removed, a service that is on counts as added.
            Platform.settings.set(nil, forKey: key)
            Plugins.shared.setOn(shelf, true)
            #expect(Plugins.addedServices.map(\.id) == ["audiobookshelf"])
        }
    }

    @Test func onlyServersThatAreSetUpAreOffered() async throws {
        try await TestServer.with { client, _ in
            let none = try await client.ask(.get, "/api/send")
            #expect(none.status == .ok && (none.json["servers"] as? [[String: Any]])?.isEmpty == true, "\(none.words)")
            try await Self.withShelf { shelf, _ in
                let some = try await client.ask(.get, "/api/send")
                let servers = try #require(some.json["servers"] as? [[String: Any]])
                #expect(servers.count == 1 && servers[0]["id"] as? String == "audiobookshelf" && servers[0]["name"] as? String == shelf.name)
            }
        }
    }

    @Test func aMadeAudiobookIsSentToTheServer() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Lähetettävä kirja", to: engine)
            _ = try await client.ask(.post, "/api/create", json: ["books": [id.uuidString]])
            #expect(await FakePlatform.wait { engine.activity == nil && engine.data.books.first { $0.id == id }?.createdState == .upToDate })
            try await Self.withShelf { _, folder in
                let sent = try await client.ask(.post, "/api/send", json: ["books": [id.uuidString], "server": "audiobookshelf"])
                #expect(sent.status == .ok && sent.json["books"] as? [String] == [id.uuidString], "\(sent.words)")
                #expect(await FakePlatform.wait { engine.activity == nil })
                let arrived = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { ($0 as? URL)?.pathExtension } ?? []
                #expect(arrived.contains("m4b"), "the audiobook is in the server's folder: \(arrived)")

                // Sending can take long: its end is a notification (#202), unless switched off.
                let front = RecordingFrontEnd()
                engine.frontEnd = front
                let before = AppSettings.shared.notifySent
                defer { AppSettings.shared.notifySent = before }
                AppSettings.shared.notifySent = true
                _ = try await client.ask(.post, "/api/send", json: ["books": [id.uuidString], "server": "audiobookshelf"])
                #expect(await FakePlatform.wait { engine.activity == nil })
                #expect(front.notes.count == 1 && front.notes[0].hasPrefix("Sent to "), "got \(front.notes)")
                AppSettings.shared.notifySent = false
                _ = try await client.ask(.post, "/api/send", json: ["books": [id.uuidString], "server": "audiobookshelf"])
                #expect(await FakePlatform.wait { engine.activity == nil })
                #expect(front.notes.count == 1, "switched off, sending says nothing: \(front.notes)")
                #expect(front.replaceQuestions == [["Lähetettävä kirja"], ["Lähetettävä kirja"]], "sent again, it is asked about")
            }
        }
    }

    @Test func thePageLearnsTheChoicesAnAudiobookIsMadeWith() async throws {
        try await TestServer.with { client, _ in
            let answer = try await client.ask(.get, "/api/audiobook-choices")
            #expect(answer.status == .ok, "\(answer.words)")
            let presets = try #require(answer.json["presets"] as? [[String: Any]])
            #expect(presets.map { $0["id"] as? String } == QualityPreset.menuOrder.map(\.rawValue))
            let mono = try #require(presets.first { $0["id"] as? String == "mono" })
            let audio = try #require(mono["audio"] as? [String: Any])
            #expect(mono["title"] as? String == QualityPreset.mono.menuTitle)
            #expect(audio["encoder"] as? String == "aac" && audio["dataRate"] as? Int == 64_000 && audio["channels"] as? Int == 1 && audio["sampleRate"] as? Double == 44_100)
            #expect(presets.first { $0["id"] as? String == "source" }?["audio"] == nil, "Same as Source has no numbers of its own")
            let styles = try #require(answer.json["partStyles"] as? [[String: Any]])
            #expect(styles.map { $0["id"] as? String } == ["files", "chapters", "equal", "per-chapter"])
            #expect(styles.last?["title"] as? String == "One File per Chapter" && styles.last?["counted"] as? Bool == false)
        }
    }

    /// A container that is stopped and made anew has another name, so a lock left behind
    /// would keep the new one out of its own library until the lock grew old.
    @Test func aStoppedServerLetsGoOfTheLibrary() async throws {
        try await TestServer.withServer { _, server in
            let lock = server.engine.library.staging.appendingPathComponent("lock.json")
            #expect(FileManager.default.fileExists(atPath: lock.path), "an open library is held")
            await server.stopping(within: 0.2)
            #expect(!FileManager.default.fileExists(atPath: lock.path))
        }
    }

    /// Work that didn't wind up in time may still be writing: the library stays marked as in
    /// use, so no other copy takes it meanwhile. The mark grows old by itself.
    @Test func aServerStoppedInTheMiddleOfWorkKeepsTheLibrary() async throws {
        try await TestServer.withServer { _, server in
            let lock = server.engine.library.staging.appendingPathComponent("lock.json")
            server.engine.activity = Activity(.adding, title: "Still writing")
            await server.stopping(within: 0.1)
            #expect(FileManager.default.fileExists(atPath: lock.path))
            server.engine.activity = nil
        }
    }

    @Test func sendingIsRefusedWithoutAServerOrAnAudiobook() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Tekemätön kirja", to: engine)
            let nowhere = try await client.ask(.post, "/api/send", json: ["books": [id.uuidString], "server": "audiobookshelf"])
            #expect(nowhere.status == .conflict && !nowhere.words.isEmpty, "a server that isn't set up takes nothing")
            let unknown = try await client.ask(.post, "/api/send", json: ["books": [id.uuidString], "server": "no-such"])
            #expect(unknown.status == .notFound)
            try await Self.withShelf { _, _ in
                let unmade = try await client.ask(.post, "/api/send", json: ["books": [id.uuidString], "server": "audiobookshelf"])
                #expect(unmade.status == .conflict && unmade.words.contains("no audiobook"), "\(unmade.words)")
                engine.activity = Activity(.adding, title: "Adding File(s)")
                defer { engine.activity = nil }
                let busy = try await client.ask(.post, "/api/send", json: ["books": [id.uuidString], "server": "audiobookshelf"])
                #expect(busy.status == .conflict)
            }
        }
    }

    /// A stand-in Audiobookshelf the app is set up to upload to, for as long as `work` runs.
    /// It takes the token "oikea" and no other.
    /// It has the books whose folder is in `has`, and then takes an upload only to write over
    /// them, as Audiobookshelf does since 2.39.
    static func withUploads(token: String = "oikea", has: [String] = [], _ work: (HomeServerTarget, TinyServer) async throws -> Void) async throws {
        let shelf = try #require(Plugins.registry.plugin(id: "audiobookshelf") as? HomeServerTarget)
        let there = try TinyServer { request in
            guard request.headers["authorization"] == "Bearer oikea" else { return .init(status: 401, body: Data("{}".utf8)) }
            if request.path == "/api/libraries" {
                return .init(body: Data(#"{"libraries":[{"id":"kirjat","name":"Kirjat","mediaType":"book","folders":[{"id":"f1","fullPath":"/kirjat"}]}]}"#.utf8))
            }
            if request.path == "/api/filesystem/pathexists" {
                let directory = ((try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any])?["directory"] as? String ?? ""
                return .init(body: Data(#"{"exists":\#(has.contains(directory))}"#.utf8))
            }
            if request.path == "/api/upload" {
                let form = String(decoding: request.body, as: UTF8.self)
                let known = has.contains { form.contains(($0 as NSString).lastPathComponent) }
                if known, !form.contains("name=\"overwrite\"") {
                    return .init(status: 409, body: Data(#"{"code":"UPLOAD_PATH_EXISTS","error":"File already exists"}"#.utf8))
                }
            }
            return .init(body: Data("{}".utf8))
        }
        shelf.stored.set(ShelfMethod.upload.rawValue, "method")
        shelf.stored.set(there.address, "address")
        shelf.setShelfFolder(ShelfFolder(libraryID: "kirjat", libraryName: "Kirjat", folderID: "f1", path: "/kirjat"))
        HomeServerToken.save(token, for: .audiobookshelf)
        Plugins.shared.addService(shelf)
        defer {
            shelf.stored.set("", "method")
            shelf.stored.set("", "address")
            shelf.setShelfFolder(nil)
            HomeServerToken.save("", for: .audiobookshelf)
            Platform.settings.set(nil, forKey: "services.added")
            Plugins.shared.setOn(shelf, false)
            there.stop()
        }
        try await work(shelf, there)
    }

    @Test func aServiceThatAnswersIsShownAsConnected() async throws {
        try await TestServer.with { client, engine in
            let none = try await client.ask(.post, "/api/services/check", json: [:])
            #expect(none.status == .ok && engine.services.statuses.isEmpty, "a service that isn't set up isn't shown")
            try await Self.withUploads { _, _ in
                _ = try await client.ask(.post, "/api/services/check", json: [:])
                let state = try await client.ask(.get, "/api/state")
                let shown = try #require((state.json["services"] as? [[String: Any]])?.first)
                #expect(shown["id"] as? String == "audiobookshelf" && shown["name"] as? String == "Audiobookshelf")
                #expect(shown["standing"] as? String == "up" && shown["words"] as? String == "Connected")
                #expect(shown["detail"] as? String == "1 book library", "got \(shown)")
            }
        }
    }

    @Test func aServiceThatRefusesTheTokenOrIsDownIsShownSo() async throws {
        let (engine, _, _) = FakePlatform.engine()
        try await Self.withUploads(token: "väärä") { _, _ in
            await engine.services.check()
            let refused = try #require(engine.services.statuses.first)
            #expect(refused.standing == .trouble && refused.words == "It didn't accept the API token", "got \(refused)")
        }
        try await Self.withUploads { _, there in
            await engine.services.check()
            let seen = try #require(engine.services.statuses.first?.lastSeen)
            there.stop()
            await engine.services.check()
            let down = try #require(engine.services.statuses.first)
            #expect(down.standing == .trouble && down.words == "Not answering" && down.lastSeen == seen, "got \(down)")
        }
        await engine.services.check()
        #expect(engine.services.statuses.isEmpty, "taken out of Settings, it isn't shown any more")
    }

    /// A keychain that asks the person before it hands a token out, as the Mac's does after an update.
    private struct AskingStore: SecretsStore {
        let kept: any SecretsStore
        func hasSecret(for service: String) -> Bool { kept.hasSecret(for: service) }
        func secret(for service: String) -> String? { kept.secret(for: service) }
        func setSecret(_ value: String?, for service: String) -> Bool { kept.setSecret(value, for: service) }
        func secretWithoutAsking(for service: String) -> String? { nil }
    }

    /// The check that runs by itself never raises the keychain's question: that waits for the
    /// person, whose yes then holds for the checks that follow.
    @Test func aCheckThatRunsByItselfNeverAsksForTheToken() async throws {
        let (engine, _, _) = FakePlatform.engine()
        let kept = Platform.secrets
        Platform.install(secrets: AskingStore(kept: kept))
        defer { Platform.install(secrets: kept) }
        try await Self.withUploads { _, there in
            await engine.services.check(asking: false)
            let waiting = try #require(engine.services.statuses.first)
            #expect(waiting.standing == .checking && waiting.words == "Not checked yet" && !waiting.detail.isEmpty, "got \(waiting)")
            #expect(there.requests.isEmpty, "nothing is asked without the token")
            await engine.services.check()
            #expect(engine.services.statuses.first?.standing == .up)
            await engine.services.check(asking: false)
            #expect(engine.services.statuses.first?.standing == .up, "the token allowed once is used until the program closes")
            HomeServerToken.save("väärä", for: .audiobookshelf)
            engine.services.forgetTokens()
            await engine.services.check(asking: false)
            #expect(engine.services.statuses.first?.standing == .checking, "a token changed in Settings is asked for anew")
        }
    }

    @Test func aBookThatDidNotGoIsNotSaidToBeSent() async throws {
        let (engine, _, _) = FakePlatform.engine()
        try await Self.withUploads(token: "väärä") { shelf, _ in
            engine.send(try Self.items(["Winter Harbour"]), to: shelf)
            #expect(await FakePlatform.wait { engine.activity == nil })
            #expect(engine.status?.text == "“Winter Harbour” wasn't sent to Audiobookshelf" && engine.alert != nil, "got \(engine.status?.text ?? "")")
        }
    }

    /// Titles of the books uploaded, and whether each was to be written over.
    private static func uploaded(_ there: TinyServer, _ titles: [String]) -> [String: Bool] {
        var found: [String: Bool] = [:]
        for request in there.requests where request.path == "/api/upload" {
            let form = String(decoding: request.body, as: UTF8.self)
            for title in titles where form.contains(title) { found[title] = form.contains("name=\"overwrite\"") }
        }
        return found
    }

    private static func items(_ titles: [String]) throws -> [LibraryEngine.ServerItem] {
        try titles.map { title in
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4b")
            try Data("sound".utf8).write(to: file)
            return LibraryEngine.ServerItem(title: title, files: [file], metadata: Metadata(title: title, author: "Ada Marsh"), cover: nil)
        }
    }

    @Test func whatTheServerHasIsAskedAboutOnceAndReplacedOnlyOnAYes() async throws {
        let titles = ["Winter Harbour", "Quiet Engines", "The Lantern Road"]
        for yes in [true, false] {
            let (engine, front, _) = FakePlatform.engine()
            front.replaces = yes
            try await Self.withUploads(has: ["Ada Marsh/Winter Harbour", "Ada Marsh/The Lantern Road"]) { shelf, there in
                engine.send(try Self.items(titles), to: shelf)
                #expect(await FakePlatform.wait { engine.activity == nil })
                #expect(front.replaceQuestions == [["Winter Harbour", "The Lantern Road"]], "one question for all of them")
                #expect(engine.alert == nil, "\(engine.alert?.message ?? "")")
                let sent = Self.uploaded(there, titles)
                #expect(sent == (yes ? ["Winter Harbour": true, "Quiet Engines": false, "The Lantern Road": true] : ["Quiet Engines": false]), "got \(sent)")
                #expect(engine.status?.text == (yes ? "Sent 3 audiobooks to Audiobookshelf"
                    : "Sent 1 of 3 audiobooks to Audiobookshelf; 2 audiobooks already there were left as they are"), "got \(engine.status?.text ?? "")")
            }
        }
    }

    /// An audiobook made anew goes to the server by itself: what is there is asked about then
    /// too, and a no leaves the book in the library even when sent books are removed.
    @Test func aBookMadeAnewAsksBeforeItReplacesTheOneOnTheServer() async throws {
        try await TestServer.with { client, engine in
            let front = RecordingFrontEnd()
            engine.frontEnd = front
            front.replaces = false
            let id = try await TestServer.addBook("Uudelleen tehty", to: engine)
            let author = try #require(engine.data.books.first { $0.id == id }).metadata
            let folder = HomeServerTarget.subfolder(for: author, server: .audiobookshelf)
            let after = AppSettings.shared.afterSending
            defer { AppSettings.shared.afterSending = after }
            AppSettings.shared.afterSending = .remove
            try await Self.withUploads(has: [folder]) { shelf, there in
                Plugins.shared.setOn(shelf, true)
                _ = try await client.ask(.post, "/api/create", json: ["books": [id.uuidString]])
                #expect(await FakePlatform.wait { front.replaceQuestions.count == 1 })
                try await Task.sleep(nanoseconds: 200_000_000)
                #expect(!there.requests.contains { $0.path == "/api/upload" }, "a no sends nothing")
                #expect(engine.data.books.contains { $0.id == id }, "what didn't go stays in the library")
                #expect(engine.alert == nil)
            }
        }
    }

    @Test func thePageIsAskedAndItsAnswerReplaces() async throws {
        try await TestServer.withServer { client, server in
            try await Self.withUploads(has: ["Ada Marsh/Winter Harbour"]) { shelf, there in
                server.engine.send(try Self.items(["Winter Harbour"]), to: shelf)
                var waiting: [String: Any]?
                for _ in 0..<200 where waiting == nil {
                    waiting = (try await client.ask(.get, "/api/state").json["questions"] as? [[String: Any]])?.first
                    if waiting == nil { try await Task.sleep(nanoseconds: 50_000_000) }
                }
                let asked = try #require(waiting)
                #expect(asked["kind"] as? String == "replace" && asked["title"] as? String == "“Winter Harbour” is already on Audiobookshelf. Replace it?")
                #expect((asked["choices"] as? [[String: Any]])?.map { $0["id"] as? String } == ["skip", "replace"])
                #expect(!there.requests.contains { $0.path == "/api/upload" }, "nothing goes before the answer")
                let answered = try await client.ask(.post, "/api/questions/\(try #require(asked["id"] as? String))", json: ["choice": "replace"])
                #expect(answered.status == .ok, "\(answered.words)")
                #expect(await FakePlatform.wait { server.engine.activity == nil })
                #expect(Self.uploaded(there, ["Winter Harbour"]) == ["Winter Harbour": true])
            }
        }
    }

    /// A long book isn't sent to a server that won't take it: the server is asked first.
    @Test func nothingIsUploadedToAServerThatRefusesTheToken() async throws {
        try await Self.withUploads(token: "väärä") { shelf, there in
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4b")
            try Data("sound".utf8).write(to: file)
            defer { try? FileManager.default.removeItem(at: file) }
            await #expect(throws: MessageError.self) { try await shelf.send([file], book: Metadata(), cover: nil) { _ in } }
            #expect(!there.requests.contains { $0.path == "/api/upload" })
        }
    }
}
#endif
