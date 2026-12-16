import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking // URLSession on Linux and Windows
#endif
import Synchronization
import AudiobookCore

/// Hears speech through a server that speaks the common transcription interface
/// (`POST /v1/audio/transcriptions`, as faster-whisper-server, Speaches, LocalAI and
/// whisper.cpp's own server do): for people who run one already, perhaps on a machine with a
/// graphics card. The sound of the book is sent to that server.
package struct SpeechServer: LocalSpeech {
    package let id = "speech-server"
    package let name = "Speech Server"
    package let summary = "Hears speech through a transcription server you run (the OpenAI-style /v1/audio/transcriptions)."
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.services
    package let about = """
        Sends the stretches to be heard to a transcription server and reads back the words with their \
        times. Works with servers that speak the common interface (faster-whisper-server, Speaches, \
        LocalAI, whisper.cpp's server). It is used once an address is given; the sound leaves this \
        computer for that server and goes nowhere else.
        """
    package var settings: [PluginSetting] {
        [PluginSetting(key: "address", title: "Server address", help: "Where the server is, as http://host:port.",
                       kind: .text(default: "", prompt: "http://192.168.1.10:8000")),
         PluginSetting(key: "model", title: "Model", help: "The model's name as the server knows it; leave empty for the server's own choice.",
                       kind: .text(default: "", prompt: "whisper-1"))]
    }

    private let givenAddress: String?, givenModel: String?

    package init(address: String? = nil, model: String? = nil) {
        (givenAddress, givenModel) = (address, model)
    }

    /// Where the sound is posted: the address as given when it names the path, else with the
    /// usual path added.
    private var endpoint: URL? {
        var text = (givenAddress ?? stored.string("address")).trimmingCharacters(in: .whitespaces)
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty else { return nil }
        if url.path.hasSuffix("/audio/transcriptions") { return url }
        return URL(string: text + (url.path.hasSuffix("/v1") ? "/audio/transcriptions" : "/v1/audio/transcriptions"))
    }

    package var isReady: Bool { endpoint != nil }

    package func languages() async -> [SpeechLanguage] {
        SpeechPlugins.languages(SpeechModels.whisperLanguages, installed: isReady)
    }

    package func prepare(locale: Locale, name: String, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard isReady else { throw SpeechFailure.unsupported("The speech server has no address yet. Give one in Settings.") }
    }

    /// The server answered, but not with words.
    struct Refused: LocalizedError {
        var status: Int
        var said: String
        var errorDescription: String? {
            "The speech server answered with an error (\(status))" + (said.isEmpty ? "." : ": \(said)")
        }
    }

    private var model: String { (givenModel ?? stored.string("model")).trimmingCharacters(in: .whitespaces) }
    package var hears: String { "\(id) \(model)" }

    package func words(in url: URL, name: String, locale: Locale, range: (start: Double, seconds: Double)?,
                       onHeard: @escaping @Sendable (Double) -> Void,
                       onWords: @escaping @Sendable ([HeardWord]) -> Void) async throws -> [HeardWord] {
        guard let endpoint else { throw SpeechFailure.unsupported("The speech server has no address yet. Give one in Settings.") }
        return try await SpeechSound.with(url, name: name, range: range) { wav, seconds, _ in
            let boundary = "sonuslibri-\(UUID().uuidString)"
            var body = Data()
            func field(_ name: String, _ value: String) {
                body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
            }
            field("model", model.isEmpty ? "whisper-1" : model)
            field("language", SpeechPlugins.code(of: locale))
            field("response_format", "verbose_json")
            field("timestamp_granularities[]", "word")
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8))
            body.append(try Data(contentsOf: wav))
            body.append(Data("\r\n--\(boundary)--\r\n".utf8))
            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"
            request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
            let (data, status) = try await Self.send(request)
            guard status == 200 else {
                let said = String(decoding: data.prefix(300), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                throw Refused(status: status, said: said)
            }
            let words = try SpeechText.words(transcription: data)
            onHeard(seconds)
            onWords(words)
            return words
        }
    }

    package func wordsAlone(in url: URL, name: String, locale: Locale, from start: Double, seconds: Double) async throws -> [HeardWord]? {
        do {
            return try await words(in: url, name: name, locale: locale, range: (start, seconds), onHeard: { _ in }, onWords: { _ in })
                .map { HeardWord($0.text, start: $0.start + start, end: $0.end + start) }
        } catch is Refused {
            return nil
        }
    }

    // Hearing a long stretch takes a server a while: it is given an hour before this gives up.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3600
        config.timeoutIntervalForResource = 3600
        return URLSession(configuration: config)
    }()

    private static func send(_ request: URLRequest) async throws -> (Data, Int) {
        let running = Mutex<URLSessionDataTask?>(nil)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<(Data, Int), any Error>) in
                let task = session.dataTask(with: request) { data, response, error in
                    if let error {
                        continuation.resume(throwing: (error as? URLError)?.code == .cancelled ? WriterError.canceled : error)
                    } else {
                        continuation.resume(returning: (data ?? Data(), (response as? HTTPURLResponse)?.statusCode ?? 0))
                    }
                }
                running.withLock { $0 = task }
                task.resume()
                if Task.isCancelled { task.cancel() }
            }
        } onCancel: {
            running.withLock { $0 }?.cancel()
        }
    }
}
