import Foundation
import Observation
import AudiobookCore
/// Listens for chapter headings in the background, one stored file at a time: each audiobook
/// disc as soon as it is ripped (while the next one goes in; Settings → CDs), and the books Find
/// Chapters is asked for when several are selected or other work is running. What is heard is
/// kept with each file (`AudioFile.heard`) and checked against the rest of the book when it is
/// shown (numbers said alone run on from disc to disc; a heading heard twice counts once). Books
/// asked for go to Review when they are heard, to be used after a look; nothing changes
/// a book's chapters by itself. Music discs aren't heard.
@MainActor
@Observable
package final class ChapterHearing {
    private struct Item {
        var book: UUID
        var file: UUID
        /// Heard even when it was heard before in the book's language (Analyse Again).
        var again = false
        /// Only the start of the file is heard, for the book's opening (a book being prepared).
        var openingOnly = false
    }

    /// How far a book asked for has got: files heard (or found heard already) of its files.
    package struct Progress: Equatable {
        package var done: Int
        package var total: Int
    }

    @ObservationIgnored private weak var doc: LibraryEngine?
    private var waiting: [Item] = []
    /// The book whose file is being heard now.
    package private(set) var current: UUID?
    /// Books Find Chapters was asked for that are still being heard, in the order asked.
    package private(set) var asked: [UUID] = []
    package private(set) var progress: [UUID: Progress] = [:]
    /// Books asked for whose headings are heard, waiting for Review to be used or set
    /// aside, in the order they were done.
    package private(set) var toReview: [UUID] = []
    /// The file being heard now, how far it is heard (0…1), and the headings heard in it so far
    /// (their times from its start), for the status display and the queue.
    private(set) var currentFile: UUID?
    package private(set) var currentFileName = ""
    private(set) var fileFraction = 0.0
    private(set) var liveHeadings: [HeardChapter] = []
    /// Counts the files heard, so word from a file that is done changes nothing.
    @ObservationIgnored private var fileSerial = 0
    /// Books being prepared by themselves (added from files, or a CD set being ripped) until
    /// their preparation settles: they are analysed and looked up, and wait for their review
    /// only when there is something to offer.
    package private(set) var automatic: Set<UUID> = []
    /// How many of the books prepared by themselves in this run have something to review.
    @ObservationIgnored private var readied = 0
    /// Books asked for with at least one file heard in this run, not taken from before.
    @ObservationIgnored private var heardNow: Set<UUID> = []

    /// How far a book is heard (0…1), with the part of the file being heard now.
    package func fraction(of book: UUID) -> Double? {
        guard let progress = progress[book] else { return current == book ? fileFraction : nil }
        return min((Double(progress.done) + (current == book ? fileFraction : 0)) / Double(max(progress.total, 1)), 1)
    }

    /// The headings heard in a book so far, placed in the book: those of the files heard, and
    /// those coming in from the file being heard now, placed as they will be once it is heard
    /// (each piece of the stored file taking the headings in its stretch).
    package func headingsSoFar(in book: Book) -> [HeardChapter] {
        let files = book.chapters.flatMap(\.files)
        let language = files.lazy.compactMap(\.heard?.language).first
        var known = ChapterSpotter.heardBefore(book.chapters, language: language).known
        if current == book.id, let currentFile, !liveHeadings.isEmpty,
           let stored = files.first(where: { $0.id == currentFile })?.storedName {
            var at = 0.0
            for file in files {
                if file.storedName == stored { known += ChapterSpotter.place(liveHeadings, in: file, at: at) }
                at += file.duration
            }
        }
        return ChapterSpotter.tidied(known, language: language)
    }

    private func heardSome(_ serial: Int, fraction: Double) {
        guard serial == fileSerial else { return }
        let fraction = min(max(fraction, 0), 1)
        if fraction - fileFraction > 0.004 { fileFraction = fraction }
    }

    private func heardHeadings(_ serial: Int, _ headings: [HeardChapter]) {
        guard serial == fileSerial, headings.count != liveHeadings.count else { return }
        liveHeadings = headings
    }

    /// Chapters are named with the titles the reader says, in books that have them (Review).
    package var spokenTitles = true
    /// The headings left out and renamed in each book waiting for Review, until they
    /// are used or turned down.
    package var edits: [UUID: HeadingEdits] = [:]
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var hearing: Task<HeardInFile, any Error>?
    /// The book taken out of the queue while its file was being heard.
    @ObservationIgnored private var stopped: UUID?
    /// The languages the recogniser in use hears, kept until another is chosen.
    @ObservationIgnored private var languages: (recogniser: String?, list: [ChapterListener.Language])?
    /// Files of a book that couldn't be heard, and why the last one couldn't.
    package private(set) var missed: [UUID: (count: Int, reason: String)] = [:]

    package init(doc: LibraryEngine) { self.doc = doc }

    /// Whether a book still has files to be heard.
    package func isHearing(_ book: UUID) -> Bool { current == book || waiting.contains { $0.book == book } }

    /// Books with files waiting to be heard after the one being heard now, in queue order.
    package var waitingBooks: [UUID] {
        var seen: Set<UUID> = current.map { [$0] } ?? []
        return waiting.map(\.book).filter { seen.insert($0).inserted }
    }

    /// A ripped disc's tracks, after the files already waiting.
    package func hear(_ files: [UUID], ofBook book: UUID) {
        guard ChapterListener.isOffered else { return }
        enqueue(files.map { Item(book: book, file: $0) })
    }

    /// Added books are prepared: each one's opening is heard first (the first minute of its first
    /// file, before any file waiting to be analysed in full), so every book added together is
    /// recognised and looked up within minutes; then each book's files are analysed for chapters
    /// as Find Chapters queues them. With detecting turned off in Settings no opening is
    /// heard, and the book is looked up by its title and author as they are.
    func prepare(inBooks ids: [UUID]) {
        guard let doc else { return }
        let fresh = ids.filter { id in !asked.contains(id) && doc.data.books.contains { $0.id == id && !$0.chapters.isEmpty } }
        guard !fresh.isEmpty else { return }
        var openings: [Item] = []
        for id in fresh {
            guard let first = doc.data.books.first(where: { $0.id == id })?.chapters.first?.files.first else { continue }
            if AppSettings.shared.detectBookDetails, first.heard == nil, ChapterListener.isOffered {
                openings.append(Item(book: id, file: first.id, openingOnly: true))
            } else {
                doc.lookUp(book: id)
            }
        }
        waiting.insert(contentsOf: openings, at: waiting.firstIndex { !$0.openingOnly } ?? waiting.count)
        automatic.formUnion(fresh)
        findChapters(inBooks: fresh, quietly: true)
        let names = fresh.count == 1 ? "“\(title(of: fresh[0], in: doc))”" : "\(fresh.count) books"
        doc.status = StatusNote(text: "Preparing \(names): details and chapters · Review shows \(fresh.count == 1 ? "it" : "each") when it is ready")
    }

    /// A CD set being ripped is prepared as added books are: its discs are analysed as they
    /// are ripped, and it waits for its review once the last is in.
    package func joinAutomatic(_ id: UUID) { automatic.insert(id) }

    /// A book's preparation has settled (`LibraryEngine.settleReview`): `ready` when it has
    /// something to review. Returns how many books became ready once the last one settles.
    package func settled(_ id: UUID, ready: Bool) -> Int? {
        guard automatic.remove(id) != nil else { return nil }
        if ready { readied += 1 }
        guard automatic.isEmpty else { return nil }
        defer { readied = 0 }
        return readied
    }

    /// "Probably “Quiet Engines” by Tomas Reyes": what a book being prepared was recognised as,
    /// by the catalogues' match, else by what was heard at its start; nil when by neither.
    package func probably(_ book: Book) -> String? {
        guard let doc else { return nil }
        let found = doc.prepared(book)
        var title = "", author = ""
        if let match = found.suggested, found.notThisBook != true {
            title = BookSuggestion.bookTitle(match.title)
            author = BookSuggestion.bookAuthor(match.author)
        } else if let opening = doc.detectedOpening(of: book) {
            title = opening.title ?? ""
            author = opening.author
        }
        guard !title.isEmpty else { return nil }
        return author.isEmpty ? "Probably “\(title)”" : "Probably “\(title)” by \(author)"
    }

    /// A book shown as part way through its preparation (`--demo-books preparing`).
    package func showPreparing(_ id: UUID, done: Int, total: Int) {
        automatic.insert(id)
        if !asked.contains(id) { asked.append(id) }
        progress[id] = Progress(done: done, total: total)
    }

    /// Find Chapters for several books (or one while other work runs): each book's files not
    /// heard yet in its language by the model now chosen are heard in turn (every file when
    /// `again`), and the book goes to Review. `quietly` for books being prepared, which say so themselves.
    package func findChapters(inBooks ids: [UUID], again: Bool = false, quietly: Bool = false) {
        guard let doc, ChapterListener.isOffered else { return }
        var added = 0
        for id in ids where !asked.contains(id) {
            guard let book = doc.data.books.first(where: { $0.id == id }), !book.chapters.isEmpty else { continue }
            // One item per stored file: the pieces of a file cut at chapters are heard once.
            var stored = Set<String>()
            let files = book.chapters.flatMap(\.files).filter { stored.insert($0.storedName).inserted }
            // Heard in part, by a version that didn't note by what: going on might leave half the
            // book to a model since replaced, so it is heard from its start.
            let anew = !quietly && ChapterSpotter.heardInBook(book.chapters) == nil
            let queued = Set(waiting.filter { $0.book == id && !$0.openingOnly }.map(\.file))
            toReview.removeAll { $0 == id }
            edits[id] = nil
            doc.keepHeadingsSetAside(false, inBook: id)
            asked.append(id)
            progress[id] = Progress(done: 0, total: files.count)
            enqueue(files.filter { !queued.contains($0.id) }.map { Item(book: id, file: $0.id, again: again || anew && $0.heard != nil && $0.heard?.by == nil) })
            added += 1
        }
        guard added > 0, !quietly else { return }
        doc.status = StatusNote(text: added == 1 && asked.count == 1
                                ? "Analysing “\(title(of: asked[0], in: doc))” for chapters · Review shows them when it is done"
                                : "Analysing \(asked.count) books for chapters · Review shows them as each is done")
    }

    /// Takes a book out of the queue, stopping the file being heard when it is that book's.
    /// What was heard of it already stays with its files.
    package func stop(_ book: UUID) {
        heardNow.remove(book)
        // The last book still being prepared: those that settled before it are ready.
        if let ready = settled(book, ready: false) { doc?.announceReady(ready) }
        waiting.removeAll { $0.book == book }
        asked.removeAll { $0 == book }
        progress[book] = nil
        if current == book {
            stopped = book
            hearing?.cancel()
        }
    }

    /// Takes every book out of the queue.
    func stopAll() {
        for book in (current.map { [$0] } ?? []) + waitingBooks { stop(book) }
    }

    /// Books whose files are heard already, put for Review as if just heard
    /// (`--demo-books chapters-found`).
    package func showFound(_ ids: [UUID]) {
        toReview += ids.filter { !toReview.contains($0) }
    }

    /// The headings heard in a book as they would be used: without those left out, with the
    /// names typed over those heard; nil while a file isn't analysed.
    package func headings(for book: Book) -> [HeardChapter]? {
        guard let heard = ChapterSpotter.heardInBook(book.chapters)?.headings else { return nil }
        return edits[book.id]?.applied(to: heard) ?? heard
    }

    /// The chapters a book would get from them, named with the titles the reader says when
    /// that is chosen and the book has them.
    package func chapters(for book: Book) -> [SourceChapter] {
        guard let heard = ChapterSpotter.heardInBook(book.chapters)?.headings else { return [] }
        return ChapterSpotter.marks(edits[book.id]?.applied(to: heard) ?? heard, bookLength: book.duration,
                                    spokenTitles: spokenTitles && ChapterSpotter.hasSpokenTitles(heard))
    }

    /// A book's headings aren't wanted: it leaves Review and isn't offered again
    /// until Find Chapters is asked for it.
    package func turnDown(_ book: UUID) {
        setAside(book)
        doc?.keepHeadingsSetAside(true, inBook: book)
    }

    /// A book's headings were used, or put away, so it leaves Review.
    package func setAside(_ book: UUID) {
        toReview.removeAll { $0 == book }
        edits[book] = nil
        missed[book] = nil
        automatic.remove(book)
        // Used or put away: it doesn't wait for its review any more.
        doc?.keepPreparation(ofBook: book) { $0.awaitsReview = nil }
    }

    private func enqueue(_ items: [Item]) {
        waiting += items
        guard running == nil, !items.isEmpty else { return }
        running = Task { await work() }
    }

    /// Goes on with the files waiting, after the queue was paused.
    package func resume() {
        guard running == nil, !waiting.isEmpty else { return }
        running = Task { await work() }
    }

    private func work() async {
        // A paused queue stops here after the file being heard; `resume` picks it up again.
        while !waiting.isEmpty, let doc, !doc.quitting, !doc.queuePaused {
            let next = waiting.removeFirst()
            current = next.book
            await hear(next, in: doc)
            current = nil
            let wasStopped = stopped == next.book
            stopped = nil
            if !wasStopped, !waiting.contains(where: { $0.book == next.book }) { finished(next.book, in: doc) }
        }
        running = nil
    }

    /// Hears one file (where it is now: it may have moved into its book's folder since it was
    /// queued) in the book's language, unless it was heard in it already, and keeps what was
    /// heard with it and the other pieces of the same file.
    private func hear(_ item: Item, in doc: LibraryEngine) async {
        defer { if !item.openingOnly { progress[item.book]?.done += 1 } }
        guard let book = doc.data.books.first(where: { $0.id == item.book }),
              let file = book.chapters.lazy.flatMap(\.files).first(where: { $0.id == item.file }) else { return }
        // Which model it is counts too: an English-only one hears less.
        let using = ChapterListener.recogniser?.hears
        if languages == nil || languages?.recogniser != using { languages = (using, await ChapterListener.languages()) }
        guard stopped != item.book else { return }
        guard let language = ChapterListener.preferred(in: languages?.list ?? [], bookLanguage: book.metadata.language) else {
            note(item.book, "this Mac has no speech recognition")
            return
        }
        if item.openingOnly {
            await hearOpening(of: file, in: book, language: language, doc: doc)
            return
        }
        // Analysed already in this language, by the finder as it is now and the model now chosen.
        guard item.again || file.heard?.language != language.id || file.heard?.isCurrent != true
                || (file.heard?.by ?? using) != using else { return }
        heardNow.insert(item.book)
        let url = doc.audioURL(file), name = file.name
        // The whole stored file is heard, however many chapters use pieces of it.
        let length = max(book.chapters.lazy.flatMap(\.files).filter { $0.storedName == file.storedName }
            .map { $0.startInFile + $0.duration }.max() ?? file.duration, 1)
        fileSerial += 1
        let serial = fileSerial
        currentFile = item.file
        currentFileName = name
        fileFraction = 0
        liveHeadings = []
        defer {
            fileSerial += 1
            currentFile = nil
            currentFileName = ""
            fileFraction = 0
            liveHeadings = []
        }
        let heard: @Sendable (Double) -> Void = { [weak self] seconds in
            Task { @MainActor in self?.heardSome(serial, fraction: seconds / length) }
        }
        let candidates: @Sendable ([HeardChapter]) -> Void = { [weak self] headings in
            Task { @MainActor in self?.heardHeadings(serial, headings) }
        }
        let detect = AppSettings.shared.detectBookDetails
        let afterPauses = AppSettings.shared.listenAfterPauses
        // The title, author and reader are said at the start of the book's first file, and its
        // first chapter may begin after them with little pause.
        let opens = book.chapters.first?.files.first?.storedName == file.storedName
        let start = opens ? ListeningPlan.bookStart : ListeningPlan.fileStart
        // A detached task doesn't see the recogniser chosen around this work (a test's), only the
        // program's: the one that is on now goes with it.
        let recogniser = ChapterListener.recogniser
        let task = Task.detached(priority: .utility) {
            try await ChapterListener.with(recogniser: recogniser) {
                try await ChapterListener.heard(in: url, name: name, language: language, detectOpening: detect, afterPauses: afterPauses,
                                                start: start, onHeard: heard, onCandidates: candidates)
            }
        }
        hearing = task
        defer { hearing = nil }
        do {
            var heard = try await task.value
            // The opening heard alone before (a book being prepared) is kept as it stands now,
            // its names' spelling put right since.
            if let earlier = doc.data.books.first(where: { $0.id == item.book })?.chapters.lazy.flatMap(\.files)
                .first(where: { $0.id == item.file })?.heard, earlier.openingOnly == true, let opening = earlier.opening {
                heard.opening = opening
            }
            heard.by = using
            doc.keepHeard(heard, likeFile: item.file)
            // Names said at the start of the book are put right from names known, and the book
            // is looked up in the catalogues: by what was said, else by its title and author.
            if heard.opening != nil || opens { doc.lookUp(book: item.book) }
        } catch {
            // A book taken out of the queue stops its file part way; that isn't a failure.
            if stopped != item.book { note(item.book, error.localizedDescription) }
        }
    }

    /// Hears the start of a book's first file for its opening, keeps it with the file, and has
    /// the book looked up. A file that can't be heard is left for the full analysis to report.
    private func hearOpening(of file: AudioFile, in book: Book, language: ChapterListener.Language, doc: LibraryEngine) async {
        guard file.heard == nil else { return }
        let url = doc.audioURL(file), name = file.name
        currentFile = file.id
        currentFileName = name
        defer {
            currentFile = nil
            currentFileName = ""
        }
        let recogniser = ChapterListener.recogniser
        let task = Task.detached(priority: .utility) {
            try await ChapterListener.with(recogniser: recogniser) { try await ChapterListener.opening(in: url, name: name, language: language) }
        }
        hearing = task
        defer { hearing = nil }
        if let heard = try? await task.value, stopped != book.id { doc.keepHeard(heard, likeFile: file.id) }
        if stopped != book.id { doc.lookUp(book: book.id) }
    }

    private func note(_ book: UUID, _ reason: String) {
        missed[book] = ((missed[book]?.count ?? 0) + 1, reason)
    }

    private func title(of book: UUID, in doc: LibraryEngine) -> String {
        doc.data.books.first { $0.id == book }?.displayTitle ?? "Untitled Book"
    }

    /// The last file of a book is heard. A book asked for goes to Review (which opens
    /// when the last book asked for is done); a ripped set says on the status line (and in a
    /// notification) how many headings were heard, once all its discs are in.
    private func finished(_ bookID: UUID, in doc: LibraryEngine) {
        guard let book = doc.data.books.first(where: { $0.id == bookID }) else {
            asked.removeAll { $0 == bookID }
            progress[bookID] = nil
            missed[bookID] = nil
            automatic.remove(bookID)
            return
        }
        // Every file heard: the book's length and headings are known, for a catalogue's chapter list.
        doc.suggestChapters(inBook: bookID)
        if automatic.contains(bookID) {
            // Prepared by itself: it waits for its review once the catalogues have answered, and
            // only when there is something to show (`settleReview` says so, once for all of them).
            let asked = asked.contains(bookID)
            self.asked.removeAll { $0 == bookID }
            progress[bookID] = nil
            heardNow.remove(bookID)
            if asked || !book.awaitsMoreDiscs {
                if !toReview.contains(bookID) { toReview.append(bookID) }
                doc.settleReview(ofBook: bookID)
            }
            if asked { return }
        }
        let heard = ChapterSpotter.heardInBook(book.chapters)?.headings
        let count = heard?.count ?? 0
        let headings = "\(Format.counted(count, "chapter heading"))"
        if asked.contains(bookID) {
            asked.removeAll { $0 == bookID }
            progress[bookID] = nil
            toReview.append(bookID)
            // Every file was heard before: what was heard then is shown at once, and saying so
            // tells why nothing was listened to (Review can analyse it again).
            let before = heardNow.remove(bookID) == nil
            if asked.isEmpty {
                let books = toReview.count
                doc.status = StatusNote(text: books == 1 && before
                                        ? "“\(book.displayTitle)” was analysed before: \(headings) heard · click Review to see them or analyse it again"
                                        : books == 1 ? "“\(book.displayTitle)”: \(headings) heard · click Review to see them"
                                        : "\(books) books ready to review · click Review to see them")
                if !doc.front.isInFront, AppSettings.shared.notifyHeard {
                    doc.front.notify(title: "Ready to review", body: books == 1
                                         ? "\(book.displayTitle): \(headings). Review shows them, ready to use."
                                         : "\(books) books are analysed. Review shows what was found, ready to use.")
                }
            } else {
                doc.status = StatusNote(text: "“\(book.displayTitle)”: \(headings) heard · \(asked.count) more to analyse")
            }
            return
        }
        guard book.discCount != nil, book.missingDiscs.isEmpty else { return }
        let problem = missed.removeValue(forKey: bookID).map { missed in
            " · \(Format.counted(missed.count, "track")) couldn't be analysed (\(missed.reason))"
        } ?? ""
        let title = "“\(book.displayTitle)”"
        let found = count == 0
            ? "\(title): no chapter headings heard while ripping (the reader may not say them)"
            : "\(title): \(headings) heard while ripping · Review shows them, ready to use"
        doc.status = StatusNote(text: found + problem)
        if AppSettings.shared.notifyHeard, count > 0 {
            doc.front.notify(title: "Chapters heard in \(title)",
                                 body: "\(headings). Review shows them, ready to use as chapter marks.")
        }
    }
}
