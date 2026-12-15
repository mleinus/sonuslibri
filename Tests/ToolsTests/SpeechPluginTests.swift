import Foundation
import Synchronization
import Testing
import AudiobookCore
import AudiobookEngine
import PlatformTools

@Suite struct SpeechPlugins_ {
    static let english = SpeechLanguage(locale: Locale(identifier: "en"), name: "English", installed: true)

    static func folder(_ name: String) throws -> URL {
        let folder = MadeAudio.folder.appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// A program for tests: a shell script, in a folder of its own where it can leave notes.
    static func script(_ name: String, _ body: String) throws -> URL {
        let tool = try folder("tool").appendingPathComponent(name)
        try Data(("#!/bin/sh\nhere=\"$(dirname \"$0\")\"\n" + body + "\n").utf8).write(to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        return tool
    }

    /// Stands in for whisper-cli: notes what it was asked, keeps the sound it was given, and
    /// writes the recorded answer where `-of` says.
    static func whisper() throws -> URL {
        let tool = try script("whisper-cli", """
            echo "$@" > "$here/asked.txt"
            while [ $# -gt 0 ]; do
              case "$1" in -of) out="$2"; shift;; -f) cp "$2" "$here/given.wav"; shift;; esac
              shift
            done
            echo "whisper_print_progress_callback: progress =  50%" >&2
            cp "$here/recorded.json" "$out.json"
            """)
        try SpeechAsText.whisperJSON.write(to: tool.deletingLastPathComponent().appendingPathComponent("recorded.json"))
        return tool
    }

    /// Whether the sound file the stand-in tool was last given (after `-f`) is still there.
    static func soundLeft(by notes: URL) throws -> Bool {
        let asked = try String(contentsOf: notes.appendingPathComponent("asked.txt"), encoding: .utf8).split(separator: " ").map(String.init)
        let at = try #require(asked.firstIndex(of: "-f"))
        return FileManager.default.fileExists(atPath: asked[at + 1])
    }

    static func models(_ names: [String]) throws -> URL {
        let folder = try folder("models")
        for name in names { try Data("lmgg model".utf8).write(to: folder.appendingPathComponent(name)) }
        return folder
    }

    @Test func whisperListsTheModelsInItsFolderAndIsOnlyReadyWithOne() async throws {
        let tool = try Self.whisper()
        let empty = WhisperLocal(folder: try Self.models(["notes.txt", "small.bin"]), tool: tool)
        #expect(empty.models.isEmpty && !empty.isReady)
        #expect(await empty.languages().allSatisfy { !$0.installed })
        await #expect(throws: SpeechFailure.self) { try await empty.prepare(locale: Locale(identifier: "fi"), name: "Finnish", progress: { _ in }) }
        let folder = try Self.models(["ggml-small.bin", "ggml-base.en.bin", "readme.md"])
        let both = WhisperLocal(folder: folder, tool: tool)
        #expect(both.models.map(\.lastPathComponent) == ["ggml-base.en.bin", "ggml-small.bin"] && both.isReady)
        // The one picked is used; a pick that is gone falls back to one that is there.
        #expect(WhisperLocal(folder: folder, tool: tool, model: "ggml-small.bin").model?.lastPathComponent == "ggml-small.bin")
        #expect(WhisperLocal(folder: folder, tool: tool, model: "ggml-gone.bin").model?.lastPathComponent == "ggml-base.en.bin")
        #expect(WhisperLocal(folder: folder, tool: tool, model: "../../etc/passwd").model?.lastPathComponent == "ggml-base.en.bin")
        let many = await WhisperLocal(folder: folder, tool: tool, model: "ggml-small.bin").languages()
        #expect(many.count > 50 && many.contains { $0.locale.identifier == "fi" && $0.installed } && many.contains { $0.locale.identifier == "sv" })
        // An English-only model hears English only.
        #expect(await both.languages().map(\.locale.identifier) == ["en"])
        #expect(!WhisperLocal(folder: folder, tool: URL(fileURLWithPath: "/no/such/whisper-cli")).isReady)
    }

    @Test func whisperRunsTheToolWithModelLanguageAndRange() async throws {
        let tool = try Self.whisper()
        let notes = tool.deletingLastPathComponent()
        let plugin = WhisperLocal(folder: try Self.models(["ggml-small.bin"]), tool: tool)
        let heard = Mutex<[Double]>([])
        let batches = Mutex<[[HeardWord]]>([])
        let sound = try await MadeAudio.file("ten-minutes.flac")
        let words = try await plugin.words(in: sound, name: "01", locale: Locale(identifier: "fi_FI"), range: (start: 60, seconds: 6),
                                           onHeard: { value in heard.withLock { $0.append(value) } },
                                           onWords: { batch in batches.withLock { $0.append(batch) } })
        #expect(words.map(\.text) == ["Chapter", "one.", "It", "was", "a", "dark", "night."] && words[0].start == 0.1)
        #expect(batches.withLock { $0 } == [words])
        #expect(heard.withLock { $0 } == [3, 6], "half way as the tool says, then all of it; got \(heard.withLock { $0 })")
        let asked = try String(contentsOf: notes.appendingPathComponent("asked.txt"), encoding: .utf8)
        #expect(asked.contains("-m \(plugin.folder.path)/ggml-small.bin") && asked.contains("-l fi ") && asked.contains("-ojf"))
        // Words are timed by the small model's attention, which needs flash attention off.
        #expect(asked.contains("-nfa -dtw small"))
        // The tool was given just the six seconds asked for, as 16 kHz mono.
        let given = try await FFmpegProbe.probe(notes.appendingPathComponent("given.wav"))
        #expect(given.sampleRate == 16_000 && given.channels == 1 && abs(given.duration - 6) < 0.01)
        // A stretch heard alone is timed from the file's start.
        let alone = try await plugin.wordsAlone(in: sound, name: "01", locale: Locale(identifier: "fi"), from: 60, seconds: 6)
        #expect(alone?.first == HeardWord("Chapter", start: 60.1, end: 60.7))
        // Nothing is left behind where the sound was made ready.
        #expect(try Self.soundLeft(by: notes) == false)
    }

    @Test func whisperTellsTheLanguageItselfInOneHearing() async throws {
        let tool = try Self.whisper()
        let notes = tool.deletingLastPathComponent()
        let sound = try await MadeAudio.file("ten-minutes.flac")
        let plugin = WhisperLocal(folder: try Self.models(["ggml-small.bin"]), tool: tool)
        let heard = try #require(try await plugin.wordsInItsOwnLanguage(in: sound, name: "01", range: (start: 60, seconds: 6)))
        #expect(heard.language == "en" && heard.words.map(\.text) == ["Chapter", "one.", "It", "was", "a", "dark", "night."])
        let asked = try String(contentsOf: notes.appendingPathComponent("asked.txt"), encoding: .utf8)
        #expect(asked.contains("-l auto "), "got \(asked)")
        #expect(try Self.soundLeft(by: notes) == false)
        // A model that hears English only can't tell languages apart.
        let english = WhisperLocal(folder: try Self.models(["ggml-base.en.bin"]), tool: tool)
        #expect(try await english.wordsInItsOwnLanguage(in: sound, name: "01", range: (start: 60, seconds: 6)) == nil)
    }

    @Test func aFailingToolIsAnErrorNotACrash() async throws {
        let broken = try Self.script("whisper-cli", "echo \"$@\" > \"$here/asked.txt\"\necho 'error: failed to load model' >&2\nexit 3")
        let plugin = WhisperLocal(folder: try Self.models(["ggml-small.bin"]), tool: broken)
        let sound = try await MadeAudio.file("tone-a.wav")
        do {
            _ = try await plugin.words(in: sound, name: "01", locale: Locale(identifier: "en"), range: nil, onHeard: { _ in }, onWords: { _ in })
            Issue.record("a failing tool gave words")
        } catch {
            #expect(error.localizedDescription.contains("failed to load model"), "got \(error.localizedDescription)")
        }
        #expect(try await plugin.wordsAlone(in: sound, name: "01", locale: Locale(identifier: "en"), from: 0, seconds: 1) == nil)
        // A tool that ends well but writes rubbish, and a file that isn't sound.
        let silent = try Self.script("whisper-cli", "while [ $# -gt 0 ]; do case \"$1\" in -of) out=\"$2\"; shift;; esac; shift; done\necho rubbish > \"$out.json\"")
        await #expect(throws: (any Error).self) {
            _ = try await WhisperLocal(folder: plugin.folder, tool: silent).words(in: sound, name: "01", locale: Locale(identifier: "en"), range: nil, onHeard: { _ in }, onWords: { _ in })
        }
        await #expect(throws: SpeechFailure.self) {
            _ = try await plugin.words(in: try await MadeAudio.file("notes.txt"), name: "notes", locale: Locale(identifier: "en"), range: nil, onHeard: { _ in }, onWords: { _ in })
        }
        #expect(try Self.soundLeft(by: broken.deletingLastPathComponent()) == false)
    }

