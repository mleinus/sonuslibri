#if canImport(SonusLibriServer)
import Foundation
import Testing
import HTTPTypes
import HummingbirdTesting
import AudiobookCore
import AudiobookEngine
import PlatformTools
import ServerPlugins
import CDPlugins
@testable import SonusLibriServer

/// Settings, the tools and speech models, and first-run setup. One at a time: the program's
/// settings are one set for the whole test run.
@MainActor @Suite(.serialized) struct SettingsThroughTheAPI {
    /// Every setting the page is given, by its key.
    static func settings(_ answer: TestResponse) -> [String: [String: Any]] {
        var all: [String: [String: Any]] = [:]
        for section in answer.json["sections"] as? [[String: Any]] ?? [] {
            for group in section["groups"] as? [[String: Any]] ?? [] {
                for setting in group["settings"] as? [[String: Any]] ?? [] { all[setting["key"] as? String ?? ""] = setting }
            }
        }
        return all
    }

    static func plugin(_ id: String, in answer: TestResponse) -> [String: Any]? {
        (answer.json["plugins"] as? [[String: Any]])?.first { $0["id"] as? String == id }
    }

    static func setting(_ key: String, of plugin: [String: Any]?) -> [String: Any]? {
        (plugin?["settings"] as? [[String: Any]])?.first { $0["key"] as? String == key }
    }

    @Test func theSettingsAreListedBySectionAndChanged() async throws {
        try await TestServer.with { client, _ in
            let listed = try await client.ask(.get, "/api/settings")
            #expect(listed.status == .ok, "\(listed.words)")
            let sections = try #require(listed.json["sections"] as? [[String: Any]])
            #expect(sections.map { $0["id"] as? String } == ["general", "output", "notifications", "bookInfo", "cds", "services", "tools", "access"])
            #expect(sections.map { $0["title"] as? String } == ["General", "Output", "Notifications", "Metadata", "CDs", "Services", "Tools", "Access"])
            // Changed here: a setting nothing else in the test run reads (the suites run side by side on one set of settings).
            let all = Self.settings(listed)
            let toggle = try #require(all["notifyAfterCD"])
            #expect(toggle["kind"] as? String == "toggle" && toggle["value"] as? Bool == AppSettings.shared.notifyAfterCD && (toggle["label"] as? String)?.isEmpty == false)
            let style = try #require(all["fileNameStyle"])
            #expect(style["kind"] as? String == "choice" && (style["choices"] as? [[String: Any]])?.map { $0["value"] as? String } == ["fileName", "titleInFile"])
            let largest = try #require(all["largestPicture"])
            #expect((largest["choices"] as? [[String: Any]])?.count == PictureSize.choices.count)

            let before = AppSettings.shared.notifyAfterCD
            defer { AppSettings.shared.notifyAfterCD = before }
            let changed = try await client.ask(.put, "/api/settings/notifyAfterCD", json: ["value": !before])
            #expect(changed.status == .ok && changed.json["revision"] is Int, "\(changed.words)")
            #expect(AppSettings.shared.notifyAfterCD == !before)
            let after = try await client.ask(.get, "/api/settings")
            #expect(Self.settings(after)["notifyAfterCD"]?["value"] as? Bool == !before)
            // What discs are ripped as, and music's own quality, aren't set in Settings.
            #expect(all["ripMode"] == nil && all["musicLossless"] == nil && all["musicImportAudio"] == nil && all["cdLossless"] != nil)

            let colour = AppSettings.shared.chapterArtBackgroundHex
            defer { AppSettings.shared.chapterArtBackgroundHex = colour }
            let painted = try await client.ask(.put, "/api/settings/chapterArtBackground", json: ["value": "#1a2B3c"])
            #expect(painted.status == .ok && AppSettings.shared.chapterArtBackgroundHex == "#1A2B3C", "\(painted.words)")

            // What can't be meant is refused in words, and nothing changes.
            let wrongKind = try await client.ask(.put, "/api/settings/notifyAfterCD", json: ["value": "yes"])
            let notAChoice = try await client.ask(.put, "/api/settings/fileNameStyle", json: ["value": "backwards"])
            let notAColour = try await client.ask(.put, "/api/settings/chapterArtBackground", json: ["value": "red"])
            let unknown = try await client.ask(.put, "/api/settings/noSuchSetting", json: ["value": true])
            let empty = try await client.ask(.put, "/api/settings/notifyAfterCD", json: [:])
            #expect(wrongKind.status == .badRequest && notAChoice.status == .badRequest && notAColour.status == .badRequest && empty.status == .badRequest)
            #expect(unknown.status == .notFound && !wrongKind.words.isEmpty && !notAChoice.words.isEmpty)
            #expect(AppSettings.shared.notifyAfterCD == !before && AppSettings.shared.chapterArtBackgroundHex == "#1A2B3C")
        }
    }

