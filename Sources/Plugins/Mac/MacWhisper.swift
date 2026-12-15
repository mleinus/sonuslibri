import Foundation
import AVFoundation
import whisper
import AudiobookCore
import PlatformMac

/// A Whisper model heard on this Mac with whisper.cpp, chosen in Settings → AI Models in place
/// of Apple's speech recognition. The models are those the Linux server offers
/// (`SpeechModels.known`), heard with the same whisper.cpp release and settings as its
/// whisper-cli, so a book's headings come out alike on both. Nothing is sent anywhere.
package struct MacWhisper: SpeechRecogniser {
    package let id = "mac-whisper"
    package let summary = "Hears chapter headings and a book's opening with a Whisper model, on this Mac."
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.general
    /// The model file it hears with.
    package let model: URL

    package init(model: URL) { self.model = model }

    package var name: String { "Whisper " + Self.title(of: model.lastPathComponent) }

    /// The key of the chosen model's file name in the defaults; none or empty is Apple's speech
    /// recognition.
    package static let choiceKey = "speechModel"

    /// Where downloaded models are kept. `speechModelsFolder` in the defaults puts them
    /// elsewhere, for pictures and checks.
    package static var folder: URL { folder() }

    package static func folder(in settings: any SettingsStore = Platform.settings) -> URL {
        if let set = settings.string(forKey: "speechModelsFolder"), !set.isEmpty { return URL(fileURLWithPath: set, isDirectory: true) }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("SonusLibri/Speech Models", isDirectory: true)
    }

    /// The model files in the folder, by name.
    package static var downloaded: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasPrefix("ggml-") && $0.hasSuffix(".bin") }.sorted()
    }

    /// The Whisper model chosen in Settings, while it is on this Mac; otherwise Apple's speech
    /// recognition is used.
    package static var chosen: MacWhisper? { chosen() }

    package static func chosen(in settings: any SettingsStore = Platform.settings) -> MacWhisper? {
        guard let file = settings.string(forKey: choiceKey), !file.isEmpty else { return nil }
        let url = folder(in: settings).appendingPathComponent(file)
        return FileManager.default.fileExists(atPath: url.path) ? MacWhisper(model: url) : nil
    }

    /// A model's name as the list gives it ("Small"), else its file's.
    package static func title(of file: String) -> String {
        SpeechModels.known.first { $0.file == file }?.name ?? file
    }

    package func languages() async -> [SpeechLanguage] {
        SpeechModels.languages(ofFile: model.lastPathComponent)
            .map { SpeechLanguage(locale: Locale(identifier: $0), name: SpeechModels.languageName($0), installed: true) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    package func prepare(locale: Locale, name: String, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard FileManager.default.fileExists(atPath: model.path) else {
            throw SpeechFailure.unsupported("The Whisper model “\(Self.title(of: model.lastPathComponent))” isn't on this Mac any more: download it again in Settings → AI Models, or choose another there.")
        }
    }

    /// How much of a file is heard at once (its sound is held in memory meanwhile: 10 minutes
    /// is 38 MB), and how far past that it is heard so that a word said across the cut is heard
    /// whole.
    static let piece = 600.0, overlap = 10.0

    package func words(in url: URL, name: String, locale: Locale, range: (start: Double, seconds: Double)?,
                       onHeard: @escaping @Sendable (Double) -> Void,
                       onWords: @escaping @Sendable ([HeardWord]) -> Void) async throws -> [HeardWord] {
        try await prepare(locale: locale, name: name, progress: { _ in })
        let language = SpeechModels.languageCode(locale.identifier)
        guard language.withCString({ whisper_lang_id($0) }) >= 0 else {
            throw SpeechFailure.unsupported("Whisper can't hear \(SpeechModels.languageName(language)).")
        }
        let start = range?.start ?? 0
        var length = range?.seconds ?? .infinity
        if !length.isFinite {
            guard let duration = try? await AVURLAsset(url: url).load(.duration).seconds, duration.isFinite else {
                throw SpeechFailure.unreadable(name, "its length can't be read")
            }
            length = duration - start
        }
        var words: [HeardWord] = []
        // Where the last word kept ends: a word heard again at the start of the next piece is left out.
        var heardTo = 0.0, at = 0.0
        while at < length {
            let piece = min(Self.piece, length - at)
            let last = at + piece >= length
            let samples = try await Self.samples(url, name: name, from: start + at, seconds: last ? piece : piece + Self.overlap)
            guard !samples.isEmpty else { break }
            let offset = at
            let heard = try await WhisperRunner.shared.words(model: model, samples: samples, language: language) { fraction in
                onHeard(offset + fraction * piece)
            }.words
            let kept = heard.map { HeardWord($0.text, start: $0.start + offset, end: $0.end + offset) }
                .filter { $0.start >= heardTo && (last || $0.start < offset + piece) }
            if let end = kept.last?.end { heardTo = end }
            words += kept
            onWords(kept)
            onHeard(offset + piece)
            at += piece
        }
        return words
    }

    package func wordsAlone(in url: URL, name: String, locale: Locale, from start: Double, seconds: Double) async throws -> [HeardWord]? {
        do {
            return try await words(in: url, name: name, locale: locale, range: (start, seconds), onHeard: { _ in }, onWords: { _ in })
                .map { HeardWord($0.text, start: $0.start + start, end: $0.end + start) }
        } catch is WhisperRunner.Failure {
            return nil
        }
    }

    package func wordsInItsOwnLanguage(in url: URL, name: String, range: (start: Double, seconds: Double)) async throws -> (language: String, words: [HeardWord])? {
        // A model that hears English only (….en) can't tell languages apart.
        guard SpeechModels.languages(ofFile: model.lastPathComponent).count > 1 else { return nil }
        try await prepare(locale: Locale(identifier: "en"), name: name, progress: { _ in })
        let samples = try await Self.samples(url, name: name, from: range.start, seconds: range.seconds)
        guard !samples.isEmpty else { return ("", []) }
        return try await WhisperRunner.shared.words(model: model, samples: samples, language: "auto", progress: { _ in })
    }

    /// A stretch of the file as Whisper takes it: 16 kHz, one channel.
    static func samples(_ url: URL, name: String, from start: Double, seconds: Double) async throws -> [Float] {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: true) else {
            throw SpeechFailure.unreadable(name, "its audio can't be converted for Whisper")
        }
        var samples: [Float] = []
        samples.reserveCapacity(Int(seconds * 16_000) + 1)
        try await MacAudioReader.read(url, from: start, seconds: seconds, as: format) { buffer in
            try Task.checkCancellation()
            guard let channel = buffer.floatChannelData?[0] else { return }
            samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        }
        return samples
    }

    /// Lets go of the model in memory (it was removed, or another was chosen).
    package static func letGo() { WhisperRunner.shared.letGo() }
}

