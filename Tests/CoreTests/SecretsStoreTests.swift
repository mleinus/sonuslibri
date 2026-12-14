import Foundation
import Testing
import AudiobookCore
import PlatformTools
import ServerPlugins

/// The secrets file used where there is no keychain (Linux, Windows), and the server keys
/// kept through whichever store is installed.
@Suite struct SecretsStores {
    private func newFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("secrets-\(UUID().uuidString).json")
    }

    @Test func secretRoundTrips() {
        let file = newFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let store = FileSecretsStore(file: file)
        #expect(store.secret(for: "SonusLibri: Audiobookshelf") == nil && !store.hasSecret(for: "SonusLibri: Audiobookshelf"))
        #expect(store.setSecret("abc.def", for: "SonusLibri: Audiobookshelf"))
        let again = FileSecretsStore(file: file)
        #expect(again.secret(for: "SonusLibri: Audiobookshelf") == "abc.def" && again.hasSecret(for: "SonusLibri: Audiobookshelf"))
    }

    @Test func deletingRemoves() {
        let file = newFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let store = FileSecretsStore(file: file)
        store.setSecret("abc", for: "a")
        #expect(store.setSecret(nil, for: "a"))
        #expect(FileSecretsStore(file: file).secret(for: "a") == nil)
    }

    /// What tells the server its password was cleared on purpose: only a file read and
    /// understood that keeps none. A missing or damaged file says nothing either way.
    @Test func onlyAReadableFileSaysASecretIsSurelyNotKept() throws {
        let file = newFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let store = FileSecretsStore(file: file)
        #expect(!store.surelyLacks("a"), "no file: nothing is known")
        store.setSecret("abc", for: "a")
        #expect(!store.surelyLacks("a"))
        FileSecretsStore(file: file).setSecret(nil, for: "a")
        #expect(store.surelyLacks("a"), "cleared by another program: surely not kept")
        try Data("{ not json".utf8).write(to: file)
        #expect(!store.surelyLacks("a") && !store.hasSecret(for: "a"), "a damaged file: nothing is known")
        #expect(MemorySecretsStore().surelyLacks("a"))
    }

    @Test func fileIsOwnerOnly() throws {
        let file = newFile()
        defer { try? FileManager.default.removeItem(at: file) }
        FileSecretsStore(file: file).setSecret("abc", for: "a")
        let mode = try #require(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber)
        #expect(mode.intValue == 0o600)
    }

    @Test func aServerKeyIsTrimmedAndAnEmptyOneRemovesIt() {
        let store = MemorySecretsStore()
        #expect(HomeServerToken.save("  key-1\n", service: "s", in: store))
        #expect(store.secret(for: "s") == "key-1")
        #expect(HomeServerToken.save("   ", service: "s", in: store))
        #expect(store.secret(for: "s") == nil)
    }

    @Test func aKeyUnderTheEarlierNameMovesToTheNewOne() {
        let store = MemorySecretsStore()
        store.setSecret("old-key", for: "earlier")
        #expect(HomeServerToken.read(service: "now", earlierService: "earlier", in: store) == "old-key")
        #expect(store.secret(for: "now") == "old-key" && store.secret(for: "earlier") == nil)
        #expect(HomeServerToken.read(service: "now", earlierService: "earlier", in: store) == "old-key")
    }
}
