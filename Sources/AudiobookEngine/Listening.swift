import Foundation
import Synchronization
import AudiobookCore

/// Listens to a book through the speech recogniser that is on (a `SpeechRecogniser` plugin:
/// Apple's on the Mac, a model the person supplies elsewhere) and finds where its chapters
/// begin (ChapterSpotter). With no recogniser on, listening isn't offered (`isOffered`).
nonisolated package enum ChapterListener {
    /// A language the recogniser can listen to.
    package typealias Language = SpeechLanguage
    package typealias Failure = SpeechFailure

    // MARK: The recogniser in use

    private static let provider = Mutex<(@Sendable () -> (any SpeechRecogniser)?)?>(nil)

    /// One recogniser for the work inside `with(recogniser:)`, in place of the program's.
    private enum Choice: Sendable {
        case none
        case this(any SpeechRecogniser)
    }
    @TaskLocal private static var choice: Choice?

    /// Tells the listener where to find the recogniser that is on (asked each time, so
    /// switching a plugin on or off takes effect at once). Called once when the program starts.
    package static func install(recogniser: @escaping @Sendable () -> (any SpeechRecogniser)?) {
        provider.withLock { $0 = recogniser }
    }

    /// The recogniser that is on; nil when none is.
    package static var recogniser: (any SpeechRecogniser)? {
        switch choice {
        case .none?: return nil
        case .this(let chosen)?: return chosen
        case nil: return provider.withLock { $0 }?()
        }
    }

    /// Whether anything that listens can be offered: a recogniser is on.
    package static var isOffered: Bool { recogniser != nil }

    /// Runs `work` with this recogniser (or with none) in place of the program's.
    package static func with<T>(recogniser: (any SpeechRecogniser)?, isolation: isolated (any Actor)? = #isolation,
                                _ work: () async throws -> T) async rethrows -> T {
        try await $choice.withValue(recogniser.map(Choice.this) ?? Choice.none, operation: work, isolation: isolation)
    }

    private static func theRecogniser() throws -> any SpeechRecogniser {
        guard let recogniser else { throw SpeechFailure.noRecogniser }
        return recogniser
    }

    /// One piece of the book: a file, or the part of one a chapter uses, and where it sits in the book.
    package struct Piece: Sendable {
        package var url: URL
        package var name: String
        package var startInFile: Double
        package var duration: Double
        package var bookStart: Double

        package init(url: URL, name: String, startInFile: Double, duration: Double, bookStart: Double) {
            self.url = url
            self.name = name
            self.startInFile = startInFile
            self.duration = duration
            self.bookStart = bookStart
        }
    }

    package struct Progress: Sendable, Equatable {
        package var fraction: Double
        package var message: String

        package init(fraction: Double, message: String) {
            self.fraction = fraction
            self.message = message
        }
    }

    /// How much of each file "the start of each file" hears.
    static let startSeconds = 60.0

    /// Every language the recogniser knows; none without a recogniser.
    package static func languages() async -> [Language] {
        await recogniser?.languages() ?? []
    }

    /// The language to offer first: the book's (or else the Mac's) language, spoken in the Mac's
    /// region when it can be, else where it is most spoken (English of the United States,
    /// Portuguese of Brazil).
    package static func preferred(in languages: [Language], bookLanguage: String?) -> Language? {
        let region = Locale.current.region?.identifier
        func best(_ code: String?) -> Language? {
            guard let code, !code.isEmpty else { return nil }
            let short = BookLanguage.code(from: code) ?? code
            let matching = languages.filter { $0.locale.language.languageCode?.identifier == short }
            let likely = Locale.Language(identifier: Locale.Language(identifier: short).maximalIdentifier).region?.identifier
            return matching.first { $0.locale.region?.identifier == region }
                ?? matching.first { $0.locale.region?.identifier == likely }
                ?? matching.first { $0.installed } ?? matching.first
        }
        return best(bookLanguage) ?? best(Locale.current.language.languageCode?.identifier) ?? best("en") ?? languages.first
    }

    /// The languages whose speech model is on this Mac, one per language (English once, in the
    /// Mac's region when it can be).
    static func installedLanguages(in languages: [Language]) -> [Language] {
        let installed = languages.filter(\.installed)
        return codes(of: installed).compactMap { preferred(in: installed, bookLanguage: $0) }
    }

    /// The languages' codes, each once, in the order given ("en" for English of every region).
    package static func codes(of languages: [Language]) -> [String] {
        var codes: [String] = []
        for code in languages.compactMap({ $0.locale.language.languageCode?.identifier }) where !codes.contains(code) { codes.append(code) }
        return codes
    }

    /// How well words heard in a language fit it, for telling a file's language from its sound.
    package struct LanguageFit {
        /// How sure the system's language recogniser is that the words are that language (0…1).
        package var sure: Double
        /// `sure` times the number of words: the language heard best has the highest.
        package var score: Double
        /// Enough words, and sure enough, to be the language at all.
        package var counts: Bool
        package init(sure: Double, score: Double, counts: Bool) {
            self.sure = sure
            self.score = score
            self.counts = counts
        }
    }

    /// The fewest words, and how sure the recogniser must be, for words to tell the language.
    static let fewestWords = 15, leastSure = 0.7

    package static func fit(_ words: [HeardWord], to language: Language) -> LanguageFit {
        guard let code = language.locale.language.languageCode?.identifier else { return LanguageFit(sure: 0, score: 0, counts: false) }
        let sure = Platform.textLanguage.confidence(that: words.map(\.text).joined(separator: " "), is: code)
        // Speech it can't follow comes back partly as bare commas: those aren't words.
        let said = words.filter { $0.text.contains(where: \.isLetter) }.count
        return LanguageFit(sure: sure, score: Double(said) * sure, counts: said >= fewestWords && sure >= leastSure)
    }

    /// Where in a file a stretch is heard to tell its language: a minute in, past the opening
    /// music, then further in twice, should that be silence, a jingle, or a stretch the
    /// recogniser fails on. A short file has one.
    package static func guessStarts(duration: Double) -> [Double] {
        var starts: [Double] = []
        for start in [60.0, duration * 0.4, duration * 0.7] {
            let clipped = max(0, min(start, duration - guessSeconds))
            if !starts.contains(where: { abs($0 - clipped) < guessSeconds }) { starts.append(clipped) }
        }
        return starts
    }

    /// The language one stretch tells, from how its words fit each language tried (nil for a
    /// language the stretch couldn't be heard in): the best of those that count. A stretch
    /// one language couldn't be heard in tells nothing, since that may be the book's language.
    package static func told(by fits: [(Language, LanguageFit?)]) -> Language? {
        guard !fits.contains(where: { $0.1 == nil }) else { return nil }
        return fits.filter { $0.1?.counts == true }.max { ($0.1?.score ?? 0) < ($1.1?.score ?? 0) }?.0
    }

    /// The language a file is read in, told from its sound: a short stretch is heard in each
    /// language whose speech model is ready, and the one whose words the platform's language
    /// recogniser takes for that language wins. (The transcriber must be told the language; heard
    /// in the wrong one it gives words that are no language.) A recogniser that tells the
    /// language itself hears the stretch once, and its words must still be that language's.
    /// Nil when none fits: the book is in a language without a model here, or the stretch had
    /// no speech.
    package static func guessLanguage(of url: URL, name: String, duration: Double,
                                      report: (@Sendable (Double, Language, [HeardWord]?, LanguageFit?) -> Void)? = nil) async -> Language? {
        let candidates = installedLanguages(in: await languages())
        guard !candidates.isEmpty else { return nil }
        var itTells = candidates.count > 1
        for start in guessStarts(duration: duration) {
            var fits: [(Language, LanguageFit?)]?
            if itTells {
                fits = await fitsInItsOwnLanguage(url, name: name, start: start, duration: duration, among: candidates, report: report)
                itTells = fits != nil
            }
            if fits == nil { fits = await fitsInEach(candidates, url, name: name, start: start, duration: duration, report: report) }
            if let told = told(by: fits ?? []) { return told }
        }
        return nil
    }

    /// The stretches a stretch at `start` is heard in: it, and should the recogniser fail
    /// outright on it, the one after it, once.
    private static func tries(_ start: Double, duration: Double) -> [Double] {
        [start, start + guessSeconds].filter { $0 + guessSeconds <= max(duration, guessSeconds) }
    }

    /// How a stretch's words fit each language, heard in each in turn (nil for a language the
    /// recogniser failed on).
    private static func fitsInEach(_ candidates: [Language], _ url: URL, name: String, start: Double, duration: Double,
                                   report: (@Sendable (Double, Language, [HeardWord]?, LanguageFit?) -> Void)?) async -> [(Language, LanguageFit?)] {
        var fits: [(Language, LanguageFit?)] = []
        for language in candidates {
            var fit: LanguageFit?
            var words: [HeardWord]?
            for from in tries(start, duration: duration) where words == nil {
                do { words = try await transcribe(url, name: name, locale: language.locale, range: (from, guessSeconds), onHeard: { _ in }) } catch {
                    Log.note("Telling the language of \(name) as \(language.id) at \(Int(from.rounded())) s: \(String(describing: error))")
                }
            }
            if let words { fit = self.fit(words, to: language) }
            report?(start, language, words, fit)
            fits.append((language, fit))
        }
        return fits
    }

    /// How a stretch's words fit the language the recogniser heard them in by itself: one
    /// hearing. Empty when it heard a language there's no model for here, or failed; nil when
    /// the recogniser can't tell languages apart by itself.
    private static func fitsInItsOwnLanguage(_ url: URL, name: String, start: Double, duration: Double, among candidates: [Language],
                                             report: (@Sendable (Double, Language, [HeardWord]?, LanguageFit?) -> Void)?) async -> [(Language, LanguageFit?)]? {
        guard let recogniser else { return nil }
        for from in tries(start, duration: duration) {
            do {
                guard let heard = try await recogniser.wordsInItsOwnLanguage(in: url, name: name, range: (from, guessSeconds)) else { return nil }
                let code = Locale(identifier: heard.language).language.languageCode?.identifier
                guard let language = candidates.first(where: { $0.locale.language.languageCode?.identifier == code }) else { return [] }
                let fit = self.fit(heard.words, to: language)
                report?(start, language, heard.words, fit)
                return [(language, fit)]
            } catch {
                Log.note("Telling the language of \(name) at \(Int(from.rounded())) s: \(String(describing: error))")
            }
        }
        return []
    }

    /// What a recording says at its start, heard before anything else is known of it (a disc
    /// the lookup services don't know): the title, author and reader said before the book
    /// begins, in the language its words are heard to be in. Nil when it names no title or
    /// reader (an author alone may be a story's first words taken for a name: "Hän sanoi…"),
    /// no language fits, or nothing listens.
    /// With it, the number of the disc, when it says one.
    package static func startOfUnknown(_ url: URL, name: String) async -> (opening: HeardOpening?, disc: Int?)? {
        guard let start = await wordsOfUnknown(url, name: name, seconds: startSeconds) else { return nil }
        return (named(heard(start.words, language: start.language).opening),
                SpokenDisc.number(in: start.words.filter { $0.start < SpokenDisc.seconds }, language: start.language.locale.identifier, count: nil))
    }

    /// The words at the start of a disc of a book in `bookLanguage`: heard in that language when
    /// there is a model for it, else in the one they are heard to be in.
    package static func startOfDisc(_ url: URL, name: String, bookLanguage: String?) async -> (words: [HeardWord], language: Language)? {
        let installed = installedLanguages(in: await languages())
        if let code = BookLanguage.code(from: bookLanguage),
           let language = installed.first(where: { $0.locale.language.languageCode?.identifier == code }),
           let words = try? await transcribe(url, name: name, locale: language.locale, range: (0, SpokenDisc.seconds), onHeard: { _ in }) {
            return (words, language)
        }
        return await wordsOfUnknown(url, name: name, seconds: SpokenDisc.seconds)
    }

    /// The words of a recording's first `seconds`, and the language they are heard to be in.
    private static func wordsOfUnknown(_ url: URL, name: String, seconds: Double) async -> (words: [HeardWord], language: Language)? {
        let candidates = installedLanguages(in: await languages())
        guard !candidates.isEmpty else { return nil }
        let range = (start: 0.0, seconds: seconds)
        // A recogniser that tells the language itself hears it once.
        if candidates.count > 1, let recogniser,
           let own = try? await recogniser.wordsInItsOwnLanguage(in: url, name: name, range: range) {
            let code = Locale(identifier: own.language).language.languageCode?.identifier
            return candidates.first { $0.locale.language.languageCode?.identifier == code }.map { (own.words, $0) }
        }
        // Else it is heard in each language, and the words that read as theirs are kept.
        var fits: [(Language, LanguageFit?)] = []
        var said: [String: [HeardWord]] = [:]
        for language in candidates {
            var words: [HeardWord]?
            do { words = try await transcribe(url, name: name, locale: language.locale, range: range, onHeard: { _ in }) } catch {
                Log.note("Hearing the start of \(name) as \(language.id): \(String(describing: error))")
            }
            said[language.id] = words
            fits.append((language, words.map { fit($0, to: language) }))
        }
        guard let language = told(by: fits), let words = said[language.id] else { return nil }
        return (words, language)
    }

    private static func named(_ opening: HeardOpening?) -> HeardOpening? {
        guard let opening, opening.title != nil || !opening.narrators.isEmpty else { return nil }
        return opening
    }

    /// How much of a file is heard to tell its language.
    static let guessSeconds = 25.0

    /// The headings found so far while listening; a later report has a higher serial and
    /// replaces an earlier one.
    package struct Found: Sendable {
        var serial: Int
        package var chapters: [HeardChapter]
    }

    /// With `afterPauses`, a file heard whole is heard only at its start and after its long
    /// pauses (`ListeningPlan`).
    /// Hears the book (all of it, or the first minute of each piece) and returns the chapter
    /// headings found in it, with `known`: headings heard earlier in files not given in
    /// `pieces` (while ripping), placed in the book. `found` gets the headings found so far each
    /// time one is added, the known ones at once.
    package static func findChapters(in pieces: [Piece], language: Language, onlyStarts: Bool, afterPauses: Bool = false,
                             known: [HeardChapter] = [],
                             progress: @escaping @Sendable (Progress) -> Void,
                             found: @escaping @Sendable (Found) -> Void = { _ in }) async throws -> [HeardChapter] {
        let live = LiveHearing(language: language.locale.identifier, report: found)
        live.include(known)
        if !pieces.isEmpty { try await installModel(for: language, progress: progress) }
        if onlyStarts {
            for (i, piece) in pieces.enumerated() {
                try Task.checkCancellation()
                progress(Progress(fraction: Double(i) / Double(max(pieces.count, 1)),
                                  message: "Analysing the start of “\(piece.name)” (\(i + 1) of \(pieces.count))…"))
                let seconds = min(piece.duration, startSeconds)
                var heard = piece
                heard.duration = seconds
                live.listen(to: [heard], heardFrom: piece.startInFile)
                _ = try await transcribe(piece.url, name: piece.name, locale: language.locale, range: (piece.startInFile, seconds),
                                         onHeard: { _ in }, onWords: { live.hear($0) })
            }
        } else {
            // Each file is heard once, even when several chapters use parts of it.
            var files: [URL] = []
            var lengths: [URL: Double] = [:]
            for piece in pieces {
                if lengths[piece.url] == nil { files.append(piece.url) }
                lengths[piece.url] = max(lengths[piece.url] ?? 0, piece.startInFile + piece.duration)
            }
            let total = max(files.reduce(0) { $0 + (lengths[$1] ?? 0) }, 1)
            let fileCount = files.count
            var done = 0.0
            for (i, url) in files.enumerated() {
                try Task.checkCancellation()
                let length = lengths[url] ?? 0
                let name = pieces.first { $0.url == url }?.name ?? url.lastPathComponent
                let before = done
                let report: @Sendable (Double) -> Void = { heard in
                    let at = before + min(max(heard, 0), length)
                    progress(Progress(fraction: at / total,
                                      message: "Analysing “\(name)” (\(i + 1) of \(fileCount)) · \(Format.clock(at)) of \(Format.clock(total))"))
                }
                report(0)
                live.listen(to: pieces.filter { $0.url == url }, heardFrom: 0)
                if afterPauses {
                    _ = try await transcribeAfterPauses(url, name: name, locale: language.locale, onHeard: report, onWords: { live.hear($0) })
                } else {
                    _ = try await transcribe(url, name: name, locale: language.locale, range: nil, onHeard: report, onWords: { live.hear($0) })
                }
                done += length
            }
        }
        return live.finish()
    }

    /// The headings heard in one whole file, in seconds from its start, before they are checked
    /// against the rest of the book (`ChapterSpotter.tidied`): what is kept for a track heard
    /// while its disc is ripped (`AudioFile.heard`).
    /// `onHeard` says how many seconds of the file are heard so far, and `onCandidates` the
    /// headings found in it so far, for showing progress.
    package static func headings(in url: URL, name: String, language: Language,
                         onHeard: @escaping @Sendable (Double) -> Void = { _ in },
                         onCandidates: @escaping @Sendable ([HeardChapter]) -> Void = { _ in }) async throws -> [HeardChapter] {
        try await heard(in: url, name: name, language: language, detectOpening: false, onHeard: onHeard, onCandidates: onCandidates).headings
    }

    /// One whole file heard: its headings, and the title, author and reader said before the
    /// first of them, when they are (they are always said before the book begins).
    /// With `afterPauses`, only the file's first `start` seconds and a while after each long
    /// pause are heard (`ListeningPlan`); `start` is longer for the file an opening is said in.
    package static func heard(in url: URL, name: String, language: Language, detectOpening: Bool = true,
                      afterPauses: Bool = false, start: Double = ListeningPlan.fileStart,
                      onHeard: @escaping @Sendable (Double) -> Void = { _ in },
                      onCandidates: @escaping @Sendable ([HeardChapter]) -> Void = { _ in }) async throws -> HeardInFile {
        try await installModel(for: language) { _ in }
        let live = LiveCandidates(language: language.locale.identifier)
        let words = afterPauses
            ? try await transcribeAfterPauses(url, name: name, locale: language.locale, start: start, onHeard: onHeard,
                                              onWords: { onCandidates(live.add($0)) })
            : try await transcribe(url, name: name, locale: language.locale, range: nil, onHeard: onHeard,
                                   onWords: { onCandidates(live.add($0)) })
        return heard(words, language: language, detectOpening: detectOpening)
    }

    /// The start of a book's first file (`startSeconds`) heard for its opening alone: the title,
    /// author and reader said before the book begins, when they are. Its headings aren't looked
    /// for (`openingOnly`): the file is analysed in full when its turn comes.
    package static func opening(in url: URL, name: String, language: Language,
                                onHeard: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> HeardInFile {
        try await installModel(for: language) { _ in }
        let words = try await transcribe(url, name: name, locale: language.locale, range: (0, startSeconds), onHeard: onHeard)
        // A heading in the first minute is found again, with the rest, by the full analysis.
        var found = heard(words, language: language)
        found.headings = []
        found.openingOnly = true
        return found
    }

    /// What a file's words give: its headings, and the announcement said before the first
    /// (not looked for when `detectOpening` is off: Settings → Book Info).
    package static func heard(_ words: [HeardWord], language: Language, detectOpening: Bool = true) -> HeardInFile {
        var spotter = LiveChapterSpotter(language: language.locale.identifier)
        spotter.begin(at: 0)
        spotter.add(words)
        spotter.end()
        let headings = spotter.candidates
        let opening = detectOpening ? OpeningSpotter.opening(in: words, before: headings.first?.start, language: language.locale.identifier) : nil
        var heard = HeardInFile(language: language.id, headings: headings, opening: opening)
        heard.titles = true
        heard.version = HeardInFile.currentVersion
        return heard
    }

    /// The headings found in one file's words as they come in.
    private final class LiveCandidates: @unchecked Sendable {
        private let lock = NSLock()
        private var spotter: LiveChapterSpotter

        init(language: String) {
            spotter = LiveChapterSpotter(language: language)
            spotter.begin(at: 0)
        }

        func add(_ words: [HeardWord]) -> [HeardChapter] {
            lock.lock()
            defer { lock.unlock() }
            spotter.add(words)
            return spotter.candidates
        }
    }

    /// Takes the words of one file as they are heard to the book's stretches that use it, and
    /// finds the headings in them as it goes.
    private final class LiveHearing: @unchecked Sendable {
        private let lock = NSLock()
        private var spotter: LiveChapterSpotter
        private let report: @Sendable (Found) -> Void
        private var pieces: [Piece] = []
        private var heardFrom = 0.0
        private var current: Int?
        private var reported: [HeardChapter] = []
        private var serial = 0

        init(language: String, report: @escaping @Sendable (Found) -> Void) {
            spotter = LiveChapterSpotter(language: language)
            self.report = report
        }

        /// Headings heard earlier, placed in the book, reported at once.
        func include(_ earlier: [HeardChapter]) {
            lock.lock()
            spotter.include(earlier)
            let news = takeNews()
            lock.unlock()
            if let news { report(news) }
        }

        /// The pieces the next file's words belong to, and where in the file hearing starts.
        func listen(to pieces: [Piece], heardFrom: Double) {
            lock.lock()
            self.pieces = pieces.sorted { $0.startInFile < $1.startInFile }
            self.heardFrom = heardFrom
            current = nil
            lock.unlock()
        }

        func hear(_ words: [HeardWord]) {
            lock.lock()
            for word in words {
                let inFile = heardFrom + word.start
                // Words come in order, so the piece holding this one is the current one or a later one.
                var p = current ?? 0
                while p < pieces.count, inFile >= pieces[p].startInFile + pieces[p].duration { p += 1 }
                guard p < pieces.count, inFile >= pieces[p].startInFile - 0.05 else { continue }
                if p != current {
                    spotter.begin(at: pieces[p].bookStart)
                    current = p
                }
                let shift = pieces[p].bookStart - pieces[p].startInFile + heardFrom
                spotter.add([HeardWord(word.text, start: word.start + shift, end: word.end + shift)])
            }
            let news = takeNews()
            lock.unlock()
            if let news { report(news) }
        }

        func finish() -> [HeardChapter] {
            lock.lock()
            spotter.end()
            let news = takeNews()
            let found = spotter.found
            lock.unlock()
            if let news { report(news) }
            return found
        }

        private func takeNews() -> Found? {
            guard spotter.found != reported else { return nil }
            reported = spotter.found
            serial += 1
            return Found(serial: serial, chapters: reported)
        }
    }

    /// Asks the recogniser to make the language ready (on the Mac, macOS downloads its speech
    /// model when it isn't there yet).
    private static func installModel(for language: Language, progress: @escaping @Sendable (Progress) -> Void) async throws {
        try await theRecogniser().prepare(locale: language.locale, name: language.name) { fraction in
            progress(Progress(fraction: fraction, message: "Downloading the speech model for \(language.name)…"))
        }
    }

    /// The words in a file (or in `range`: start and length in seconds), timed from the start
    /// of what was heard. `onHeard` gets how far into it the recogniser has got.
    package static func transcribe(_ url: URL, name: String, locale: Locale, range: (start: Double, seconds: Double)?,
                           onHeard: @escaping @Sendable (Double) -> Void,
                           onWords: @escaping @Sendable ([HeardWord]) -> Void = { _ in }) async throws -> [HeardWord] {
        try await theRecogniser().words(in: url, name: name, locale: locale, range: range, onHeard: onHeard, onWords: onWords)
    }

    /// The words of a whole file's stretches worth hearing for chapter headings (`ListeningPlan`:
    /// its first `start` seconds and a while after each long pause), timed from the file's
    /// start and given in order. All of the file is heard when that is most of it, or when its
    /// pauses can't be measured.
    package static func transcribeAfterPauses(_ url: URL, name: String, locale: Locale, start: Double = ListeningPlan.fileStart,
                                              onHeard: @escaping @Sendable (Double) -> Void,
                                              onWords: @escaping @Sendable ([HeardWord]) -> Void = { _ in }) async throws -> [HeardWord] {
        let length = (try? await Platform.audio.duration(of: url)) ?? 0
        let levels = (try? await AudioLevels.levels(of: url, cancel: nil)) ?? []
        try Task.checkCancellation()
        let plan = levels.isEmpty ? [] : ListeningPlan.stretches(pauses: PauseFinder.pauses(levels: levels, offset: 0), length: length, start: start)
        guard !plan.isEmpty, !ListeningPlan.isWhole(plan, length: length) else {
            return try await transcribe(url, name: name, locale: locale, range: nil, onHeard: onHeard, onWords: onWords)
        }
        let recogniser = try theRecogniser()
        return try await hear(plan, of: url, name: name, recogniser: recogniser, locale: locale, onHeard: onHeard, onWords: onWords)
    }

    /// Hears a file's stretches, as many at a time as the recogniser is good for, and gives
    /// their words in the file's order. Each is heard as a stretch heard again is
    /// (`MissedSpeech`): in shorter pieces when the recogniser fails on it or passes over part of it.
    private static func hear(_ plan: [ListeningPlan.Stretch], of url: URL, name: String,
                             recogniser: any SpeechRecogniser, locale: Locale,
                             onHeard: @escaping @Sendable (Double) -> Void,
                             onWords: @escaping @Sendable ([HeardWord]) -> Void) async throws -> [HeardWord] {
        let listeners = max(1, recogniser.listeners)
        return try await withThrowingTaskGroup(of: (Int, [HeardWord]).self) { group in
            var all: [HeardWord] = []
            var done: [Int: [HeardWord]] = [:]
            var started = 0, given = 0
            while given < plan.count {
                while started < plan.count, started - given < listeners {
                    let index = started, stretch = plan[index]
                    started += 1
                    group.addTask {
                        let words = try await MissedSpeech.hearAgain(from: stretch.start, seconds: stretch.seconds) { start, seconds in
                            try await recogniser.wordsAlone(in: url, name: name, locale: locale, from: start, seconds: seconds)
                        }
                        return (index, words)
                    }
                }
                guard let (index, words) = try await group.next() else { break }
                done[index] = words
                while let words = done.removeValue(forKey: given) {
                    all += words
                    onWords(words)
                    onHeard(plan[given].end)
                    given += 1
                }
            }
            return all
        }
    }
}
