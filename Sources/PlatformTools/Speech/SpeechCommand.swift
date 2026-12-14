import Foundation
import AudiobookCore

/// Hears speech with any program the person names: it is given a 16 kHz mono WAV file and a
/// language code and answers with subtitles (SRT), written to a file or printed. For
/// recognisers the program has no plugin for (docs/plugins/speech.md).
package struct SpeechCommand: LocalSpeech {
    package let id = "speech-command"
    package let name = "Speech Command"
    package let summary = "Hears speech with a program of your choice that writes subtitles (SRT)."
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.services
    package let onByDefault = false
    package let about = """
        For a speech recogniser of your own. Give the command to run, with {input} where the sound file \
        goes (a 16 kHz mono WAV), {language} where the language code goes ("fi") and {output} where the \
        subtitles are to be written (SRT); a command that prints its subtitles needs no {output}. \
        Without {input}, the sound file and the language are added at the end. The command is run as \
        written, not through a shell. List the languages your model hears, by their codes.
        """
    package var settings: [PluginSetting] {
        [PluginSetting(key: "command", title: "Command", help: "With {input}, {language} and {output} where those go.",
                       kind: .text(default: "", prompt: "whisper-cli -m /models/ggml-small.bin -l {language} -osrt -of {output} {input}")),
         PluginSetting(key: "languages", title: "Languages", help: "The codes of the languages it hears, with commas between.",
                       kind: .text(default: "", prompt: "fi, en, sv"))]
    }

    private let givenCommand: String?, givenLanguages: String?

    package init(command: String? = nil, languages: String? = nil) {
        (givenCommand, givenLanguages) = (command, languages)
    }

    private var command: [String] { Self.arguments(of: givenCommand ?? stored.string("command")) }

    private var codes: [String] {
        (givenLanguages ?? stored.string("languages")).split(whereSeparator: { $0 == "," || $0.isWhitespace }).map { $0.lowercased() }
            .filter { !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0 == "-" || $0 == "_" } }
    }

    private var tool: URL? {
        guard let first = command.first else { return nil }
        if first.contains("/") { return FileManager.default.isExecutableFile(atPath: first) ? URL(fileURLWithPath: first) : nil }
        return Tools.find(first)
    }

    package var isReady: Bool { tool != nil && !codes.isEmpty }

    /// A command line in its words, as a shell would split it: quotes keep spaces together and
    /// a backslash takes the next character as it is. Nothing else of a shell is done.
    package static func arguments(of line: String) -> [String] {
        var words: [String] = [], word = "", quote: Character?, started = false, escaped = false
        for character in line {
            if escaped {
                word.append(character); escaped = false
            } else if character == "\\", quote != "'" {
                escaped = true; started = true
            } else if let open = quote {
                if character == open { quote = nil } else { word.append(character) }
            } else if character == "\"" || character == "'" {
                quote = character; started = true
            } else if character.isWhitespace {
                if started { words.append(word); word = ""; started = false }
            } else {
                word.append(character); started = true
            }
        }
        if started { words.append(word) }
        return words
    }

    package func languages() async -> [SpeechLanguage] {
        SpeechPlugins.languages(codes, installed: isReady, sorted: false)
    }

    package func prepare(locale: Locale, name: String, progress: @escaping @Sendable (Double) -> Void) async throws {
        _ = try ready(for: locale, name: name)
    }

    private func ready(for locale: Locale, name: String) throws -> (tool: URL, language: String) {
        guard let tool else { throw SpeechFailure.unsupported("The speech command's program wasn't found. Check the command in Settings.") }
        let language = SpeechPlugins.code(of: locale)
        guard codes.contains(language) else {
            throw SpeechFailure.unsupported("The speech command isn't set up for \(SpeechPlugins.name(of: language)). Add \"\(language)\" to its languages in Settings if your model hears it.")
        }
        return (tool, language)
    }

    package func words(in url: URL, name: String, locale: Locale, range: (start: Double, seconds: Double)?,
                       onHeard: @escaping @Sendable (Double) -> Void,
                       onWords: @escaping @Sendable ([HeardWord]) -> Void) async throws -> [HeardWord] {
        let (tool, language) = try ready(for: locale, name: name)
        let written = Array(command.dropFirst())
        return try await SpeechSound.with(url, name: name, range: range) { wav, seconds, folder in
            let subtitles = folder.appendingPathComponent("heard.srt")
            var arguments = written.map {
                $0.replacingOccurrences(of: "{input}", with: wav.path).replacingOccurrences(of: "{language}", with: language)
                    .replacingOccurrences(of: "{output}", with: subtitles.path)
            }
            if !written.contains(where: { $0.contains("{input}") }) { arguments += [wav.path, language] }
            let result = try await ToolRunner.run(tool, arguments)
            guard result.status == 0 else {
                throw ToolFailure.failed(tool: tool.lastPathComponent, status: result.status, message: SpeechSound.lastLine(result.errorTail, or: ""))
            }
            // Written where it was told to, or (as whisper-cli does with -of) there with ".srt" added, or printed.
            let files = [subtitles, subtitles.appendingPathExtension("srt")].compactMap { try? Data(contentsOf: $0) }
            let text = String(decoding: files.first { !$0.isEmpty } ?? result.output, as: UTF8.self)
            let words = SpeechText.words(srt: text)
            onHeard(seconds)
            onWords(words)
            return words
        }
    }

    package func wordsAlone(in url: URL, name: String, locale: Locale, from start: Double, seconds: Double) async throws -> [HeardWord]? {
        do {
            return try await words(in: url, name: name, locale: locale, range: (start, seconds), onHeard: { _ in }, onWords: { _ in })
                .map { HeardWord($0.text, start: $0.start + start, end: $0.end + start) }
        } catch ToolFailure.failed {
            return nil
        }
    }
}
