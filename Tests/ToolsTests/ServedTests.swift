#if os(Linux)
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Glibc
import Testing
import AudiobookCore
import PlatformTools

/// The program serving a library with the real tools, asked over real connections.
@Suite struct TheProgramServing {
    /// A running `sonuslibri serve` with one source folder.
    final class Served: Sendable {
        let port: Int
        let data: URL
        let source: URL
        private let stop = CancelFlag()

        init() async throws {
            port = 20_000 + Int.random(in: 0..<20_000)
            data = MadeAudio.folder.appendingPathComponent("served-\(UUID().uuidString)", isDirectory: true)
            source = data.appendingPathComponent("input", isDirectory: true)
            try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
            let arguments = ["serve", "--port", String(port), "--data", data.path, "--source", source.path]
            let stop = self.stop
            Task.detached { _ = try? await ToolRunner.run(TheCommand.program, arguments, cancel: stop) }
            for _ in 0..<150 {
                if (try? await ask("GET", "/api/about"))?.status == 200 { return }
                try await Task.sleep(for: .milliseconds(100))
            }
            throw Failed(what: "the server didn't start")
        }

        func end() { stop.set() }

        struct Failed: Error { var what: String }

        func ask(_ method: String, _ path: String, json: [String: Any]? = nil, bytes: Data? = nil) async throws -> (status: Int, body: Data, type: String) {
            var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)\(path)")!)
            request.httpMethod = method
            if let json {
                request.httpBody = try JSONSerialization.data(withJSONObject: json)
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
            if let bytes { request.httpBody = bytes }
            let (body, answer) = try await URLSession.shared.data(for: request)
            let http = answer as? HTTPURLResponse
            return (http?.statusCode ?? 0, body, http?.value(forHTTPHeaderField: "Content-Type") ?? "")
        }

        func object(_ path: String) async throws -> [String: Any] {
            (try JSONSerialization.jsonObject(with: try await ask("GET", path).body)) as? [String: Any] ?? [:]
        }

