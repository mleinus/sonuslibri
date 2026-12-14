#if canImport(SonusLibriServer)
import Foundation
import Testing
import HummingbirdTesting
import AudiobookCore
import AudiobookEngine
import SonusLibriServer

/// Audio sent from the browser (dropped on the page, or chosen from the computer): it is
/// kept in the library's hidden folder until it has been added, and then it goes.
@MainActor @Suite struct UploadingAudio {
    static func uploads(_ engine: LibraryEngine) -> URL { engine.library.staging.appendingPathComponent("Uploads", isDirectory: true) }
    static func there(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    @Test func aDroppedFolderBecomesABookAndTheUploadGoes() async throws {
        try await TestServer.with { client, engine in
            let batch = UUID().uuidString, key = UUID().uuidString.prefix(8)
            let names = ["\(key)-1.mp3", "\(key)-2.mp3"]
            // Each its own sound: identical files in a folder count as copies of one.
            for name in names {
                FakeAudioEngine.shared.script(name, tags: BookTags(album: "Dropped Book", artist: "Minna Canth"))
                let put = try await client.ask(.put, "/api/uploads/\(batch)?name=\(name)&folder=Dropped%20Book/CD%201", bytes: Data("the sound of \(name)".utf8))
                #expect(put.status == .ok, "got \(put.words)")
            }
            let kept = Self.uploads(engine).appendingPathComponent("\(batch)/Dropped Book/CD 1/\(names[0])")
            #expect(Self.there(kept), "an upload waits under its batch, in the folder it was dropped in")
            let add = try await client.ask(.post, "/api/uploads/\(batch)/add", json: ["into": "new"])
            #expect(add.status == .ok && add.json["revision"] is Int, "got \(add.words)")
            #expect(await FakePlatform.wait { engine.data.books.contains { $0.metadata.title == "Dropped Book" && $0.chapters.count == 2 } })
            #expect(await FakePlatform.wait { !Self.there(Self.uploads(engine).appendingPathComponent(batch)) }, "the library has its own copy now")
        }
    }

    @Test func onlyAudioAndWhatDescribesItIsTaken() async throws {
        try await TestServer.with { client, engine in
            let batch = UUID().uuidString
            let script = try await client.ask(.put, "/api/uploads/\(batch)?name=run.sh", bytes: Data("#!/bin/sh".utf8))
            #expect(script.status == .unsupportedMediaType && script.words.contains("audio"))
            let page = try await client.ask(.put, "/api/uploads/\(batch)?name=index.html", bytes: Data("<p>".utf8))
            #expect(page.status == .unsupportedMediaType)
            let sheet = try await client.ask(.put, "/api/uploads/\(batch)?name=disc.cue", bytes: Data("FILE".utf8))
            #expect(sheet.status == .ok, "a cue sheet describes a rip")
            #expect(!Self.there(Self.uploads(engine).appendingPathComponent("\(batch)/run.sh")))
        }
    }

    @Test func aPlaylistCannotBringInFilesFromOutsideItsBatch() async throws {
        try await TestServer.with { client, engine in
            // Audio elsewhere on the server, which no page was given.
            let elsewhere = try FakePlatform.audioFolder("Private", files: ["secret.mp3"])
            let batch = UUID().uuidString, before = engine.data.books.count
            let list = Data("\(elsewhere.appendingPathComponent("secret.mp3").path)\n".utf8)
            #expect(try await client.ask(.put, "/api/uploads/\(batch)?name=all.m3u", bytes: list).status == .ok)
            let add = try await client.ask(.post, "/api/uploads/\(batch)/add", json: ["into": "new"])
            #expect(add.status == .forbidden && add.words.contains("secret.mp3"), "got \(add.status) \(add.words)")
            #expect(engine.data.books.count == before && engine.activity == nil)
            #expect(!Self.there(Self.uploads(engine).appendingPathComponent(batch)), "a refused batch is not kept")
        }
    }

    @Test func whatArrivesAfterAddingWasAskedIsNotPartOfIt() async throws {
        try await TestServer.with { client, engine in
            let batch = UUID().uuidString, name = "\(UUID().uuidString.prefix(8)).mp3"
            FakeAudioEngine.shared.script(name, tags: BookTags(album: "Sealed Book", artist: "Minna Canth"))
            _ = try await client.ask(.put, "/api/uploads/\(batch)?name=\(name)", bytes: Data("the sound of \(name)".utf8))
            #expect(try await client.ask(.post, "/api/uploads/\(batch)/add", json: ["into": "new"]).status == .ok)
            #expect(!Self.there(Self.uploads(engine).appendingPathComponent(batch)), "the batch is set aside before adding is answered")
            // The batch was set aside when adding was asked: what is sent under its id now is another batch.
            let late = try await client.ask(.put, "/api/uploads/\(batch)?name=late.mp3", bytes: Data("the sound of late".utf8))
            #expect(late.status == .ok)
            #expect(await FakePlatform.wait { engine.data.books.contains { $0.metadata.title == "Sealed Book" } && engine.activity == nil })
            let staged = { (try? FileManager.default.contentsOfDirectory(atPath: Self.uploads(engine).path)) ?? [] }
            #expect(await FakePlatform.wait { staged() == [batch] }, "only the late file's batch is left, got \(staged())")
            #expect(engine.data.books.first { $0.metadata.title == "Sealed Book" }?.chapters.count == 1)
            #expect(Self.there(Self.uploads(engine).appendingPathComponent("\(batch)/late.mp3")))
        }
    }

    @Test func aLibraryFolderNamedUploadsIsNotTheStagingFolder() async throws {
        try await TestServer.with { client, engine in
            // An author can be called anything, "Uploads" too: that folder is the library's own.
            let authors = engine.library.root.appendingPathComponent("Uploads/A Book", isDirectory: true)
            try FileManager.default.createDirectory(at: authors, withIntermediateDirectories: true)
            let batch = UUID().uuidString
            _ = try await client.ask(.put, "/api/uploads/\(batch)?name=one.mp3", bytes: Data("sound".utf8))
            #expect(!Self.there(engine.library.root.appendingPathComponent("Uploads/\(batch)")))
            _ = try await client.ask(.delete, "/api/uploads/\(batch)")
            #expect(Self.there(authors))
        }
    }

    @Test func startingClearsOnlyWhatUploadsLeft() async throws {
        let (engine, _, _) = FakePlatform.engine()
        let staging = Self.uploads(engine)
        let left = staging.appendingPathComponent(UUID().uuidString, isDirectory: true), other = staging.appendingPathComponent("kept by hand", isDirectory: true)
        let sealed = staging.appendingPathComponent("adding-\(UUID().uuidString)", isDirectory: true)
        for folder in [left, sealed, other] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        EngineServer.clearLeftUploads(in: staging)
        #expect(!Self.there(left) && !Self.there(sealed) && Self.there(other))
    }

    @Test func thePageIsToldWhatCanBeSent() async throws {
        try await TestServer.withServer(largestUpload: 4096) { client, _ in
            let answer = try await client.ask(.get, "/api/uploads")
            let kinds = try #require(answer.json["kinds"] as? [String])
            #expect(kinds.contains("mp3") && kinds.contains("m4b") && kinds.contains("cue") && kinds.contains("m3u") && !kinds.contains("sh"))
            #expect(kinds == kinds.sorted() && answer.json["largest"] as? Int == 4096)
        }
    }

    @Test func aNameCannotLeaveItsBatch() async throws {
        try await TestServer.with { client, engine in
            let batch = UUID().uuidString
            for query in ["name=..%2Fout.mp3", "name=a%2Fb.mp3", "name=.hidden.mp3", "name=ok.mp3&folder=..%2F..", "name=ok.mp3&folder=a%2F.%2Fb",
                          "name=ok.mp3&folder=%2Fetc", "name=", "folder=x"] {
                let answer = try await client.ask(.put, "/api/uploads/\(batch)?\(query)", bytes: Data("sound".utf8))
                #expect(answer.status == .badRequest, "\(query) got \(answer.status)")
            }
            let odd = try await client.ask(.put, "/api/uploads/not-a-batch?name=ok.mp3", bytes: Data("sound".utf8))
            #expect(odd.status == .badRequest)
            #expect(!Self.there(engine.library.root.appendingPathComponent("out.mp3")) && !Self.there(Self.uploads(engine).appendingPathComponent("out.mp3")))
        }
    }

    @Test func aFileOverTheLimitIsRefusedAndNothingOfItKept() async throws {
        try await TestServer.withServer(largestUpload: 8) { client, server in
            let batch = UUID().uuidString
            let big = try await client.ask(.put, "/api/uploads/\(batch)?name=big.mp3", bytes: Data("more than eight bytes".utf8))
            #expect(big.status == .contentTooLarge && big.words.contains("large"))
            let folder = Self.uploads(server.engine).appendingPathComponent(batch)
            #expect(((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).isEmpty)
            let small = try await client.ask(.put, "/api/uploads/\(batch)?name=ok.mp3", bytes: Data("8 bytes!".utf8))
            #expect(small.status == .ok)
        }
    }

    @Test func nothingUploadedCannotBeAddedAndAStoppedUploadLeavesNothing() async throws {
        try await TestServer.with { client, engine in
            let batch = UUID().uuidString
            let none = try await client.ask(.post, "/api/uploads/\(batch)/add", json: ["into": "new"])
            #expect(none.status == .notFound)
            _ = try await client.ask(.put, "/api/uploads/\(batch)?name=one.mp3", bytes: Data("sound".utf8))
            let wrong = try await client.ask(.post, "/api/uploads/\(batch)/add", json: ["into": "somewhere"])
            #expect(wrong.status == .badRequest)
            let stop = try await client.ask(.delete, "/api/uploads/\(batch)")
            #expect(stop.status == .ok && !Self.there(Self.uploads(engine).appendingPathComponent(batch)))
            let again = try await client.ask(.delete, "/api/uploads/\(batch)")
            #expect(again.status == .ok, "stopping twice is no error")
        }
    }

    @Test func aPageThatIsNotSignedInCannotUpload() async throws {
        try await TestServer.with(listen: "0.0.0.0", access: "password") { client, _ in
            let answer = try await client.ask(.put, "/api/uploads/\(UUID().uuidString)?name=ok.mp3", host: "192.168.1.20:8080", bytes: Data("sound".utf8))
            #expect(answer.status == .unauthorized)
        }
    }
}
#endif
