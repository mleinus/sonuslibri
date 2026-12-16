import Foundation

// The kinds of plugin: each is one hook where the app asks plugins for something. A plugin
// conforms to the kinds it offers. docs/plugins/ has a page and an example for each.

// MARK: CDs

/// Reads audio CDs: which discs are in, each disc's table of contents, and each track as a file
/// of the disc's own samples. The app uses the reader chosen in Settings → CDs (the first that is
/// on, when there is no choice). Built in: the macOS reader, and the careful reader.
package protocol DiscReader: AudiobookPlugin {
    /// The audio CDs in the drives now.
    func audioDiscs() -> [AudioCD]
    /// The disc's table of contents, when it can be read without reading the audio.
    func tableOfContents(of disc: AudioCD) -> DiscTOC?
    /// Reads one track into a file in `folder` (a folder of the app's for this disc, removed
    /// once the disc is imported and checked) and returns it: 44.1 kHz 16-bit stereo, the
    /// samples as the drive gives them (no offset correction), as AIFF or WAV. The audio
    /// engine encodes from it and the rip checks read it, so the disc is read only once.
    /// Reports progress (0…1) and stops with `WriterError.canceled` when `cancel` is set.
    func readTrack(_ track: CDTrack, of disc: AudioCD, into folder: URL, cancel: CancelFlag?,
                   progress: @escaping @Sendable (Double) -> Void) async throws -> URL
    /// The drive the disc is in ("HL-DT-ST BD-RE EF56GH78"), for drive-specific settings such
    /// as the read offset; nil when unknown.
    func driveName(of disc: AudioCD) -> String?
    func eject(_ disc: AudioCD) throws
    /// The optical drives connected, by name ("HL-DT-ST BD-RE EF56GH78"), with or without a
    /// disc in them; empty when the reader can't tell.
    func connectedDrives() -> [String]
    /// Calls `changed`, on the main thread, each time a disc goes in or comes out, for as
    /// long as the returned object is kept (nil: it watches for as long as the program runs,
    /// or not at all). A reader that can't watch never calls.
    func watchDiscs(_ changed: @escaping @Sendable (DiscChange) -> Void) -> AnyObject?
    /// It reads each track carefully (twice, compared): a track it read that the rip checks
    /// doubt isn't helped by reading it carefully again, only by a clean disc.
    var readsCarefully: Bool { get }
    /// A careful reader that reads tracks again for a reader that doesn't read carefully: a
    /// track that reader can't read, or that the rip checks doubt, while the disc is still in.
    var rereadsDoubtedTracks: Bool { get }
    /// The first `seconds` of a track as a sound file, to hear what a disc says at its start
    /// before it is ripped: the track's own file where the system shows a disc as files (a
    /// Mac), else read once into `folder`. Nil when the reader can't.
    func start(of track: CDTrack, of disc: AudioCD, seconds: Double, into folder: URL) async throws -> URL?
}

extension DiscReader {
    package func start(of track: CDTrack, of disc: AudioCD, seconds: Double, into folder: URL) async throws -> URL? {
        track.url.isFileURL && FileManager.default.fileExists(atPath: track.url.path) ? track.url : nil
    }
    package func driveName(of disc: AudioCD) -> String? { nil }
    package func connectedDrives() -> [String] { [] }
    package func watchDiscs(_ changed: @escaping @Sendable (DiscChange) -> Void) -> AnyObject? { nil }
    package var readsCarefully: Bool { false }
    package var rereadsDoubtedTracks: Bool { false }
}

/// A disc going into a drive or coming out of one, with its address when the system says.
package enum DiscChange: Sendable {
    case appeared(URL?)
    case gone(URL?)
}

/// One ripped disc, for checking: its table of contents, the drive, and each track as read
/// from the disc and as imported.
package struct RippedDisc: Sendable {
    package struct Track: Sendable {
        package var number: Int
        /// The track as read from the disc (`DiscReader.readTrack`): the exact samples.
        package var source: URL
        /// The imported file (AAC or Apple Lossless), when the track became a file of its own;
        /// nil when the disc was imported as one file.
        package var file: URL?
        /// The imported file's length in seconds (0 without a file of its own).
        package var duration: Double

        package init(number: Int, source: URL, file: URL? = nil, duration: Double = 0) {
            self.number = number
            self.source = source
            self.file = file
            self.duration = duration
        }
    }

    package var toc: DiscTOC?
    /// The drive it was read in (`DiscReader.driveName`).
    package var drive: String?
    /// The tracks read, in disc order; tracks left out of the import are missing.
    package var tracks: [Track]
    /// The samples are already corrected for the drive's read offset: an earlier rip brought
    /// in from files (#18), which its ripper corrected as it read.
    package var corrected: Bool
    /// A folder of the app's where a checker may write repaired copies of tracks (`RipReport.
    /// repaired`); nil when tracks mustn't be repaired (they are someone's own files).
    package var repairFolder: URL?
    /// The tracks read carefully (`DiscReader.readsCarefully`): a doubt about one of them asks
    /// for a clean disc, not for the careful reader.
    package var carefullyRead: Set<Int>

    package init(toc: DiscTOC?, drive: String? = nil, tracks: [Track], corrected: Bool = false, repairFolder: URL? = nil,
                 carefullyRead: Set<Int> = []) {
        self.toc = toc
        self.drive = drive
        self.tracks = tracks
        self.corrected = corrected
        self.repairFolder = repairFolder
        self.carefullyRead = carefullyRead
    }
}

