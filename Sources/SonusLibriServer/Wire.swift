import Foundation
import Hummingbird
import HTTPTypes
import AudiobookCore
import PlatformTools
import AudiobookEngine

/// The shapes pages get. Core's own types (a book with its chapters and files) go out as
/// they are kept in the library; what the engine works out from them goes beside them.
enum Wire {
    /// One line of JSON (events are lines), keys in order so that the same state is the same bytes.
    static func encode(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(value)
    }
}

struct StateView: Encodable {
    /// Counts up with every change sent to the pages.
    var revision: Int
    var library: LibraryView
    var activity: ActivityView?
    var rips: [ActivityView]
    /// Plugins at work that say what they are doing.
    var plugins: [PluginView]
    var queue: QueueView
    var status: StatusView?
    var alert: AlertView?
    var canUndo: Bool
    var canRedo: Bool
    /// What the engine has asked and nobody has answered yet.
    var questions: [Question]
    /// The drives, the disc being set up and the half-ripped discs.
    var discs: DiscsView
    /// Books waiting for review, being listened to or looked up; whether listening is offered.
    var finding: FindingView
    /// The services set up in Settings, and whether each is there.
    var services: [ServiceStatus]
    /// A newer version of the program, when there is one.
    var update: NewerVersion?

    // Nothing is left out when it is nil: a page reads "activity": null as "nothing is being done".
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(revision, forKey: .revision)
        try container.encode(library, forKey: .library)
        try container.encode(activity, forKey: .activity)
        try container.encode(rips, forKey: .rips)
        try container.encode(plugins, forKey: .plugins)
        try container.encode(queue, forKey: .queue)
        try container.encode(status, forKey: .status)
        try container.encode(alert, forKey: .alert)
        try container.encode(canUndo, forKey: .canUndo)
        try container.encode(canRedo, forKey: .canRedo)
        try container.encode(questions, forKey: .questions)
        try container.encode(discs, forKey: .discs)
        try container.encode(finding, forKey: .finding)
        try container.encode(services, forKey: .services)
        try container.encode(update, forKey: .update)
    }

    enum CodingKeys: String, CodingKey { case revision, library, activity, rips, plugins, queue, status, alert, canUndo, canRedo, questions, discs, finding, services, update }
}

struct LibraryView: Encodable {
    var name: String
    var books: [BookSummary]
}

/// A book as the library's list shows it.
struct BookSummary: Encodable {
    var id: UUID
    var title: String
    var author: String
    var narrator: String
    var series: String?
    var seriesNumber: String?
    /// The cover's picture, by its name among the library's pictures.
    var cover: String?
    var chapters: Int
    var seconds: Double
    /// "notCreated", "upToDate", "detailsChanged" or "audioChanged".
    var created: String
    /// Waiting to be made, or being made now.
    var queued: Bool
    var creating: Bool

    /// What it still lacks before it is a finished audiobook: "title", "author", "cover", "chapters".
    var issues: [String]
    /// The details beyond those that are still empty, by name ("Narrator", "Year").
    var detailsMissing: [String]
    /// The one thing to do next, when there is one.
    var nextStep: BookAction?
    var checklist: [ChecklistLine]
    /// Where its chapters stand, in words.
    var chapterText: String
    /// Added since the program started.
    var addedThisSession: Bool
    /// It waits in the review walk (the sidebar's To Review).
    var review: Bool
    var genres: [String]
    var year: Int?
    /// How many CDs it was ripped from.
    var discs: Int

    @MainActor init(_ book: Book, in engine: LibraryEngine, toReview: Set<UUID>) {
        id = book.id
        title = book.metadata.title
        author = book.metadata.author
        narrator = book.metadata.narratedBy
        series = book.metadata.seriesName
        seriesNumber = book.metadata.seriesNumber
        cover = book.coverArtName
        chapters = book.chapters.count
        seconds = book.duration
        created = book.createdState.name
        queued = engine.booksWaitingToBeCreated.contains(book.id)
        creating = engine.creatingBooks.contains(book.id)
        issues = book.issues(chapterState: engine.chapterState(of: book)).map { String(describing: $0) }
        detailsMissing = book.metadata.incompleteDetails.map(\.rawValue)
        nextStep = engine.nextStep(of: book).map(BookAction.init)
        checklist = ChecklistLine.lines(of: book, in: engine)
        chapterText = engine.chapterText(of: book)
        addedThisSession = engine.sessionBooks.contains(book.id)
        review = toReview.contains(book.id)
        genres = book.metadata.genres
        year = book.metadata.year
        discs = book.importedDiscs.count
    }
}

