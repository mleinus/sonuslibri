import Foundation
import AudiobookCore
import ServerPlugins
import AudiobookEngine
import CDPlugins
import PlatformTools

/// A recogniser that "hears" the words it was made with, whatever the file: words inside the
/// stretch asked for, timed from that stretch's start, as a real one gives them.
struct FakeRecogniser: SpeechRecogniser {
    let id = "fake-speech", name = "Fake Speech", summary = "Hears what the test wrote.", version = "1.0.0", author = "Tests"
    let section = SettingsSection.general
    var locales = ["fi_FI", "en_US", "en_GB"]
    var words: [HeardWord] = []
    /// Seconds each hearing takes, for tests that act while a book is being heard.
    var takes: Double = 0
    /// The language it hears its words in by itself, as Whisper can; nil: it must be told.
    var tellsLanguage: String?
    /// The model it says it hears with.
    var hears = "fake-speech small"
    /// What was asked for, in order: "whole", or "start+seconds".
    let asked = Asked()

    final class Asked: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [String] = []
        func add(_ what: String) { lock.lock(); list.append(what); lock.unlock() }
        var all: [String] { lock.lock(); defer { lock.unlock() }; return list }
    }

    func languages() async -> [SpeechLanguage] {
        locales.map { SpeechLanguage(locale: Locale(identifier: $0), name: $0, installed: true) }
    }

    func prepare(locale: Locale, name: String, progress: @escaping @Sendable (Double) -> Void) async throws {}

    func words(in url: URL, name: String, locale: Locale, range: (start: Double, seconds: Double)?,
               onHeard: @escaping @Sendable (Double) -> Void,
               onWords: @escaping @Sendable ([HeardWord]) -> Void) async throws -> [HeardWord] {
        asked.add(range.map { "\(Int($0.start))+\(Int($0.seconds))" } ?? "whole")
        if takes > 0 { try await Task.sleep(for: .seconds(takes)) }
        let from = range?.start ?? 0, to = range.map { $0.start + $0.seconds } ?? .infinity
        let heard = words.filter { $0.start >= from && $0.start < to }
            .map { HeardWord($0.text, start: $0.start - from, end: $0.end - from) }
        onWords(heard)
        onHeard(heard.last?.end ?? 0)
        return heard
    }

    func wordsInItsOwnLanguage(in url: URL, name: String, range: (start: Double, seconds: Double)) async throws -> (language: String, words: [HeardWord])? {
        guard let tellsLanguage else { return nil }
        asked.add("own \(Int(range.start))+\(Int(range.seconds))")
        let heard = words.filter { $0.start >= range.start && $0.start < range.start + range.seconds }
            .map { HeardWord($0.text, start: $0.start - range.start, end: $0.end - range.start) }
        return (tellsLanguage, heard)
    }

    func wordsAlone(in url: URL, name: String, locale: Locale, from start: Double, seconds: Double) async throws -> [HeardWord]? {
        asked.add("alone \(Int(start))+\(Int(seconds))")
        // A file heard in stretches takes its time too: a test that stops a book being heard
        // would otherwise race the hearing, which ends at once.
        if takes > 0 { try await Task.sleep(for: .seconds(takes)) }
        return words.filter { $0.start >= start && $0.start < start + seconds }
    }
}

/// Words as a recogniser gives them, a third of a second each from `start`.
func spoken(_ text: String, from start: Double = 0) -> [HeardWord] {
    text.split(separator: " ").enumerated().map { i, word in
        HeardWord(String(word), start: start + Double(i) * 0.33, end: start + Double(i) * 0.33 + 0.3)
    }
}

/// An audio engine for tests: every file that is there is ten minutes of MP3 with the tags
/// scripted for its name, and writing an audiobook records what was asked for and leaves a
/// small file where the audiobook would be.
final class FakeAudioEngine: AudioEngine, @unchecked Sendable {
    static let shared = FakeAudioEngine()
    private let lock = NSLock()
    private var tags: [String: BookTags] = [:]
    private var covers: [String: Data] = [:]
    private var jobs: [(url: URL, job: AudioWriter)] = []

    /// What a file of this name says about itself.
    func script(_ name: String, tags: BookTags, cover: Data? = nil) {
        lock.lock(); defer { lock.unlock() }
        self.tags[name] = tags
        covers[name] = cover
    }

    /// The audiobooks written into a folder (or below it), in order.
    func written(under folder: URL) -> [AudioWriter] {
        lock.lock(); defer { lock.unlock() }
        return jobs.filter { $0.url.path.hasPrefix(folder.path) }.map(\.job)
    }

    func probe(_ url: URL) async throws -> ProbedAudio {
        guard FileManager.default.fileExists(atPath: url.path) else { throw MessageError(message: "“\(url.lastPathComponent)” isn't there.") }
        let (tags, cover) = lock.withLock { (self.tags[url.lastPathComponent] ?? BookTags(), covers[url.lastPathComponent]) }
        return ProbedAudio(duration: 600, formatID: AudioFormat.mp3, formatDescriptionCount: 1, bitRate: 64_000, channels: 1,
                           sampleRate: 44_100, artwork: cover, tags: tags)
    }

    func duration(of url: URL) async throws -> Double { 600 }

    /// A book whose title has "Slow" in it is never finished: it is written until it is stopped.
    func write(_ job: AudioWriter, to url: URL) async throws {
        lock.withLock { jobs.append((url, job)) }
        let slow = job.metadata.contains { "\($0)".contains("Slow") }
        while slow {
            if job.cancel?.isSet == true { throw WriterError.canceled }
            try await Task.sleep(for: .milliseconds(10))
        }
        if job.cancel?.isSet == true { throw WriterError.canceled }
        job.progress(1)
        try Data("an audiobook".utf8).write(to: url)
    }

