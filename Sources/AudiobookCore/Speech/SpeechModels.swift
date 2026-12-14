import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking // URLSession on Linux and Windows
#endif
import Synchronization

/// A Whisper model that can be fetched into the models folder.
package struct SpeechModel: Codable, Identifiable, Hashable, Sendable {
    /// Its file's name in the folder ("ggml-small.bin").
    package var file: String
    package var name: String
    /// Its size, for showing before it is fetched.
    package var megabytes: Int
    /// What it is good for, in a line.
    package var about: String
    package var url: String
    /// The languages it hears, by code, when they aren't all of Whisper's.
    package var languages: [String]?
    package var id: String { file }

    package init(file: String, name: String, megabytes: Int, about: String, url: String, languages: [String]? = nil) {
        (self.file, self.name, self.megabytes, self.about, self.url, self.languages) = (file, name, megabytes, about, url, languages)
    }
}

/// The "Get a model" list, and fetching from it (Settings → AI Models on the Mac, Services →
/// Whisper on the web page). Nothing is fetched unasked: only when the person picks a model.
package enum SpeechModels {
    /// The languages Whisper's models hear, by their codes, in the order Whisper lists them
    /// (most used first).
    package static let whisperLanguages = """
        en zh de es ru ko fr ja pt tr pl ca nl ar sv it id hi fi vi he uk el ms cs ro da hu ta no th ur hr bg lt la mi ml cy sk te fa \
        lv bn sr az sl kn et mk br eu is hy ne mn bs kk sq sw gl mr pa si km sn yo so af oc ka be tg sd gu am yi lo uz fo ht ps tk nn \
        mt sa lb my bo tl mg as tt haw ln ha ba jw su yue
        """.split(separator: " ").map(String.init)

    /// The languages a model file hears, by code: those its entry lists, else English alone
    /// for a model named ….en (ggml-base.en.bin), else every one Whisper knows.
    package static func languages(ofFile file: String) -> [String] {
        if let listed = known.first(where: { $0.file == file })?.languages { return listed }
        return file.contains(".en") ? ["en"] : whisperLanguages
    }

    /// The model's size as whisper.cpp names it for timing words by its attention (`-dtw` of
    /// whisper-cli: "base", "small.en", "large.v3.turbo"), when its file's name says it; nil
    /// when it doesn't, and words are timed as the model writes them.
    package static func alignment(ofFile file: String) -> String? {
        let name = file.lowercased()
        let english = name.contains(".en")
        for size in ["tiny", "base", "small", "medium"] where name.contains("-\(size)") {
            return english ? size + ".en" : size
        }
        if name.contains("large-v3-turbo") { return "large.v3.turbo" }
        if name.contains("large-v3") { return "large.v3" }
        if name.contains("large-v2") { return "large.v2" }
        if name.contains("large-v1") || name.hasSuffix("-large.bin") { return "large.v1" }
        return nil
    }

    /// The languages books are read in that a recogniser hears, and those it doesn't, as
    /// language codes ("fi", not "fi_FI"), in the order of `books`.
    package static func compare(hears codes: [String], books: [String]) -> (heard: [String], missed: [String]) {
        let heard = Set(codes.map(languageCode))
        var seen = Set<String>(), result: (heard: [String], missed: [String]) = ([], [])
        for code in books.map(languageCode) where !code.isEmpty && seen.insert(code).inserted {
            if heard.contains(code) { result.heard.append(code) } else { result.missed.append(code) }
        }
        return result
    }

    /// A language's name in the computer's language ("Finnish" for "fi"), else in English.
    package static func languageName(_ code: String) -> String {
        Locale.current.localizedString(forLanguageCode: code) ?? Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code
    }

    /// A locale's or code's language alone, in lower case ("fi" of "fi_FI" or "fi-FI").
    package static func languageCode(_ identifier: String) -> String {
        identifier.split(whereSeparator: { $0 == "_" || $0 == "-" || $0 == "@" }).first.map { $0.lowercased() } ?? ""
    }

    /// The models offered: whisper.cpp's own files, from where its makers keep them. Kept as
    /// JSON so the list can be changed without touching code.
    package static let known: [SpeechModel] = (try? JSONDecoder().decode([SpeechModel].self, from: Data(list.utf8))) ?? []

    private static let list = """
        [
          {"file": "ggml-small.bin", "name": "Small", "megabytes": 488,
           "about": "A good start: hears chapter headings well in most languages, at a few times the speed of speech on a plain processor.",
           "url": "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.bin"},
          {"file": "ggml-base.bin", "name": "Base", "megabytes": 148,
           "about": "Fast and light, for a small or old computer. Misses more words, most of all outside English.",
           "url": "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin"},
          {"file": "ggml-large-v3-turbo-q5_0.bin", "name": "Large v3 Turbo (compact)", "megabytes": 574,
           "about": "Hears nearly as well as the largest model at about the size of Small. Best choice for Finnish and other smaller languages.",
           "url": "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin"},
          {"file": "ggml-medium.bin", "name": "Medium", "megabytes": 1534,
           "about": "Hears better than Small and takes about three times as long.",
           "url": "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-medium.bin"},
          {"file": "ggml-large-v3-turbo.bin", "name": "Large v3 Turbo", "megabytes": 1625,
           "about": "The best hearing that is still quick; wants 4 GB of memory to spare, or a graphics card.",
           "url": "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo.bin"}
        ]
        """

    /// How every model file of whisper.cpp begins.
    private static let opening = Data("lmgg".utf8)

    private static let kept = Mutex<[URLSession]>([])

    /// Fetches a model into the folder and returns the file. `progress` goes from 0 to 1. A
    /// fetch that is stopped, fails, or brings something that isn't a model leaves nothing behind.
    @discardableResult
    package static func download(_ model: SpeechModel, into folder: URL, progress: @escaping @Sendable (Double) -> Void,
                                 cancel: CancelFlag?) async throws -> URL {
        let name = model.file
        guard name.hasPrefix("ggml-"), name.hasSuffix(".bin"), !name.contains("/"), !name.contains("\\"), !name.contains("..") else {
            throw WriterError.cannotWrite("“\(name)” isn't a model file's name.")
        }
        guard let url = URL(string: model.url), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            throw WriterError.cannotRead("The model's address can't be used.")
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let part = folder.appendingPathComponent(".\(name).part")
        try? FileManager.default.removeItem(at: part)
        guard FileManager.default.createFile(atPath: part.path, contents: nil), let file = FileHandle(forWritingAtPath: part.path) else {
            throw WriterError.cannotWrite("The model can't be written into \(folder.path).")
        }
        let receiver = Receiver(file: file, progress: progress, cancel: cancel)
        let session = URLSession(configuration: .ephemeral, delegate: receiver, delegateQueue: nil)
        // Linux's Foundation ends the whole program ("_MultiHandle deallocated with non-zero
        // retain count") when a session is let go of right after a large fetch, so a session
        // is told to finish and then kept for as long as the program runs. There is one for
        // each model fetched, which is a handful in a server's life.
        Self.kept.withLock { $0.append(session) }
        defer { session.finishTasksAndInvalidate() }
        let task = session.dataTask(with: url)
        progress(0)
        // A fetch that has stalled hears of nothing, so stopping is looked for from outside it.
        let watching = Task.detached {
            while !Task.isCancelled {
                if cancel?.isSet == true { task.cancel(); return }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        defer { watching.cancel() }
        let outcome: Result<Void, any Error> = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                receiver.whenDone { continuation.resume(returning: $0) }
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
        try? file.close()
        do {
            if cancel?.isSet == true || Task.isCancelled { throw WriterError.canceled }
            try outcome.get()
            let final = folder.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: final)
            try FileManager.default.moveItem(at: part, to: final)
            progress(1)
            return final
        } catch {
            try? FileManager.default.removeItem(at: part)
            throw error
        }
    }

    /// Takes what the server sends, writes it to the file and says how far it is.
    private final class Receiver: NSObject, URLSessionDataDelegate, Sendable {
        private struct State {
            var expected: Int64 = -1
            var received: Int64 = 0
            var start = Data()
            var failure: (any Error)?
            var done: (@Sendable (Result<Void, any Error>) -> Void)?
            var result: Result<Void, any Error>?
        }

        private let file: FileHandle
        private let progress: @Sendable (Double) -> Void
        private let cancel: CancelFlag?
        private let state = Mutex(State())

        init(file: FileHandle, progress: @escaping @Sendable (Double) -> Void, cancel: CancelFlag?) {
            (self.file, self.progress, self.cancel) = (file, progress, cancel)
        }

        func whenDone(_ done: @escaping @Sendable (Result<Void, any Error>) -> Void) {
            let already = state.withLock { state -> Result<Void, any Error>? in
                if state.result == nil { state.done = done }
                return state.result
            }
            if let already { done(already) }
        }

        private func fail(_ error: any Error, _ task: URLSessionTask) {
            state.withLock { if $0.failure == nil { $0.failure = error } }
            task.cancel()
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else {
                state.withLock { $0.failure = WriterError.cannotRead("The model couldn't be fetched (the server answered \(status)).") }
                completionHandler(.cancel)
                return
            }
            state.withLock { $0.expected = response.expectedContentLength }
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            if cancel?.isSet == true { dataTask.cancel(); return }
            let (isModel, fraction) = state.withLock { state -> (Bool, Double) in
                if state.start.count < SpeechModels.opening.count { state.start.append(data.prefix(SpeechModels.opening.count - state.start.count)) }
                state.received += Int64(data.count)
                let known = state.start.count < SpeechModels.opening.count || state.start == SpeechModels.opening
                return (known, state.expected > 0 ? min(0.999, Double(state.received) / Double(state.expected)) : 0)
            }
            // A sign-in page or an error page isn't a model, whatever its address was.
            guard isModel else { fail(WriterError.cannotRead("What came from the model's address isn't a Whisper model."), dataTask); return }
            do { try file.write(contentsOf: data) } catch {
                fail(WriterError.cannotWrite("The model can't be written: \(error.localizedDescription)"), dataTask)
                return
            }
            if fraction > 0 { progress(fraction) }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
            let (result, done) = state.withLock { state -> (Result<Void, any Error>, (@Sendable (Result<Void, any Error>) -> Void)?) in
                let result: Result<Void, any Error>
                if let failure = state.failure {
                    result = .failure(failure)
                } else if let error {
                    result = .failure((error as? URLError)?.code == .cancelled ? WriterError.canceled
                                      : WriterError.cannotRead("The model couldn't be fetched: \(error.localizedDescription)"))
                } else if state.start != SpeechModels.opening || (state.expected > 0 && state.received != state.expected) {
                    result = .failure(WriterError.cannotRead("The model didn't arrive whole. Try again."))
                } else {
                    result = .success(())
                }
                state.result = result
                defer { state.done = nil }
                return (result, state.done)
            }
            done?(result)
        }
    }
}
