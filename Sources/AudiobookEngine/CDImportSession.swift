import Foundation
import Observation
import AudiobookCore
/// Importing CDs into the library, from the moment a disc goes in until a set is complete.
///
/// It watches the drive itself and works out each disc as soon as it is inserted: its table
/// of contents, the lookup services' name for it, the book it belongs to, its number in the
/// set, the set's record from the CD set plugins (number of discs, reader) and a large cover.
/// Pressing ⏺ shows that in a small window to confirm; once one disc of a set is in, each
/// next disc is ripped by itself, and the window only comes back when a disc needs a decision
/// (from another book, its number unknown, several CD sets to choose from). A disc counts as
/// in the library while files ripped from it are (`AudioFile.discKey`), so removing its tracks
/// lets it be ripped again.
/// What it is doing, and which disc to insert next, shows in the status display.
@MainActor
@Observable
package final class CDImportSession {
    /// The library owns the session, so the session doesn't own it back. Work the session
    /// starts in the background (`Task { [doc] in … }`) holds the library while it runs: a
    /// library closed meanwhile is kept until that work is done, never read after it is gone.
    @ObservationIgnored package unowned let doc: LibraryEngine

    // The disc in the drive.
    package private(set) var cd: AudioCD?
    package var tracks: [CDTrack] = []
    package private(set) var toc: DiscTOC?
    package private(set) var trying: String?
    package private(set) var matches: [DiscMatch] = []
    package private(set) var attempts: [DiscLookup.Attempt] = []
    package var chosen: UUID? {
        didSet {
            guard chosen != oldValue else { return }
            applyMatch(replacing: matches.first { $0.id == oldValue })
        }
    }
    package private(set) var stereo: Bool?
    package private(set) var checkingChannels = false
    /// Hearing what a disc the lookup services don't know says at its start (`hearStart`, `hearNumber`).
    package private(set) var listening = false
    /// The number the disc says it is at its start, when its disc information gives none.
    private var spokenDisc: Int?
    /// The number the person chose for the disc in the drive: it comes before any found.
    private var chosenDisc: Int?
    /// What is asked while nothing tells the disc's number.
    @ObservationIgnored private var numberQuestion: String?
    /// The names heard at the disc's start, waiting for the CD sets looked up by the title heard:
    /// a set's spelling of them comes first.
    private var heardNames: HeardOpening?

    // Where it goes and what it is called.
    package var target = CDImportSession.newBook { didSet { if target != oldValue { targetChanged() } } }
    package var title = "" { didSet { if title != oldValue { titleChanged() } } }
    package var author = ""
    package var narrator = ""
    package var disc = 1 { didSet { if disc != oldValue { nameTracks() } } }
    package var discCountText = "" { didSet { if discCountText != oldValue { nameTracks() } } }

    // The library's record of the CD set.
    package private(set) var editions: [BookResult] = []
    package var edition: String? { didSet { if edition != oldValue { applyEdition() } } }
    package private(set) var findingEditions = false
    package private(set) var editionNote: String?
    private var editionsFor = ""
    /// The best cover the cover plugins found for the book (CoverProvider), for the window and
    /// the book.
    package private(set) var cover: CoverSearch.Fetched?
    private var coverFor = ""

    // How it is ripped.
    package var settings = AudioSettings()
    package var lossless = AppSettings.shared.cdLossless
    package var asSingleFile = false
    /// The drive watcher (`--headless`): every disc is ripped and ejected as it goes in, with no
    /// window to ask.
    package var unattended = false { didSet { if unattended { continueIfReady() } } }
    /// The window's Audiobook / Music switch: each keeps its own quality and lossless choice.
    package var music = AppSettings.shared.ripMode == .music { didSet { if music != oldValue { modeChanged() } } }

    /// The book of the set being imported: while set, each inserted disc of it is ripped by itself.
    package private(set) var setBook: UUID? { didSet { if setBook == nil, oldValue != nil { askedBy = nil } } }
    /// The Mac that imports with this drive over the network, for its disc and the rest of the
    /// set; nil when the import was asked for here.
    @ObservationIgnored package var askedBy: String?
    /// The disc being set up is ripping. Once its rip starts, the session moves on to a disc in
    /// another drive (#16), so this is mostly false while the rip goes on.
    package var importing: Bool { cd.map { doc.rip(of: $0) != nil } ?? false }
    package var errorText: String?
    package var askAgain = false
    package private(set) var askAgainText = "This disc is in the library already."
    /// ⏺ was pressed: the window is showing (or waiting for the disc to be worked out).

    package static let newBook = "new"
    package static let noEdition = "none"

    /// A disc that stayed in the drive once it was imported: ejecting is switched off, or the
    /// drive wouldn't let go of it (`why`). Until it is taken out it is said to be done, under
    /// its own number, rather than taken for the next disc of its set.
    private struct LeftIn {
        var url: URL
        var key: String
        var disc: Int
        var why: String?
    }
    @ObservationIgnored private var leftIn: LeftIn?

    /// Changes each time a disc is examined. Every disc without text mounts at the same
    /// "/Volumes/Audio CD", so work started for one disc checks this, not the address,
    /// before using its results.
    @ObservationIgnored private var examination = UUID()
    @ObservationIgnored private var watch: AnyObject?

    package init(doc: LibraryEngine) {
        self.doc = doc
        reloadModeSettings()
        // The platform's own disc reader says when a disc goes in or out, on the main thread.
        watch = EnginePlugins.platformDiscReader?.watchDiscs { [weak self] change in
            MainActor.assumeIsolated {
                switch change {
                case .appeared(let mounted):
                    // A disc going in may be in a drive not seen before (DriveCheck).
                    DriveCheck.run()
                    self?.refresh(preferring: mounted)
                case .gone(let gone):
                    guard let self else { return }
                    // The next disc of a set usually mounts at the same address, so a disc that goes
                    // away is forgotten at once rather than mistaken for the one that comes next.
                    if let gone, gone.standardizedFileURL.path == self.cd?.url.standardizedFileURL.path {
                        self.forgetDisc()
                    }
                    if gone == nil || gone?.standardizedFileURL.path == self.leftIn?.url.standardizedFileURL.path { self.leftIn = nil }
                    self.refresh()
                }
            }
        }
        target = defaultTarget()
        fillBookDetails()
        refresh()
    }

    // MARK: What it knows

    package var match: DiscMatch? { matches.first { $0.id == chosen } }
    package var discCount: Int? { Int(discCountText.trimmingCharacters(in: .whitespaces)).flatMap { $0 > 0 ? $0 : nil } }
    package var targetBook: Book? { UUID(uuidString: target).flatMap { doc.data.bookIndex(of: $0) }.map { doc.data.books[$0] } }
    /// "Disc 3 of 12": lowercase it inside a sentence.
    package var discLabel: String { CDRip.discName(disc, of: discCount) }
    package var bookLabel: String { title.trimmingCharacters(in: .whitespaces).isEmpty ? "the book" : "“\(title)”" }
    package var chosenEdition: BookResult? { editions.first { $0.id == edition } }
    /// Several CD sets and none chosen yet: the person says which one they have first.
    package var editionUndecided: Bool { editions.count > 1 && edition == nil }
    /// Still working the disc out (reading it, asking the services and libraries).
    package var working: Bool { cd != nil && (toc == nil || trying != nil || checkingChannels || findingEditions || listening) }
    /// The discs of the set being imported that are still to go (and not ripping in another drive).
    package var setRemaining: [Int] {
        let reserved = doc.reservedDiscs(of: setBook)
        return (setBook.flatMap { id in doc.data.books.first { $0.id == id } }?.missingDiscs ?? []).filter { !reserved.contains($0) }
    }
    /// Why the disc can't go in now: it, or its number in the book, is ripping in the other drive.
    var ripsElsewhere: String? {
        guard let cd, doc.rip(of: cd) == nil else { return nil }
        if let key = toc?.key, doc.rips.contains(where: { $0.discKey == key }) { return "The same disc is being ripped in the other drive" }
        if doc.reservedDiscs(of: targetBook?.id).contains(disc) { return "Disc \(disc) of \(bookLabel) is being ripped in the other drive" }
        return nil
    }
    package var canImport: Bool {
        cd != nil && toc != nil && tracks.contains { $0.include } && trying == nil && !importing && !findingEditions && !editionUndecided
            // Its number is being heard.
            && !(listening && targetBook?.importedDiscs.isEmpty == false)
    }

    /// For the status display when nothing runs: the disc in the drive, or the disc to insert next.
    package var driveLines: (String, String)? {
        guard !importing else { return nil }
        if let cd {
            let name = match.map { $0.album } ?? cd.shownName
            let what: String
            if working { what = trying.map { "Looking it up on \($0)…" } ?? (listening ? "Listening to the start of track 1…" : "Reading the disc…") }
            else if let errorText { what = errorText }
            else if match == nil { what = "\(cd.tracks.count) tracks · not recognised" + (unattended ? "" : " · ⏺ to name it") }
            else { what = "\(discLabel) of \(bookLabel) · ready to import" }
            return ("\(name) in the drive", what)
        }
        if let paused = doc.waitingRips.first {
            return ("\(paused.label) is half-ripped", "\(paused.progress) · insert it to continue")
        }
        if setBook != nil {
            let toGo = setRemaining
            if toGo.isEmpty, !doc.reservedDiscs(of: setBook).isEmpty { return ("The last disc of \(bookLabel) is ripping", "In the other drive") }
            if toGo.count == 1 { return ("Insert disc \(toGo[0]) of \(bookLabel)", "The last one · it starts by itself") }
            return ("Insert another disc of \(bookLabel)",
                    (toGo.isEmpty ? "" : "Still to go: \(CDRip.discList(toGo)) · ") + "it starts by itself")
        }
        return nil
    }

    /// The disc's own number from the disc information ("Myrskylyhty CD03" is disc 3), when the
    /// disc belongs to the given book (or the book is new). With it, discs can go in in any order.
    func matchedDisc(for book: Book?) -> Int? {
        guard let match, let n = match.discNumber else { return nil }
        guard let book else { return n }
        return Self.sameBook(match, book) ? n : nil
    }

    /// The disc's own number: as chosen, from its information, or from what it says at its start.
    private func knownDisc(for book: Book?) -> Int? { chosenDisc ?? matchedDisc(for: book) ?? spokenDisc }

    /// Chooses the disc's number by hand (the row of discs, or the number's field).
    package func choose(disc number: Int) {
        chosenDisc = number
        disc = number
        askNumber()
    }

    /// Whether disc information names this book. The book's title may have been changed after
    /// its first disc (a catalogue's fuller title, or typed), so a title that starts the other
    /// counts ("Myrskylyhty" and "Myrskylyhty: romaani"), and so does the same author with the same
    /// number of discs.
    package static func sameBook(_ match: DiscMatch, _ book: Book) -> Bool {
        let found = DiscMatch.titleKey(match.bookTitle), have = DiscMatch.titleKey(book.metadata.title)
        guard !found.isEmpty, !have.isEmpty else { return true }
        if found == have || found.hasPrefix(have) || have.hasPrefix(found) { return true }
        func words(_ s: String) -> Set<String> {
            Set(s.lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { $0.count > 2 })
        }
        guard let count = match.discCount, count == book.discCount else { return false }
        return !words(match.artist).isDisjoint(with: words(book.metadata.author))
    }

    /// The book holding tracks ripped from this disc (by its table of contents) whose files are
    /// still on disk, and the disc number they have there.
    package func holder(of key: String) -> (book: Book, disc: Int?)? {
        Self.holder(of: key, in: doc.data.books, exists: exists)
    }

    /// "This disc is already in “Myrskylyhty” as disc 3".
    func heldText(_ held: (book: Book, disc: Int?)) -> String {
        "This disc is already in “\(held.book.displayTitle)”" + (held.disc.map { " as disc \($0)" } ?? "")
    }

    package static func holder(of key: String, in books: [Book], exists: (AudioFile) -> Bool) -> (book: Book, disc: Int?)? {
        for book in books {
            for chapter in book.chapters where chapter.files.contains(where: { $0.discKey == key && exists($0) }) {
                return (book, chapter.disc)
            }
        }
        return nil
    }

    /// Whether disc `n` is in the book with at least one of its files still on disk. A disc whose
    /// files were all deleted can be ripped again, and replaces its old tracks.
    package func has(disc n: Int, in book: Book?) -> Bool {
        Self.has(disc: n, in: book, exists: exists)
    }

    package static func has(disc n: Int, in book: Book?, exists: (AudioFile) -> Bool) -> Bool {
        book?.chapters.contains { $0.disc == n && $0.files.contains(where: exists) } == true
    }

    private func exists(_ file: AudioFile) -> Bool {
        FileManager.default.fileExists(atPath: doc.audioURL(file).path)
    }

    /// The disc's number is known: from its information, from what it says at its start, or
    /// because the book's discs so far are 1, 2, 3… without a gap, so this is the next. Discs
    /// going in out of order that don't tell their number can't be told apart, so the window asks.
    var discNumberKnown: Bool {
        if knownDisc(for: targetBook) != nil { return true }
        guard let book = targetBook else { return true }
        let have = book.importedDiscs.union(doc.reservedDiscs(of: book.id))
        return have.isEmpty || have == Set(1...(have.max() ?? 1))
    }

    /// For the Disc information menu: what is remembered for a match, to find it again.
    static func choiceKey(_ m: DiscMatch) -> String { "\(m.service)|\(m.album)|\(m.artist)" }

    /// The window's Disc information menu. The choice is remembered for this disc (by its table
    /// of contents), so the next time it goes in it is named the same way, or not at all.
    package var chosenByPerson: UUID? {
        get { chosen }
        set {
            chosen = newValue
            errorText = nil
            guard let key = toc?.key else { return }
            doc.data.discChoices[key] = newValue.flatMap { id in matches.first { $0.id == id } }.map(Self.choiceKey) ?? DiscChoice.none
            askNumber()
        }
    }

    // MARK: The disc

    /// Follows the discs in the drives: keeps the disc being set up while it is in and not
    /// ripping, else takes a disc that isn't ripping (with two drives, the other one's). A disc
    /// just inserted (`preferring`) takes the place of one that is only waiting (already in the
    /// library, say), unless the window shows that one or it is still being worked out.
    package func refresh(preferring mounted: URL? = nil) {
        let free = Plugins.discReader.audioDiscs().filter { doc.rip(of: $0) == nil }
        func same(_ a: URL, _ b: URL) -> Bool { a.standardizedFileURL.path == b.standardizedFileURL.path }
        if let mounted, let fresh = free.first(where: { same($0.url, mounted) }), let cd, !same(cd.url, mounted),
           free.contains(where: { same($0.url, cd.url) }), !working, doc.requestedSheet != .importCD {
            forgetDisc()
            examine(fresh)
            return
        }
        if let cd, free.contains(where: { same($0.url, cd.url) }) {
            if toc == nil, !working { examine(cd) }
            return
        }
        if let next = free.first { examine(next) } else if cd != nil { forgetDisc() }
    }

    /// Drops everything known about the disc that was examined. Unless a set is being imported,
    /// what was found or typed for its book goes too: the next disc may be another book's.
    /// (A disc that starts ripping has taken those with it already.)
    private func forgetDisc() {
        examination = UUID()
        cd = nil
        tracks = []
        matches = []; attempts = []; chosen = nil; stereo = nil; toc = nil
        trying = nil; checkingChannels = false; listening = false; heardNames = nil; spokenDisc = nil; chosenDisc = nil; errorText = nil
        guard setBook == nil else {
            // The number was the disc's that went: the set's next starts from the lowest missing.
            if let book = targetBook { disc = book.nextDisc(excluding: doc.reservedDiscs(of: book.id)) }
            return
        }
        editions = []; edition = nil; editionNote = nil; editionsFor = ""; findingEditions = false
        cover = nil; coverFor = ""
        let found = defaultTarget()
        if found != target { target = found } else { fillBookDetails() }
    }

    /// Reads the disc's table, checks whether it is stereo and looks it up.
    private func examine(_ disc: AudioCD?) {
        if !importing { followSettings() }
        let token = UUID()
        examination = token
        cd = disc
        tracks = disc?.tracks ?? []
        matches = []; attempts = []; chosen = nil; stereo = nil; toc = nil; errorText = nil; trying = nil; listening = false; spokenDisc = nil; chosenDisc = nil
        nameTracks()
        guard let disc else { checkingChannels = false; return }
        // The disc's own table is a small file at the top of the disc, readable at once. Until
        // the disc is identified it can't be imported.
        toc = Plugins.discReader.tableOfContents(of: disc)
        let urls = disc.tracks.map(\.url)
        checkingChannels = true
        Task { [doc] in
            var durations: [Double] = []
            for url in urls { durations.append((try? await AudioProbe.duration(of: url)) ?? 0) }
            guard examination == token else { return }
            if toc == nil { toc = DiscTOC.fromDurations(durations) }
            // A disc whose rip was cut short continues at once: it is known already.
            if let toc, let paused = doc.pausedRip(for: toc.key) {
                checkingChannels = false
                continuePaused(paused)
                return
            }
            lookUp()
            // The longest track says the most about the recording; ten seconds of it are enough.
            let longest = zip(urls, durations).max { $0.1 < $1.1 }?.0 ?? urls.first
            var found: Bool?
            if let longest { found = await AudioProbe.isTrueStereo(longest, seconds: 10) }
            guard examination == token else { return }
            stereo = found
            checkingChannels = false
            continueIfReady()
        }
    }

    /// Re-check: the drive is looked at anew. The disc shown, still in it, is looked up again;
    /// a disc not seen yet, or another in its place that the drive didn't tell of, is worked
    /// out afresh.
    package func recheck() {
        guard !importing else { return }
        let free = Plugins.discReader.audioDiscs().filter { doc.rip(of: $0) == nil }
        if let cd, let shown = toc,
           let still = free.first(where: { $0.url.standardizedFileURL.path == cd.url.standardizedFileURL.path }),
           (Plugins.discReader.tableOfContents(of: still)?.key ?? shown.key) == shown.key {
            lookUp()
            return
        }
        if cd != nil { forgetDisc() }
        refresh()
    }

    package func lookUp() {
        guard let toc, cd != nil else { return }
        let token = examination
        trying = "the lookup services"
        Task { [doc] in
            let providers = Plugins.registry.enabled((any DiscInfoProvider).self)
            let result = await DiscLookup.lookup(toc, providers: providers) { @MainActor name in
                if self.examination == token { self.trying = name }
            }
            guard examination == token else { return }
            trying = nil
            matches = result.matches
            attempts = result.attempts
            // The information chosen for this disc before (or none), else the first found.
            let remembered = doc.data.discChoices[toc.key]
            if remembered == DiscChoice.none { chosen = nil }
            else if let remembered, let earlier = result.matches.first(where: { Self.choiceKey($0) == remembered }) { chosen = earlier.id }
            else { chosen = result.matches.first?.id }
            if setBook == nil { let found = defaultTarget(); if found != target { target = found } }
            applyMatch()
            // A set starting (or one whose size isn't known yet, like a book found in the
            // library folder): its CD sets in the libraries give the number of discs, the
            // reader and more before the disc is ripped.
            if !music, let match, setBook == nil, targetBook?.discCount == nil,
               DiscMatch.titleKey(match.bookTitle) != editionsFor {
                findEditions(title: match.bookTitle, author: match.artist)
            }
            if !hearNumber(), match == nil { hearStart() }
            continueIfReady()
        }
    }

    /// Which disc of its book it is, when its information doesn't say: the reader says it at the
    /// start of each disc of most sets ("Author, title, disc ten"). Without that, the next disc
    /// could only be taken for the first one missing. False when there is nothing to find out:
    /// the number is known, the disc is in the library, or no book waits for it.
    private func hearNumber() -> Bool {
        guard !music, let book = targetBook, !book.importedDiscs.isEmpty, matchedDisc(for: book) == nil,
              let toc, let cd, let first = cd.tracks.first else { return false }
        // A disc in the book already has its number there.
        if let held = holder(of: toc.key) {
            if held.book.id == book.id, let number = held.disc { found(number: number) }
            return false
        }
        // With chapters not listened for, the next in order is what there is to go by.
        guard ChapterListener.isOffered, AppSettings.shared.listenWhileRipping else { askNumber(); return true }
        let token = examination
        listening = true
        Task { [doc] in
            // Held for continueIfReady(), which can start the rip into the library.
            defer { withExtendedLifetime(doc) {} }
            let heard = await Self.startHeard(of: first, of: cd, seconds: SpokenDisc.seconds) {
                await ChapterListener.startOfDisc($0, name: first.name, bookLanguage: book.metadata.language)
            }
            guard examination == token else { return }
            listening = false
            if let heard, targetBook?.id == book.id,
               let number = SpokenDisc.number(in: heard.words, language: heard.language.locale.identifier, count: discCount, title: book.metadata.title) {
                // A database that takes the disc for another album is wrong when the disc says this
                // book's title (unless that album was chosen by hand).
                if let match, !Self.sameBook(match, book), doc.data.discChoices[toc.key] == nil,
                   SpokenDisc.says(book.metadata.title, in: heard.words) { chosen = nil }
                found(number: number)
            }
            askNumber()
            continueIfReady()
        }
        return true
    }

    /// The number heard is the disc's, unless the person chose one meanwhile.
    private func found(number: Int) {
        spokenDisc = number
        if chosenDisc == nil { disc = number }
    }

    /// Asks for the disc's number when nothing tells it, with the next in order as the one to go
    /// by, and stops asking once something does.
    private func askNumber() {
        if !discNumberKnown {
            // Not while it is still being found out.
            guard cd != nil, toc != nil, !importing, !music, trying == nil, !listening else { return }
            numberQuestion = "Is this disc \(disc) of \(bookLabel)? It is the next in order, but nothing says the disc's number. Choose another if it isn't, then Import."
            errorText = numberQuestion
        } else if let asked = numberQuestion {
            numberQuestion = nil
            if errorText == asked { errorText = nil }
        }
    }

    /// What `hear` makes of the first `seconds` of a track, read from the disc for it.
    private static func startHeard<T>(of track: CDTrack, of cd: AudioCD, seconds: Double, _ hear: (URL) async -> T?) async -> T? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sonuslibri-disc-start-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            guard let sound = try await Plugins.discReader.start(of: track, of: cd, seconds: seconds, into: folder) else { return nil }
            return await hear(sound)
        } catch {
            Log.note("Hearing the start of the disc: \(String(describing: error))")
            return nil
        }
    }

    /// A disc the lookup services don't know may say what it is: the start of its first track
    /// is heard for the title, author and reader said before the book begins (Settings → Book
    /// Info), which fill what is still empty, and the CD sets are looked for by them. Not for
    /// a disc of the set being imported, one going into a book with a title, or music.
    private func hearStart() {
        guard !music, setBook == nil, AppSettings.shared.detectBookDetails, ChapterListener.isOffered,
              title.trimmingCharacters(in: .whitespaces).isEmpty, let cd, let first = cd.tracks.first else { return }
        let token = examination
        listening = true
        Task { [doc] in
            // Held for continueIfReady(), which can start the rip into the library.
            defer { withExtendedLifetime(doc) {} }
            let start = await Self.startHeard(of: first, of: cd, seconds: ChapterListener.startSeconds) {
                await ChapterListener.startOfUnknown($0, name: first.name)
            }
            guard examination == token else { return }
            listening = false
            // A disc imported meanwhile has taken the form with it.
            if setBook == nil {
                if let number = start?.disc { found(number: number) }
                if let opening = start?.opening { use(opening) }
            }
            continueIfReady()
        }
    }

    /// What the disc said at its start fills what is still empty. A title heard looks up its
    /// CD sets by the title alone, as names are often misheard: a set gives the number of discs,
    /// the author and reader as written, and a cover; the names heard fill what it leaves empty.
    private func use(_ opening: HeardOpening) {
        guard Self.isEmpty(title), let heard = opening.title, !Self.isEmpty(heard) else { fillNames(from: opening); return }
        title = heard
        heardNames = opening
        findEditions(title: heard, author: "")
    }

    private func fillNames(from opening: HeardOpening) {
        if Self.isEmpty(author), !opening.authors.isEmpty { author = opening.author }
        if Self.isEmpty(narrator), !opening.narrators.isEmpty { narrator = opening.narrators.joined(separator: ", ") }
    }

    private static func isEmpty(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Fills what the chosen disc information gives. Choosing other information (or none)
    /// first takes away what came from the information chosen before, so a disc named wrongly
    /// can be put right in the window.
    private func applyMatch(replacing old: DiscMatch? = nil) {
        // While a set is being imported, the book keeps its title.
        if setBook == nil {
            if let old {
                if title == old.bookTitle { title = "" }
                if author == old.artist { author = "" }
                if let count = old.discCount, discCountText == String(count) { discCountText = "" }
                let found = defaultTarget()
                if found != target { target = found }
            }
            if let match {
                if title.trimmingCharacters(in: .whitespaces).isEmpty { title = match.bookTitle }
                if author.trimmingCharacters(in: .whitespaces).isEmpty { author = match.artist }
                if discCountText.isEmpty, let count = match.discCount { discCountText = String(count) }
            }
        }
        if let n = knownDisc(for: targetBook) { disc = n }
        else if old?.discNumber == disc, let book = targetBook { disc = book.nextDisc(excluding: doc.reservedDiscs(of: book.id)) }
        nameTracks()
    }

    /// The Audiobook / Music switch: the quality and lossless choice of the mode, and CD sets
    /// are only looked for in the catalogues for audiobooks.
    private func modeChanged() {
        AppSettings.shared.ripMode = music ? .music : .audiobook
        reloadModeSettings()
        if music {
            // The cover stays: it was found for the title and author, which music keeps too.
            // (A new title clears it, in titleChanged.)
            editions = []; edition = nil; editionNote = nil; editionsFor = ""; findingEditions = false
        } else if let match, setBook == nil, targetBook?.discCount == nil {
            findEditions(title: match.bookTitle, author: match.artist)
        }
        nameTracks()
    }

    private func reloadModeSettings() {
        settings = music ? AppSettings.shared.musicImportAudio : doc.data.importAudio
        // A library's first CD matches the disc's stereo or mono unless a quality was chosen before.
        if !music, doc.data.books.allSatisfy({ $0.importedDiscs.isEmpty }), settings == AudioSettings() { settings.applyPreset(.source) }
        lossless = music ? AppSettings.shared.musicLossless : AppSettings.shared.cdLossless
    }

    /// Settings → CDs (or the drive watcher's page) may have changed the mode, or a mode's
    /// quality, while the window was closed.
    package func followSettings() {
        guard !importing else { return }
        let wanted = AppSettings.shared.ripMode == .music
        if music != wanted { music = wanted } else { reloadModeSettings() }
    }

    /// Track names from the chosen disc information, else the CD's own; tracks without
    /// names are numbered (with the disc in a set).
    private func nameTracks() {
        let original = cd?.tracks ?? []
        for i in tracks.indices {
            let found = match.flatMap { i < $0.tracks.count ? $0.tracks[i] : nil } ?? ""
            let name = found.isEmpty ? (i < original.count ? original[i].name : tracks[i].name) : found
            tracks[i].name = CDRip.trackName(name, track: tracks[i].number, disc: disc, discs: discCount)
        }
    }

    // MARK: The book

    private func targetChanged() {
        // Choosing another book ends the set being imported.
        if let setBook, target != setBook.uuidString { self.setBook = nil }
        fillBookDetails()
        askNumber()
    }

    private func titleChanged() {
        // Sets found (or being looked up) for another title don't belong to this one.
        if !editionsFor.isEmpty, DiscMatch.titleKey(title) != editionsFor {
            editions = []; edition = nil; editionNote = nil; editionsFor = ""; findingEditions = false
            cover = nil; coverFor = ""
            // The names heard wait no longer for sets of the title heard.
            if let heard = heardNames {
                heardNames = nil
                fillNames(from: heard)
            }
        }
    }

    /// The title, author and next disc number of the book the disc goes into.
    private func fillBookDetails() {
        guard let book = targetBook else {
            if setBook == nil, target == Self.newBook {
                title = match?.bookTitle ?? ""
                author = match?.artist ?? ""
                narrator = chosenEdition?.narrator ?? ""
                disc = knownDisc(for: nil) ?? 1
                discCountText = match?.discCount.map(String.init) ?? ""
            }
            return
        }
        let cdName = cd?.ownName ?? ""
        title = [book.metadata.title, match?.bookTitle ?? "", cdName].first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        author = [book.metadata.author, match?.artist ?? ""].first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        narrator = book.metadata.narratedBy.isEmpty ? (chosenEdition?.narrator ?? "") : book.metadata.narratedBy
        // The disc's own number when it is known; otherwise the lowest disc still missing.
        disc = knownDisc(for: book) ?? book.nextDisc(excluding: doc.reservedDiscs(of: book.id))
        discCountText = (book.discCount ?? chosenEdition?.discCount ?? match?.discCount).map(String.init) ?? ""
    }

    /// Where the disc goes: the book of the set being imported, the book of the same title,
    /// the selected book while its set isn't complete, the empty selected book, or a new book.
    private func defaultTarget() -> String {
        let d = doc.data
        if let setBook, d.bookIndex(of: setBook) != nil { return setBook.uuidString }
        if let toc, let held = holder(of: toc.key) { return held.book.id.uuidString }
        if let match {
            let title = DiscMatch.titleKey(match.album)
            if !title.isEmpty, let book = d.books.first(where: { DiscMatch.titleKey($0.metadata.title) == title }) {
                return book.id.uuidString
            }
            // A set whose title was changed after its first disc: the one waiting for discs that fits.
            let waiting = d.books.filter { $0.awaitsMoreDiscs && Self.sameBook(match, $0) }
            if !title.isEmpty, waiting.count == 1 { return waiting[0].id.uuidString }
        }
        if d.book.awaitsMoreDiscs { return d.book.id.uuidString }
        if d.book.isBlank { return d.book.id.uuidString }
        return Self.newBook
    }

    // MARK: The library's record of the set

    /// Looks the book's CD sets up with the CD set plugins that are on (EditionFinder: Finna, for
    /// example), by the disc information's (or typed) title and author.
    package func findEditions(title: String? = nil, author: String? = nil) {
        let t = (title ?? self.title).trimmingCharacters(in: .whitespaces)
        let a = (author ?? self.author).trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        let asked = DiscMatch.titleKey(t)
        editionsFor = asked
        findingEditions = true
        editionNote = nil
        Task { [doc] in
            // Held for continueIfReady(), which can start the rip into the library.
            defer { withExtendedLifetime(doc) {} }
            var note: String?
            let book = DiscMatch.stripDisc(t)
            let (found, unreachable) = await CDSetSearch.find(title: book, author: a, with: Plugins.registry.enabled((any EditionFinder).self))
            if found.isEmpty {
                note = unreachable.first ?? "No CD set of “\(book)” was found."
            }
            guard editionsFor == asked else { return }
            editions = found
            edition = found.count == 1 ? found[0].id : nil
            editionNote = note
            findingEditions = false
            applyEdition()
            if let heard = heardNames {
                heardNames = nil
                fillNames(from: heard)
            }
            if chosenEdition == nil { findCover() }
            continueIfReady()
        }
    }

    /// The chosen set gives the number of discs, and the author when none is typed.
    private func applyEdition() {
        guard let e = chosenEdition else { return }
        if let n = e.discCount { discCountText = String(n) }
        if author.trimmingCharacters(in: .whitespaces).isEmpty { author = e.author }
        if narrator.trimmingCharacters(in: .whitespaces).isEmpty, let reader = e.narrator { narrator = reader }
        nameTracks()
        findCover()
    }

    /// Asks the cover plugins for the book's covers (by the chosen CD set's ISBNs too) and keeps
    /// the best. In the background: importing doesn't wait for it.
    private func findCover() {
        let book = DiscMatch.stripDisc(title.trimmingCharacters(in: .whitespaces))
        guard !book.isEmpty else { return }
        let e = chosenEdition
        let query = CoverQuery(title: book, author: author.trimmingCharacters(in: .whitespaces),
                               isbns: ([e?.isbn].compactMap { $0 } + (e?.otherISBNs ?? [])))
        let key = "\(query.title)|\(query.author)|\(query.isbns.joined(separator: ","))"
        guard key != coverFor else { return }
        coverFor = key
        let providers = Plugins.registry.enabled((any CoverProvider).self)
        Task {
            let best = CoverSearch.best(await CoverSearch.fetch(await CoverSearch.find(query, with: providers)))
            guard coverFor == key else { return }
            cover = best
        }
    }

    // MARK: Importing

    /// ⏺: shows the window with the disc as worked out so far (or waiting for a disc).
    package func show() {
        followSettings()
        refresh()
        errorText = errorText.flatMap { $0.isEmpty ? nil : $0 }
        doc.requestedSheet = .importCD
    }

    /// The window's Import: rips the disc and closes the window; asks first when its tracks
    /// (or the book's disc of that number) are still in the library.
    package func confirm() {
        guard cd != nil, let toc else { return }
        if let elsewhere = ripsElsewhere {
            errorText = elsewhere + "."
        } else if has(disc: disc, in: targetBook) {
            askAgainText = "Disc \(disc) is already in \(bookLabel). Importing it again replaces its tracks."
            askAgain = true
        } else if let held = holder(of: toc.key) {
            askAgainText = heldText(held) + "."
            askAgain = true
        } else {
            rip()
        }
    }

    /// After other work ends (an audiobook created, files added): a disc of the set that waited in the
    /// drive is ripped now.
    package func resume() { continueIfReady() }

    /// The next disc of a set goes in by itself once it has been worked out. A disc that
    /// needs a decision (from another book, its number unknown) opens the window instead. The
    /// drive watcher (`unattended`) has no window: it decides by itself, and ejects a disc that
    /// is in the library already.
    private func continueIfReady() {
        if let toc, cd != nil, let paused = doc.pausedRip(for: toc.key) { continuePaused(paused); return }
        if sayLeftIn() { return }
        // Several CD sets and nobody to choose: none is used.
        if unattended, editionUndecided { edition = Self.noEdition }
        guard setBook != nil || unattended, AppSettings.shared.continueDiscs || unattended, !importing, !working, !editionUndecided,
              doc.activity == nil, !doc.quitting, cd != nil, let toc else { return }
        let toGo = setRemaining.isEmpty ? "" : " Still to go: \(CDRip.discList(setRemaining))."
        // Its number in the book is ripping in the other drive: with no number of its own it
        // takes the next free one; otherwise it waits (the drive watcher ejects it).
        if doc.reservedDiscs(of: targetBook?.id).contains(disc), knownDisc(for: targetBook) == nil, let book = targetBook {
            disc = book.nextDisc(excluding: doc.reservedDiscs(of: book.id))
        }
        if let elsewhere = ripsElsewhere {
            if unattended { skipUnattended(elsewhere + ": ejected.") } else { errorText = elsewhere + ".\(toGo)" }
            return
        }
        if unattended {
            // Another book's disc ends the set in progress and goes to its own book.
            if let match, let book = targetBook, setBook != nil, !book.metadata.title.isEmpty, !Self.sameBook(match, book) {
                setBook = nil
                target = defaultTarget()
            }
            if let held = holder(of: toc.key) {
                skipUnattended(heldText(held) + ": ejected.")
                return
            }
            if has(disc: disc, in: targetBook) {
                skipUnattended("Disc \(disc) is already in \(bookLabel): ejected.\(toGo)")
                return
            }
            if title.trimmingCharacters(in: .whitespaces).isEmpty, targetBook == nil {
                let name = cd?.ownName ?? ""
                title = name.isEmpty ? "Unknown CD " + Date().formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute()) : name
            }
            // A disc under the wrong number is worse than one that waits to be told its own.
            guard discNumberKnown else { askNumber(); return }
            rip()
            return
        }
        if let match, let book = targetBook, !book.metadata.title.isEmpty, !Self.sameBook(match, book) {
            errorText = "This disc seems to be from “\(match.bookTitle)”, not \(bookLabel). "
                + "If that's wrong, choose Don't Use Disc Information and Import."
            doc.requestedSheet = .importCD
            return
        }
        if let held = holder(of: toc.key) {
            errorText = heldText(held) + ".\(toGo)"
            return
        }
        if has(disc: disc, in: targetBook) {
            errorText = "Disc \(disc) is already in \(bookLabel).\(toGo)"
            return
        }
        guard discNumberKnown else {
            askNumber()
            doc.requestedSheet = .importCD
            return
        }
        rip()
    }

    /// Whether the disc in the drive is the one just imported, still there: says so, and what to
    /// put in next. The drive watcher tries once more to eject one the drive held on to.
    private func sayLeftIn() -> Bool {
        guard let left = leftIn, cd != nil, !importing, toc?.key == left.key, left.why == nil || !unattended else { return false }
        disc = left.disc
        let toGo = setRemaining
        var said = "Disc \(left.disc) is imported"
        if let why = left.why { said += ", but the disc couldn't be ejected: \(why.hasSuffix(".") ? String(why.dropLast()) : why)" }
        said += ". Take it out"
        if toGo.count == 1 {
            said += " and insert disc \(toGo[0]), the last one of \(bookLabel)."
        } else if setBook != nil {
            said += " and insert another disc of \(bookLabel)." + (toGo.isEmpty ? "" : " Still to go: \(CDRip.discList(toGo)).")
        } else {
            said += "."
        }
        if left.why == nil { said += " To have discs ejected by themselves, turn on “Eject each CD when it's imported” in Settings → CDs." }
        errorText = said
        return true
    }

    /// The drive watcher leaves a disc it won't rip: it says why and ejects it (the disc being
    /// set up, or the one given), so the next can go in.
    private func skipUnattended(_ reason: String, disc given: AudioCD? = nil) {
        errorText = reason
        guard let cd = given ?? cd else { return }
        do { try Plugins.discReader.eject(cd) } catch {
            errorText = reason + " It couldn't be ejected: \(error.localizedDescription)"
        }
    }

    /// Continues a disc whose rip was cut short, with what was chosen when it started; when
    /// other work is running, once it ends.
    private func continuePaused(_ paused: RipJournal) {
        guard doc.activity == nil, !doc.quitting, !importing, cd != nil else { return }
        setBook = paused.bookID
        target = paused.bookID.uuidString
        title = paused.title
        author = paused.author
        disc = paused.plan.disc
        discCountText = paused.plan.discCount.map(String.init) ?? ""
        let wanted = Set(paused.plan.tracks.map(\.number))
        for i in tracks.indices { tracks[i].include = wanted.contains(tracks[i].number) }
        doc.status = StatusNote(text: "\(paused.label) continues · \(paused.progress)")
        rip()
    }

    /// Rips the disc into its book. The window closes; the status display follows the rip.
    package func rip() {
        guard let cd else { return }
        errorText = nil
        if doc.requestedSheet == .importCD { doc.requestedSheet = nil }
        let plan = CDImport(tracks: tracks.filter(\.include), asSingleFile: asSingleFile, settings: settings, lossless: lossless,
                            stereo: stereo, bookID: target == Self.newBook ? nil : UUID(uuidString: target),
                            title: title, author: author, narrator: narrator, disc: disc, discCount: discCount,
                            match: match,
                            toc: toc, edition: chosenEdition, coverURL: cover?.candidate.imageURL, music: music)
        let imported = discLabel, bookName = bookLabel, number = disc, key = toc?.key
        let started = doc.importCD(cd, plan) { [weak self] outcome in
            guard let self else { return }
            // What the book still needs, now that this disc is in (without discs still ripping
            // in the other drive).
            let book: Book? = if case .imported(let id, _) = outcome { doc.data.books.first { $0.id == id } } else { nil }
            let reserved = doc.reservedDiscs(of: book?.id)
            let remaining = (book?.missingDiscs ?? []).filter { !reserved.contains($0) }
            let count = book?.discCount
            notify(outcome, disc: imported, book: bookName, remaining: remaining, count: count, ripping: !reserved.isEmpty)
            guard case .imported(let bookID, _) = outcome else {
                // A book that got nothing is gone: its set ends.
                if let setBook, doc.data.bookIndex(of: setBook) == nil { self.setBook = nil }
                // The drive watcher doesn't leave a disc it couldn't read in the drive.
                if unattended, case .failed = outcome { skipUnattended("\(imported) of \(bookName) couldn't be ripped: ejected.", disc: cd) }
                continueIfReady()
                return
            }
            // A disc being set up in the other drive for another book keeps its book and number.
            let slotFree = self.cd == nil || self.cd?.url == cd.url
            if slotFree || target == bookID.uuidString {
                setBook = bookID
                if target != bookID.uuidString { target = bookID.uuidString }
            }
            if let count, remaining.isEmpty, reserved.isEmpty {
                doc.status = StatusNote(text: "All \(count) discs of \(bookName) are in · "
                                        + (doc.chapterHearing.isHearing(bookID) ? "finding its chapters" : "ready to create"))
                if setBook == bookID { setBook = nil }
            }
            if slotFree { disc = book?.nextDisc(excluding: reserved) ?? disc + 1 }
            // While it was ripped the disc wasn't this session's to show. A disc that stays in
            // the drive (not ejected, or the drive kept it) is the disc in the drive again, so
            // that it can be ejected by hand.
            if AppSettings.shared.ejectAfterCD {
                do { try Plugins.discReader.eject(cd) } catch {
                    leftIn = key.map { LeftIn(url: cd.url, key: $0, disc: number, why: error.localizedDescription) }
                    refresh()
                    errorText = "The disc couldn't be ejected: \(error.localizedDescription)"
                }
            } else {
                leftIn = key.map { LeftIn(url: cd.url, key: $0, disc: number) }
                refresh()
            }
            continueIfReady()
        }
        // The set goes on from this book at once, so a disc of it in the other drive goes in
        // the same book while this one rips; the session moves on to that disc.
        if let started {
            doc.rip(of: cd)?.askedBy = askedBy
            setBook = started
            if target != started.uuidString { target = started.uuidString }
            if let book = doc.data.books.first(where: { $0.id == started }) {
                disc = book.nextDisc(excluding: doc.reservedDiscs(of: started))
            }
            refresh()
        }
    }

    /// Tells the person, who may be away from the Mac while a disc rips, that it's time for
    /// another disc (and which are still to go), that the set is complete, or that something
    /// went wrong.
    private func notify(_ outcome: CDImportOutcome, disc label: String, book: String, remaining: [Int], count: Int?, ripping: Bool = false) {
        guard AppSettings.shared.notifyAfterCD else { return }
        switch outcome {
        case .canceled, .paused:
            return
        case .failed:
            doc.front.notify(title: "\(label) couldn't be imported", body: "Open SonusLibri to see what went wrong with \(book).")
        case .imported(_, let skipped):
            let problems = skipped.isEmpty ? "" : " \(Format.counted(skipped.count, "track")) couldn't be read."
            if ripping, remaining.isEmpty {
                doc.front.notify(title: "\(label) is imported", body: "The last disc of \(book) is ripping in the other drive.\(problems)")
            } else if let count, remaining.isEmpty {
                doc.front.notify(title: "All \(count) discs are imported", body: "\(book) is ready.\(problems)")
            } else if remaining.count == 1 {
                doc.front.notify(title: "\(label) is imported", body: "Insert disc \(remaining[0]), the last one of \(book).\(problems)")
            } else if !remaining.isEmpty {
                doc.front.notify(title: "\(label) is imported",
                                     body: "Insert another disc of \(book): \(CDRip.discList(remaining)) to go.\(problems)")
            } else {
                doc.front.notify(title: "\(label) is imported", body: "Insert the next disc of \(book).\(problems)")
            }
        }
    }

    /// Ends the set in progress (the window's "Stop Asking for Discs").
    package func endSet() {
        setBook = nil
    }

    /// For pictures of the edition choice without a disc (`--demo-books editions`).
    package func demo(title: String, author: String) {
        target = Self.newBook
        self.title = title
        self.author = author
        findEditions()
    }
}
