import Foundation
import Testing
import AudiobookCore
import AudiobookEngine

/// A library written before the engine existed (Tests/Fixtures) is not changed by being opened.
@MainActor @Suite struct ALibraryFromBeforeTheEngine {
    static func contents(of root: URL) -> [String: Data] {
        var found: [String: Data] = [:]
        let base = root.standardizedFileURL.path
        for case let url as URL in FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]) ?? .init() {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            found[String(url.standardizedFileURL.path.dropFirst(base.count + 1))] = try? Data(contentsOf: url)
        }
        return found
    }

    @Test func opensWritesAndClosesWithoutChangingAByte() throws {
        _ = FakePlatform.installed
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/library-before-engine", isDirectory: true)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("earlier-\(UUID().uuidString)", isDirectory: true)
        // Copied file by file: copying the folder whole has failed on a read-only mount.
        let base = fixture.standardizedFileURL.path
        for case let url as URL in FileManager.default.enumerator(at: fixture, includingPropertiesForKeys: [.isRegularFileKey]) ?? .init() {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            let target = root.appendingPathComponent(String(url.standardizedFileURL.path.dropFirst(base.count + 1)))
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contentsOf: url).write(to: target)
        }
        defer { try? FileManager.default.removeItem(at: root) }
        let before = Self.contents(of: root)
        #expect(before.count == 6)
        let engine = LibraryEngine(library: Library(root: root))
        #expect(engine.data.books.map(\.metadata.title).sorted() == ["A Second Book", "Tähtien äänet"])
        #expect(engine.data.books.first { $0.metadata.title == "Tähtien äänet" }?.metadata.narratedBy == "Lukija Öhman")
        engine.writeLibrary()
        engine.closeLibrary()
        let after = Self.contents(of: root)
        #expect(Set(after.keys) == Set(before.keys))
        for (name, bytes) in before { #expect(after[name] == bytes, "\(name) changed") }
    }
}
