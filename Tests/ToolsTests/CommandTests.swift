#if os(Linux)
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
import AudiobookCore
import PlatformTools

/// The `sonuslibri` program itself, run as a person would run it: each command prints JSON.
@Suite struct TheCommand {
    /// The program, built beside the tests.
    static let program = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("sonuslibri")

    static func run(_ arguments: [String], data given: URL? = nil) async throws -> (status: Int32, answer: [String: Any], said: String) {
        let data = given ?? MadeAudio.folder.appendingPathComponent("data-\(UUID().uuidString)", isDirectory: true)
        let result = try await ToolRunner.run(program, arguments + ["--data", data.path])
        let answer = (try? JSONSerialization.jsonObject(with: result.output)) as? [String: Any] ?? [:]
        return (result.status, answer, String(decoding: result.output, as: UTF8.self) + result.errorTail)
    }

    @Test func toolsListsWhatWasFoundWithVersions() async throws {
        let (status, answer, said) = try await Self.run(["tools"])
        #expect(status == 0, "\(said)")
        let ffmpeg = try #require(answer["ffmpeg"] as? [String: Any])
        #expect((ffmpeg["path"] as? String)?.hasSuffix("/ffmpeg") == true && (ffmpeg["version"] as? String)?.isEmpty == false)
        #expect((ffmpeg["encoders"] as? [String: Bool])?["aac"] == true && (ffmpeg["encoders"] as? [String: Bool])?["alac"] == true)
        #expect(((answer["ffprobe"] as? [String: Any])?["path"] as? String)?.hasSuffix("/ffprobe") == true)
        // No whisper-cli and no drive in the test container: said plainly, not as an error.
        #expect(answer["whisper-cli"] is NSNull && (answer["drives"] as? [Any])?.isEmpty == true)
        let speech = try #require(answer["speech"] as? [String: Any])
        #expect(speech["ready"] is NSNull && (speech["plugins"] as? [String]) == ["whisper-local", "speech-server", "speech-command"])
    }

