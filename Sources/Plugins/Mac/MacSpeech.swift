import Foundation
import AVFoundation
import Speech
import AudiobookCore
import PlatformMac

/// The Mac's own speech recognition (Speech: SpeechAnalyzer) as the speech recogniser plugin.
/// It all happens on this Mac; macOS downloads a language's speech model the first time it is
/// used.
///
/// Two recognisers cover different languages: SpeechTranscriber (long-form speech, about 45
/// locales) is used where it can be, and DictationTranscriber (the dictation model, about 55,
/// Finnish, Swedish, Danish, Norwegian, Dutch, Polish and others among them) elsewhere.
package struct MacSpeech: SpeechRecogniser {
    package let id = "mac-speech"
    package let name = "Speech Recognition"
    package let summary = "Hears chapter headings and a book's opening with the Mac's own speech recognition."
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.general

    package init() {}

    /// How many stretches of a file are heard at once. The recogniser works on one shared chip:
    /// two listeners hear about 1.4 times as much a second as one, and more add nothing
    /// (measured on an Apple silicon Mac: 52–60, 76, 80 and 83 times real speed for 1, 2, 4 and 6).
    package let listeners = 2

    private static func unsupported(_ language: String) -> SpeechFailure {
        .unsupported("This Mac can't analyse speech in \(language).")
    }

    /// Every language either recogniser knows, by name in the Mac's language.
    package func languages() async -> [SpeechLanguage] {
        let speech = await SpeechTranscriber.supportedLocales
        let dictation = await DictationTranscriber.supportedLocales
        let installedSpeech = await SpeechTranscriber.installedLocales
        let installedDictation = await DictationTranscriber.installedLocales
        let installed = Set((installedSpeech + installedDictation).map(\.identifier))
        var seen = Set<String>()
        var list: [SpeechLanguage] = []
        for locale in speech + dictation where seen.insert(locale.identifier).inserted {
            let name = Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
            list.append(SpeechLanguage(locale: locale, name: name, installed: installed.contains(locale.identifier)))
        }
        return list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Asks macOS for the language's speech model when it isn't on this Mac yet.
    package func prepare(locale wanted: Locale, name: String, progress: @escaping @Sendable (Double) -> Void) async throws {
        let module: any SpeechModule
        if let locale = await SpeechTranscriber.supportedLocale(equivalentTo: wanted) {
            module = Self.speechModule(locale)
        } else if let locale = await DictationTranscriber.supportedLocale(equivalentTo: wanted) {
            module = Self.dictationModule(locale)
        } else {
            throw Self.unsupported(name)
        }
        let status = await AssetInventory.status(forModules: [module])
        guard status != .unsupported else { throw Self.unsupported(name) }
        guard status != .installed else { return }
        progress(0)
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) else { return }
        let watch = Task {
            while !Task.isCancelled {
                progress(request.progress.fractionCompleted)
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
        defer { watch.cancel() }
        try await request.downloadAndInstall()
    }

    private static func speechModule(_ locale: Locale) -> SpeechTranscriber {
        SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
    }

    private static func dictationModule(_ locale: Locale) -> DictationTranscriber {
        DictationTranscriber(locale: locale, contentHints: [], transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
    }

    package func words(in url: URL, name: String, locale: Locale, range: (start: Double, seconds: Double)?,
                       onHeard: @escaping @Sendable (Double) -> Void,
                       onWords: @escaping @Sendable ([HeardWord]) -> Void) async throws -> [HeardWord] {
        // A whole file's length, for hearing again a stretch at its end that gave no words.
        let length: Double? = range == nil ? try? await AVURLAsset(url: url).load(.duration).seconds : nil
        if let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
            let again: (@Sendable () -> SpeechTranscriber)? = range == nil ? { @Sendable in Self.speechModule(supported) } : nil
            return try await Self.transcribe(Self.speechModule(supported), url: url, name: name, range: range, length: length,
                                        again: again, onHeard: onHeard, onWords: onWords)
        }
        if let supported = await DictationTranscriber.supportedLocale(equivalentTo: locale) {
            let again: (@Sendable () -> DictationTranscriber)? = range == nil ? { @Sendable in Self.dictationModule(supported) } : nil
            return try await Self.transcribe(Self.dictationModule(supported), url: url, name: name, range: range, length: length,
                                        again: again, onHeard: onHeard, onWords: onWords)
        }
        throw Self.unsupported(Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier)
    }

    package func wordsAlone(in url: URL, name: String, locale: Locale, from start: Double, seconds: Double) async throws -> [HeardWord]? {
        if let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
            return try await Self.hearAlone(url, name: name, from: start, seconds: seconds, module: { Self.speechModule(supported) })
        }
        if let supported = await DictationTranscriber.supportedLocale(equivalentTo: locale) {
            return try await Self.hearAlone(url, name: name, from: start, seconds: seconds, module: { Self.dictationModule(supported) })
        }
        throw Self.unsupported(Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier)
    }

    /// `again` makes a new recogniser for hearing the stretches of a whole file that gave no
    /// words (`MissedSpeech`); `length` is the file's, for such a stretch at its end. Words are
    /// still given in order: those of a stretch heard again come before the words after it.
    private static func transcribe<Module: SpeechModule>(_ module: Module, url: URL, name: String, range: (start: Double, seconds: Double)?,
                                                         length: Double? = nil, again: (@Sendable () -> Module)? = nil,
                                                         onHeard: @escaping @Sendable (Double) -> Void,
                                                         onWords: @escaping @Sendable ([HeardWord]) -> Void) async throws -> [HeardWord]
    where Module.Result: TimedText {
        let results = module.results
        let collector = Task {
            var words: [HeardWord] = []
            var heardTo = 0.0
            let hear: MissedSpeech.Hear? = again.map { again in
                { start, seconds in try await hearAlone(url, name: name, from: start, seconds: seconds, module: again) }
            }
            for try await result in results {
                var heard = Self.words(in: result.text)
                if let hear { heard = try await MissedSpeech.filled(heard, after: &heardTo, hear: hear) }
                words += heard
                onWords(heard)
                onHeard(result.range.end.seconds)
            }
            if let hear, let length, length - heardTo >= MissedSpeech.holeSeconds {
                let missed = try await MissedSpeech.hearAgain(from: heardTo, seconds: length - heardTo, hear: hear)
                words += missed
                onWords(missed)
            }
            return words
        }
        let analyzer = SpeechAnalyzer(modules: [module], options: SpeechAnalyzer.Options(priority: .userInitiated, modelRetention: .lingering))
        do {
            try await withTaskCancellationHandler {
                // A whole file is fed the same way as a part of one. The analyzer's own reading of a
                // file (`analyzeSequence(from:)`) fails on some MP3 files, always the same ones, with
                // an error that says nothing; read here and converted, they are heard to the end.
                try await feed(url, name: name, range: range ?? (0, .infinity), to: analyzer, module: module)
            } onCancel: {
                Task { await analyzer.cancelAndFinishNow() }
            }
        } catch {
            await analyzer.cancelAndFinishNow()
            collector.cancel()
            throw error
        }
        try Task.checkCancellation()
        return try await collector.value
    }

    /// One stretch of a file heard on its own, its words timed from the file's start; nil when
    /// the recogniser fails on it (`MissedSpeech` then hears it in shorter pieces).
    private static func hearAlone<Module: SpeechModule>(_ url: URL, name: String, from start: Double, seconds: Double,
                                                        module: @Sendable () -> Module) async throws -> [HeardWord]?
    where Module.Result: TimedText {
        do {
            let words = try await transcribe(module(), url: url, name: name, range: (start, seconds), onHeard: { _ in }, onWords: { _ in })
            return words.map { HeardWord($0.text, start: $0.start + start, end: $0.end + start) }
        } catch {
            try Task.checkCancellation()
            guard (error as NSError).domain == SFSpeechError.errorDomain else { throw error }
            return nil
        }
    }

    /// Feeds part of a file to the analyzer, converted to the format it asks for.
    private static func feed<Module: SpeechModule>(_ url: URL, name: String, range: (start: Double, seconds: Double),
                                                   to analyzer: SpeechAnalyzer, module: Module) async throws {
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
            throw SpeechFailure.unreadable(name, "no audio format the recogniser takes")
        }
        let (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
        try await analyzer.start(inputSequence: stream)
        // Read as the audiobook writer reads (MacAudioReader, with its rule for files that end
        // early), at the recogniser's rate and channels; the converter makes the sample type.
        guard let source = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: format.sampleRate,
                                         channels: format.channelCount, interleaved: true),
              let converter = AVAudioConverter(from: source, to: format) else {
            throw SpeechFailure.unreadable(name, "its audio can't be converted for the recogniser")
        }
        try await MacAudioReader.read(url, from: range.start, seconds: range.seconds.isFinite ? range.seconds : nil, as: source) { buffer in
            try Task.checkCancellation()
            input.yield(AnalyzerInput(buffer: try convert(buffer, with: converter, to: format)))
        }
        input.finish()
        try await analyzer.finalizeAndFinishThroughEndOfInput()
    }

    private static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter, to format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return buffer }
        var given = false
        var problem: NSError?
        converter.convert(to: output, error: &problem) { _, status in
            if given {
                status.pointee = .noDataNow
                return nil
            }
            given = true
            status.pointee = .haveData
            return buffer
        }
        if let problem { throw problem }
        return output
    }

    /// Each timed word of a result.
    package static func words(in text: AttributedString) -> [HeardWord] {
        text.runs.compactMap { run in
            guard let time = run.audioTimeRange else { return nil }
            let word = String(text[run.range].characters).trimmingCharacters(in: .whitespacesAndNewlines)
            return word.isEmpty ? nil : HeardWord(word, start: time.start.seconds, end: time.end.seconds)
        }
    }
}

/// A recogniser's result with timed text (both recognisers' results have one).
nonisolated protocol TimedText {
    var text: AttributedString { get }
}

nonisolated extension SpeechTranscriber.Result: TimedText {}
nonisolated extension DictationTranscriber.Result: TimedText {}