/// Runs whisper.cpp one hearing at a time, on a thread of its own: a hearing takes seconds to
/// minutes, too long to hold one of Swift's shared threads. The model stays loaded between
/// hearings, as a book's files are heard one after another, and is let go of after two minutes
/// unused. Its state is only touched on `queue`.
final class WhisperRunner: @unchecked Sendable {
    static let shared = WhisperRunner()

    /// whisper.cpp couldn't hear a stretch (it said so with an error number).
    struct Failure: LocalizedError {
        let status: Int32
        var errorDescription: String? { "Whisper couldn't hear it (error \(status))." }
    }

    private let queue = DispatchQueue(label: "SonusLibri.whisper", qos: .utility)
    private var loaded: (path: String, context: OpaquePointer)?
    private var release: DispatchWorkItem?
    private var letGoOnExit = false
    /// Set as the program ends: a hearing still running stops.
    private static let quitting = CancelFlag()

    private init() {
        // whisper.cpp says a great deal as it loads a model; none of it is for the person.
        whisper_log_set({ _, _, _ in }, nil)
    }

    /// What a hearing's callbacks need, passed to whisper.cpp as a pointer.
    private final class Callbacks: Sendable {
        let cancel = CancelFlag()
        let progress: @Sendable (Double) -> Void
        init(progress: @escaping @Sendable (Double) -> Void) { self.progress = progress }
    }