    func encodableBitRates(format: UInt32, sampleRate: Double, channels: Int) -> [Int] { [64_000] }
    func isTrueStereo(_ url: URL, seconds: Double) async -> Bool? { nil }
    func readsAudio(extension ext: String) -> Bool { false }
}

/// A decoder that finds no sound in any file.
struct SilentSound: SoundReader {
    func read(_ url: URL, from start: Double, seconds: Double?, sampleRate: Double, channels: Int,
              take: (UnsafeBufferPointer<Float>) throws -> Void) async throws {}
    func readCDAudio(_ url: URL, take: (Data) throws -> Void) async throws {}
}

/// Picture tools that keep every picture as it comes and call it a JPEG.
struct PlainPictures: PictureTools {
    func prepared(_ data: Data, longestSide limit: Int) -> PreparedPicture? {
        data.isEmpty ? nil : PreparedPicture(data: data, fileExtension: "jpg", width: 100, height: 100)
    }
    func jpeg(_ data: Data, quality: Double) -> Data? { data }
    func size(ofPictureAt url: URL) -> (width: Int, height: Int)? { nil }
    func squareJPEG(ofPictureAt url: URL, side: Int, backgroundHex: String, quality: Double) -> Data? { nil }
}

/// An output plugin that notes what it is handed, and fails for a book called "Never Arrives".
final class FakeTarget: OutputTarget, @unchecked Sendable {
    static let shared = FakeTarget()
    let id = "fake-target", name = "Fake Shelf", summary = "Keeps what tests make.", version = "1.0.0", author = "Tests"
    let section = SettingsSection.general
    let formats: Set<OutputFormat> = [.m4b]
    private let lock = NSLock()
    private var got: [String: [URL]] = [:]

    func delivered(_ title: String) -> [URL]? { lock.withLock { got[title] } }

    func deliver(_ files: [URL], format: OutputFormat, book: Metadata) async throws {
        if book.title == "Never Arrives" { throw MessageError(message: "The shelf is full.") }
        lock.withLock { got[book.title] = files }
    }
}

/// A front end that notes what the engine asked of it.
final class RecordingFrontEnd: FrontEnd {
    var sounds: [String] = []
    var notes: [String] = []
    var isInFront: Bool { false }
    func play(sound name: String) { sounds.append(name) }
    func notify(title: String, body: String) { notes.append(title) }
    /// What it was asked to replace on a server, and what it answers.
    var replaceQuestions: [[String]] = []
    var replaces = true
    func askToReplace(_ titles: [String], on server: String) async -> Bool { replaceQuestions.append(titles); return replaces }
    var languageQuestions = 0
    func askLanguage(of books: [Book], in engine: LibraryEngine) async -> String? { languageQuestions += 1; return nil }
    func askAboutSources(_ books: [Book], originals: [String], in engine: LibraryEngine) {}
    func chooseOutputFolder() -> URL? { nil }
}

/// The stand-in platform every engine test runs on, installed once. Settings are in memory;
/// audiobooks are made into `FakePlatform.output`, each test's under its own author.
@MainActor enum FakePlatform {
    static let output = FileManager.default.temporaryDirectory.appendingPathComponent("engine-out-\(UUID().uuidString)", isDirectory: true)

    static let installed: Void = {
        Platform.install(audio: FakeAudioEngine.shared)
        Platform.install(pictures: PlainPictures(), sound: SilentSound())
        Platform.install(textLanguage: PlainTextLanguage())
        Platform.install(settings: MemorySettingsStore())
        Platform.install(secrets: MemorySecretsStore())
        // The rest are off unless a test turns them on: a plugin with a setting that runs
        // something, one that keeps a secret, a careful disc reader and a rip check.
        EnginePlugins.install(PluginRegistry([FakeTarget.shared, FakeCatalogue.shared, SpeechCommand(), HomeServerTarget(.audiobookshelf),
                                              FakeCarefulReader.shared, FakeDoubtingCheck.shared]),
                              discReader: FakeDiscReader.shared)
        let settings = AppSettings.shared
        settings.prepareAddedBooks = false
        settings.audiobookLocation = .path
        settings.audiobookPath = output.path
        settings.sourceCleanup = .keep
        // No speech recogniser here, and no AccurateRip to ask: discs are ripped and nothing more.
        settings.listenWhileRipping = false
        // Nor its list of drives: it has no stand-in drive, so every session there has been would
        // fetch the list and go through it, on the main thread, each time a disc goes in.
        AccurateRipCheck().stored.set(false, "lookUpOffsets")
    }()

    /// A library in a folder of its own with a front end that records.
    static func engine() -> (engine: LibraryEngine, front: RecordingFrontEnd, root: URL) {
        _ = installed
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("engine-\(UUID().uuidString)", isDirectory: true)
        let engine = LibraryEngine(library: Library(root: root))
        let front = RecordingFrontEnd()
        engine.frontEnd = front
        return (engine, front, root)
    }

    /// A folder of files that pass for audio, named as given.
    static func audioFolder(_ name: String, files: [String]) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("engine-in-\(UUID().uuidString)/\(name)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Each its own sound: identical files in a folder count as copies of one.
        for file in files { try Data("the sound of \(file)".utf8).write(to: folder.appendingPathComponent(file)) }
        return folder
    }

    /// Waits for the engine's background work to get somewhere; false when it didn't in time.
    static func wait(seconds: Double = 30, until done: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !done() {
            if Date() > end { return false }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return true
    }
}