/// A problem a rip check found, shown to the person after the disc is imported.
package struct RipProblem: Sendable, Hashable {
    package var track: Int?
    package var message: String
    /// Sound is missing (a track cut short, spots that never read the same), not only in doubt:
    /// the disc's light turns red (`DiscCheck`).
    package var severe: Bool
    /// What was found, in a few words beside the track in the disc's report ("0:02 shorter
    /// than on the disc"); nil when the message says it best.
    package var short: String?
    /// The database of other people's rips the track doesn't match (`RipChecker.service`), set
    /// as the disc is checked; nil for what the disc's own reading found.
    package var service: String?

    package init(track: Int?, message: String, severe: Bool = false, short: String? = nil) {
        self.track = track
        self.message = message
        self.severe = severe
        self.short = short
    }
}

/// What a rip check found: problems to show, and a short note for the status display when
/// there is something good or worth knowing to say ("AccurateRip: all 18 tracks accurate").
package struct RipReport: Sendable {
    package var problems: [RipProblem]
    package var note: String?
    /// Tracks the checker put right, by number: a repaired copy of the track as read, in the
    /// disc's `repairFolder`, of the same kind as the tracks as read. The app makes the
    /// track's file again from it and checks the disc again.
    package var repaired: [Int: URL]
    /// Every track of the disc matched other people's rips exactly: nothing is left for
    /// another database to say.
    package var confirmed: Bool
    /// The tracks that matched other people's rips, for the green boxes of the disc's report.
    package var matched: Set<Int>

    package init(problems: [RipProblem] = [], note: String? = nil, repaired: [Int: URL] = [:], confirmed: Bool = false,
                 matched: Set<Int> = []) {
        self.problems = problems
        self.note = note
        self.repaired = repaired
        self.confirmed = confirmed
        self.matched = matched
    }
}

/// Checks a disc after it is ripped. Every checker that is on runs; their problems are shown
/// with the finished disc and their notes in the status display. Built in: the length check,
/// AccurateRip, and the careful reader's report of spots that never read the same.
package protocol RipChecker: AudiobookPlugin {
    func check(_ disc: RippedDisc) async -> RipReport
    /// A check against a further database of other people's rips, of use only while no
    /// earlier check has confirmed the disc.
    var secondOpinion: Bool { get }
    /// The database of other people's rips it compares with, by the name the disc's report
    /// gives it ("AccurateRip"); nil for a check of the disc's own reading.
    var service: String? { get }
}

extension RipChecker {
    package var secondOpinion: Bool { false }
    package var service: String? { nil }
}

/// Asks a disc's rip checkers in turn. Once one has confirmed every track, a second opinion
/// isn't asked: the disc would be told to another service for nothing.
package struct RipChecking {
    private var confirmed = false

    package init() {}

    /// The checker's report, or nil when it wasn't asked.
    package mutating func ask(_ checker: any RipChecker, about disc: RippedDisc) async -> RipReport? {
        if confirmed, checker.secondOpinion { return nil }
        let report = await checker.check(disc)
        if report.confirmed { confirmed = true }
        return report
    }
}

/// What one lookup service answered for a disc.
package struct DiscLookupResult: Sendable {
    package var matches: [DiscMatch]
    /// What each service asked answered ("found it", "doesn't know this disc", an error).
    package var attempts: [DiscLookup.Attempt]

    package init(matches: [DiscMatch], attempts: [DiscLookup.Attempt]) {
        self.matches = matches
        self.attempts = attempts
    }
}

/// Names a disc from its table of contents (album, artist, track names, disc n of m).
/// Providers are asked in order until one knows the disc. Built in: the disc databases
/// (MusicBrainz and CDDB servers, as listed in Settings → CDs).
package protocol DiscInfoProvider: AudiobookPlugin {
    /// `trying` names the service being asked, for the status line.
    func lookUp(_ toc: DiscTOC, trying: @escaping @Sendable (String) async -> Void) async -> DiscLookupResult
}

