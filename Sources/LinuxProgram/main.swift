import Foundation
import AudiobookCore
import AudiobookEngine
import PlatformTools
import CDPlugins
import SonusLibriServer

// sonuslibri: the engine from the command line. Every command prints JSON on its output and
// says what it is doing on its error output; it ends with 0 when it did what was asked, 1
// when it couldn't (the JSON then has "error"), 2 when it wasn't understood.

let usage = """
    sonuslibri                                    start on this computer and open the page
    sonuslibri serve [--listen 0.0.0.0] [--port 8080]   run as a server
        [--library <folder>] [--audiobooks <folder>] [--music <folder>] [--source <folder>[:ro]]…
    sonuslibri tools                              the programs, drives and speech recognisers found
    sonuslibri probe <file>                       what an audio file holds
    sonuslibri create <folder> --to <folder>      make an audiobook from a folder of audio
        [--title <text>] [--author <text>]
    sonuslibri rip --device /dev/sr0 --to <folder>   read an audio CD into WAV files and check them
        [--tracks 1,2,5] [--eject]
    sonuslibri hear <file> --language fi          the chapter headings heard in a file
    sonuslibri reset-password                     clear a forgotten password; setup asks again how the page is protected

    Everywhere: --config <folder>  where settings are kept (default: $SONUSLIBRI_DATA, else /config
                when there is one, else ~/.config/sonuslibri)
    """

struct Failure: LocalizedError {
    var text: String
    init(_ text: String) { self.text = text }
    var errorDescription: String? { text }
}

var arguments = Array(CommandLine.arguments.dropFirst())

/// Takes an option and its value out of the arguments.
func option(_ name: String) -> String? {
    guard let at = arguments.firstIndex(of: name), at + 1 < arguments.count else { return nil }
    defer { arguments.removeSubrange(at...(at + 1)) }
    return arguments[at + 1]
}

func flag(_ name: String) -> Bool {
    guard let at = arguments.firstIndex(of: name) else { return false }
    arguments.remove(at: at)
    return true
}

func say(_ text: String) {
    FileHandle.standardError.write(Data((text + "\n").utf8))
}

func answer(_ value: [String: Any]) {
    let data = (try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])) ?? Data("{}".utf8)
    FileHandle.standardOutput.write(data + Data("\n".utf8))
}

/// Waits for the engine's work to get somewhere.
func wait(seconds: Double, until done: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while !done() {
        if Date() > end { return false }
        try? await Task.sleep(for: .milliseconds(50))
    }
    return true
}

func orNull(_ value: Any?) -> Any { value ?? NSNull() }

// MARK: The commands

func tools() async -> [String: Any] {
    func found(_ name: String) async -> Any {
        guard let tool = Tools.find(name) else { return NSNull() }
        var entry: [String: Any] = ["path": tool.path]
        if name != "whisper-cli" { entry["version"] = orNull(await Tools.version(of: tool)) }
        if name == "ffmpeg" {
            let encoders = await Tools.encoders(of: tool)
            entry["encoders"] = ["aac": encoders.contains("aac"), "libfdk_aac": encoders.contains("libfdk_aac"), "alac": encoders.contains("alac")]
        }
        return entry
    }
    let reader = LinuxPlatform.discs
    let withDisc = Set(reader.audioDiscs().map(\.url.path))
    let whisper = WhisperLocal()
    return [
        "ffmpeg": await found("ffmpeg"), "ffprobe": await found("ffprobe"), "whisper-cli": await found("whisper-cli"),
        "drives": reader.devices().map { ["device": $0, "audioDisc": withDisc.contains($0)] as [String: Any] },
        "driveNames": reader.connectedDrives(),
        "speech": ["plugins": LinuxPlatform.speech.map(\.id),
                   "ready": orNull(SpeechPlugins.ready(among: LinuxPlatform.speech, isOn: LinuxPlatform.registry.isOn)?.id),
                   "modelsFolder": whisper.folder.path, "models": whisper.models.map(\.lastPathComponent)] as [String: Any],
    ]
}

