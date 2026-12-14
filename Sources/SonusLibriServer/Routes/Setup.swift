import Foundation
import Hummingbird
import HTTPTypes
import Synchronization
import AudiobookCore
import AudiobookEngine
import PlatformTools
import CDPlugins

/// The speech models being fetched now, and what went wrong with the last fetch of each.
final class ModelDownloads: Sendable {
    private struct Entry {
        var progress = 0.0
        var cancel = CancelFlag()
    }

    private struct State {
        var fetching: [String: Entry] = [:]
        var failed: [String: String] = [:]
    }

    private let state = Mutex(State())

    func progress(of file: String) -> Double? { state.withLock { $0.fetching[file]?.progress } }
    func failure(of file: String) -> String? { state.withLock { $0.failed[file] } }

    /// The flag that stops this fetch; nil when the model is being fetched already.
    func begin(_ file: String) -> CancelFlag? {
        state.withLock { state in
            guard state.fetching[file] == nil else { return nil }
            let entry = Entry()
            state.fetching[file] = entry
            state.failed[file] = nil
            return entry.cancel
        }
    }

    func note(_ progress: Double, of file: String) { state.withLock { $0.fetching[file]?.progress = min(1, max(0, progress)) } }

    func end(_ file: String, failure: String?) {
        state.withLock { state in
            state.fetching[file] = nil
            state.failed[file] = failure
        }
    }

    /// False when it isn't being fetched.
    func stop(_ file: String) -> Bool {
        state.withLock { state in
            guard let entry = state.fetching[file] else { return false }
            entry.cancel.set()
            return true
        }
    }
}

/// A folder the program keeps things in, checked by writing to it.
enum FolderCheck {
    /// The account the program runs as, for saying whose folder it has to be.
    static var account: String {
        #if os(Windows)
        return "the account SonusLibri runs as"
        #else
        return "user \(getuid()), group \(getgid())"
        #endif
    }

    /// Why the folder can't be written to (made first when it isn't there); nil when it can.
    /// Tried by writing, since what the system says a folder allows isn't always so (a share
    /// mounted from another computer, an administrator's account).
    static func whyNotWritable(_ folder: URL, making: Bool) -> String? {
        let fm = FileManager.default
        var isFolder: ObjCBool = false
        if !fm.fileExists(atPath: folder.path, isDirectory: &isFolder) {
            guard making else {
                // Not made yet: it can be when the nearest folder above it can be written to.
                let above = folder.deletingLastPathComponent()
                return above.path == folder.path ? "there is no such folder" : whyNotWritable(above, making: false)
            }
            do { try fm.createDirectory(at: folder, withIntermediateDirectories: true) } catch {
                return "the folder can't be made (\(error.localizedDescription))"
            }
        } else if !isFolder.boolValue {
            return "it is a file, not a folder"
        }
        let probe = folder.appendingPathComponent(".sonuslibri-write-check-\(UUID().uuidString)")
        do {
            try Data().write(to: probe)
            try fm.removeItem(at: probe)
            return nil
        } catch {
            try? fm.removeItem(at: probe)
            return "the account SonusLibri runs as (\(account)) may not write there"
        }
    }

    static func refusal(_ folder: URL, _ why: String) -> String {
        "SonusLibri can't write to \(folder.path): \(why). Give that account the folder; in Docker, set PUID and PGID to the folder's owner."
    }
}

extension EngineServer {
    // MARK: Speech models

    private static func isModelName(_ name: String) -> Bool {
        name.hasPrefix("ggml-") && name.hasSuffix(".bin") && !name.contains("/") && !name.contains("\\") && !name.contains("..")
    }