/// A book with everything in it.
struct BookView: Encodable {
    /// One of the files the book would be made into.
    struct Part: Encodable {
        var index: Int
        var start: Double
        var seconds: Double
        var chapters: Int
    }

    var book: Book
    var created: String
    var seconds: Double
    /// What Create would make of it with its output choices: the files, the sound in words
    /// ("AAC 64 kbps mono"), and about how large.
    var parts: [Part]
    var audio: String
    /// Said beside it when the book's own choice can't be made here and something else is.
    var audioNote: String?
    var estimatedBytes: Int64
    /// The details that still hold what a catalogue gave them, by catalogue.
    var sources: [Found]

    struct Found: Encodable {
        var source: String
        var fields: [String]
    }

    init(_ book: Book) {
        self.book = book
        created = book.createdState.name
        seconds = book.duration
        parts = book.plannedParts.map { Part(index: $0.index, start: $0.start, seconds: $0.duration, chapters: $0.chapters.count) }
        let files = book.chapters.flatMap(\.files)
        if book.joinsUnchanged {
            audio = "Files kept as they are"
        } else {
            let wanted = book.audiobookOptions.audio.resolved(for: files), encoders = MadeSound.encodersNow
            let summary = MadeSound.made(wanted, encoders: encoders).numbersSummary
            audio = book.audiobookOptions.levels ? summary + " · volume levelled" : summary
            audioNote = MadeSound.note(for: wanted, encoders: encoders)
        }
        estimatedBytes = book.estimatedOutputBytes
        // As `LibraryData.foundDetails` has it for the open book: a detail typed over since is
        // no longer the catalogue's.
        var found: [Found] = []
        for field in BookField.allCases {
            guard let detail = book.metadata.detailSources?[field.rawValue], !detail.value.isEmpty, detail.value == book.detailValue(field) else { continue }
            if let index = found.firstIndex(where: { $0.source == detail.source }) {
                found[index].fields.append(field.rawValue)
            } else {
                found.append(Found(source: detail.source, fields: [field.rawValue]))
            }
        }
        sources = found
    }
}

struct ActivityView: Encodable {
    /// "adding", "ripping", "creating" or "sending".
    var kind: String
    var title: String
    var step: String
    /// 0…1; nil while how far it is can't be told.
    var fraction: Double?
    var timeLeft: String?
    var canceled: Bool
    var resumable: Bool
    var discKey: String?
    var disc: Int?
    var bookID: UUID?
    /// The Mac a disc is ripped for.
    var askedBy: String?

    @MainActor init(_ activity: Activity) {
        switch activity.kind {
        case .adding: kind = "adding"
        case .ripping: kind = "ripping"
        case .creating: kind = "creating"
        case .sending: kind = "sending"
        }
        title = activity.title
        step = activity.step
        // Hundredths: a bar doesn't show less, and a page isn't sent every sample of progress.
        fraction = activity.fraction.map { ($0 * 100).rounded() / 100 }
        timeLeft = activity.shortTimeLeft()
        canceled = activity.canceled
        resumable = activity.resumable
        discKey = activity.discKey
        disc = activity.disc
        bookID = activity.bookID
        askedBy = activity.askedBy
    }
}

/// What a plugin at work says of it.
struct PluginView: Encodable {
    var id: UUID
    var name: String
    var text: String
    var fraction: Double?
    var canceled: Bool

    @MainActor init(_ work: PluginWork) {
        (id, name, text, canceled) = (work.id, work.name, work.text, work.canceled)
        fraction = work.fraction.map { ($0 * 100).rounded() / 100 }
    }
}

