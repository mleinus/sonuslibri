import Foundation
import AudiobookCore

/// Hears speech with whisper.cpp's `whisper-cli` program and a model file the person supplies
/// (`ggml-….bin`, in the models folder). It is ready as soon as a model is there.
package struct WhisperLocal: LocalSpeech {
    package let id = "whisper-local"
    package let name = "Whisper"
    package let summary = "Hears speech on this computer with a Whisper model, for finding chapters and a book's title by listening."
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.services
    package let about = """
        Runs whisper.cpp's whisper-cli program on this computer; nothing is sent anywhere. It needs a \
        model file (ggml-….bin) in the models folder: get one from the list in Settings, or put one \
        there yourself. Bigger models hear better and take longer; "small" is a good start, and a \
        model whose name ends in .en hears English only.
        """

    private let givenFolder: URL?, givenTool: URL?, givenModel: String?

    /// Without arguments it follows Settings; tests name the folder, the tool and the model.
    package init(folder: URL? = nil, tool: URL? = nil, model: String? = nil) {
        (givenFolder, givenTool, givenModel) = (folder, tool, model)
    }

    /// Where models are kept unless Settings says otherwise: `/models` in Docker.
    package static var defaultFolder: String { ProcessInfo.processInfo.environment["SONUSLIBRI_MODELS"] ?? "/models" }

    // The model's choices are the files in the folder, and the folder is a setting: these are
    // declared apart, so listing the choices doesn't ask for the settings again.
    private static var fixed: [PluginSetting] {
        [PluginSetting(key: "folder", title: "Models folder", help: "Where the model files (ggml-….bin) are.",
                       kind: .text(default: defaultFolder, prompt: defaultFolder)),
         PluginSetting(key: "threads", title: "Processor threads", help: "More is faster, up to the processor's cores.",
                       kind: .number(range: 1...32, step: 1, default: 4, unit: "threads"))]
    }
    private var values: PluginSettings { PluginSettings(pluginID: id, declared: Self.fixed) }

    package var settings: [PluginSetting] {
        let found = models.map { (value: $0.lastPathComponent, label: $0.lastPathComponent) }
        let options = found.isEmpty ? [(value: "", label: "No model in the folder yet")] : found
        let model = PluginSetting(key: "model", title: "Model", help: "Bigger models hear better and take longer.",
                                  kind: .choice(options: options, default: options[0].value))
        return [Self.fixed[0], model, Self.fixed[1]]
    }

    package var folder: URL { givenFolder ?? URL(fileURLWithPath: values.string("folder"), isDirectory: true) }

    /// The model files in the folder, by name.
    package var models: [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0.hasPrefix("ggml-") && $0.hasSuffix(".bin") }.sorted().map { folder.appendingPathComponent($0) }
    }

    /// The model picked, when it is there; else the first that is.
    package var model: URL? {
        let picked = givenModel ?? values.string("model")
        return models.first { $0.lastPathComponent == picked } ?? models.first
    }

    private var tool: URL? {
        if let givenTool { return FileManager.default.isExecutableFile(atPath: givenTool.path) ? givenTool : nil }
        return Tools.find("whisper-cli")
    }

    package var isReady: Bool { tool != nil && model != nil }
    package var hears: String { "\(id) \(model?.lastPathComponent ?? "")" }

    package func languages() async -> [SpeechLanguage] {
        // A model named ….en (ggml-base.en.bin) hears English only.
        SpeechPlugins.languages(model.map { SpeechModels.languages(ofFile: $0.lastPathComponent) } ?? SpeechModels.whisperLanguages, installed: isReady)
    }

    package func prepare(locale: Locale, name: String, progress: @escaping @Sendable (Double) -> Void) async throws {
        _ = try ready()
    }

    private func ready() throws -> (tool: URL, model: URL) {
        guard let tool else { throw ToolFailure.missing("whisper-cli") }
        guard let model else {
            throw SpeechFailure.unsupported("Whisper has no model yet: put a model file (ggml-….bin) in \(folder.path), or get one in Settings.")
        }
        return (tool, model)
    }

    package func words(in url: URL, name: String, locale: Locale, range: (start: Double, seconds: Double)?,
                       onHeard: @escaping @Sendable (Double) -> Void,
                       onWords: @escaping @Sendable ([HeardWord]) -> Void) async throws -> [HeardWord] {
        try await hear(url, name: name, language: SpeechPlugins.code(of: locale), range: range, onHeard: onHeard, onWords: onWords).words
    }

    package func wordsInItsOwnLanguage(in url: URL, name: String, range: (start: Double, seconds: Double)) async throws -> (language: String, words: [HeardWord])? {
        // A model that hears English only (….en) can't tell languages apart.
        guard SpeechModels.languages(ofFile: try ready().model.lastPathComponent).count > 1 else { return nil }
        return try await hear(url, name: name, language: "auto", range: range, onHeard: { _ in }, onWords: { _ in })
    }

    /// The words heard in `language` ("auto": the model tells it), and the language they were
    /// heard in.
    private func hear(_ url: URL, name: String, language: String, range: (start: Double, seconds: Double)?,
                      onHeard: @escaping @Sendable (Double) -> Void,
                      onWords: @escaping @Sendable ([HeardWord]) -> Void) async throws -> (language: String, words: [HeardWord]) {
        let (tool, model) = try ready()
        let threads = String(Int(values.number("threads")))
        var heardIn = language
        let words = try await SpeechSound.with(url, name: name, range: range) { wav, seconds, folder in
            let answer = folder.appendingPathComponent("heard")
            var arguments = ["-m", model.path, "-l", language, "-t", threads, "-ojf", "-of", answer.path, "-pp", "-f", wav.path]
            // Words timed by the model's attention (`WhisperWords.Piece.moment`); it needs flash attention off.
            if let size = SpeechModels.alignment(ofFile: model.lastPathComponent) { arguments += ["-nfa", "-dtw", size] }
            let result = try await ToolRunner.run(tool, arguments, onErrorLine: { line in
                // "whisper_print_progress_callback: progress =  50%"
                guard let mark = line.range(of: "progress =") else { return }
                let digits = line[mark.upperBound...].filter(\.isNumber)
                if let percent = Double(digits), percent < 100 { onHeard(seconds * percent / 100) }
            })
            guard result.status == 0 else {
                throw ToolFailure.failed(tool: "whisper-cli", status: result.status, message: SpeechSound.lastLine(result.errorTail, or: ""))
            }
            guard let data = try? Data(contentsOf: answer.appendingPathExtension("json")) else {
                throw SpeechFailure.unreadable(name, "whisper-cli gave no answer")
            }
            let words = try SpeechText.words(whisperJSON: data)
            if let told = SpeechText.language(whisperJSON: data) { heardIn = told }
            onHeard(seconds)
            onWords(words)
            return words
        }
        return (heardIn, words)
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
