import Foundation
import Testing
import AudiobookCore
import PlatformTools

/// The settings file used where there is no system store for preferences (Linux, Windows).
@Suite struct SettingsStores {
    private func newFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("settings-\(UUID().uuidString).json")
    }

    @Test func unsetKeysFallBack() {
        let store = JSONSettingsStore(file: newFile())
        #expect(store.bool(forKey: "none") == false)
        #expect(store.integer(forKey: "none") == 0)
        #expect(store.double(forKey: "none") == 0)
        #expect(store.string(forKey: "none") == nil)
        #expect(store.data(forKey: "none") == nil)
        #expect(store.stringArray(forKey: "none") == nil)
        #expect(store.object(forKey: "none") == nil)
    }

    @Test func valuesRoundTripThroughTheFile() {
        let file = newFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let first = JSONSettingsStore(file: file)
        first.set("Luku", forKey: "word")
        first.set(true, forKey: "pad")
        first.set(9, forKey: "start")
        first.set(3.0, forKey: "whole")
        first.set(0.25, forKey: "part")
        first.set(Data([0, 1, 254, 255]), forKey: "bytes")
        first.set(["finna", "plex"], forKey: "plugins.on")
        first.set(["a": "b"], forKey: "names")

        let second = JSONSettingsStore(file: file)
        #expect(second.string(forKey: "word") == "Luku")
        #expect(second.bool(forKey: "pad") == true)
        #expect(second.object(forKey: "pad") as? Bool == true)
        #expect(second.integer(forKey: "start") == 9)
        #expect(second.double(forKey: "start") == 9)
        #expect(second.double(forKey: "whole") == 3.0)
        #expect(second.double(forKey: "part") == 0.25)
        #expect(second.data(forKey: "bytes") == Data([0, 1, 254, 255]))
        #expect(second.stringArray(forKey: "plugins.on") == ["finna", "plex"])
        #expect(second.object(forKey: "names") as? [String: String] == ["a": "b"])
        #expect(second.string(forKey: "pad") == nil, "a switch isn't read as text")
    }

    @Test func nilRemoves() {
        let file = newFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let store = JSONSettingsStore(file: file)
        store.set("x", forKey: "a")
        store.set(nil, forKey: "a")
        #expect(store.object(forKey: "a") == nil)
        #expect(JSONSettingsStore(file: file).object(forKey: "a") == nil)
    }

    @Test func damagedFileStartsEmptyAndIsKept() throws {
        let file = newFile(), kept = file.appendingPathExtension("damaged")
        defer { for url in [file, kept] { try? FileManager.default.removeItem(at: url) } }
        try Data(#"{"a":"#.utf8).write(to: file)
        let store = JSONSettingsStore(file: file)
        #expect(store.object(forKey: "a") == nil)
        #expect(try Data(contentsOf: kept) == Data(#"{"a":"#.utf8))
        store.set("fine", forKey: "b")
        #expect(JSONSettingsStore(file: file).string(forKey: "b") == "fine")
    }

    @Test func theMemoryStoreKeepsWhatItIsGiven() {
        let store = MemorySettingsStore(["levelVolume": true])
        #expect(store.bool(forKey: "levelVolume"))
        store.set(["x"], forKey: "list")
        #expect(store.stringArray(forKey: "list") == ["x"])
    }

    @Test func theSystemStoreReadsWhatUserDefaultsHolds() throws {
        let name = "settings-store-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("x", forKey: "selfTest.store")
        let store = UserDefaultsStore(defaults)
        #expect(store.string(forKey: "selfTest.store") == "x")
        #expect(store.bool(forKey: "unset") == false)
        store.set(nil, forKey: "selfTest.store")
        #expect(defaults.object(forKey: "selfTest.store") == nil)
    }
}

/// What a service's icon says under its name.
@Suite struct AServicesStanding {
    @Test func oneThatDoesntAnswerSaysWhenItLastDid() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        let noon = Date(timeIntervalSince1970: 1_799_928_000)
        var shelf = ServiceStatus(id: "audiobookshelf", name: "Audiobookshelf", standing: .up, words: "Connected", lastSeen: noon)
        func said(_ now: Date) -> String { shelf.said(at: now, locale: Locale(identifier: "en_GB"), timeZone: utc) }
        #expect(said(noon) == "Connected")
        (shelf.standing, shelf.words, shelf.answering) = (.trouble, "Not answering", false)
        #expect(said(noon.addingTimeInterval(3600)) == "Not answering · last seen 12:00")
        #expect(said(noon.addingTimeInterval(86400)).hasPrefix("Not answering · last seen 14 Jan"), "got \(said(noon.addingTimeInterval(86400)))")
        shelf.lastSeen = nil
        #expect(said(noon) == "Not answering")
    }
}
