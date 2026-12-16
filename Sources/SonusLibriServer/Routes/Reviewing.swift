import Foundation
import Hummingbird
import AudiobookCore
import AudiobookEngine

/// What finds things for books in the background: which books wait for their review, which are
/// being listened to and how far, and whether listening is offered at all.
struct FindingView: Encodable {
    struct Hearing: Encodable {
        var book: UUID
        /// 0…1, with the part of the file being heard now.
        var fraction: Double?
        var now: Bool
    }

    /// A chapter beginning heard, for the Queue.
    struct Found: Encodable {
        var title: String
        /// Seconds from the book's start.
        var start: Double
        /// The words heard there.
        var heard: String
    }

    var canListen: Bool
    /// Why listening isn't offered, and what to do about it.
    var whyNot: String?
    /// Books prepared or listened to, waiting to be looked at.
    var review: [UUID]
    var hearing: [Hearing]
    /// The file being heard now.
    var file: String?
    /// Where it is heard, when a Mac has a part in it: "Listening on your Mac".
    var place: String?
    /// The chapters heard so far in the book being listened to now.
    var found: [Found]
    /// Books the catalogues are being asked about.
    var lookingUp: [UUID]
}

/// A book's review: what was found for it, to be used or set aside.
struct ReviewView: Encodable {
    struct List: Encodable {
        var source: String
        var recording: String
        var count: Int
        /// "same length", or how much longer or shorter the recording is than the book.
        var length: String
        var sameLength: Bool
    }

    struct Option: Encodable {
        var id: String
        var title: String
    }

    /// What the Title and Author fields start with.
    var title: String
    var author: String
    var match: OrNull<BookResult>
    /// What the reader says at the start.
    var opening: OrNull<HeardOpening>
    var list: OrNull<List>
    /// Whether every file was analysed for headings.
    var analysed: Bool
    /// How many chapters the headings heard make, as they would be used.
    var found: Int
    var heardNote: String
    /// Why the headings heard may not be the chapters (numbers missing from their run).
    var concerns: [String]
    /// What can be done about the chapters, the best first.
    var options: [Option]
    var lookingUp: Bool
    var hearing: Bool
}

struct HeadingsView: Encodable {
    struct Heading: Encodable {
        var id: UUID
        var title: String
        var start: Double
        var heard: String
        var skipped: Bool
        /// The name typed over the one heard.
        var name: String?
    }

    var headings: [Heading]
    var spokenTitles: Bool
    var hasSpokenTitles: Bool
}

struct ComparisonView: Encodable {
    struct Side: Encodable {
        var index: Int
        var title: String
        var start: Double
    }

    struct Line: Encodable {
        var ours: OrNull<Side>
        var theirs: OrNull<Side>
        /// How much later the catalogue's chapter starts, when both have it.
        var offset: OrNull<Double>
        var sameName: Bool
        /// Where in the book a chapter only the catalogue has would begin if added (compared by time).
        var at: OrNull<Double>
    }

    var source: String
    var recording: String
    var lines: [Line]
    /// How well the two agree, in a sentence.
    var summary: String
}

extension ComparisonView {
    /// The book's chapters beside a catalogue's list: by time, or in order when only the names would be used.
    init(book: Book, marks: [SourceChapter], source: String, recording: String, inOrder: Bool) {
        let ours = ChapterComparison.timeline(book.chapters)
        let matches = ChapterComparison.compare(ours: ours, theirs: marks, inOrder: inOrder)
        lines = matches.enumerated().map { index, line in
            Line(ours: OrNull(line.ours.map { .init(index: $0, title: ours[$0].title, start: ours[$0].start) }),
                 theirs: OrNull(line.theirs.map { .init(index: $0, title: marks[$0].title, start: marks[$0].start) }),
                 offset: OrNull(line.ours != nil && line.theirs != nil ? line.offset : nil), sameName: line.sameName,
                 at: OrNull(inOrder ? nil : ChapterComparison.startInBook(ofLine: index, in: matches, theirs: marks)))
        }
        summary = ChapterComparison.summary(matches, source: source, inOrder: inOrder)
        self.source = source
        self.recording = recording
    }
}

extension EngineServer {
    static let noRecogniser = "No speech recogniser is switched on, so chapters can't be found by listening. Settings → Plugins has them; a speech model is needed too."

    static let noMac = "Chapters are listened to on your Mac, and it hasn't connected yet. Open SonusLibri on it, with its listening shared."

    private var whyNoListening: String { mac.isWanted ? Self.noMac : Self.noRecogniser }