// MARK: Books

/// A catalogue Find Book Info searches: title, author, narrator, series, cover, description,
/// chapters. Built in: AudioSilo, Audible, Apple Books, Open Library, Finna, Suomalainen Kirjakauppa.
package protocol BookInfoProvider: AudiobookPlugin {
    /// The catalogue's name in results and in "Take each detail from" (usually `name`).
    var catalogue: Catalogue { get }
    /// The details it can give.
    var offers: Set<BookField> { get }
    /// Details it is a good source for, with a rank (lower first), taken from it when the person
    /// hasn't chosen a catalogue for them ("Take each detail from").
    var preferredFor: [BookField: Int] { get }
    func search(_ query: String) async throws -> [BookResult]
    /// Fills in what a search result leaves out, when the person picks it.
    func details(for result: BookResult) async throws -> BookResult
    /// The chapter names and times of one of the result's recordings (`result.recordings`),
    /// for catalogues that know them.
    func chapters(for result: BookResult, recording: String) async throws -> [SourceChapter]
}

extension BookInfoProvider {
    package var catalogue: Catalogue { Catalogue(name) }
    package var preferredFor: [BookField: Int] { [:] }
    package func details(for result: BookResult) async throws -> BookResult { result }
    package func chapters(for result: BookResult, recording: String) async throws -> [SourceChapter] { [] }
}

/// Finds the CD sets (editions) of a book, before its discs are ripped: number of discs,
/// reader, publisher, cover. All finders that are on are asked; then each may `improve` the
/// sets found (a bookshop adding a bigger cover). Built in: Finna, and the bookshop's covers.
package protocol EditionFinder: AudiobookPlugin {
    func findEditions(title: String, author: String) async throws -> [BookResult]
    func improve(_ editions: [BookResult], title: String, author: String) async -> [BookResult]
}

extension EditionFinder {
    package func findEditions(title: String, author: String) async throws -> [BookResult] { [] }
    package func improve(_ editions: [BookResult], title: String, author: String) async -> [BookResult] { editions }
}

// MARK: Covers

/// What a cover is looked for by: the book, and the ISBNs of its edition when known.
package struct CoverQuery: Sendable, Hashable {
    package var title: String
    package var author: String
    /// ISBNs as thirteen digits (`ISBN.normalized`), the edition's own first, each once.
    package var isbns: [String]

    /// The ISBNs given are normalised; ones that aren't ISBNs are left out.
    package init(title: String, author: String, isbns: [String] = []) {
        self.title = title
        self.author = author
        var seen = Set<String>()
        self.isbns = isbns.compactMap(ISBN.normalized).filter { seen.insert($0).inserted }
    }

    /// Whether a catalogue's result is this book (`BookMatch`).
    package func fits(_ result: BookResult) -> Bool {
        BookMatch.isSameBook(title: title, author: author, as: result)
    }
}

/// A cover a plugin found.
package struct CoverCandidate: Sendable, Hashable, Identifiable {
    package var imageURL: URL
    /// A smaller picture for lists, when there is one.
    package var thumbnailURL: URL?
    /// Its size when the catalogue says; otherwise measured once it is fetched.
    package var size: PixelSize?
    /// The plugin's name.
    package var source: String
    /// What it is a cover of ("Audiobook", "Print edition, 2008"), when known.
    package var note: String

    package var id: String { imageURL.absoluteString }

    package init(imageURL: URL, thumbnailURL: URL? = nil, size: PixelSize? = nil, source: String, note: String = "") {
        self.imageURL = imageURL
        self.thumbnailURL = thumbnailURL
        self.size = size
        self.source = source
        self.note = note
    }
}

/// Finds covers for a book. Every cover plugin that is on is asked; the CD import takes the
/// best (at least 500 pixels, near square, the largest), and Choose Cover shows them all. Built
/// in: AudioSilo, Audible, Apple Books, Open Library, Finna (by ISBN), Suomalainen Kirjakauppa.
package protocol CoverProvider: AudiobookPlugin {
    func covers(for query: CoverQuery) async throws -> [CoverCandidate]
}

// MARK: Audio in and out

/// Brings audio into the open book from somewhere else, as a menu item ("Add Music
/// Selection"). Built in: the Music app's selection.
package protocol AudioSource: AudiobookPlugin {
    var menuTitle: String { get }
    /// The audio files to add, in order.
    func audioFiles() async throws -> [URL]
}