    func modelsView() -> [String: Any] {
        let folder = options.modelsFolder()
        let there = Self.modelFiles(in: folder)
        func entry(_ file: String, _ name: String, _ megabytes: Int, _ about: String, known: Bool) -> [String: Any] {
            let progress = downloads.progress(of: file)
            return ["file": file, "name": name, "megabytes": megabytes, "about": about, "known": known,
                    "installed": there.contains(file) && progress == nil, "downloading": progress != nil,
                    "progress": progress ?? NSNull(), "error": downloads.failure(of: file) ?? NSNull()]
        }
        var models = SpeechModels.known.map { entry($0.file, $0.name, $0.megabytes, $0.about, known: true) }
        // Models the person put in the folder themselves.
        for file in there where !SpeechModels.known.contains(where: { $0.file == file }) {
            let bytes = (try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(file).path))?[.size] as? NSNumber
            models.append(entry(file, file, Int(((bytes?.doubleValue ?? 0) / 1_000_000).rounded()), "", known: false))
        }
        let speech = Plugins.registry.plugins((any LocalSpeech).self)
        return ["folder": folder.path, "models": models,
                "ready": SpeechPlugins.ready(among: speech, isOn: Plugins.registry.isOn)?.id ?? NSNull()]
    }

    private func modelFile(_ asked: Asked) throws -> String {
        guard let file = asked.parameters.get("file"), Self.isModelName(file) else { throw Asked.wrong("A model file is named ggml-….bin.") }
        return file
    }

    // MARK: Setup

    /// The folders the program keeps things in, each with whether it can be written to.
    func foldersShown() -> [[String: Any]] {
        func entry(_ id: String, _ label: String, _ url: URL, fixed: Bool, mustWrite: Bool, readOnly: Bool = false) -> [String: Any] {
            let why = readOnly ? "It was named as read-only when the program was started." : FolderCheck.whyNotWritable(url, making: false)
            return ["id": id, "label": label, "path": url.path, "fixed": fixed, "mustWrite": mustWrite,
                    "canWrite": why == nil, "why": why.map { readOnly ? $0 : FolderCheck.refusal(url, $0) } ?? NSNull()]
        }
        let s = AppSettings.shared
        var folders = [
            entry("library", "Library", options.library ?? engine.library.root, fixed: true, mustWrite: true),
            entry("audiobooks", "Audiobooks", options.audiobooks ?? URL(fileURLWithPath: s.audiobookPath, isDirectory: true), fixed: options.audiobooks != nil, mustWrite: true),
            entry("music", "Music", options.music ?? URL(fileURLWithPath: s.musicPath, isDirectory: true), fixed: options.music != nil, mustWrite: false),
        ]
        for source in options.sources.enumerated() {
            folders.append(entry("source.\(source.offset)", "Source: \(source.element.lastPathComponent)", source.element, fixed: true, mustWrite: false,
                                 readOnly: options.readOnlySources.contains(source.element.path)))
        }
        return folders
    }

    func setupView() async -> [String: Any] {
        var steps = ["tools", "drives", "folders"]
        // How the page is protected is a question only when it can be reached from elsewhere.
        if !options.isLocalOnly { steps.append("access") }
        let tools = await toolsView()
        return [
            "done": access.setupDone, "steps": steps,
            "tools": ["tools": tools["tools"] ?? [], "locked": access.whyLocked ?? NSNull(), "speech": tools["speech"] ?? [:]] as [String: Any],
            "drives": ["drives": tools["drives"] ?? [], "locked": access.whyLocked ?? NSNull(),
                       "connected": AppSettings.shared.drives.map { ["name": $0.name, "offset": $0.offset ?? NSNull(), "note": $0.note] as [String: Any] }] as [String: Any],
            "folders": ["folders": foldersShown(), "account": FolderCheck.account, "locked": access.whyLocked ?? NSNull()] as [String: Any],
            "access": ["needed": !options.isLocalOnly, "choice": access.choice?.rawValue ?? NSNull(),
                       "note": !options.isLocalOnly && access.choice == .open ? "Anyone on your network can use this page." : NSNull()] as [String: Any],
        ]
    }

    private func locked() throws {
        if let why = access.whyLocked { throw HTTPError(.forbidden, message: why) }
    }

    /// Takes a folder for made audiobooks or music, once it is seen that it can be written to.
    private func take(_ sent: Any?, fixed: URL?, flag: String, set: (String) -> Void) throws {
        guard let sent else { return }
        if let fixed { throw Asked.cannot("That folder (\(fixed.path)) was given when the program was started (\(flag)), so it is changed there.") }
        try locked()
        guard let path = (sent as? String)?.trimmingCharacters(in: .whitespaces), path.hasPrefix("/"), !path.contains("\0") else {
            throw Asked.wrong("A folder is given by its whole path, from the root.")
        }
        let folder = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        if let why = FolderCheck.whyNotWritable(folder, making: true) { throw Asked.cannot(FolderCheck.refusal(folder, why)) }
        set(folder.path)
    }

    func addSetupRoutes(to router: Router<ServerContext>) {
        reading(router, "/api/setup") { await $0.setupView() }
        reading(router, "/api/speech/models") { $0.modelsView() }

        action(router, "/api/speech/models/{file}/download") { asked in
            let server = asked.server
            let file = try server.modelFile(asked)
            guard let model = SpeechModels.known.first(where: { $0.file == file }) else { throw Asked.missing("“\(file)” isn't a model SonusLibri knows where to fetch.") }
            let folder = server.options.modelsFolder()
            guard !FileManager.default.fileExists(atPath: folder.appendingPathComponent(file).path) else { throw Asked.cannot("\(model.name) is there already.") }
            let downloads = server.downloads, fetch = server.options.fetchModel
            guard let cancel = downloads.begin(file) else { throw Asked.cannot("\(model.name) is being fetched already.") }
            Task.detached {
                do {
                    _ = try await fetch(model, folder, { downloads.note($0, of: file) }, cancel)
                    downloads.end(file, failure: nil)
                } catch {
                    // Stopped on purpose is no failure.
                    downloads.end(file, failure: cancel.isSet || error is CancellationError ? nil : error.localizedDescription)
                }
            }
            return [:]
        }

        action(router, "/api/speech/models/{file}/cancel") { asked in
            let server = asked.server
            return ["stopped": server.downloads.stop(try server.modelFile(asked))]
        }

        action(router, "/api/speech/models/{file}", method: .delete) { asked in
            let server = asked.server
            let file = try server.modelFile(asked)
            let url = server.options.modelsFolder().appendingPathComponent(file)
            guard server.downloads.progress(of: file) == nil else { throw Asked.cannot("It is being fetched; stop that first.") }
            guard FileManager.default.fileExists(atPath: url.path) else { throw Asked.missing("There is no such model in the folder.") }
            do { try FileManager.default.removeItem(at: url) } catch { throw Asked.cannot("The model couldn't be removed: \(error.localizedDescription)") }
            return [:]
        }

        // The programs: a path for each, or empty for the program's own.
        action(router, "/api/setup/tools") { asked in
            let server = asked.server
            try server.locked()
            let named = Self.toolNames.filter { asked.body[$0] != nil }
            guard !named.isEmpty else { throw Asked.wrong("Name a program (\(Self.toolNames.joined(separator: ", "))) with its path.") }
            for name in named { try server.setTool(name, asked.body[name]) }
            return [:]
        }

        // The drives: one switched on or off, one added by its device or taken away again,
        // a read offset set by hand or looked up again.
        action(router, "/api/setup/drives") { asked in
            let server = asked.server
            if asked.has("add") {
                try server.locked()
                do { try DriveChoices.add(try asked.string("add")) } catch let error as WriterError { throw Asked.wrong(error.localizedDescription) }
            } else if asked.has("remove") {
                DriveChoices.remove(try asked.string("remove"))
            } else if asked.has("device") {
                let device = try asked.string("device")
                let ask = server.options.drives
                guard await Task.detached(operation: { ask().contains { $0.device == device } }).value else { throw Asked.missing("There is no drive \(device).") }
                DriveChoices.setOn(device, try asked.bool("on"))
            } else if asked.has("drive") {
                let name = try asked.string("drive")
                var offset: Int?
                if asked.has("offset") {
                    offset = try asked.int("offset")
                    guard abs(offset ?? 0) <= Self.largestReadOffset else { throw Asked.wrong("A read offset is a few hundred samples, not \(offset ?? 0).") }
                }
                AccurateRipCheck().setOffset(offset, for: name)
                AppSettings.shared.drives = AppSettings.shared.drives.map {
                    $0.name == name ? ConnectedDrive(name: name, offset: offset, state: offset == nil ? .notListed : .remembered) : $0
                }
            } else if asked.has("lookUp") {
                DriveCheck.run(again: true)
            } else {
                throw Asked.wrong("Say what to change: a “device” to switch “on” or off, one to “add” or “remove”, a “drive” with its “offset”, or “lookUp”.")
            }
            return ["drives": await server.drivesShown()]
        }

        // The folders: all checked by writing to them; one for audiobooks or music taken when
        // the program wasn't started with one.
        action(router, "/api/setup/folders") { asked in
            let server = asked.server, s = AppSettings.shared
            try server.take(asked.body["audiobooks"], fixed: server.options.audiobooks, flag: "--audiobooks") {
                s.audiobookLocation = .path
                s.audiobookPath = $0
            }
            try server.take(asked.body["music"], fixed: server.options.music, flag: "--music") {
                s.musicLocation = .path
                s.musicPath = $0
            }
            let folders = server.foldersShown()
            if let unwritable = folders.first(where: { $0["mustWrite"] as? Bool == true && $0["canWrite"] as? Bool == false }) {
                throw Asked.cannot(unwritable["why"] as? String ?? "A folder can't be written to.")
            }
            return ["folders": folders]
        }

        action(router, "/api/setup/done") { asked in
            let server = asked.server
            guard !server.access.waitsForChoice else { throw Asked.cannot("First choose how this page is protected: with a password, or without one on purpose.") }
            server.options.settings.set(true, forKey: Access.setupDoneKey)
            return [:]
        }
    }

    private static let largestReadOffset = 5000
}