func probe(_ path: String) async throws -> [String: Any] {
    guard FileManager.default.fileExists(atPath: path) else { throw Failure("There is no file at \(path).") }
    let found = try await AudioProbe.probe(URL(fileURLWithPath: path))
    let format = withUnsafeBytes(of: found.formatID.bigEndian) { String(decoding: $0, as: UTF8.self) }.trimmingCharacters(in: .whitespaces)
    return [
        "seconds": found.duration, "format": format, "bitRate": found.bitRate, "channels": found.channels, "sampleRate": found.sampleRate,
        "title": orNull(found.title), "album": orNull(found.tags.album), "artist": orNull(found.tags.artist),
        "language": orNull(found.tags.language), "cover": found.artwork != nil,
        "chapters": found.chapters.map { ["title": $0.title, "start": $0.start, "seconds": $0.duration] as [String: Any] },
    ]
}

/// A folder of audio becomes a book in a library of its own, and the book an audiobook: the
/// same steps a person takes in a front end, through the engine.
func create(_ folder: String, to out: String, title: String?, author: String?, data: URL) async throws -> [String: Any] {
    var isFolder: ObjCBool = false
    guard FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder) else { throw Failure("There is nothing at \(folder).") }
    let output = URL(fileURLWithPath: out, isDirectory: true)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    let settings = AppSettings.shared
    // Nobody is here to answer: books aren't looked up or listened to first, the audiobook
    // goes where it was asked for, and the files it is made from are left alone.
    settings.prepareAddedBooks = false
    settings.audiobookLocation = .path
    settings.audiobookPath = output.path
    settings.sourceCleanup = .keep
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("sonuslibri-library-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let engine = LibraryEngine(library: Library(root: root))
    engine.frontEnd = QuietFrontEnd()
    defer { engine.closeLibrary() }

    say("Adding \(folder)")
    engine.addFiles([URL(fileURLWithPath: folder)], into: .newBooks)
    // Adding is over when nothing is being done and nothing waits; what it found is then there.
    _ = await wait(seconds: 24 * 3600) { engine.activity == nil && engine.queuedAdds.isEmpty }
    guard engine.data.books.contains(where: { !$0.chapters.isEmpty }) else {
        throw Failure(engine.alert?.message ?? "No audio was found in \(folder).")
    }
    let ids = engine.data.books.filter { !$0.chapters.isEmpty }.map(\.id)
    // Files that don't say which book they are take the folder's name, as a person would type it.
    let named = URL(fileURLWithPath: folder).lastPathComponent
    engine.edit { library in
        for id in ids {
            guard let at = library.bookIndex(of: id) else { continue }
            if let title { library.books[at].metadata.title = title } else if library.books[at].metadata.title.isEmpty, ids.count == 1 {
                library.books[at].metadata.title = named
            }
            if let author { library.books[at].metadata.author = author }
        }
    }
    say("Creating \(ids.count == 1 ? "the audiobook" : "\(ids.count) audiobooks")")
    engine.alert = nil
    engine.createAudiobooks(ids)
    func made() -> Bool { ids.allSatisfy { id in engine.data.books.first { $0.id == id }?.createdState == .upToDate } }
    var shown = ""
    let finished = await wait(seconds: 24 * 3600) {
        if let step = engine.activity?.step, step != shown { shown = step; say(step) }
        return (engine.activity == nil && made()) || engine.alert != nil
    }
    guard finished, made() else { throw Failure(engine.alert?.message ?? engine.status?.text ?? "The audiobook couldn't be made.") }
    let books = engine.data.books.filter { ids.contains($0.id) }
    return ["books": books.map { book in
        ["title": book.metadata.title, "author": book.metadata.author, "chapters": book.chapters.count,
         "files": (engine.createdFilesInPlace(book) ?? []).map(\.path)] as [String: Any]
    }]
}