/// Gets a book's files once they are made: adds them to a library, uploads them, writes
/// something beside them. Every target that is on gets the files. Built in: Books, Music,
/// and the copy to a home server.
package protocol OutputTarget: AudiobookPlugin {
    /// The formats it takes; files of other formats aren't given to it.
    var formats: Set<OutputFormat> { get }
    func deliver(_ files: [URL], format: OutputFormat, book: Metadata) async throws
    /// The same, with the book's cover as JPEG (nil when it has none), for a target that
    /// writes it beside the files. The app calls this one; by default it calls the one above.
    func deliver(_ files: [URL], format: OutputFormat, book: Metadata, cover: Data?) async throws
}

extension OutputTarget {
    package func deliver(_ files: [URL], format: OutputFormat, book: Metadata, cover: Data?) async throws {
        try await deliver(files, format: format, book: book)
    }
}

/// Changes a book in place, from a menu item (for example chapters from silences, or
/// loudness levelling). Undo works as for any other change.
package protocol BookTool: AudiobookPlugin {
    var menuTitle: String { get }
    func canApply(to book: Book) -> Bool
    func apply(to book: Book) async throws -> Book
}

extension BookTool {
    package func canApply(to book: Book) -> Bool { !book.chapters.isEmpty }
}

// MARK: Speech

/// A language a speech recogniser can listen to.
package struct SpeechLanguage: Hashable, Identifiable, Sendable {
    package var locale: Locale
    package var name: String
    /// Whether it can be heard now (its model is on this computer); otherwise it is fetched or
    /// must be supplied before the first use (`SpeechRecogniser.prepare`).
    package var installed: Bool
    package var id: String { locale.identifier }

    package init(locale: Locale, name: String, installed: Bool) {
        self.locale = locale
        self.name = name
        self.installed = installed
    }
}

/// Why speech couldn't be heard.
package enum SpeechFailure: LocalizedError {
    /// The recogniser can't hear this language; the text is the whole message.
    case unsupported(String)
    case unreadable(String, String)
    /// No speech recogniser is switched on: listening isn't offered, so this is only met by
    /// work that was already waiting when the recogniser was switched off.
    case noRecogniser

    package var errorDescription: String? {
        switch self {
        case .unsupported(let message): message
        case .unreadable(let name, let reason): "“\(name)” couldn't be read: \(reason)"
        case .noRecogniser: "No speech recogniser is switched on."
        }
    }
}

/// Turns speech in an audio file into timed words. What listens for chapter headings and for
/// the title said at a book's start uses whichever recogniser is on; with none on, those
/// features aren't offered. The Mac's own is `MacSpeech`; elsewhere a person supplies a
/// model (docs/plugins/speech.md).
package protocol SpeechRecogniser: AudiobookPlugin {
    /// Every language it can hear, in the order to list them.
    func languages() async -> [SpeechLanguage]
    /// Makes a language ready to hear. `progress` (0…1) is called only when that takes a
    /// while (a model being downloaded), the first time with 0.
    func prepare(locale: Locale, name: String, progress: @escaping @Sendable (Double) -> Void) async throws
    /// The words in a file (or in `range`: start and length in seconds), timed from the start
    /// of what was heard and given in order. `onHeard` gets how far into it the recogniser
    /// has got, `onWords` each batch of words as it is heard.
    func words(in url: URL, name: String, locale: Locale, range: (start: Double, seconds: Double)?,
               onHeard: @escaping @Sendable (Double) -> Void,
               onWords: @escaping @Sendable ([HeardWord]) -> Void) async throws -> [HeardWord]
    /// One stretch of a file heard on its own, its words timed from the file's start; nil
    /// when the recogniser fails on the stretch (it is then heard in shorter pieces).
    func wordsAlone(in url: URL, name: String, locale: Locale, from start: Double, seconds: Double) async throws -> [HeardWord]?
    /// What it hears with: itself and, when it has several, the model chosen. A file heard with
    /// another is heard again when its chapters are looked for.
    var hears: String { get }
    /// How many stretches of a file it is worth hearing at once.
    var listeners: Int { get }
    /// For a recogniser that tells languages apart by itself, as Whisper does: the words in a
    /// stretch of a file, heard in the language it takes them to be, and that language's code
    /// ("fi"). Nil for one that can't: a file's language is then told by hearing a stretch in
    /// each language in turn, which for a recogniser of 99 languages is 99 hearings.
    func wordsInItsOwnLanguage(in url: URL, name: String, range: (start: Double, seconds: Double)) async throws -> (language: String, words: [HeardWord])?
}

extension SpeechRecogniser {
    package var hears: String { "\(id) \(name)" }
    package var listeners: Int { 1 }
    package func wordsInItsOwnLanguage(in url: URL, name: String, range: (start: Double, seconds: Double)) async throws -> (language: String, words: [HeardWord])? { nil }
}