    @Test func createMakesABookFromAFolder() async throws {
        let folder = MadeAudio.folder.appendingPathComponent("in-\(UUID().uuidString)/Seitsemän veljestä", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (number, name) in ["tone-a.wav", "tone-b.wav", "tone-c.wav"].enumerated() {
            try FileManager.default.copyItem(at: try await MadeAudio.file(name), to: folder.appendingPathComponent("0\(number + 1) Luku.wav"))
        }
        let out = MadeAudio.folder.appendingPathComponent("out-\(UUID().uuidString)", isDirectory: true)
        let (status, answer, said) = try await Self.run(["create", folder.path, "--to", out.path, "--author", "Aleksis Kivi"])
        #expect(status == 0, "\(said)")
        let book = try #require((answer["books"] as? [[String: Any]])?.first, "\(said)")
        #expect(book["title"] as? String == "Seitsemän veljestä" && book["author"] as? String == "Aleksis Kivi" && book["chapters"] as? Int == 3, "\(said)")
        let file = URL(fileURLWithPath: try #require((book["files"] as? [String])?.first))
        #expect(file.pathExtension == "m4b" && file.path.hasPrefix(out.path))
        // The book as any player sees it.
        let made = try await FFmpegProbe.probe(file)
        #expect(abs(made.duration - 7.5) < 0.1 && made.chapters.count == 3 && made.formatID == AudioFormat.aac)
        #expect(made.tags.album == "Seitsemän veljestä" && made.tags.artist == "Aleksis Kivi")
        #expect(abs(made.chapters[1].start - 2) < 0.05 && abs(made.chapters[2].start - 6) < 0.05)
    }

    @Test func createLeavesThePersonsSettingsAlone() async throws {
        // The data folder is the server's too: one book made by hand must not change where
        // the server writes books or what it does with their sources.
        let data = MadeAudio.folder.appendingPathComponent("data-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        let kept = data.appendingPathComponent("settings.json")
        try Data(#"{"audiobookPath":"/audiobooks"}"#.utf8).write(to: kept)
        let folder = MadeAudio.folder.appendingPathComponent("in-\(UUID().uuidString)/Kirja", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: try await MadeAudio.file("tone-a.wav"), to: folder.appendingPathComponent("01.wav"))
        let out = MadeAudio.folder.appendingPathComponent("out-\(UUID().uuidString)", isDirectory: true)
        let (status, _, said) = try await Self.run(["create", folder.path, "--to", out.path], data: data)
        #expect(status == 0, "\(said)")
        #expect(try String(contentsOf: kept, encoding: .utf8) == #"{"audiobookPath":"/audiobooks"}"#)
        #expect(try FileManager.default.contentsOfDirectory(atPath: data.path) == ["settings.json"], "nothing of the making is left")
    }

    @Test func createSaysAtOnceWhenAFolderHasNoAudio() async throws {
        let folder = MadeAudio.folder.appendingPathComponent("in-\(UUID().uuidString)/Tyhjä", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("not sound".utf8).write(to: folder.appendingPathComponent("notes.txt"))
        let began = Date()
        let (status, answer, _) = try await Self.run(["create", folder.path, "--to", MadeAudio.folder.appendingPathComponent("out-none").path])
        #expect(status == 1 && (answer["error"] as? String)?.isEmpty == false && Date().timeIntervalSince(began) < 20)
    }

    @Test func probeDescribesAFile() async throws {
        let (status, answer, said) = try await Self.run(["probe", try await MadeAudio.file("book.m4b").path])
        #expect(status == 0, "\(said)")
        #expect((answer["seconds"] as? Double ?? 0) > 1 && answer["channels"] as? Int != nil && (answer["chapters"] as? [[String: Any]])?.isEmpty == false)
    }

    @Test func serveAnswersOnItsPort() async throws {
        let port = 20_000 + Int.random(in: 0..<20_000)
        let data = MadeAudio.folder.appendingPathComponent("serve-\(UUID().uuidString)", isDirectory: true)
        let stop = CancelFlag()
        let running = Task {
            try? await ToolRunner.run(Self.program, ["serve", "--port", String(port), "--data", data.path,
                                                     "--library", data.appendingPathComponent("library").path], cancel: stop)
        }
        defer { stop.set() }
        let url = try #require(URL(string: "http://127.0.0.1:\(port)/api/about"))
        var about: [String: Any] = [:]
        for _ in 0..<150 where about.isEmpty {
            if let (body, _) = try? await URLSession.shared.data(from: url) {
                about = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
            } else {
                try await Task.sleep(for: .milliseconds(100))
            }
        }
        #expect(about["name"] as? String == "SonusLibri" && about["access"] as? String == "local", "\(about)")
        // Over a real connection too, a request for another name is turned away.
        var other = URLRequest(url: url)
        other.setValue("evil.example", forHTTPHeaderField: "Host")
        let (_, answer) = try await URLSession.shared.data(for: other)
        #expect((answer as? HTTPURLResponse)?.statusCode == 403)
        // The live updates come over a connection that stays open, the first at once.
        let listener = Listener()
        let session = URLSession(configuration: .ephemeral, delegate: listener, delegateQueue: nil)
        let events = session.dataTask(with: try #require(URL(string: "http://127.0.0.1:\(port)/api/events")))
        events.resume()
        for _ in 0..<100 where !listener.text.contains("\n\n") { try await Task.sleep(for: .milliseconds(50)) }
        #expect(listener.text.hasPrefix("event: hello\ndata: {") && listener.text.contains("\"library\""), "\(listener.text.prefix(120))")
        events.cancel()
        session.invalidateAndCancel()
        stop.set()
        _ = await running.value
        let after = try? await URLSession.shared.data(from: url)
        #expect(after == nil, "asked to stop, the server is gone")
        #expect(FileManager.default.fileExists(atPath: data.appendingPathComponent("library").path), "the library was opened there")
    }

    /// Takes what a connection sends as it comes.
    final class Listener: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private var got = Data()
        var text: String { lock.withLock { String(decoding: got, as: UTF8.self) } }
        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            lock.withLock { got.append(data) }
        }
    }

    @Test func resetPasswordClearsAForgottenPassword() async throws {
        let data = MadeAudio.folder.appendingPathComponent("data-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        // As the server keeps them: the hash among the secrets, the choice among the settings.
        let secrets = data.appendingPathComponent("secrets.json"), settings = data.appendingPathComponent("settings.json")
        #expect(FileSecretsStore(file: secrets).setSecret("pbkdf2-sha256$1000$00$00", for: "server.password"))
        #expect(FileSecretsStore(file: secrets).setSecret("pidetään", for: "something else"))
        JSONSettingsStore(file: settings).set("password", forKey: "server.access")
        let reset = try await Self.run(["reset-password"], data: data)
        #expect(reset.status == 0 && reset.answer["cleared"] as? Bool == true, "\(reset.said)")
        #expect(FileSecretsStore(file: secrets).secret(for: "server.password") == nil && FileSecretsStore(file: secrets).secret(for: "something else") == "pidetään")
        #expect(JSONSettingsStore(file: settings).string(forKey: "server.access") == nil, "setup asks again how the page is protected")
        let again = try await Self.run(["reset-password"], data: data)
        #expect(again.status == 0 && again.answer["cleared"] as? Bool == false)
    }

    @Test func whatCannotBeDoneIsSaidInWordsAndInTheExitCode() async throws {
        let unknown = try await Self.run(["dance"])
        #expect(unknown.status == 2 && unknown.said.contains("sonuslibri tools"))
        let missing = try await Self.run(["probe", "/no/such/file.mp3"])
        #expect(missing.status == 1 && (missing.answer["error"] as? String)?.isEmpty == false)
        let noDrive = try await Self.run(["rip", "--device", "/dev/sr9", "--to", MadeAudio.folder.appendingPathComponent("rip-none").path])
        #expect(noDrive.status == 1 && (noDrive.answer["error"] as? String)?.contains("/dev/sr9") == true)
        let noSpeech = try await Self.run(["hear", try await MadeAudio.file("tone-a.wav").path, "--language", "fi"])
        #expect(noSpeech.status == 1 && (noSpeech.answer["error"] as? String)?.contains("speech recogniser") == true)
    }
}
#endif