    /// The words in `samples` (16 kHz, one channel), timed from their start, and the language
    /// they were heard in: `language`, or with "auto" the one the model took them to be.
    /// `progress` goes from 0 to 1; cancelling the task stops whisper.cpp part way.
    func words(model: URL, samples: [Float], language: String, progress: @escaping @Sendable (Double) -> Void) async throws -> (language: String, words: [HeardWord]) {
        let callbacks = Callbacks(progress: progress)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    continuation.resume(with: Result { try self.hear(model: model, samples: samples, language: language, callbacks: callbacks) })
                }
            }
        } onCancel: {
            callbacks.cancel.set()
        }
    }

    func letGo() { queue.async { self.unload() } }

    private func hear(model: URL, samples: [Float], language: String, callbacks: Callbacks) throws -> (language: String, words: [HeardWord]) {
        release?.cancel()
        defer { scheduleRelease() }
        if callbacks.cancel.isSet { throw CancellationError() }
        let context = try load(model)
        // whisper-cli's own defaults (beam search of 5, best of 5), as the Linux server hears with.
        var params = whisper_full_default_params(WHISPER_SAMPLING_BEAM_SEARCH)
        params.greedy.best_of = whisper_full_default_params(WHISPER_SAMPLING_GREEDY).greedy.best_of
        params.n_threads = Int32(min(4, ProcessInfo.processInfo.activeProcessorCount))
        params.token_timestamps = true
        params.print_progress = false
        params.print_realtime = false
        params.print_timestamps = false
        params.print_special = false
        params.detect_language = false
        let user = Unmanaged.passUnretained(callbacks).toOpaque()
        params.progress_callback = { _, _, percent, user in
            guard let user else { return }
            Unmanaged<Callbacks>.fromOpaque(user).takeUnretainedValue().progress(Double(percent) / 100)
        }
        params.progress_callback_user_data = user
        params.abort_callback = { user in
            guard let user else { return false }
            return Unmanaged<Callbacks>.fromOpaque(user).takeUnretainedValue().cancel.isSet || WhisperRunner.quitting.isSet
        }
        params.abort_callback_user_data = user
        let status = withExtendedLifetime(callbacks) {
            language.withCString { code in
                params.language = code
                return samples.withUnsafeBufferPointer { whisper_full(context, params, $0.baseAddress, Int32($0.count)) }
            }
        }
        if callbacks.cancel.isSet { throw CancellationError() }
        guard status == 0 else { throw Failure(status: status) }
        let told = language == "auto" ? whisper_lang_str(whisper_full_lang_id(context)).map { String(cString: $0) } : nil
        return (told ?? language, Self.words(in: context))
    }

    /// The words of what whisper.cpp heard last, put together from its pieces of words.
    private static func words(in context: OpaquePointer) -> [HeardWord] {
        let marks = whisper_token_eot(context)
        var words: [HeardWord] = []
        for segment in 0..<whisper_full_n_segments(context) {
            // A line that is a note in place of speech ("[BLANK_AUDIO]", "(music)") has no words.
            if let text = whisper_full_get_segment_text(context, segment), WhisperWords.isNote(String(cString: text)) { continue }
            var pieces: [WhisperWords.Piece] = []
            for token in 0..<whisper_full_n_tokens(context, segment) {
                let data = whisper_full_get_token_data(context, segment, token)
                guard data.id < marks, let text = whisper_full_get_token_text(context, segment, token) else { continue }
                let bytes = UnsafeRawBufferPointer(start: text, count: strlen(text))
                // Times are in hundredths of a second.
                pieces.append(WhisperWords.Piece(Array(bytes), start: Double(data.t0) / 100, end: Double(data.t1) / 100,
                                                 moment: data.t_dtw >= 0 ? Double(data.t_dtw) / 100 : nil))
            }
            words += WhisperWords.words(pieces)
        }
        return words
    }

    private func load(_ model: URL) throws -> OpaquePointer {
        if let loaded, loaded.path == model.path { return loaded.context }
        unload()
        var params = whisper_context_default_params()
        params.use_gpu = true
        // Words timed by the model's attention: the pause before a chapter heading is heard as
        // it is, where the model's own times run a sentence's last word on over it. This needs
        // flash attention off, which costs a fifth more time.
        if let preset = SpeechModels.alignment(ofFile: model.lastPathComponent).flatMap({ Self.presets[$0] }) {
            params.dtw_token_timestamps = true
            params.dtw_aheads_preset = preset
            params.flash_attn = false
        }
        guard let context = whisper_init_from_file_with_params(model.path, params) else {
            throw SpeechFailure.unsupported("The Whisper model “\(MacWhisper.title(of: model.lastPathComponent))” couldn't be loaded: download it again in Settings → AI Models.")
        }
        loaded = (model.path, context)
        // whisper.cpp's Metal part checks, as the program ends, that no model is left in the
        // graphics memory, and stops the program with a crash report if one is. Let go of it
        // first: what is registered with atexit after whisper.cpp's own ends runs before it.
        if !letGoOnExit {
            letGoOnExit = true
            atexit { WhisperRunner.shared.quit() }
        }
        return context
    }

    /// The program is ending: a hearing still running stops, and the model is let go of.
    private func quit() {
        Self.quitting.set()
        queue.sync { unload() }
    }

    /// whisper.cpp's alignment heads for each size of model.
    private static let presets: [String: whisper_alignment_heads_preset] = [
        "tiny": WHISPER_AHEADS_TINY, "tiny.en": WHISPER_AHEADS_TINY_EN, "base": WHISPER_AHEADS_BASE, "base.en": WHISPER_AHEADS_BASE_EN,
        "small": WHISPER_AHEADS_SMALL, "small.en": WHISPER_AHEADS_SMALL_EN, "medium": WHISPER_AHEADS_MEDIUM, "medium.en": WHISPER_AHEADS_MEDIUM_EN,
        "large.v1": WHISPER_AHEADS_LARGE_V1, "large.v2": WHISPER_AHEADS_LARGE_V2, "large.v3": WHISPER_AHEADS_LARGE_V3,
        "large.v3.turbo": WHISPER_AHEADS_LARGE_V3_TURBO,
    ]

    private func unload() {
        release?.cancel()
        release = nil
        if let loaded { whisper_free(loaded.context) }
        loaded = nil
    }

    private func scheduleRelease() {
        let item = DispatchWorkItem { [weak self] in self?.unload() }
        release = item
        queue.asyncAfter(deadline: .now() + 120, execute: item)
    }
}