        /// Adds a file of the source as a book; the book's id and its file's.
        func add(_ name: String) async throws -> (book: String, file: String) {
            let added = try await ask("POST", "/api/add", json: ["source": 0, "paths": [name], "into": "new"])
            guard added.status == 200 else { throw Failed(what: "add: \(String(decoding: added.body, as: UTF8.self))") }
            for _ in 0..<300 {
                let state = try await object("/api/state")
                let books = (state["library"] as? [String: Any])?["books"] as? [[String: Any]] ?? []
                if state["activity"] is NSNull, let id = books.first?["id"] as? String {
                    let book = (try await object("/api/books/\(id)"))["book"] as? [String: Any]
                    let file = ((book?["chapters"] as? [[String: Any]])?.first?["files"] as? [[String: Any]])?.first?["id"] as? String
                    if let file { return (id, file) }
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            throw Failed(what: "the book didn't appear")
        }

        /// The FFmpeg processes now reading from this server's folders.
        func converters() -> Int {
            let processes = (try? FileManager.default.contentsOfDirectory(atPath: "/proc")) ?? []
            return processes.filter { Int($0) != nil }.count { process in
                guard let line = FileManager.default.contents(atPath: "/proc/\(process)/cmdline") else { return false }
                let words = String(decoding: line, as: UTF8.self)
                return words.contains("ffmpeg") && words.contains(data.lastPathComponent) && words.contains("adts")
            }
        }
    }

    @Test func alacIsConvertedAndStartsWhereAsked() async throws {
        let served = try await Served()
        defer { served.end() }
        try await MadeAudio.make(MadeAudio.sine(440, seconds: 6) + ["-c:a", "alac", served.source.appendingPathComponent("häviötön.m4a").path])
        let (_, file) = try await served.add("häviötön.m4a")
        let whole = try await served.ask("GET", "/api/files/\(file)/audio")
        #expect(whole.status == 200 && whole.type == "audio/aac", "\(whole.status) \(String(decoding: whole.body.prefix(600), as: UTF8.self))")
        // AAC in ADTS frames: each begins with twelve set bits.
        #expect(whole.body.count > 20_000 && whole.body.first == 0xFF && (whole.body.dropFirst().first ?? 0) & 0xF0 == 0xF0)
        let late = try await served.ask("GET", "/api/files/\(file)/audio?t=4")
        #expect(late.status == 200 && late.body.first == 0xFF)
        #expect(late.body.count * 2 < whole.body.count, "two of six seconds: \(late.body.count) of \(whole.body.count) bytes")
        let odd = try await served.ask("GET", "/api/files/\(file)/audio?t=-3")
        #expect(odd.status == 400)
        let past = try await served.ask("GET", "/api/files/\(file)/audio?t=600")
        #expect(past.status == 416 && String(decoding: past.body, as: UTF8.self).contains("no sound"), "\(past.status)")
        for _ in 0..<20 where served.converters() > 0 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(served.converters() == 0, "a finished conversion leaves nothing running")
    }

    @Test func aClientThatLeavesLeavesNoFFmpeg() async throws {
        let served = try await Served()
        defer { served.end() }
        // Half an hour of sound: far more than a connection holds waiting, so FFmpeg has to wait for the listener.
        try await MadeAudio.make(MadeAudio.sine(220, seconds: 1800, rate: 22_050) + ["-ac", "1", "-c:a", "alac", served.source.appendingPathComponent("pitkä.m4a").path])
        let (_, file) = try await served.add("pitkä.m4a")

        let connection = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #expect(connection >= 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(served.port).bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let connected = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(connection, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        #expect(connected == 0)
        let request = "GET /api/files/\(file)/audio?t=60 HTTP/1.1\r\nHost: 127.0.0.1:\(served.port)\r\n\r\n"
        _ = request.withCString { send(connection, $0, strlen($0), 0) }
        var first = [UInt8](repeating: 0, count: 4096)
        #expect(recv(connection, &first, first.count, 0) > 0, "the sound begins to come")

        // The listener takes no more: FFmpeg waits rather than convert the whole book into memory.
        try await Task.sleep(for: .milliseconds(1500))
        #expect(served.converters() == 1, "FFmpeg is still at it, waiting for the listener")
        close(connection)
        let left = Date()
        while served.converters() > 0, Date().timeIntervalSince(left) < 5 { try await Task.sleep(for: .milliseconds(25)) }
        #expect(served.converters() == 0 && Date().timeIntervalSince(left) < 1, "gone \(Date().timeIntervalSince(left)) s after the listener")
    }

    @Test func aDamagedPictureIsRefusedInWords() async throws {
        let served = try await Served()
        defer { served.end() }
        try FileManager.default.copyItem(at: try await MadeAudio.file("tagged.mp3"), to: served.source.appendingPathComponent("kirja.mp3"))
        let (book, _) = try await served.add("kirja.mp3")
        let damaged = try await served.ask("PUT", "/api/books/\(book)/cover", bytes: Data("this was a picture once".utf8))
        let words = ((try? JSONSerialization.jsonObject(with: damaged.body)) as? [String: Any])?["error"] as? String
        #expect(damaged.status == 400 && words?.contains("picture") == true, "\(damaged.status) \(words ?? "")")

        let cover = try Data(contentsOf: try await MadeAudio.file("cover.jpg"))
        let put = try await served.ask("PUT", "/api/books/\(book)/cover", bytes: cover)
        #expect(put.status == 200, "\(String(decoding: put.body, as: UTF8.self))")
        let shown = try await served.ask("GET", "/api/books/\(book)/cover")
        let small = try await served.ask("GET", "/api/books/\(book)/cover?size=100")
        #expect(shown.status == 200 && shown.type.hasPrefix("image/") && shown.body.count > 500)
        #expect(small.status == 200 && small.body.count < shown.body.count, "600 pixels made 100: \(small.body.count) of \(shown.body.count) bytes")
    }
}
#endif