    @Test func namePatternsAreCheckedBeforeTheyAreKept() async throws {
        try await TestServer.with { client, _ in
            let listed = try await client.ask(.get, "/api/settings")
            let folders = try #require(Self.settings(listed)["folderPattern"])
            #expect(folders["kind"] as? String == "pattern" && folders["prompt"] as? String == NamePattern.standardFolders
                    && (folders["choices"] as? [[String: Any]])?.count == NamePattern.tags.count)
            let notes = (listed.json["sections"] as? [[String: Any]] ?? []).flatMap { $0["groups"] as? [[String: Any]] ?? [] }.compactMap { $0["note"] as? String }
            #expect(notes.contains { $0.contains("Jane Doe/Saga/Book 2 - The Story/The Story, Part 1.m4b") }, "the note shows where a book would go")

            let before = AppSettings.shared.folderPattern, files = AppSettings.shared.fileNamePattern
            defer { AppSettings.shared.folderPattern = before }
            let unknown = try await client.ask(.put, "/api/settings/folderPattern", json: ["value": "<writer>/<title>"])
            let folderInName = try await client.ask(.put, "/api/settings/fileNamePattern", json: ["value": "<author>/<title>"])
            #expect(unknown.status == .badRequest && unknown.words.contains("<writer> isn't a tag") && folderInName.status == .badRequest)
            #expect(AppSettings.shared.folderPattern == before && AppSettings.shared.fileNamePattern == files, "nothing is kept")
            // The standard pattern written out names as the empty one does: books other tests make meanwhile go where they would have.
            let kept = try await client.ask(.put, "/api/settings/folderPattern", json: ["value": " \(NamePattern.standardFolders) "])
            #expect(kept.status == .ok && AppSettings.shared.folderPattern == NamePattern.standardFolders && AppSettings.folders() == NamePattern.standardFolders,
                    "\(kept.words)")
        }
    }

    @Test func aPluginIsSwitchedOnAndSet() async throws {
        try await TestServer.with { client, _ in
            let command = try #require(Plugins.registry.plugin(id: "speech-command"))
            defer {
                Plugins.shared.setOn(command, false)
                command.stored.set("", "languages")
            }
            let listed = try await client.ask(.get, "/api/settings")
            let before = try #require(Self.plugin("speech-command", in: listed))
            #expect(before["on"] as? Bool == false && before["section"] as? String == "services" && before["name"] as? String == "Speech Command")
            #expect((before["summary"] as? String)?.isEmpty == false && (before["about"] as? String)?.isEmpty == false)
            let on = try await client.ask(.put, "/api/plugins/speech-command/on", json: ["on": true])
            #expect(on.status == .ok && Plugins.registry.isOn(command), "\(on.words)")
            let set = try await client.ask(.put, "/api/plugins/speech-command/settings/languages", json: ["value": "fi, en"])
            #expect(set.status == .ok && command.stored.string("languages") == "fi, en", "\(set.words)")
            let after = try await client.ask(.get, "/api/settings")
            let plugin = Self.plugin("speech-command", in: after)
            let languages = try #require(Self.setting("languages", of: plugin))
            #expect(plugin?["on"] as? Bool == true && languages["value"] as? String == "fi, en" && languages["kind"] as? String == "text")
            #expect(languages["prompt"] as? String == "fi, en, sv" && languages["label"] as? String == "Languages")

            let noPlugin = try await client.ask(.put, "/api/plugins/no-such/on", json: ["on": true])
            let noSetting = try await client.ask(.put, "/api/plugins/speech-command/settings/nothing", json: ["value": "x"])
            let wrongKind = try await client.ask(.put, "/api/plugins/speech-command/settings/languages", json: ["value": 3])
            #expect(noPlugin.status == .notFound && noSetting.status == .notFound && wrongKind.status == .badRequest)
        }
    }

    @Test func whatFetchMetadataSearchesIsItsMenuNotARowOfSettings() async throws {
        try await TestServer.with { client, _ in
            let before = AppSettings.shared.searchCatalogues
            defer { AppSettings.shared.searchCatalogues = before }
            let listed = try await client.ask(.get, "/api/settings")
            let menu = try #require(listed.json["searchCatalogues"] as? [String: Any])
            #expect(menu["kind"] as? String == "set" && (menu["choices"] as? [[String: Any]])?.isEmpty == false)
            #expect(Self.settings(listed)["searchCatalogues"] == nil, "catalogues are switched on and off as features in Metadata")
            let name = try #require(Plugins.catalogues.first?.catalogue.rawValue)
            let picked = try await client.ask(.put, "/api/settings/searchCatalogues", json: ["value": [name]])
            #expect(picked.status == .ok && AppSettings.shared.searchCatalogues.first == name, "\(picked.words)")
            let wrong = try await client.ask(.put, "/api/settings/searchCatalogues", json: ["value": ["No Such Catalogue"]])
            #expect(wrong.status == .badRequest)
        }
    }

    @Test func aSecretIsWrittenAndNeverRead() async throws {
        try await TestServer.with { client, _ in
            defer { HomeServerToken.save("", for: .audiobookshelf) }
            let saved = try await client.ask(.put, "/api/plugins/audiobookshelf/settings/token", json: ["value": "hyvin-salainen-avain"])
            #expect(saved.status == .ok && HomeServerToken.read(.audiobookshelf) == "hyvin-salainen-avain", "\(saved.words)")
            let listed = try await client.ask(.get, "/api/settings")
            let token = try #require(Self.setting("token", of: Self.plugin("audiobookshelf", in: listed)))
            #expect(token["kind"] as? String == "secret" && token["value"] as? Bool == true)
            #expect(!String(buffer: listed.body).contains("hyvin-salainen-avain"), "a secret is never sent back")
            let cleared = try await client.ask(.put, "/api/plugins/audiobookshelf/settings/token", json: ["value": ""])
            #expect(cleared.status == .ok && HomeServerToken.read(.audiobookshelf) == nil)
            let again = try await client.ask(.get, "/api/settings")
            #expect(Self.setting("token", of: Self.plugin("audiobookshelf", in: again))?["value"] as? Bool == false)
            // The list a plugin keeps for itself goes as it is, and is checked as it comes.
            let shelf = try #require(Plugins.registry.plugin(id: "audiobookshelf") as? HomeServerTarget)
            defer { shelf.setShelfFolder(nil) }
            let chosen = try await client.ask(.put, "/api/plugins/audiobookshelf/settings/library",
                                              json: ["value": ["libraryID": "lib1", "libraryName": "Kirjat", "folderID": "f1", "path": "/audiobooks"]])
            #expect(chosen.status == .ok && shelf.shelfFolder?.libraryName == "Kirjat", "\(chosen.words)")
            let half = try await client.ask(.put, "/api/plugins/audiobookshelf/settings/library", json: ["value": ["libraryID": "lib1"]])
            #expect(half.status == .badRequest && shelf.shelfFolder?.libraryName == "Kirjat")
        }
    }

    @Test func aLockedSettingCannotBeChangedFromAfarWithoutAPassword() async throws {
        let command = try #require(Plugins.registry.plugin(id: "speech-command"))
        let toolKey = Tools.settingKey("whisper-cli")
        defer {
            Platform.settings.set(nil, forKey: toolKey)
            command.stored.set("", "command")
        }
        // On the network without a password: whoever reaches the page can't make the server run a thing.
        try await TestServer.withServer(listen: "0.0.0.0", access: "open") { client, _ in
            let pass = try await client.pass(host: "192.168.1.5:8080")
            let listed = try await client.ask(.get, "/api/settings", host: "192.168.1.5:8080", cookie: pass)
            #expect(listed.status == .ok, "\(listed.words)")
            let tool = try #require(Self.settings(listed)[toolKey])
            #expect(tool["locked"] as? Bool == true && (tool["why"] as? String)?.contains("password") == true)
            let line = try #require(Self.setting("command", of: Self.plugin("speech-command", in: listed)))
            #expect(line["locked"] as? Bool == true && line["why"] as? String == tool["why"] as? String)
            #expect(Self.setting("languages", of: Self.plugin("speech-command", in: listed))?["locked"] == nil)

            let path = try await client.ask(.put, "/api/settings/\(toolKey)", host: "192.168.1.5:8080", cookie: pass, json: ["value": "/bin/sh"])
            let run = try await client.ask(.put, "/api/plugins/speech-command/settings/command", host: "192.168.1.5:8080", cookie: pass, json: ["value": "/bin/sh -c id"])
            let setup = try await client.ask(.post, "/api/setup/tools", host: "192.168.1.5:8080", cookie: pass, json: ["whisper-cli": "/bin/sh"])
            #expect(path.status == .forbidden && run.status == .forbidden && setup.status == .forbidden)
            #expect(path.words == tool["why"] as? String && run.words == path.words)
            #expect(Platform.settings.string(forKey: toolKey) == nil && command.stored.string("command").isEmpty)
            // Nor send a kept key, or what it hears, to an address of their choosing, or use a folder of their choosing.
            let shelf = Self.plugin("audiobookshelf", in: listed)
            for key in ["address", "token", "library", "folder"] {
                #expect(Self.setting(key, of: shelf)?["locked"] as? Bool == true, "\(key)")
                let value: Any = key == "library" ? ["libraryID": "a", "libraryName": "b", "folderID": "c", "path": "/d"] : "http://192.168.1.66:9"
                let change = try await client.ask(.put, "/api/plugins/audiobookshelf/settings/\(key)", host: "192.168.1.5:8080", cookie: pass, json: ["value": value])
                #expect(change.status == .forbidden && change.words == path.words, "\(key)")
            }
            let asked = try await client.ask(.post, "/api/plugins/audiobookshelf/check", host: "192.168.1.5:8080", cookie: pass)
            #expect(asked.status == .forbidden)
            #expect(EngineServer.sends("speech-server", "address") && EngineServer.sends("whisper-local", "folder") && EngineServer.sends("disc-databases", "services"))
            #expect(!EngineServer.sends("whisper-local", "threads") && !EngineServer.sends("accuraterip", "lookUpOffsets"))
            // What runs nothing is changed as ever.
            let languages = try await client.ask(.put, "/api/plugins/speech-command/settings/languages", host: "192.168.1.5:8080", cookie: pass, json: ["value": ""])
            #expect(languages.status == .ok)
        }
        // Nor in setup, before the choice is made.
        try await TestServer.withServer(listen: "0.0.0.0") { client, _ in
            let setup = try await client.ask(.post, "/api/setup/tools", host: "192.168.1.5:8080", json: ["whisper-cli": "/bin/sh"])
            #expect(setup.status == .forbidden && Platform.settings.string(forKey: toolKey) == nil)
        }
        // From this computer only: allowed.
        try await TestServer.withServer(listen: "127.0.0.1") { client, _ in
            let listed = try await client.ask(.get, "/api/settings")
            #expect(Self.settings(listed)[toolKey]?["locked"] == nil)
            let path = try await client.ask(.put, "/api/settings/\(toolKey)", json: ["value": "/bin/sh"])
            #expect(path.status == .ok && Platform.settings.string(forKey: toolKey) == "/bin/sh", "\(path.words)")
            let notAProgram = try await client.ask(.put, "/api/settings/\(toolKey)", json: ["value": "/etc/hostname-that-is-not-there"])
            #expect(notAProgram.status == .badRequest && notAProgram.words.contains("/etc/hostname-that-is-not-there"))
            let cleared = try await client.ask(.put, "/api/settings/\(toolKey)", json: ["value": ""])
            #expect(cleared.status == .ok && Platform.settings.string(forKey: toolKey) == nil)
        }
        // On the network with a password: whoever is signed in may.
        try await TestServer.withServer(listen: "0.0.0.0") { client, _ in
            let chosen = try await client.ask(.post, "/api/setup/access", host: "192.168.1.5:8080", json: ["choice": "password", "password": "hyvin pitkä salasana"])
            let cookie = try #require(SigningIn.cookie(chosen))
            let stranger = try await client.ask(.put, "/api/plugins/speech-command/settings/command", host: "192.168.1.5:8080", json: ["value": "/bin/sh -c id"])
            #expect(stranger.status == .unauthorized)
            let run = try await client.ask(.put, "/api/plugins/speech-command/settings/command", host: "192.168.1.5:8080", cookie: cookie,
                                           json: ["value": "whisper-cli -l {language} {input}"])
            #expect(run.status == .ok && command.stored.string("command") == "whisper-cli -l {language} {input}", "\(run.words)")
            let setup = try await client.ask(.post, "/api/setup/tools", host: "192.168.1.5:8080", cookie: cookie, json: ["whisper-cli": "/bin/sh"])
            #expect(setup.status == .ok && Platform.settings.string(forKey: toolKey) == "/bin/sh", "\(setup.words)")
        }
    }

    @Test func theToolsAreListedAsTheProgramSeesThem() async throws {
        try await TestServer.with { client, _ in
            let tools = try await client.ask(.get, "/api/tools")
            #expect(tools.status == .ok, "\(tools.words)")
            let programs = try #require(tools.json["tools"] as? [[String: Any]])
            #expect(programs.map { $0["name"] as? String } == ["ffmpeg", "ffprobe", "whisper-cli"])
            #expect(programs.allSatisfy { $0["path"] != nil && $0["needed"] is Bool && ($0["for"] as? String)?.isEmpty == false })
            let drives = try #require(tools.json["drives"] as? [[String: Any]])
            #expect(drives.count == 2 && drives[1]["canOpen"] as? Bool == false)
            #expect((tools.json["speech"] as? [String: Any])?["plugins"] is [Any])
        }
    }

    @Test func aFolderTheAccountCannotWriteIsRefusedWithWhy() async throws {
        let before = (AppSettings.shared.audiobookLocation, AppSettings.shared.audiobookPath)
        defer { (AppSettings.shared.audiobookLocation, AppSettings.shared.audiobookPath) = before }
        try await TestServer.withServer { client, server in
            let setup = try await client.ask(.get, "/api/setup")
            #expect(setup.status == .ok && setup.json["done"] as? Bool == false, "\(setup.words)")
            let folders = try #require((setup.json["folders"] as? [String: Any])?["folders"] as? [[String: Any]])
            #expect(folders.contains { $0["id"] as? String == "library" && $0["canWrite"] as? Bool == true })

            // A folder that can't be: its place is taken by a file, so not even the administrator can write there.
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("not-a-folder-\(UUID().uuidString)")
            try Data("a file".utf8).write(to: file)
            defer { try? FileManager.default.removeItem(at: file) }
            let impossible = file.appendingPathComponent("audiobooks").path
            let refused = try await client.ask(.post, "/api/setup/folders", json: ["audiobooks": impossible])
            #expect(refused.status == .conflict && refused.words.contains(impossible) && refused.words.contains("write"), "\(refused.words)")
            #expect(AppSettings.shared.audiobookPath == before.1)

            let good = FileManager.default.temporaryDirectory.appendingPathComponent("made-books-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: good) }
            let taken = try await client.ask(.post, "/api/setup/folders", json: ["audiobooks": good.path])
            #expect(taken.status == .ok && AppSettings.shared.audiobookPath == good.path && AppSettings.shared.audiobookLocation == .path, "\(taken.words)")
            let left = try FileManager.default.contentsOfDirectory(atPath: good.path)
            #expect(left.isEmpty, "the check leaves nothing behind")
            let relative = try await client.ask(.post, "/api/setup/folders", json: ["audiobooks": "books"])
            #expect(relative.status == .badRequest)
        }
    }

    @Test func aFolderGivenAtTheStartIsNotChangedFromThePage() async throws {
        let (engine, _, root) = FakePlatform.engine()
        var options = ServerOptions(config: root.appendingPathComponent("config", isDirectory: true))
        options.discs = false
        options.settings = MemorySettingsStore()
        options.secrets = MemorySecretsStore()
        options.audiobooks = root.appendingPathComponent("valmiit", isDirectory: true)
        let fixed = options.audiobooks
        try await EngineServer(engine: engine, options: options).application().test(.router) { client in
            let setup = try await client.ask(.get, "/api/setup")
            let folders = try #require((setup.json["folders"] as? [String: Any])?["folders"] as? [[String: Any]])
            let books = try #require(folders.first { $0["id"] as? String == "audiobooks" })
            #expect(books["path"] as? String == fixed?.path && books["fixed"] as? Bool == true)
            let other = try await client.ask(.post, "/api/setup/folders", json: ["audiobooks": root.appendingPathComponent("muualle").path])
            #expect(other.status == .conflict && other.words.contains("started"), "\(other.words)")
        }
    }

    @Test func setupIsWalkedThroughOnce() async throws {
        try await TestServer.withServer(listen: "0.0.0.0") { client, server in
            let first = try await client.ask(.get, "/api/setup", host: "192.168.1.5:8080")
            #expect(first.status == .ok && first.json["done"] as? Bool == false, "\(first.words)")
            #expect(first.json["steps"] as? [String] == ["tools", "drives", "folders", "access"])
            let access = try #require(first.json["access"] as? [String: Any])
            #expect(access["needed"] as? Bool == true && access["choice"] is NSNull)
            let drives = try #require((first.json["drives"] as? [String: Any])?["drives"] as? [[String: Any]])
            #expect(drives.count == 2 && drives[0]["on"] as? Bool == true && (drives[1]["why"] as? String)?.contains("/dev/sr1") == true)
            // Done can't be said before the page is protected one way or the other.
            let early = try await client.ask(.post, "/api/setup/done", host: "192.168.1.5:8080")
            #expect(early.status == .conflict && !early.words.isEmpty)
            // Choosing no password lets the page that chose it in.
            let opened = try await client.ask(.post, "/api/setup/access", host: "192.168.1.5:8080", json: ["choice": "open"])
            let pass = try #require(opened.cookie)
            let done = try await client.ask(.post, "/api/setup/done", host: "192.168.1.5:8080", cookie: pass)
            #expect(done.status == .ok, "\(done.words)")
            let about = try await client.ask(.get, "/api/about", host: "192.168.1.5:8080")
            let after = try await client.ask(.get, "/api/setup", host: "192.168.1.5:8080", cookie: pass)
            #expect(about.json["setupDone"] as? Bool == true && after.json["done"] as? Bool == true)
            // Without a password the page is told so, to say it once.
            #expect((after.json["access"] as? [String: Any])?["note"] as? String == "Anyone on your network can use this page.")
        }
        try await TestServer.with { client, _ in
            let local = try await client.ask(.get, "/api/setup")
            #expect(local.json["steps"] as? [String] == ["tools", "drives", "folders"], "nothing to choose when only this computer can reach it")
            let done = try await client.ask(.post, "/api/setup/done")
            #expect(done.status == .ok)
        }
    }

    @Test func aDriveIsSwitchedOffAndAddedByItsDevice() async throws {
        defer {
            Platform.settings.set(nil, forKey: DriveChoices.offKey)
            Platform.settings.set(nil, forKey: DriveChoices.addedKey)
        }
        try await TestServer.withServer { client, _ in
            let off = try await client.ask(.post, "/api/setup/drives", json: ["device": "/dev/sr1", "on": false])
            #expect(off.status == .ok && DriveChoices.off() == ["/dev/sr1"], "\(off.words)")
            let setup = try await client.ask(.get, "/api/setup")
            let drives = try #require((setup.json["drives"] as? [String: Any])?["drives"] as? [[String: Any]])
            #expect(drives.first { $0["device"] as? String == "/dev/sr1" }?["on"] as? Bool == false)
            let on = try await client.ask(.post, "/api/setup/drives", json: ["device": "/dev/sr1", "on": true])
            #expect(on.status == .ok && DriveChoices.off().isEmpty)

            // A drive the system doesn't list is added by its device; only a device will do.
            let added = try await client.ask(.post, "/api/setup/drives", json: ["add": "/dev/null"])
            #expect(added.status == .ok && DriveChoices.added() == ["/dev/null"], "\(added.words)")
            let notADevice = try await client.ask(.post, "/api/setup/drives", json: ["add": "/etc/passwd"])
            let notThere = try await client.ask(.post, "/api/setup/drives", json: ["add": "/dev/no-such-drive"])
            let sideways = try await client.ask(.post, "/api/setup/drives", json: ["add": "/dev/../etc/passwd"])
            #expect(notADevice.status == .badRequest && notThere.status == .badRequest && sideways.status == .badRequest)
            #expect(notThere.words.contains("/dev/no-such-drive"))
            let removed = try await client.ask(.post, "/api/setup/drives", json: ["remove": "/dev/null"])
            #expect(removed.status == .ok && DriveChoices.added().isEmpty)
        }
        // Adding a device by its path makes the server open it: locked like what runs.
        try await TestServer.withServer(listen: "0.0.0.0", access: "open") { client, _ in
            let pass = try await client.pass(host: "192.168.1.5:8080")
            let added = try await client.ask(.post, "/api/setup/drives", host: "192.168.1.5:8080", cookie: pass, json: ["add": "/dev/null"])
            #expect(added.status == .forbidden && DriveChoices.added().isEmpty)
        }
    }

    @Test func aDrivesReadOffsetIsSetByHand() async throws {
        let before = AppSettings.shared.drives
        defer {
            AccurateRipCheck().setOffset(nil, for: "FAKE DRIVE 1.0")
            AppSettings.shared.drives = before
        }
        try await TestServer.withServer { client, _ in
            AppSettings.shared.drives = [ConnectedDrive(name: "FAKE DRIVE 1.0", offset: nil, state: .notListed)]
            let set = try await client.ask(.post, "/api/setup/drives", json: ["drive": "FAKE DRIVE 1.0", "offset": 667])
            #expect(set.status == .ok && AccurateRipCheck().offsets["FAKE DRIVE 1.0"] == 667, "\(set.words)")
            #expect(AppSettings.shared.drives.first?.offset == 667)
            let far = try await client.ask(.post, "/api/setup/drives", json: ["drive": "FAKE DRIVE 1.0", "offset": 100_000])
            #expect(far.status == .badRequest && AccurateRipCheck().offsets["FAKE DRIVE 1.0"] == 667)
            let cleared = try await client.ask(.post, "/api/setup/drives", json: ["drive": "FAKE DRIVE 1.0", "offset": NSNull()])
            #expect(cleared.status == .ok && AccurateRipCheck().offsets["FAKE DRIVE 1.0"] == nil)
        }
    }

    @Test func aModelDownloadShowsItsProgressAndCanBeStopped() async throws {
        let (engine, _, root) = FakePlatform.engine()
        let models = root.appendingPathComponent("models", isDirectory: true)
        try FileManager.default.createDirectory(at: models, withIntermediateDirectories: true)
        try Data("lmgg an earlier model".utf8).write(to: models.appendingPathComponent("ggml-own-model.bin"))
        var options = ServerOptions(config: root.appendingPathComponent("config", isDirectory: true))
        options.discs = false
        options.settings = MemorySettingsStore()
        options.secrets = MemorySecretsStore()
        options.modelsFolder = { models }
        let asked = ModelFetches()
        // A fetch that gets half way and then waits to be stopped, or finishes when told to.
        options.fetchModel = { model, folder, progress, cancel in
            asked.note(model.file)
            progress(0)
            progress(0.5)
            while !cancel.isSet && !asked.mayFinish { try await Task.sleep(for: .milliseconds(10)) }
            if cancel.isSet { throw CancellationError() }
            let file = folder.appendingPathComponent(model.file)
            try Data("lmgg the model".utf8).write(to: file)
            progress(1)
            return file
        }
        let known = try #require(SpeechModels.known.first)
        try await EngineServer(engine: engine, options: options).application().test(.router) { client in
            let listed = try await client.ask(.get, "/api/speech/models")
            #expect(listed.status == .ok && listed.json["folder"] as? String == models.path, "\(listed.words)")
            let all = try #require(listed.json["models"] as? [[String: Any]])
            #expect(all.count == SpeechModels.known.count + 1, "the known ones, and the one already in the folder")
            let first = try #require(all.first { $0["file"] as? String == known.file })
            #expect(first["installed"] as? Bool == false && first["megabytes"] as? Int == known.megabytes && first["name"] as? String == known.name)
            #expect(all.first { $0["file"] as? String == "ggml-own-model.bin" }?["installed"] as? Bool == true)

            let started = try await client.ask(.post, "/api/speech/models/\(known.file)/download")
            #expect(started.status == .ok, "\(started.words)")
            func entry() async throws -> [String: Any] {
                let answer = try await client.ask(.get, "/api/speech/models")
                return (answer.json["models"] as? [[String: Any]])?.first { $0["file"] as? String == known.file } ?? [:]
            }
            var seen: [String: Any] = [:]
            for _ in 0..<200 {
                seen = try await entry()
                if seen["progress"] as? Double == 0.5 { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(seen["downloading"] as? Bool == true && seen["progress"] as? Double == 0.5 && seen["installed"] as? Bool == false)
            let twice = try await client.ask(.post, "/api/speech/models/\(known.file)/download")
            #expect(twice.status == .conflict)

            let stopped = try await client.ask(.post, "/api/speech/models/\(known.file)/cancel")
            #expect(stopped.status == .ok)
            for _ in 0..<200 {
                seen = try await entry()
                if seen["downloading"] as? Bool == false { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(seen["downloading"] as? Bool == false && seen["installed"] as? Bool == false && seen["error"] is NSNull, "stopping is no failure")

            // Fetched to the end, it is there; and can be taken away again.
            asked.letFinish()
            _ = try await client.ask(.post, "/api/speech/models/\(known.file)/download")
            for _ in 0..<200 {
                seen = try await entry()
                if seen["installed"] as? Bool == true { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(seen["installed"] as? Bool == true && seen["downloading"] as? Bool == false && asked.files == [known.file, known.file])
            let removed = try await client.ask(.delete, "/api/speech/models/\(known.file)")
            #expect(removed.status == .ok && !FileManager.default.fileExists(atPath: models.appendingPathComponent(known.file).path), "\(removed.words)")
            // Only a model in the folder is fetched or removed, whatever name is sent.
            let unknown = try await client.ask(.post, "/api/speech/models/ggml-not-known.bin/download")
            let outside = try await client.ask(.delete, "/api/speech/models/..%2Fconfig%2Fsettings.json")
            let gone = try await client.ask(.delete, "/api/speech/models/\(known.file)")
            #expect(unknown.status == .notFound && [.notFound, .badRequest].contains(outside.status) && gone.status == .notFound)
        }
    }

    @Test func largePicturesAreScaledDownWhereTheyAre() async throws {
        let limit = AppSettings.shared.largestPicture
        defer { AppSettings.shared.largestPicture = limit }
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Suurikantinen", to: engine)
            let put = try await client.ask(.put, "/api/books/\(id)/cover", bytes: Data("a very large picture".utf8))
            #expect(put.status == .ok, "\(put.words)")
            let name = try #require(engine.data.books.first { $0.id == id }?.coverArtName)
            let cover = name.hasPrefix("/") ? name : engine.imagesFolder.appendingPathComponent(name).path
            #expect(FileManager.default.fileExists(atPath: cover))
            let outside = FileManager.default.temporaryDirectory.appendingPathComponent("outside-\(UUID().uuidString).jpg")
            try Data("not the library's".utf8).write(to: outside)
            defer { try? FileManager.default.removeItem(at: outside) }

            AppSettings.shared.largestPicture = 1000
            let shrunk = try await client.ask(.post, "/api/library/check/shrink", json: ["paths": [cover, outside.path]])
            #expect(shrunk.status == .ok && shrunk.json["done"] as? Int == 1 && shrunk.json["limit"] as? Int == 1000, "\(shrunk.words) \(shrunk.json)")
            #expect((shrunk.json["failed"] as? [String])?.count == 1 && (shrunk.json["failed"] as? [String])?.first?.contains(outside.lastPathComponent) == true)
            let untouched = try Data(contentsOf: outside)
            #expect(untouched == Data("not the library's".utf8))

            let none = try await client.ask(.put, "/api/settings/largestPicture", json: ["value": 0])
            #expect(none.status == .ok && AppSettings.shared.largestPicture == 0, "\(none.words)")
            let nothing = try await client.ask(.post, "/api/library/check/shrink", json: ["paths": [cover]])
            #expect(nothing.status == .conflict && !nothing.words.isEmpty)
            let odd = try await client.ask(.put, "/api/settings/largestPicture", json: ["value": 1234])
            #expect(odd.status == .badRequest)
        }
    }
}

/// What a stand-in model fetch was asked, and whether it may finish.
final class ModelFetches: @unchecked Sendable {
    private let lock = NSLock()
    private var names: [String] = []
    private var finish = false
    var files: [String] { lock.withLock { names } }
    var mayFinish: Bool { lock.withLock { finish } }
    func note(_ file: String) { lock.withLock { names.append(file) } }
    func letFinish() { lock.withLock { finish = true } }
}
#endif