    func findingView() -> FindingView {
        let hearing = engine.chapterHearing
        let offered = ChapterListener.isOffered
        let books = (hearing.current.map { [$0] } ?? []) + hearing.waitingBooks
        let found = engine.data.books.first { $0.id == hearing.current }.map(hearing.headingsSoFar) ?? []
        return FindingView(canListen: offered, whyNot: offered ? nil : whyNoListening, review: engine.booksToReview,
                           hearing: books.map { .init(book: $0, fraction: hearing.fraction(of: $0), now: hearing.current == $0) },
                           file: hearing.current == nil ? nil : hearing.currentFileName, place: macs.whereHeard,
                           found: found.map { .init(title: $0.name(withSpokenTitle: true), start: $0.start, heard: $0.heard) },
                           lookingUp: engine.data.books.map(\.id).filter(engine.isLookingUp))
    }

    func reviewView(of book: Book) -> ReviewView {
        let found = engine.prepared(book)
        let hearing = engine.chapterHearing
        let all = book.headingsSetAside == true ? [] : ChapterSpotter.heardInBook(book.chapters)?.headings
        let marks = (all?.isEmpty ?? true) ? 0 : hearing.chapters(for: book).count
        let list = engine.suggestedChapters(for: book)
        let concerns = marks > 0 ? ChapterSpotter.gaps(in: hearing.headings(for: book) ?? []) : []
        let options = ReviewChapters.choices(headings: marks, listCount: list?.marks.count, chapterCount: book.chapters.count,
                                             existing: engine.existingChapters(of: book), concerns: !concerns.isEmpty)
        let fields = engine.reviewFields(for: book)
        let shownList = list.map { list in
            let length = ReviewChapters.lengthNote(bookSeconds: book.duration, recordingSeconds: list.marks.last.map { $0.start + $0.duration } ?? 0)
            return ReviewView.List(source: list.source, recording: list.recording, count: list.marks.count, length: length.text, sameLength: length.same)
        }
        return ReviewView(title: fields.title, author: fields.author, match: OrNull(found.notThisBook == true ? nil : found.suggested),
                          opening: OrNull(engine.detectedOpening(of: book)), list: OrNull(shownList), analysed: all != nil, found: marks,
                          heardNote: ReviewChapters.heardNote(found: marks, analysed: all != nil, putAway: book.headingsSetAside == true),
                          concerns: concerns,
                          options: options.map { .init(id: $0.rawValue, title: $0.title(source: list?.source, headings: marks, listCount: list?.marks.count ?? 0)) },
                          lookingUp: engine.isLookingUp(book.id), hearing: hearing.isHearing(book.id))
    }

    private func bookAsked(_ id: String) throws -> Book {
        guard let id = UUID(uuidString: id) else { throw Asked.wrong("That isn't a book's id.") }
        guard let book = engine.data.books.first(where: { $0.id == id }) else { throw Asked.missing("There is no such book in the library.") }
        return book
    }

    private func reviewAnswer(_ id: String) throws -> Response { try json(reviewView(of: try bookAsked(id))) }

    private func headingsAnswer(_ id: String) throws -> Response {
        let book = try bookAsked(id)
        let hearing = engine.chapterHearing
        let all = book.headingsSetAside == true ? [] : ChapterSpotter.heardInBook(book.chapters)?.headings ?? []
        let edits = hearing.edits[book.id] ?? HeadingEdits()
        return try json(HeadingsView(headings: all.map { .init(id: $0.id, title: $0.title, start: $0.start, heard: $0.heard,
                                                               skipped: edits.skipped.contains($0.id), name: edits.names[$0.id]) },
                                     spokenTitles: hearing.spokenTitles, hasSpokenTitles: ChapterSpotter.hasSpokenTitles(all)))
    }

    private func comparison(_ id: String, inOrder: Bool) throws -> Response {
        let book = try bookAsked(id)
        guard let list = engine.suggestedChapters(for: book) else {
            throw Asked.cannot("No catalogue's chapter list has been found for this book yet. Its review searches for one.")
        }
        return try json(ComparisonView(book: book, marks: list.marks, source: list.source, recording: list.recording, inOrder: inOrder))
    }