/// Reads an audio CD into WAV files, the samples as the drive gives them, and checks them as
/// the engine checks every rip.
func rip(device: String, to out: String, tracks wanted: Set<Int>?, eject: Bool) async throws -> [String: Any] {
    let reader = LinuxPlatform.discs
    guard reader.devices().contains(device) else {
        throw Failure("There is no CD drive at \(device). Drives here: \(reader.devices().isEmpty ? "none" : reader.devices().joined(separator: ", ")). In Docker, pass the drive in with --device.")
    }
    guard let disc = reader.audioDiscs().first(where: { $0.url.path == device }), let toc = reader.tableOfContents(of: disc) else {
        throw Failure("There is no audio CD in \(device).")
    }
    let folder = URL(fileURLWithPath: out, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let drive = reader.driveName(of: disc)
    say("\(drive ?? device): \(disc.tracks.count) tracks, \(Format.clock(Double(toc.leadout - toc.offsets[0]) / 75))")
    var read: [RippedDisc.Track] = []
    let began = Date()
    for track in disc.tracks where wanted?.contains(track.number) ?? true {
        say("Track \(track.number)")
        let file = try await reader.readTrack(track, of: disc, into: folder, cancel: nil, progress: { _ in })
        read.append(RippedDisc.Track(number: track.number, source: file, duration: toc.seconds(ofTrack: track.number) ?? 0))
    }
    let ripped = RippedDisc(toc: toc, drive: drive, tracks: read)
    var reports: [[String: Any]] = []
    for checker in [TrackLengthCheck(), AccurateRipCheck(), reader] as [any RipChecker] {
        let report = await checker.check(ripped)
        reports.append(["check": checker.name, "note": orNull(report.note),
                        "problems": report.problems.map { ["track": orNull($0.track), "message": $0.message, "severe": $0.severe] as [String: Any] }])
    }
    if eject { try? reader.eject(disc) }
    return [
        "drive": orNull(drive), "musicBrainzID": toc.musicBrainzID, "cddbID": toc.cddbID, "seconds": Date().timeIntervalSince(began),
        "tracks": read.map { ["number": $0.number, "file": $0.source.path, "seconds": $0.duration] as [String: Any] },
        "checks": reports,
    ]
}

func hear(_ path: String, language code: String) async throws -> [String: Any] {
    guard FileManager.default.fileExists(atPath: path) else { throw Failure("There is no file at \(path).") }
    guard let recogniser = SpeechPlugins.ready(among: LinuxPlatform.speech, isOn: LinuxPlatform.registry.isOn) else {
        throw Failure("No speech recogniser is ready. Put a Whisper model (ggml-….bin) in \(WhisperLocal().folder.path), or set up a speech server or command (docs/plugins/speech.md).")
    }
    let languages = await ChapterListener.languages()
    guard let language = languages.first(where: { SpeechPlugins.code(of: $0.locale) == code.lowercased() }) else {
        throw Failure("\(recogniser.name) doesn't hear “\(code)”.")
    }
    let url = URL(fileURLWithPath: path)
    say("Listening with \(recogniser.name)")
    let heard = try await ChapterListener.heard(in: url, name: url.deletingPathExtension().lastPathComponent, language: language)
    return [
        "recogniser": recogniser.id, "language": heard.language,
        "headings": heard.headings.map { ["title": $0.title, "start": $0.start] as [String: Any] },
        "opening": orNull(heard.opening.map { ["title": orNull($0.title), "authors": $0.authors, "narrators": $0.narrators] as [String: Any] }),
    ]
}

/// Runs the engine behind the web interface until the program is asked to stop.
func serve(data: URL, desktop: Bool) async throws {
    var options = ServerOptions(config: data)
    if let listen = option("--listen") { options.listen = listen }
    if let port = option("--port") {
        guard let number = Int(port), (1...65535).contains(number) else { throw Failure("“\(port)” isn't a port number.") }
        options.port = number
    }
    func folder(_ name: String) -> URL? { option(name).map { URL(fileURLWithPath: $0, isDirectory: true) } }
    options.library = folder("--library") ?? data.appendingPathComponent("library", isDirectory: true)
    options.audiobooks = folder("--audiobooks")
    options.music = folder("--music")
    options.listensHere = LinuxPlatform.listensHere
    options.drives = { LinuxPlatform.discs.driveStates().map { DriveState(device: $0.device, name: $0.name, why: $0.why) } }
    // `--source <folder>:ro` names a source the program must leave as it is.
    while var named = option("--source") {
        let readOnly = named.hasSuffix(":ro")
        if readOnly { named.removeLast(3) }
        let source = URL(fileURLWithPath: named, isDirectory: true).standardizedFileURL
        options.sources.append(source)
        if readOnly { options.readOnlySources.insert(source.path) }
    }

    // In Docker, where no command can be run beside the server: start once with RESET_PASSWORD=1.
    if ProcessInfo.processInfo.environment["RESET_PASSWORD"] == "1" {
        let cleared = Password.reset(settings: options.settings, secrets: options.secrets)
        say(cleared ? "RESET_PASSWORD=1: the password is cleared. Take the variable away again, or it is cleared at every start."
                    : "RESET_PASSWORD=1: there was no password to clear. Take the variable away again.")
    }
    let settings = AppSettings.shared
    if let audiobooks = options.audiobooks {
        // The web version never asks where each book goes: it has one place for them.
        settings.audiobookLocation = .path
        settings.audiobookPath = audiobooks.path
    }
    let engine = LibraryEngine(library: Library(root: options.library ?? data))
    engine.frontEnd = QuietFrontEnd()
    defer { engine.closeLibrary() }
    _ = engine.cdImport
    let address = "http://\(options.isLocalOnly ? "127.0.0.1" : options.listen):\(options.port)/"
    say("SonusLibri is at \(address)")
    if desktop, let opener = Tools.find("xdg-open") {
        Task.detached { _ = try? await ToolRunner.run(opener, [address]) }
    }
    try await runServer(engine: engine, options: options)
}

// MARK: Running one

/// Where settings are kept when nothing says: Docker's `/config` when it is there, else the
/// person's own configuration folder.
func defaultDataFolder() -> String {
    let environment = ProcessInfo.processInfo.environment
    if let named = environment["SONUSLIBRI_DATA"], !named.isEmpty { return named }
    var isFolder: ObjCBool = false
    if FileManager.default.fileExists(atPath: "/config", isDirectory: &isFolder), isFolder.boolValue { return "/config" }
    let base = environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? NSHomeDirectory() + "/.config"
    return base + "/sonuslibri"
}

let data = URL(fileURLWithPath: option("--config") ?? option("--data") ?? defaultDataFolder(), isDirectory: true)
// With nothing asked for, the program starts for the person at this computer.
let command = arguments.first ?? "desktop"
if !arguments.isEmpty { arguments.removeFirst() }
// Only `create` sets anything, and only for its one book.
let ownSettings = command == "create" ? FileManager.default.temporaryDirectory.appendingPathComponent("sonuslibri-settings-\(UUID().uuidString).json") : nil
LinuxPlatform.install(dataFolder: data, settingsCopy: ownSettings)

/// Ends the program, leaving nothing of its own behind.
func end(_ status: Int32) -> Never {
    if let ownSettings { try? FileManager.default.removeItem(at: ownSettings) }
    exit(status)
}

do {
    switch command {
    case "serve", "desktop":
        try await serve(data: data, desktop: command == "desktop")
    case "tools":
        answer(await tools())
    case "reset-password":
        let cleared = Password.reset(settings: Platform.settings, secrets: Platform.secrets)
        say(cleared ? "The password is cleared. Open the page to choose again how it is protected."
                    : "There was no password to clear.")
        answer(["cleared": cleared])
    case "probe":
        guard let file = arguments.first else { say(usage); end(2) }
        answer(try await probe(file))
    case "create":
        let (to, title, author) = (option("--to"), option("--title"), option("--author"))
        guard let folder = arguments.first, let to else { say(usage); end(2) }
        answer(try await create(folder, to: to, title: title, author: author, data: data))
    case "rip":
        let (device, to, eject) = (option("--device") ?? "/dev/sr0", option("--to"), flag("--eject"))
        let tracks = option("--tracks").map { Set($0.split(separator: ",").compactMap { Int($0) }) }
        guard let to else { say(usage); end(2) }
        answer(try await rip(device: device, to: to, tracks: tracks, eject: eject))
    case "hear":
        let language = option("--language")
        guard let file = arguments.first, let language else { say(usage); end(2) }
        answer(try await hear(file, language: language))
    default:
        say(usage)
        end(2)
    }
} catch {
    say(error.localizedDescription)
    answer(["error": error.localizedDescription])
    end(1)
}
end(0)
