#if canImport(SonusLibriServer)
import Foundation
import Testing
import HummingbirdTesting
import AudiobookCore
import AudiobookEngine
import SonusLibriServer

@MainActor @Suite struct AddingThroughTheAPI {
    /// A source folder with a book in it, and beside it a folder the source's links lead out to.
    static func source() throws -> (source: URL, outside: URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("adding-\(UUID().uuidString)", isDirectory: true)
        let source = root.appendingPathComponent("input", isDirectory: true), outside = root.appendingPathComponent("muualla", isDirectory: true)
        let book = source.appendingPathComponent("Seitsemän veljestä/CD 1", isDirectory: true)
        try FileManager.default.createDirectory(at: book, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try Data(count: 2048).write(to: book.appendingPathComponent("01 Alku.mp3"))
        try Data(count: 10).write(to: book.appendingPathComponent("muistiinpanot.txt"))
        try Data(count: 64).write(to: book.appendingPathComponent("levy.cue"))
        try Data(count: 512).write(to: outside.appendingPathComponent("salainen.mp3"))
        try FileManager.default.createSymbolicLink(at: source.appendingPathComponent("ulos"), withDestinationURL: outside)
        try FileManager.default.createSymbolicLink(at: book.appendingPathComponent("lainattu.mp3"), withDestinationURL: outside.appendingPathComponent("salainen.mp3"))
        return (source, outside)
    }

    static func query(_ path: String) -> String {
        path.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? path
    }

    @Test func browsingStaysInsideTheSource() async throws {
        let (source, outside) = try Self.source()
        defer { try? FileManager.default.removeItem(at: source.deletingLastPathComponent()) }
        try await TestServer.withServer(sources: [source]) { client, _ in
            let sources = try await client.ask(.get, "/api/sources")
            let listed = try #require((sources.json["sources"] as? [[String: Any]])?.first)
            #expect(listed["name"] as? String == "input" && listed["index"] as? Int == 0 && listed["writable"] as? Bool == true)

            let top = try await client.ask(.get, "/api/browse?source=0")
            #expect(top.status == .ok, "\(top.words)")
            #expect((top.json["folders"] as? [[String: Any]])?.compactMap { $0["name"] as? String } == ["Seitsemän veljestä"], "a link out of the source isn't shown")

            let disc = try await client.ask(.get, "/api/browse?source=0&path=\(Self.query("Seitsemän veljestä/CD 1"))")
            let files = try #require(disc.json["files"] as? [[String: Any]])
            #expect(files.compactMap { $0["name"] as? String } == ["01 Alku.mp3", "levy.cue"], "audio and what describes it; no notes, no link out")
            #expect(files.first?["bytes"] as? Int == 2048 && files.first?["kind"] as? String == "mp3")
            #expect(files.first?["path"] as? String == "Seitsemän veljestä/CD 1/01 Alku.mp3" && disc.json["parent"] as? String == "Seitsemän veljestä")

            for path in ["..", "Seitsemän veljestä/../..", "../muualla", outside.path, "/etc", "ulos", "Seitsemän veljestä/CD 1/lainattu.mp3"] {
                let answer = try await client.ask(.get, "/api/browse?source=0&path=\(Self.query(path))")
                #expect(answer.status == .forbidden && !answer.words.isEmpty, "\(path): \(answer.status)")
            }
            let gone = try await client.ask(.get, "/api/browse?source=0&path=eiole").status
            let unknown = try await client.ask(.get, "/api/browse?source=4").status
            let unnamed = try await client.ask(.get, "/api/browse").status
            #expect(gone == .notFound && unknown == .notFound && unnamed == .badRequest)
        }
    }

    @Test func addingAFolderMakesItsBooks() async throws {
        let key = UUID().uuidString.prefix(8)
        let names = ["\(key)-1.mp3", "\(key)-2.mp3"]
        let folder = try FakePlatform.audioFolder("Lisättävä \(key)", files: names)
        for name in names { FakeAudioEngine.shared.script(name, tags: BookTags(album: "Lisättävä \(key)", artist: "Minna Canth")) }
        try await TestServer.withServer(sources: [folder.deletingLastPathComponent()]) { client, server in
            let engine = server.engine
            let out = try await client.ask(.post, "/api/add", json: ["source": 0, "paths": ["../\(folder.lastPathComponent)"], "into": "new"])
            let odd = try await client.ask(.post, "/api/add", json: ["source": 0, "paths": [folder.lastPathComponent], "into": "somewhere"])
            let none = try await client.ask(.post, "/api/add", json: ["source": 0, "paths": [String](), "into": "new"])
            #expect(out.status == .forbidden && odd.status == .badRequest && none.status == .badRequest)
            #expect(engine.activity == nil && engine.data.books.allSatisfy(\.chapters.isEmpty), "nothing was added")

            let answer = try await client.ask(.post, "/api/add", json: ["source": 0, "paths": [folder.lastPathComponent], "into": "new"])
            #expect(answer.status == .ok, "\(answer.words)")
            #expect(await FakePlatform.wait { engine.activity == nil && engine.data.books.contains { $0.metadata.title == "Lisättävä \(key)" && $0.chapters.count == 2 } })
            let book = try #require(engine.data.books.first { $0.metadata.title == "Lisättävä \(key)" })

            // More files into the book that is there.
            let more = folder.deletingLastPathComponent().appendingPathComponent("Lisää \(key)", isDirectory: true)
            try FileManager.default.createDirectory(at: more, withIntermediateDirectories: true)
            try Data("the sound of \(key)-3.mp3".utf8).write(to: more.appendingPathComponent("\(key)-3.mp3"))
            FakeAudioEngine.shared.script("\(key)-3.mp3", tags: BookTags(album: "Lisättävä \(key)", artist: "Minna Canth"))
            let into = try await client.ask(.post, "/api/add", json: ["source": 0, "paths": [more.lastPathComponent], "into": book.id.uuidString])
            #expect(into.status == .ok, "\(into.words)")
            #expect(await FakePlatform.wait { engine.activity == nil && engine.data.books.first { $0.id == book.id }?.chapters.flatMap(\.files).count == 3 })
            let lost = try await client.ask(.post, "/api/add", json: ["source": 0, "paths": [more.lastPathComponent], "into": UUID().uuidString])
            #expect(lost.status == .notFound)
        }
    }

    @Test func updateOriginalsIsRefusedOnAReadOnlySource() async throws {
        let key = UUID().uuidString.prefix(8)
        let names = ["\(key)-1.mp3", "\(key)-2.mp3"]
        let folder = try FakePlatform.audioFolder("Suojattu \(key)", files: names)
        for name in names { FakeAudioEngine.shared.script(name, tags: BookTags(album: "Suojattu \(key)", artist: "Juhani Aho")) }
        let source = folder.deletingLastPathComponent()
        try await TestServer.withServer(sources: [source], readOnly: [source]) { client, server in
            let engine = server.engine
            let sources = try await client.ask(.get, "/api/sources")
            #expect((sources.json["sources"] as? [[String: Any]])?.first?["writable"] as? Bool == false)
            _ = try await client.ask(.post, "/api/add", json: ["source": 0, "paths": [folder.lastPathComponent], "into": "new"])
            #expect(await FakePlatform.wait { engine.activity == nil && engine.data.books.contains { $0.metadata.title == "Suojattu \(key)" } })
            let book = try #require(engine.data.books.first { $0.metadata.title == "Suojattu \(key)" })
            let plan = try await client.ask(.get, "/api/books/\(book.id)/originals")
            #expect(plan.json["canUpdate"] as? Bool == false && (plan.json["problem"] as? String)?.isEmpty == false)
            let answer = try await client.ask(.post, "/api/books/\(book.id)/update-originals", json: ["chapters": true])
            #expect(answer.status == .forbidden && answer.words.contains("read-only"), "\(answer.status) \(answer.words)")
            #expect(engine.activity == nil)
        }
    }

    @Test func whatLeadsOutOfTheSourceIsNotAdded() async throws {
        let (source, outside) = try Self.source()
        defer { try? FileManager.default.removeItem(at: source.deletingLastPathComponent()) }
        // A playlist and a cue sheet that name audio elsewhere on the disk.
        let lists = source.appendingPathComponent("Listat", isDirectory: true), cues = source.appendingPathComponent("Cuet", isDirectory: true)
        let fine = source.appendingPathComponent("Kunnossa", isDirectory: true)
        for folder in [lists, cues, fine] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        try "#EXTM3U\n\(outside.path)/salainen.mp3\n".write(to: lists.appendingPathComponent("kaikki.m3u"), atomically: true, encoding: .utf8)
        try "[playlist]\nFile1=file://\(outside.path)/salainen.mp3\nNumberOfEntries=1\n".write(to: cues.appendingPathComponent("levy.pls"), atomically: true, encoding: .utf8)
        try "\u{FEFF}../../muualla/salainen.mp3\n".write(to: cues.appendingPathComponent("merkitty.m3u8"), atomically: true, encoding: .utf8)
        // A playlist that names another, which names the file outside.
        try "../Listat/kaikki.m3u\n".write(to: fine.deletingLastPathComponent().appendingPathComponent("ketju.m3u"), atomically: true, encoding: .utf8)
        try Data("the sound of kunnossa.mp3".utf8).write(to: fine.appendingPathComponent("kunnossa.mp3"))
        try "#EXTM3U\nkunnossa.mp3\n".write(to: fine.appendingPathComponent("lista.m3u"), atomically: true, encoding: .utf8)
        try await TestServer.withServer(sources: [source]) { client, server in
            // The book's folder holds a link to a file outside; so does the source's top.
            for path in ["Seitsemän veljestä", "", "Listat", "Listat/kaikki.m3u", "Cuet", "Cuet/levy.pls", "Cuet/merkitty.m3u8"] {
                let answer = try await client.ask(.post, "/api/add", json: ["source": 0, "paths": [path], "into": "new"])
                #expect(answer.status == .forbidden && answer.words.contains("outside"), "\(path): \(answer.status) \(answer.words)")
            }
            // Whatever a chain of playlists comes to, nothing from outside gets in.
            _ = try await client.ask(.post, "/api/add", json: ["source": 0, "paths": ["ketju.m3u"], "into": "new"])
            _ = await FakePlatform.wait(seconds: 1) { server.engine.activity == nil }
            #expect(server.engine.activity == nil && server.engine.queuedAdds.isEmpty && server.engine.data.books.allSatisfy(\.chapters.isEmpty))
            let inside = try await client.ask(.post, "/api/add", json: ["source": 0, "paths": ["Kunnossa"], "into": "new"])
            #expect(inside.status == .ok, "a playlist naming its own folder's files is fine: \(inside.words)")
        }
    }

    @Test func aReadOnlySourceInsideAnotherStaysReadOnly() async throws {
        let key = UUID().uuidString.prefix(8)
        let names = ["\(key)-1.mp3"]
        let folder = try FakePlatform.audioFolder("Sisäkkäin \(key)", files: names)
        for name in names { FakeAudioEngine.shared.script(name, tags: BookTags(album: "Sisäkkäin \(key)", artist: "Maria Jotuni")) }
        let outer = folder.deletingLastPathComponent()
        // The wide source may be written, the folder in it not: named in either order.
        for sources in [[outer, folder], [folder, outer]] {
            try await TestServer.withServer(sources: sources, readOnly: [folder]) { client, server in
                let engine = server.engine
                let wide = sources.firstIndex(of: outer) ?? 0
                _ = try await client.ask(.post, "/api/add", json: ["source": wide, "paths": [folder.lastPathComponent], "into": "new"])
                #expect(await FakePlatform.wait { engine.activity == nil && engine.data.books.contains { $0.metadata.title == "Sisäkkäin \(key)" } })
                let book = try #require(engine.data.books.first { $0.metadata.title == "Sisäkkäin \(key)" })
                let answer = try await client.ask(.post, "/api/books/\(book.id)/update-originals", json: ["chapters": true])
                #expect(answer.status == .forbidden && answer.words.contains("read-only"), "\(answer.status) \(answer.words)")
            }
        }
    }

    @Test func aBookAddedFromElsewhereHasNoOriginalsToUpdate() async throws {
        // Added by the command, from a folder that is no source: the page may not write there.
        try await TestServer.withServer(sources: []) { client, server in
            let id = try await TestServer.addBook("Muualta", to: server.engine)
            let answer = try await client.ask(.post, "/api/books/\(id)/update-originals", json: ["chapters": false])
            #expect(answer.status == .forbidden && !answer.words.isEmpty)
        }
    }
}
#endif