    @Test func chaptersAreFoundThroughWhisper() async throws {
        let plugin = WhisperLocal(folder: try Self.models(["ggml-small.bin"]), tool: try Self.whisper())
        let sound = try await MadeAudio.file("tone-a.wav")
        let expected = ChapterListener.heard(try SpeechText.words(whisperJSON: SpeechAsText.whisperJSON), language: Self.english)
        let heard = try await ChapterListener.with(recogniser: plugin) {
            #expect(ChapterListener.isOffered)
            #expect(await ChapterListener.languages().contains { $0.locale.identifier == "en" && $0.installed })
            return try await ChapterListener.heard(in: sound, name: "01", language: Self.english)
        }
        #expect(heard.headings.map(\.title) == expected.headings.map(\.title) && heard.headings.map(\.start) == expected.headings.map(\.start))
        #expect(heard.headings.map(\.title) == ["Chapter 1"] && (heard.headings.first?.start ?? 9) < 1, "got \(heard.headings)")
    }

    @Test func theServerIsAskedForWordTimesAndFallsBackToLines() async throws {
        let server = try TinyServer { request in
            guard request.method == "POST", request.path == "/v1/audio/transcriptions" else { return .init(status: 404) }
            return .init(body: Data(#"{"text":"Chapter one","words":[{"word":"Chapter","start":0.1,"end":0.7},{"word":"one","start":0.8,"end":1.4}]}"#.utf8))
        }
        defer { server.stop() }
        let plugin = SpeechServer(address: server.address + "/", model: "small")
        #expect(plugin.isReady && !SpeechServer(address: "").isReady && !SpeechServer(address: "file:///etc/passwd").isReady)
        let sound = try await MadeAudio.file("tone-a.wav")
        let words = try await plugin.words(in: sound, name: "01", locale: Locale(identifier: "en_US"), range: (start: 0, seconds: 1), onHeard: { _ in }, onWords: { _ in })
        #expect(words == [HeardWord("Chapter", start: 0.1, end: 0.7), HeardWord("one", start: 0.8, end: 1.4)])
        let request = try #require(server.requests.first)
        #expect(request.headers["content-type"]?.hasPrefix("multipart/form-data; boundary=") == true)
        let body = String(decoding: request.body, as: UTF8.self)
        for (field, value) in [("model", "small"), ("language", "en"), ("response_format", "verbose_json"), ("timestamp_granularities[]", "word")] {
            #expect(body.contains("name=\"\(field)\"\r\n\r\n\(value)\r\n"), "the form lacks \(field)")
        }
        #expect(body.contains("name=\"file\"; filename=\"audio.wav\"") && request.body.range(of: Data("RIFF".utf8)) != nil)

        // A server that gives lines only; one whose address already names the path; one that fails.
        let lines = try TinyServer { _ in .init(body: Data(#"{"text":"Chapter one","segments":[{"start":0,"end":2,"text":" Chapter one"}]}"#.utf8)) }
        defer { lines.stop() }
        let spread = try await SpeechServer(address: lines.address + "/v1/audio/transcriptions").wordsAlone(in: sound, name: "01", locale: Locale(identifier: "en"), from: 1, seconds: 1)
        #expect(spread == [HeardWord("Chapter", start: 1, end: 2), HeardWord("one", start: 2, end: 3)])
        #expect(lines.requests.first?.path == "/v1/audio/transcriptions")
        let failing = try TinyServer { _ in .init(status: 500, body: Data(#"{"error":"model not loaded"}"#.utf8)) }
        defer { failing.stop() }
        do {
            _ = try await SpeechServer(address: failing.address).words(in: sound, name: "01", locale: Locale(identifier: "en"), range: nil, onHeard: { _ in }, onWords: { _ in })
            Issue.record("a failing server gave words")
        } catch {
            #expect(error.localizedDescription.contains("500"), "got \(error.localizedDescription)")
        }
        #expect(try await SpeechServer(address: failing.address).wordsAlone(in: sound, name: "01", locale: Locale(identifier: "en"), from: 0, seconds: 1) == nil)
    }

    @Test func theCommandGetsAWAVAndALanguageAndItsSRTIsRead() async throws {
        let srt = "1\n00:00:01,000 --> 00:00:03,000\nLuku yksi\n"
        // One that writes its subtitles to the file named, and one that prints them.
        let writes = try Self.script("hear", "echo \"$1|$2\" > \"$here/asked.txt\"\ncp \"$1\" \"$here/given.wav\"\nprintf '\(srt.replacingOccurrences(of: "\n", with: "\\n"))' > \"$3\"")
        let notes = writes.deletingLastPathComponent()
        let plugin = SpeechCommand(command: "\(writes.path) {input} {language} {output}", languages: "fi, en,sv")
        #expect(plugin.isReady && !SpeechCommand(command: "", languages: "fi").isReady && !SpeechCommand(command: "/no/such/tool {input}", languages: "fi").isReady)
        #expect(await plugin.languages().map(\.locale.identifier) == ["fi", "en", "sv"])
        let sound = try await MadeAudio.file("tone-a.wav")
        let words = try await plugin.words(in: sound, name: "01", locale: Locale(identifier: "fi_FI"), range: nil, onHeard: { _ in }, onWords: { _ in })
        #expect(words == [HeardWord("Luku", start: 1, end: 2), HeardWord("yksi", start: 2, end: 3)])
        let asked = try String(contentsOf: notes.appendingPathComponent("asked.txt"), encoding: .utf8)
        #expect(asked.hasSuffix(".wav|fi\n"))
        let given = try await FFmpegProbe.probe(notes.appendingPathComponent("given.wav"))
        #expect(given.sampleRate == 16_000 && given.channels == 1)
        let prints = try Self.script("hear", "printf '\(srt.replacingOccurrences(of: "\n", with: "\\n"))'")
        // Without the places marked, the sound and the language are added at the end.
        let printed = try await SpeechCommand(command: prints.path, languages: "fi").wordsAlone(in: sound, name: "01", locale: Locale(identifier: "fi"), from: 1, seconds: 1)
        #expect(printed == [HeardWord("Luku", start: 2, end: 3), HeardWord("yksi", start: 3, end: 4)])
        // A stretch past the file's end has no sound: no words, and the command isn't run for it.
        #expect(try await SpeechCommand(command: "/bin/false", languages: "fi").wordsAlone(in: sound, name: "01", locale: Locale(identifier: "fi"), from: 30, seconds: 1) == [])
        // A language it wasn't given, and a command that fails.
        await #expect(throws: SpeechFailure.self) {
            _ = try await plugin.words(in: sound, name: "01", locale: Locale(identifier: "de"), range: nil, onHeard: { _ in }, onWords: { _ in })
        }
        let fails = try Self.script("hear", "echo 'no model' >&2\nexit 2")
        do {
            _ = try await SpeechCommand(command: fails.path, languages: "fi").words(in: sound, name: "01", locale: Locale(identifier: "fi"), range: nil, onHeard: { _ in }, onWords: { _ in })
            Issue.record("a failing command gave words")
        } catch {
            #expect(error.localizedDescription.contains("no model"), "got \(error.localizedDescription)")
        }
    }

    @Test func theRecogniserUsedIsTheFirstOnAndReady() throws {
        let whisper = WhisperLocal(folder: try Self.models([]), tool: try Self.whisper())
        let command = SpeechCommand(command: "/bin/cat", languages: "fi")
        #expect(SpeechPlugins.ready(among: [whisper, command], isOn: { _ in true })?.id == "speech-command", "Whisper has no model")
        #expect(SpeechPlugins.ready(among: [whisper, command], isOn: { $0.id != "speech-command" }) == nil)
        let withModel = WhisperLocal(folder: try Self.models(["ggml-tiny.bin"]), tool: try Self.whisper())
        #expect(SpeechPlugins.ready(among: [withModel, command], isOn: { _ in true })?.id == "whisper-local")
        #expect(SpeechPlugins.all.map(\.id) == ["whisper-local", "speech-server", "speech-command"])
        #expect(SpeechPlugins.all.map(\.onByDefault) == [true, true, false] && SpeechPlugins.all.allSatisfy(\.hasValidVersion))
    }

    @Test func aModelIsDownloadedIntoTheFolder() async throws {
        let model = Data("lmgg".utf8) + Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0) })
        let server = try TinyServer { request in
            switch request.path {
            case "/ggml-test.bin": .init(type: "application/octet-stream", body: model)
            case "/ggml-page.bin": .init(type: "text/html", body: Data("<html>Sign in to continue</html>".utf8))
            default: .init(status: 404)
            }
        }
        defer { server.stop() }
        let folder = try Self.folder("models")
        let seen = Mutex<[Double]>([])
        let file = try await SpeechModels.download(SpeechModel(file: "ggml-test.bin", name: "Test", megabytes: 1, about: "", url: server.address + "/ggml-test.bin"),
                                                   into: folder, progress: { value in seen.withLock { $0.append(value) } }, cancel: nil)
        let fetched = try Data(contentsOf: file)
        #expect(file == folder.appendingPathComponent("ggml-test.bin") && fetched == model)
        #expect(seen.withLock { $0.last == 1 && $0 == $0.sorted() })
        #expect(WhisperLocal(folder: folder, tool: try Self.whisper()).isReady, "Whisper is ready as soon as the model is there")
        // What isn't a model (a sign-in page, a missing file, a name that leaves the folder) is turned down.
        for (name, path) in [("ggml-page.bin", "/ggml-page.bin"), ("ggml-gone.bin", "/gone"), ("../ggml-out.bin", "/ggml-test.bin"), ("notes.txt", "/ggml-test.bin")] {
            await #expect(throws: (any Error).self, "\(name) was taken") {
                _ = try await SpeechModels.download(SpeechModel(file: name, name: "", megabytes: 1, about: "", url: server.address + path), into: folder, progress: { _ in }, cancel: nil)
            }
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["ggml-test.bin"])
        #expect(SpeechModels.known.count >= 4 && SpeechModels.known.allSatisfy { $0.file.hasPrefix("ggml-") && $0.file.hasSuffix(".bin") && $0.url.hasPrefix("https://") && $0.megabytes > 0 })
    }

    @Test func aModelDownloadCanBeStoppedAndLeavesNoHalfFile() async throws {
        let model = Data("lmgg".utf8) + Data(count: 400_000)
        let server = try TinyServer { _ in .init(type: "application/octet-stream", body: model, firstBytes: 100_000, pause: 20) }
        defer { server.stop() }
        let folder = try Self.folder("models")
        let cancel = CancelFlag()
        let began = Date()
        do {
            _ = try await SpeechModels.download(SpeechModel(file: "ggml-big.bin", name: "Big", megabytes: 1, about: "", url: server.address + "/ggml-big.bin"),
                                                into: folder, progress: { value in if value > 0 { cancel.set() } }, cancel: cancel)
            Issue.record("a stopped download finished")
        } catch {
            if case WriterError.canceled = error {} else { Issue.record("got \(error)") }
        }
        #expect(Date().timeIntervalSince(began) < 10)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }
}