struct QueueView: Encodable {
    var paused: Bool
    /// Folders and files waiting to be added.
    var adds: Int
    /// Books waiting to be made, in order, and the ones being made.
    var waiting: [UUID]
    var creating: [UUID]
}

struct StatusView: Encodable {
    var text: String
    var files: [String]
}

struct AlertView: Encodable {
    var id: UUID
    var title: String
    var message: String
    /// The disc's report track by track, when the alert tells of discs just ripped.
    var discs: [DiscReport]
}

struct UndoView: Encodable {
    var canUndo: Bool
    var canRedo: Bool
}

extension CreatedState {
    var name: String {
        switch self {
        case .notCreated: "notCreated"
        case .upToDate: "upToDate"
        case .detailsChanged: "detailsChanged"
        case .audioChanged: "audioChanged"
        }
    }
}

/// Everything the pages are kept up to date with, as it is at one moment: each part as its
/// JSON, so that a change is seen by comparing, and each book as it is.
struct Snapshot {
    var slices: [String: Data]
    var books: [UUID: Book]
}

extension EngineServer {
    func libraryView() -> LibraryView {
        // The library always holds a book; one with nothing in it is the empty library's.
        let books = engine.data.books.filter { !$0.chapters.isEmpty || !$0.metadata.title.isEmpty || engine.data.books.count > 1 }
        let toReview = Set(engine.booksToReview)
        return LibraryView(name: engine.displayName,
                           books: books.map { BookSummary($0, in: engine, toReview: toReview) })
    }

    func queueView() -> QueueView {
        QueueView(paused: engine.queuePaused, adds: engine.queuedAdds.count, waiting: engine.booksWaitingToBeCreated, creating: engine.creatingBooks)
    }

    func stateView(revision: Int) -> StateView {
        StateView(revision: revision, library: libraryView(), activity: engine.activity.map(ActivityView.init),
                  rips: engine.rips.map(ActivityView.init), plugins: engine.pluginWork.map(PluginView.init), queue: queueView(),
                  status: engine.status.map { StatusView(text: $0.text, files: $0.files.map(\.path)) },
                  alert: engine.alert.map { AlertView(id: $0.id, title: $0.title, message: $0.message, discs: $0.discs) },
                  canUndo: engine.canUndo, canRedo: engine.canRedo, questions: front.questions, discs: discsView(), finding: findingView(),
                  services: engine.services.statuses + macs.statuses, update: engine.updates.newer)
    }

    func snapshot() -> Snapshot {
        let state = stateView(revision: 0)
        func data(_ value: some Encodable) -> Data { (try? Wire.encode(value)) ?? Data("null".utf8) }
        let slices = [
            "library": data(state.library), "activity": data(state.activity), "rips": data(state.rips), "plugins": data(state.plugins), "queue": data(state.queue),
            "status": data(state.status), "alert": data(state.alert), "undo": data(UndoView(canUndo: state.canUndo, canRedo: state.canRedo)),
            "questions": data(state.questions),
            "discs": data(state.discs),
            "finding": data(state.finding),
            "services": data(state.services),
            "update": data(state.update),
        ]
        return Snapshot(slices: slices, books: Dictionary(engine.data.books.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }))
    }

    func addStateRoutes(to router: Router<ServerContext>) {
        router.get("/api/state") { [self] _, _ in
            try await json(stateView(revision: events.revision))
        }
        router.get("/api/books/{id}") { [self] _, context in
            guard let id = UUID(uuidString: context.parameters.get("id") ?? "") else {
                throw HTTPError(.badRequest, message: "That isn't a book's id.")
            }
            guard let book = await engine.data.books.first(where: { $0.id == id }) else {
                throw HTTPError(.notFound, message: "There is no such book in the library.")
            }
            return try json(BookView(book))
        }
        router.get("/api/events") { [self] _, _ in
            let stream = await events.subscribe()
            return Response(status: .ok, headers: [.contentType: "text/event-stream", .cacheControl: "no-store"],
                            body: ResponseBody { writer in
                                for await event in stream { try await writer.write(event.wire) }
                                try await writer.finish(nil)
                            })
        }
    }
}
