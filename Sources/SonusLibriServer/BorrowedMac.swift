import Foundation
import Observation
import Synchronization
import AudiobookCore

/// The Macs that use this server, and the listening one of them lends it. A Mac says hello
/// every so often and is away once it has been silent for a minute. What the server wants
/// heard waits here as jobs; the Mac asks for them, fetches the sound and says what it heard.
package final class BorrowedMac: Sendable {
    /// Whether programs with the token may use the drive. Unset for a token from before there
    /// was anything to choose: that one goes on as it was.
    static let driveKey = "share.drive"
    /// Whether the server listens on a Mac that shares its listening.
    static let listeningKey = "use.listening"
    /// Whether a book waits for a Mac that is away, rather than being listened to here.
    static let waitsKey = "use.listeningWaits"
    /// The listening last lent, kept so that a book can wait for it after a restart.
    private static let lentKey = "use.listeningLent"
    /// How long a Mac can be silent before it counts as away.
    static let silence: TimeInterval = 60
    /// How long a Mac asking for something to hear is kept waiting for it.
    static let patience: TimeInterval = 10

    struct Known {
        var hello: Sharing.Hello
        var seen: Date
    }

    private struct Work {
        var job: Sharing.Job
        var url: URL
        /// When the Mac that took it last said something about it.
        var heardOf: Date?
        var words: [HeardWord] = []
        var upTo: Double?
        var end: Sharing.Report?
    }

    private struct State {
        var macs: [String: Known] = [:]
        var work: [Work] = []
        var books: URL
        /// How many stretches this computer's own recogniser is hearing now.
        var heardHere = 0
        var closed = false
    }

    private let state: Mutex<State>
    private let settings: any SettingsStore
    private let now: @Sendable () -> Date

    init(settings: any SettingsStore, books: URL, now: @escaping @Sendable () -> Date) {
        self.settings = settings
        self.now = now
        state = Mutex(State(books: books))
    }

    var isWanted: Bool { settings.bool(forKey: Self.listeningKey) }
    var waits: Bool { settings.bool(forKey: Self.waitsKey) }

    /// Only a file in this folder, the library's, is worth waiting for a Mac for: a disc just
    /// put in is told apart now or not at all.
    package func waitsFor(folder: URL) { state.withLock { $0.books = folder } }

    /// The program is ending: a Mac waiting for something to hear is answered at once.
    func close() { state.withLock { $0.closed = true } }

    // MARK: The Macs

    /// The Macs heard from since the program started, by name, and whether each is there.
    var macs: [(hello: Sharing.Hello, seen: Date, here: Bool)] {
        let now = now()
        return state.withLock { $0.macs.values.map { ($0.hello, $0.seen, now.timeIntervalSince($0.seen) < Self.silence) } }
            .sorted { ($0.0.name, $0.0.mac) < ($1.0.name, $1.0.mac) }
    }

    /// The name a Mac gave, by its id; "your Mac" for one that hasn't said it.
    func name(of mac: String) -> String { state.withLock { $0.macs[mac]?.hello.name } ?? "your Mac" }

    func said(_ hello: Sharing.Hello) {
        let now = now()
        state.withLock { $0.macs[hello.mac] = Known(hello: hello, seen: now) }
        if let listening = hello.listening, let kept = try? String(decoding: Wire.encode(listening), as: UTF8.self),
           settings.string(forKey: Self.lentKey) != kept {
            settings.set(kept, forKey: Self.lentKey)
        }
    }

    private func stillThere(_ mac: String) {
        let now = now()
        state.withLock { $0.macs[mac]?.seen = now }
    }

    /// The Mac whose listening is used now: one that is there and shares it.
    var lender: Sharing.Hello? { isWanted ? macs.first { $0.here && $0.hello.listening != nil }?.hello : nil }

    /// Whether the only Macs there have stopped sharing: then there is nothing to wait for.
    private var isRefused: Bool { macs.contains { $0.here } && lender == nil }

    // MARK: Listening

    fileprivate func hearingHere<Heard>(_ work: () async throws -> Heard) async rethrows -> Heard {
        state.withLock { $0.heardHere += 1 }
        defer { state.withLock { $0.heardHere -= 1 } }
        return try await work()
    }

    /// What listens now: the Mac while it is there, else `local` (or the Mac still, when books
    /// are to wait for it or nothing here can listen).
    package func recogniser(here local: (any SpeechRecogniser)?) -> (any SpeechRecogniser)? {
        guard isWanted else { return local }
        let local = local.map { HereSpeech(mac: self, local: $0) }
        if let listening = lender?.listening { return BorrowedSpeech(mac: self, listening: listening, local: local) }
        guard waits || local == nil, !isRefused, let kept = settings.string(forKey: Self.lentKey),
              let listening = try? JSONDecoder().decode(Sharing.Listening.self, from: Data(kept.utf8)) else { return local }
        return BorrowedSpeech(mac: self, listening: listening, local: local)
    }

    /// Where a book being listened to is heard, in words; nil when no Mac has a part in it.
    package func whereHeard(here local: (any SpeechRecogniser)?) -> String? {
        guard isWanted else { return nil }
        if lender != nil {
            // A file begun here goes on here; the next one is the Mac's.
            if let local, state.withLock({ $0.heardHere > 0 }) { return "Using \(local.name) here until this file is done" }
            return "Listening on your Mac"
        }
        guard let listening = recogniser(here: local) else { return nil }
        return listening is BorrowedSpeech ? "Waiting for your Mac" : "Your Mac is away, using \(listening.name) here"
    }

    /// Has a Mac hear a file, or a stretch of it; nil when its recogniser fails on the stretch.
    func hear(_ url: URL, name: String, locale: Locale, start: Double?, seconds: Double?, alone: Bool, local: (any SpeechRecogniser)?,
              onHeard: @Sendable (Double) -> Void, onWords: @Sendable ([HeardWord]) -> Void,
              here: () async throws -> [HeardWord]?) async throws -> [HeardWord]? {
        let about = try? FileManager.default.attributesOfItem(atPath: url.path)
        let changed = (about?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let job = Sharing.Job(id: UUID(), file: "\(url.path)|\((about?[.size] as? NSNumber)?.intValue ?? 0)|\(changed)",
                              fileExtension: url.pathExtension, name: name, locale: locale.identifier, start: start, seconds: seconds, alone: alone)
        state.withLock { $0.work.append(Work(job: job, url: url)) }
        defer { state.withLock { $0.work.removeAll { $0.job.id == job.id } } }
        while true {
            try Task.checkCancellation()
            let (words, upTo, end) = state.withLock { state -> ([HeardWord], Double?, Sharing.Report?) in
                guard let i = state.work.firstIndex(where: { $0.job.id == job.id }) else { return ([], nil, nil) }
                defer { (state.work[i].words, state.work[i].upTo) = ([], nil) }
                return (state.work[i].words, state.work[i].upTo, state.work[i].end)
            }
            if !words.isEmpty { onWords(words) }
            if let upTo { onHeard(upTo) }
            switch end?.end {
            case .heard: return end?.words ?? []
            case .missed: return nil
            case .failed:
                // A file the Mac can't read may still be read here.
                if local != nil { return try await here() }
                throw SpeechFailure.unsupported(end?.reason ?? "Your Mac couldn't hear it.")
            case nil: break
            }
            if lender == nil {
                let isABook = state.withLock { url.standardizedFileURL.path.hasPrefix($0.books.standardizedFileURL.path + "/") }
                let comesBack = isWanted && !isRefused
                if local != nil, !waits || !comesBack { return try await here() }
                if !comesBack || !isABook { throw SpeechFailure.unsupported("Your Mac isn't there to listen.") }
            }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    /// Something for a Mac to hear: what waits longest, or what a Mac took and went silent about.
    func next(for mac: String) async -> Sharing.Job? {
        let until = Date().addingTimeInterval(Self.patience)
        while true {
            stillThere(mac)
            let now = now()
            let (job, closed) = state.withLock { state -> (Sharing.Job?, Bool) in
                guard isWanted, let i = state.work.firstIndex(where: {
                    $0.end == nil && ($0.heardOf.map { now.timeIntervalSince($0) >= Self.silence } ?? true)
                }) else { return (nil, state.closed) }
                state.work[i].heardOf = now
                return (state.work[i].job, state.closed)
            }
            if job != nil || closed || !isWanted || Date() >= until { return job }
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return nil }
        }
    }

    func audio(of job: UUID) -> URL? { state.withLock { $0.work.first { $0.job.id == job }?.url } }

    /// Takes a Mac's word about a job; false when nobody waits for it any more.
    func heard(_ report: Sharing.Report) -> Bool {
        stillThere(report.mac)
        let now = now()
        return state.withLock { state in
            guard let i = state.work.firstIndex(where: { $0.job.id == report.job }), state.work[i].end == nil else { return false }
            state.work[i].heardOf = now
            if report.end == nil {
                state.work[i].words += report.words
                if let upTo = report.upTo { state.work[i].upTo = upTo }
            } else {
                state.work[i].end = report
            }
            return true
        }
    }
}

/// This computer's own recogniser while a Mac's is wanted: the same in everything, and it is
/// known when it is at work, so that the page doesn't say the Mac is.
private struct HereSpeech: SpeechRecogniser {
    let mac: BorrowedMac
    let local: any SpeechRecogniser

    var id: String { local.id }
    var name: String { local.name }
    var summary: String { local.summary }
    var version: String { local.version }
    var author: String { local.author }
    var section: SettingsSection { local.section }
    var hears: String { local.hears }
    var listeners: Int { local.listeners }
    func languages() async -> [SpeechLanguage] { await local.languages() }

    func prepare(locale: Locale, name: String, progress: @escaping @Sendable (Double) -> Void) async throws {
        try await local.prepare(locale: locale, name: name, progress: progress)
    }

    func words(in url: URL, name: String, locale: Locale, range: (start: Double, seconds: Double)?,
               onHeard: @escaping @Sendable (Double) -> Void,
               onWords: @escaping @Sendable ([HeardWord]) -> Void) async throws -> [HeardWord] {
        try await mac.hearingHere { try await local.words(in: url, name: name, locale: locale, range: range, onHeard: onHeard, onWords: onWords) }
    }

    func wordsAlone(in url: URL, name: String, locale: Locale, from start: Double, seconds: Double) async throws -> [HeardWord]? {
        try await mac.hearingHere { try await local.wordsAlone(in: url, name: name, locale: locale, from: start, seconds: seconds) }
    }

    func wordsInItsOwnLanguage(in url: URL, name: String, range: (start: Double, seconds: Double)) async throws -> (language: String, words: [HeardWord])? {
        try await mac.hearingHere { try await local.wordsInItsOwnLanguage(in: url, name: name, range: range) }
    }
}

/// A Mac's listening, as the server's own recogniser.
struct BorrowedSpeech: SpeechRecogniser {
    let id = "mac-listening", name = "Your Mac", summary = "Listens on a Mac that shares its speech recognition.", version = "1.0.0", author = "SonusLibri"
    let section = SettingsSection.general
    let mac: BorrowedMac
    let listening: Sharing.Listening
    let local: (any SpeechRecogniser)?

    var hears: String { "mac \(listening.hears)" }
    var listeners: Int { min(max(listening.listeners, 1), 8) }
    func languages() async -> [SpeechLanguage] { listening.languages.map(\.spoken) }

    /// The Mac makes its language ready itself, when it is asked to hear it.
    func prepare(locale: Locale, name: String, progress: @escaping @Sendable (Double) -> Void) async throws {}

    func words(in url: URL, name: String, locale: Locale, range: (start: Double, seconds: Double)?,
               onHeard: @escaping @Sendable (Double) -> Void,
               onWords: @escaping @Sendable ([HeardWord]) -> Void) async throws -> [HeardWord] {
        try await mac.hear(url, name: name, locale: locale, start: range?.start, seconds: range?.seconds, alone: false, local: local,
                           onHeard: onHeard, onWords: onWords) {
            guard let local else { return nil }
            let language = try await own(locale, of: local)
            return try await local.words(in: url, name: name, locale: language, range: range, onHeard: onHeard, onWords: onWords)
        } ?? []
    }

    func wordsAlone(in url: URL, name: String, locale: Locale, from start: Double, seconds: Double) async throws -> [HeardWord]? {
        try await mac.hear(url, name: name, locale: locale, start: start, seconds: seconds, alone: true, local: local,
                           onHeard: { _ in }, onWords: { _ in }) {
            guard let local else { return nil }
            return try await local.wordsAlone(in: url, name: name, locale: try await own(locale, of: local), from: start, seconds: seconds)
        }
    }

    /// The language as this computer's recogniser names it ("fi" for the Mac's "fi_FI"), made ready.
    private func own(_ locale: Locale, of local: any SpeechRecogniser) async throws -> Locale {
        let languages = await local.languages()
        let code = locale.language.languageCode?.identifier
        guard let language = languages.first(where: { $0.id == locale.identifier })
                ?? languages.first(where: { $0.locale.language.languageCode?.identifier == code }) else {
            throw SpeechFailure.unsupported("Your Mac is away, and \(local.name) here doesn't hear this language.")
        }
        try await local.prepare(locale: language.locale, name: language.name) { _ in }
        return language.locale
    }
}

/// The Macs as the pages show them, kept apart so that a page is told when one comes or goes.
@MainActor @Observable
final class MacsShown {
    fileprivate(set) var statuses: [ServiceStatus] = []
    /// Where a book being listened to is heard (`BorrowedMac.whereHeard`).
    fileprivate(set) var whereHeard: String?
}

extension EngineServer {
    /// Looks at which Macs are there now; run every few seconds, and when one says something.
    package func lookAtMacs() {
        var shown: [ServiceStatus] = mac.macs.compactMap { known in
            let lends = known.hello.listening != nil
            // One that only used the server and went home is nobody's concern.
            guard known.here || lends && mac.isWanted else { return nil }
            var status = ServiceStatus(id: "mac-\(known.hello.mac)", name: known.hello.name, standing: known.here ? .up : .away,
                                       words: known.here ? "Connected" : "Not answering",
                                       detail: lends ? "Shares its listening" : mac.isWanted ? "Doesn't share its listening" : "",
                                       lastSeen: known.seen)
            status.answering = known.here
            return status
        }
        if shown.isEmpty, mac.isWanted {
            shown = [ServiceStatus(id: "mac", name: "Your Mac", standing: .away, words: "Not answering",
                                   detail: "Open SonusLibri on the Mac, with its listening shared in Settings → Services")]
        }
        // The time a Mac was last seen moves with every word from it; the pages need it only once it is away.
        func same(_ a: ServiceStatus, _ b: ServiceStatus) -> Bool {
            var a = a
            if a.standing == .up { a.lastSeen = b.lastSeen }
            return a == b
        }
        if shown.count != macs.statuses.count || !zip(macs.statuses, shown).allSatisfy(same) { macs.statuses = shown }
        let heard = mac.whereHeard(here: options.listensHere())
        if heard != macs.whereHeard { macs.whereHeard = heard }
    }
}
