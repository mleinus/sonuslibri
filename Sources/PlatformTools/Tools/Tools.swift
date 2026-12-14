import Foundation
import Synchronization
import AudiobookCore

/// Where the programs this one runs are, and what they can do. A tool is the one set in
/// Settings when that file is there, else the first of its name on the PATH.
package enum Tools {
    /// The setting that says where a tool is ("tool.ffmpeg").
    package static func settingKey(_ name: String) -> String { "tool.\(name)" }

    package static func find(_ name: String, settings: any SettingsStore = Platform.settings) -> URL? {
        let fm = FileManager.default
        if let set = settings.string(forKey: settingKey(name)), !set.isEmpty, fm.isExecutableFile(atPath: set) {
            return URL(fileURLWithPath: set)
        }
        let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/local/bin:/usr/bin:/bin"
        for folder in path.split(separator: ":") where !folder.isEmpty {
            let candidate = URL(fileURLWithPath: String(folder), isDirectory: true).appendingPathComponent(name)
            var isFolder: ObjCBool = false
            if fm.fileExists(atPath: candidate.path, isDirectory: &isFolder), !isFolder.boolValue, fm.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    package static func require(_ name: String, settings: any SettingsStore = Platform.settings) throws -> URL {
        guard let tool = find(name, settings: settings) else { throw ToolFailure.missing(name) }
        return tool
    }

    /// The tool's version as it says it ("7.1.6-0+deb13u1"); nil when it won't say.
    package static func version(of tool: URL) async -> String? {
        guard let result = try? await ToolRunner.run(tool, ["-version"]), result.status == 0 else { return nil }
        // "ffmpeg version 7.1.6-0+deb13u1 Copyright …": the word after "version".
        let words = String(decoding: result.output, as: UTF8.self).split(whereSeparator: \.isWhitespace)
        guard let at = words.firstIndex(of: "version"), words.index(after: at) < words.endIndex else { return nil }
        return String(words[words.index(after: at)])
    }

    private static let known = Mutex<[String: Set<String>]>([:])

    /// The encoders this FFmpeg has ("aac", "libfdk_aac", "alac", "mjpeg" …), asked once.
    package static func encoders(of ffmpeg: URL) async -> Set<String> {
        if let cached = known.withLock({ $0[ffmpeg.path] }) { return cached }
        guard let result = try? await ToolRunner.run(ffmpeg, ["-hide_banner", "-encoders"]), result.status == 0 else { return [] }
        return remember(result.output, for: ffmpeg)
    }

    /// The same, for code that can't wait (the encoder's bit rates are asked for from plain code).
    package static func encodersNow(of ffmpeg: URL) -> Set<String> {
        if let cached = known.withLock({ $0[ffmpeg.path] }) { return cached }
        guard let result = ToolRunner.runBlocking(ffmpeg, ["-hide_banner", "-encoders"]), result.status == 0 else { return [] }
        return remember(result.output, for: ffmpeg)
    }

    private static func remember(_ listing: Data, for ffmpeg: URL) -> Set<String> {
        var found = Set<String>()
        var listed = false
        for line in String(decoding: listing, as: UTF8.self).split(separator: "\n") {
            // The list follows a line of dashes; each row is flags, the name, a description.
            if line.contains("------") { listed = true; continue }
            let columns = line.split(whereSeparator: \.isWhitespace)
            if listed, columns.count >= 2 { found.insert(String(columns[1])) }
        }
        known.withLock { $0[ffmpeg.path] = found }
        return found
    }

    /// What every FFmpeg input is limited to: files on this machine and pipes. A file posing
    /// as audio (a playlist, say) can't make FFmpeg fetch an address.
    package static let localOnly = ["-protocol_whitelist", "file,pipe"]

    /// Seconds as FFmpeg takes them. Swift writes a very small number as "1.4e-14", which
    /// FFmpeg refuses as a time.
    package static func time(_ seconds: Double) -> String { String(format: "%.6f", max(0, seconds)) }
}
