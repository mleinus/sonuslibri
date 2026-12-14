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
}
#endif
