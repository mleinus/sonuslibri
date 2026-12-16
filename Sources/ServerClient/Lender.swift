import Foundation
import Synchronization
import AudiobookCore

/// A Mac that shares its listening with a SonusLibri server: it tells the server it is there,
/// asks for something to hear, fetches the sound, listens with its own recogniser and sends
/// the words back. The server never needs the Mac's address.
package actor Lender {
    private static let folders = "sonuslibri-lending-"

    private let server: RemoteServer
    private let mac: String
    private let name: String
    private let carrier: any RemoteCarrier
    /// How often the server is told how far a file is heard.
    private let reporting: Duration
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(Lender.folders + UUID().uuidString, isDirectory: true)
    /// The files fetched or being fetched, the last asked for last.
    private var files: [(key: String, fetched: Task<URL, any Error>, users: Int)] = []
    /// Files kept for the jobs still to come on them.
    private static let kept = 2

    package init(server: RemoteServer, mac: String, name: String, carrier: any RemoteCarrier = NetworkCarrier(), reporting: Duration = .seconds(2)) {
        self.server = server
        self.mac = mac
        self.name = name
        self.carrier = carrier
        self.reporting = reporting
    }

    /// Says that this Mac is there and what it lends (nil: nothing); the server says what it shares.
    package func hello(lending recogniser: (any SpeechRecogniser)?) async throws -> Sharing.Welcome {
        var listening: Sharing.Listening?
        if let recogniser {
            listening = Sharing.Listening(hears: recogniser.hears, languages: await recogniser.languages().map(Sharing.Language.init), listeners: recogniser.listeners)
        }
        return try await server.tell("hello", Sharing.Hello(mac: mac, name: name, listening: listening), carrier)
    }

    /// Asks for something to hear, waiting a little for it, and hears it. False when there was
    /// nothing. `began` gets the file's name.
    package func hearNext(with recogniser: any SpeechRecogniser, began: @Sendable (String) -> Void = { _ in }) async throws -> Bool {
        let next: Sharing.Next = try await server.tell("next", ["mac": mac], carrier)
        guard let job = next.job else { return false }
        began(job.name)
        let news = Mutex((words: [HeardWord](), upTo: Double?.none))
        let hearing = Task {
            let file = try await self.file(for: job)
            do {
                let heard = try await Self.hear(job, in: file, with: recogniser,
                                                onHeard: { upTo in news.withLock { $0.upTo = upTo } },
                                                onWords: { words in news.withLock { $0.words += words } })
                await self.done(with: job.file)
                return heard
            } catch {
                await self.done(with: job.file)
                throw error
            }
        }
        // Word of how far it is goes out while it listens, and now and then without any, so
        // that the server knows the Mac is still at it (a speech model can take long to fetch).
        let telling = Task {
            var quiet = Date()
            while !Task.isCancelled {
                try await Task.sleep(for: reporting)
                let (words, upTo) = news.withLock { news in
                    defer { news = ([], nil) }
                    return news
                }
                guard !words.isEmpty || upTo != nil || reporting < .seconds(1) || Date().timeIntervalSince(quiet) > 15 else { continue }
                quiet = Date()
                // A report that gets lost costs only a moment of the progress shown.
                let answer: Sharing.Wanted? = try? await server.tell("heard", Sharing.Report(mac: mac, job: job.id, words: words, upTo: upTo), carrier)
                if answer?.wanted == false { return hearing.cancel() }
            }
        }
        let outcome = await withTaskCancellationHandler { await hearing.result } onCancel: { hearing.cancel() }
        telling.cancel()
        _ = await telling.result
        let report: Sharing.Report
        switch outcome {
        case .success(let words?): report = Sharing.Report(mac: mac, job: job.id, words: words, end: .heard)
        case .success(nil): report = Sharing.Report(mac: mac, job: job.id, end: .missed)
        case .failure where hearing.isCancelled: return true
        case .failure(let error): report = Sharing.Report(mac: mac, job: job.id, end: .failed, reason: error.localizedDescription)
        }
        // Minutes of listening aren't thrown away for a server that restarts just then.
        for attempt in 1... {
            do {
                let _: Sharing.Wanted = try await server.tell("heard", report, carrier)
                break
            } catch where attempt < 5 {
                try await Task.sleep(for: .seconds(3))
            }
        }
        return true
    }

    /// Takes away the sound left by a program that was quit while it listened.
    package static func clearLeftovers() {
        let temporary = FileManager.default.temporaryDirectory
        for name in (try? FileManager.default.contentsOfDirectory(atPath: temporary.path)) ?? [] where name.hasPrefix(folders) {
            try? FileManager.default.removeItem(at: temporary.appendingPathComponent(name))
        }
    }

    /// Nothing more is heard for this server: the sound fetched from it goes.
    package func close() {
        files.forEach { $0.fetched.cancel() }
        files = []
        try? FileManager.default.removeItem(at: folder)
    }

    private static func hear(_ job: Sharing.Job, in file: URL, with recogniser: any SpeechRecogniser,
                             onHeard: @escaping @Sendable (Double) -> Void, onWords: @escaping @Sendable ([HeardWord]) -> Void) async throws -> [HeardWord]? {
        let locale = Locale(identifier: job.locale)
        let language = await recogniser.languages().first { $0.id == job.locale }
        try await recogniser.prepare(locale: locale, name: language?.name ?? job.locale) { _ in }
        if job.alone, let start = job.start, let seconds = job.seconds {
            return try await recogniser.wordsAlone(in: file, name: job.name, locale: locale, from: start, seconds: seconds)
        }
        let range = job.start.flatMap { start in job.seconds.map { (start: start, seconds: $0) } }
        return try await recogniser.words(in: file, name: job.name, locale: locale, range: range, onHeard: onHeard, onWords: onWords)
    }

    /// The job's sound, fetched once for all the jobs on the same file.
    private func file(for job: Sharing.Job) async throws -> URL {
        if let i = files.firstIndex(where: { $0.key == job.file }) {
            var known = files.remove(at: i)
            known.users += 1
            files.append(known)
            return try await known.fetched.value
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Only letters and digits of what the server calls it: it is a name on this Mac's disk.
        let ending = job.fileExtension.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(8)
        let url = folder.appendingPathComponent(UUID().uuidString + (ending.isEmpty ? "" : ".\(ending)"))
        let (server, carrier) = (server, carrier)
        let fetching = Task {
            try await server.download("/api/mac/jobs/\(job.id.uuidString)/audio", to: url, carrier)
            return url
        }
        files.append((job.file, fetching, 1))
        do {
            return try await fetching.value
        } catch {
            files.removeAll { $0.key == job.file }
            throw error
        }
    }

    /// A job on a file is done: the files not in use beyond the last few go.
    private func done(with key: String) {
        if let i = files.firstIndex(where: { $0.key == key }) { files[i].users -= 1 }
        while files.count > Self.kept, let i = files.firstIndex(where: { $0.users <= 0 }) {
            let old = files.remove(at: i).fetched
            Task { if let url = try? await old.value { try? FileManager.default.removeItem(at: url) } }
        }
    }
}
