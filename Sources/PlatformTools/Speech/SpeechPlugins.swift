import Foundation
import AudiobookCore

/// A recogniser the person sets up themselves (a model file, a server, a command): it can be
/// switched on and still have nothing to hear with.
package protocol LocalSpeech: SpeechRecogniser {
    /// Whether it has what it needs to hear now.
    var isReady: Bool { get }
}

/// The recognisers for computers with none built in.
package enum SpeechPlugins {
    package static var all: [any LocalSpeech] { [WhisperLocal(), SpeechServer(), SpeechCommand()] }

    /// The recogniser to listen with: the first that is on and ready. With none, nothing that
    /// listens is offered.
    package static func ready(among plugins: [any LocalSpeech] = all, isOn: (any AudiobookPlugin) -> Bool) -> (any SpeechRecogniser)? {
        plugins.first { isOn($0) && $0.isReady }
    }

    /// Languages to list, by name.
    static func languages(_ codes: [String], installed: Bool, sorted: Bool = true) -> [SpeechLanguage] {
        let list = codes.map { code in
            SpeechLanguage(locale: Locale(identifier: code), name: name(of: code), installed: installed)
        }
        return sorted ? list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } : list
    }

    static func name(of code: String) -> String { SpeechModels.languageName(code) }

    /// The language's code alone ("fi" of "fi_FI").
    package static func code(of locale: Locale) -> String {
        let code = SpeechModels.languageCode(locale.identifier)
        return code.isEmpty ? "en" : code
    }
}

/// The sound a recogniser is given: the stretch asked for, as a 16 kHz mono WAV file, which
/// every recogniser reads.
package enum SpeechSound {
    /// Makes the file, hands it to `work` with its length and a folder for what the recogniser
    /// writes, and removes it all afterwards. A stretch with no sound in it (past the file's
    /// end) has no words, and `work` isn't asked.
    static func with(_ url: URL, name: String, range: (start: Double, seconds: Double)?,
                     _ work: (_ wav: URL, _ seconds: Double, _ folder: URL) async throws -> [HeardWord]) async throws -> [HeardWord] {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sonuslibri-speech-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let wav = folder.appendingPathComponent("sound.wav")
        var arguments = ["-v", "error", "-nostdin"]
        if let range {
            if range.start > 0 { arguments += ["-ss", Tools.time(range.start)] }
            arguments += ["-t", Tools.time(range.seconds)]
        }
        arguments += Tools.localOnly + ["-i", url.path, "-vn", "-sn", "-map", "0:a:0", "-ac", "1", "-ar", "16000", "-c:a", "pcm_s16le",
                                        // Nothing but the sound: the file then begins with the plain 44 bytes.
                                        "-map_metadata", "-1", "-fflags", "+bitexact", "-f", "wav", wav.path]
        let result = try await ToolRunner.run(try Tools.require("ffmpeg"), arguments)
        let bytes = ((try? FileManager.default.attributesOfItem(atPath: wav.path))?[.size] as? NSNumber)?.intValue ?? 0
        guard result.status == 0, bytes >= 44 else {
            throw SpeechFailure.unreadable(name, lastLine(result.errorTail, or: "it has no sound that can be read"))
        }
        guard bytes > 44 else { return [] }
        // 16,000 samples of two bytes a second, after the 44 bytes that say so.
        return try await work(wav, Double(bytes - 44) / 32_000, folder)
    }

    static func lastLine(_ text: String, or fallback: String) -> String {
        text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty } ?? fallback
    }
}