    /// The review of a prepared book, listening for chapter headings, and comparing a book's
    /// chapters with a catalogue's.
    func addReviewRoutes(to router: Router<ServerContext>) {
        router.get("/api/books/{id}/review") { [self] _, context in try await reviewAnswer(context.parameters.get("id") ?? "") }
        router.get("/api/books/{id}/headings") { [self] _, context in try await headingsAnswer(context.parameters.get("id") ?? "") }
        router.get("/api/books/{id}/compare-chapters") { [self] request, context in
            try await comparison(context.parameters.get("id") ?? "", inOrder: request.uri.queryParameters.get("inOrder") == "true")
        }

        action(router, "/api/books/{id}/review/search") { asked in
            let book = try asked.book()
            let title = try asked.string("title"), author = asked.has("author") ? try asked.string("author") : ""
            guard !title.trimmingCharacters(in: .whitespaces).isEmpty, title.count <= 500, author.count <= 500 else {
                throw Asked.wrong("A title is needed to search for.")
            }
            guard !AppSettings.shared.searchedCatalogues.isEmpty else { throw Asked.cannot("No catalogue is switched on to search. Settings → Metadata lists them.") }
            let outcome = await asked.engine.searchAgain(title: title, author: author, inBook: book.id)
            return ["outcome": "\(outcome)"]
        }
        action(router, "/api/books/{id}/review/use") { asked in
            let book = try asked.book()
            guard let chapters = ReviewChapterChoice(rawValue: try asked.string("chapters")) else {
                throw Asked.wrong("“chapters” has to be one of: " + ReviewChapterChoice.allCases.map(\.rawValue).joined(separator: ", ") + ".")
            }
            let found = asked.engine.prepared(book)
            let fields = asked.engine.reviewFields(for: book)
            let match = try asked.bool("match", or: true) && found.notThisBook != true ? found.suggested : nil
            let use = ReviewUse(title: asked.has("title") ? try asked.string("title") : fields.title,
                                author: asked.has("author") ? try asked.string("author") : fields.author, match: match, chapters: chapters)
            guard await asked.engine.useReview(use, inBook: book.id) else { throw Asked.missing("The book isn't in the library any more.") }
            return [:]
        }
        action(router, "/api/books/{id}/review/not-this-book") { asked in
            asked.engine.setSuggestedBookAside(inBook: try asked.book().id)
            return [:]
        }
        // The chapters found and the catalogue's list are put away; Find Chapters brings the first back.
        action(router, "/api/books/{id}/review/dont-use") { asked in
            asked.engine.dontUseChapters(inBook: try asked.book().id)
            return [:]
        }

        action(router, "/api/books/{id}/headings") { asked in
            let book = try asked.book()
            let hearing = asked.engine.chapterHearing
            let known = Set((ChapterSpotter.heardInBook(book.chapters)?.headings ?? []).map(\.id))
            var edits = hearing.edits[book.id] ?? HeadingEdits()
            if asked.has("skipped") {
                let skipped = Set(try asked.ids("skipped"))
                guard skipped.isSubset(of: known) else { throw Asked.missing("That heading isn't one heard in this book.") }
                edits.skipped = skipped
            }
            if let names = asked.body["names"] as? [String: Any] {
                var typed: [UUID: String] = [:]
                for (key, value) in names {
                    guard let id = UUID(uuidString: key), known.contains(id) else { throw Asked.missing("That heading isn't one heard in this book.") }
                    guard let name = value as? String, name.count <= 500 else { throw Asked.wrong("A heading's name has to be text.") }
                    typed[id] = name
                }
                edits.names = typed
            }
            hearing.edits[book.id] = edits.isEmpty ? nil : edits
            if asked.has("spokenTitles") { hearing.spokenTitles = try asked.bool("spokenTitles") }
            return [:]
        }
        action(router, "/api/books/{id}/compare-chapters/add") { asked in
            let book = try asked.book()
            guard let list = asked.engine.suggestedChapters(for: book) else { throw Asked.cannot("No catalogue's chapter list has been found for this book yet.") }
            let index = try asked.int("index")
            guard ChapterComparison.missing(index, ours: ChapterComparison.timeline(book.chapters), theirs: list.marks) != nil else {
                throw Asked.missing("The book has that chapter already, or the list has no such chapter.")
            }
            try asked.open(book)
            asked.engine.addMissingChapter(index, of: list.marks)
            return [:]
        }

        action(router, "/api/listen") { asked in
            guard ChapterListener.isOffered else { throw Asked.cannot(asked.server.whyNoListening) }
            let books = try asked.ids("books")
            for id in books {
                guard !(try asked.book(id)).chapters.isEmpty else { throw Asked.cannot("A book with no audio can't be listened to.") }
            }
            // Again: every file is heard anew, whatever was heard of it before.
            if try asked.bool("again", or: false) { asked.engine.chapterHearing.findChapters(inBooks: books, again: true) } else {
                asked.engine.listenForChapters(in: books)
            }
            return [:]
        }
        action(router, "/api/listen/stop") { asked in
            for id in try asked.ids("books") { asked.engine.chapterHearing.stop(id) }
            return [:]
        }
        action(router, "/api/listen/use") { asked in
            let books = try asked.ids("books")
            for id in books { _ = try asked.book(id) }
            let details = asked.has("details") ? try asked.ids("details") : []
            let hearing = asked.engine.chapterHearing
            let before = Dictionary(uniqueKeysWithValues: asked.engine.data.books.map { ($0.id, $0.chapters) })
            let changed = asked.engine.useHeardChapters(in: books, details: details, spokenTitles: try asked.bool("spokenTitles", or: hearing.spokenTitles))
            // Used: the book doesn't wait for its review any more. One with no heading left to use still does.
            for book in asked.engine.data.books where books.contains(book.id) && before[book.id] != book.chapters { hearing.setAside(book.id) }
            return ["changed": changed]
        }
    }
}
