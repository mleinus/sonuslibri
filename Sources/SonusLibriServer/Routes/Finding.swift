import Foundation
import Hummingbird
import NIOCore
import AudiobookCore
import AudiobookEngine

/// What searches from pages found, by book. A page names a result by its id and the server
/// uses its own copy: what a catalogue said (a cover's address among it) is never taken on a
/// page's word.
@MainActor
final class FoundBooks {
    struct Search {
        var results: [BookResult] = []
        /// Results with what the catalogue adds when one is picked.
        var full: [String: BookResult] = [:]
        /// Chapter lists by "result/recording".
        var lists: [String: [SourceChapter]] = [:]
        /// Results' pictures as the server downloaded them, made small, by the address the
        /// catalogue gave.
        var pictures: [URL: Data] = [:]
    }

    private var searches: [UUID: Search] = [:]
    private var order: [UUID] = []
    /// The last search of each of this many books is kept.
    private static let kept = 40

    subscript(book: UUID) -> Search {
        get { searches[book] ?? Search() }
        set {
            searches[book] = newValue
            order.removeAll { $0 == book }
            order.append(book)
            while order.count > Self.kept { searches[order.removeFirst()] = nil }
        }
    }
}

/// A value, or `null` said out loud: a page tells "none" from "not told".
struct OrNull<Value: Encodable>: Encodable {
    var value: Value?
    init(_ value: Value?) { self.value = value }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        if let value { try container.encode(value) } else { try container.encodeNil() }
    }
}

extension Wire {
    /// A value as JSON's own objects, to put into an action's answer.
    static func object(_ value: some Encodable) throws -> Any {
        try JSONSerialization.jsonObject(with: encode(value), options: [.fragmentsAllowed])
    }
}

/// A result picked in Find Book Info, with the recording whose chapters would be used.
struct PickedResult: Encodable {
    var result: BookResult
    var recording: String?
    /// The reader: the chosen recording's, else the result's.
    var narrator: String?
    var chapters: [SourceChapter]
    var chapterCount: Int
    /// What the chapter list does to the book unless something else is chosen: "rename",
    /// "split" or "keep".
    var chapterUse: String
    /// The details it has something for.
    var offers: [String]
    /// What it has for each of them, as the book would show it: "Cover picture" for a cover.
    var values: [String: String]
    /// The chapters of the book and of the list that start or end more than the comparison's
    /// tolerance from the other's, when both have chapters.
    var offTimes: OffTimes?

    struct OffTimes: Encodable {
        var ours: [Int]
        var theirs: [Int]
    }
}

extension EngineServer {
    private static let keep = "keep", all = "all"

    private func narrator(of picked: PickedResult) -> String? {
        if let recording = picked.result.recordings.first(where: { $0.id == picked.recording }), !recording.narrators.isEmpty {
            return recording.narrators.joined(separator: ", ")
        }
        return picked.result.narrator
    }

    /// What a picked result has for a detail, as Find Book Info on the Mac shows it; nil for nothing.
    private func value(_ field: BookField, _ picked: PickedResult) -> String? {
        let result = picked.result
        let text: String
        switch field {
        case .title: text = result.title
        case .author: text = result.author
        case .narrator: text = picked.narrator ?? ""
        case .series: text = result.seriesLine
        case .genres: text = result.genres.joined(separator: ", ")
        case .year: text = result.year.map(String.init) ?? ""
        case .language: text = result.language.map(BookLanguage.name) ?? ""
        case .description: text = result.description
        case .cover: text = result.coverURL == nil ? "" : "Cover picture"
        case .chapters: text = result.recordings.isEmpty ? "" : "Chapters"
        }
        return text.isEmpty ? nil : text
    }

    private func has(_ field: BookField, _ picked: PickedResult) -> Bool { value(field, picked) != nil }

    private func chapterSuggestion(_ count: Int, for book: Book) -> CatalogueChapters {
        CatalogueChapters.suggested(listCount: count, chapterCount: book.chapters.count, existing: engine.existingChapters(of: book))
    }

    /// The results a page picked, each with its details and the chapter list of its recording
    /// (the one the page chose, else the one as long as the book), loaded when not yet known.
    func picked(_ asked: Asked, for book: Book) async throws -> [PickedResult] {
        guard let ids = asked.body["results"] as? [String], !ids.isEmpty else { throw Asked.wrong("“results” is needed, as a list of the results picked.") }
        return try await picked(ids, recordings: asked.body["recordings"] as? [String: String] ?? [:], for: book)
    }

    func picked(_ ids: [String], recordings: [String: String], for book: Book) async throws -> [PickedResult] {
        let ours = ChapterComparison.timeline(book.chapters)
        var list: [PickedResult] = []
        for id in ids {
            guard let found = self.found[book.id].results.first(where: { $0.id == id }) else {
                throw Asked.missing("That isn't one of the books found for this book. Search again.")
            }
            let catalogue = Plugins.catalogue(named: found.source)
            let result = try await full(id, for: book)
            var recording = recordings[id]
            if let chosen = recording {
                guard result.recordings.contains(where: { $0.id == chosen }) else { throw Asked.missing("“\(result.title)” has no such recording.") }
            } else {
                recording = BookLookup.bestRecording(result.recordings, bookSeconds: book.duration)?.id
            }
            var chapters: [SourceChapter] = []
            if let recording, let catalogue {
                let key = "\(id)/\(recording)"
                if let known = self.found[book.id].lists[key] { chapters = known } else {
                    do { chapters = try await catalogue.chapters(for: result, recording: recording) } catch {
                        throw HTTPError(.badGateway, message: "The chapter list couldn't be loaded: \(error.localizedDescription)")
                    }
                    self.found[book.id].lists[key] = chapters
                }
            }
            let count = chapters.isEmpty ? result.recordings.first { $0.id == recording }?.chapterCount ?? 0 : chapters.count
            var one = PickedResult(result: result, recording: recording, narrator: nil, chapters: chapters, chapterCount: count,
                                   chapterUse: "\(chapterSuggestion(count, for: book))", offers: [], values: [:])
            one.narrator = narrator(of: one)
            for field in BookField.allCases { one.values[field.rawValue] = value(field, one) }
            one.offers = BookField.allCases.filter { has($0, one) }.map(\.rawValue)
            if !ours.isEmpty, !chapters.isEmpty {
                let off = ChapterComparison.offTimes(ours: ours, theirs: chapters)
                one.offTimes = .init(ours: off.ours.sorted(), theirs: off.theirs.sorted())
            }
            list.append(one)
        }
        return list
    }

    /// A result found for the book, with its full details from its catalogue, loaded once.
    func full(_ id: String, for book: Book) async throws -> BookResult {
        guard let found = self.found[book.id].results.first(where: { $0.id == id }) else {
            throw Asked.missing("That isn't one of the books found for this book. Search again.")
        }
        if let known = self.found[book.id].full[id] { return known }
        let details: BookResult
        do { details = try await Plugins.catalogue(named: found.source)?.details(for: found) ?? found } catch {
            throw HTTPError(.badGateway, message: "More details from \(found.source) couldn't be loaded: \(error.localizedDescription)")
        }
        self.found[book.id].full[id] = details
        return details
    }

    /// One result a page names (“result”), with its recording (“recording”, else the one as long
    /// as the book) and that recording's chapter list.
    func pickedOne(_ asked: Asked, for book: Book) async throws -> PickedResult {
        let id = try asked.string("result")
        let recording = asked.has("recording") ? try asked.string("recording") : nil
        return try await picked([id], recordings: recording.map { [id: $0] } ?? [:], for: book)[0]
    }

    /// A found result's picture (its thumbnail, else its cover), downloaded by the server from
    /// where the catalogue said, so the page itself fetches nothing from a third party.
    private func foundPicture(_ id: String, result: String) async throws -> Response {
        guard let id = UUID(uuidString: id) else { throw Asked.wrong("That isn't a book's id.") }
        guard engine.data.books.contains(where: { $0.id == id }) else { throw Asked.missing("There is no such book in the library.") }
        let search = found[id]
        guard let one = search.full[result] ?? search.results.first(where: { $0.id == result }) else {
            throw Asked.missing("That isn't one of the books found for this book. Search again.")
        }
        guard let url = one.thumbnailURL ?? one.coverURL else { throw Asked.missing("\(one.source) has no picture of this book.") }
        // Only a web address is fetched: a catalogue's answer naming a file or another scheme is
        // refused. What comes back is re-encoded as a small picture, never passed on as it came.
        guard ["http", "https"].contains(url.scheme?.lowercased()) else {
            throw Asked.missing("\(one.source)'s picture isn't on the web.")
        }
        let data: Data
        if let kept = search.pictures[url] { data = kept } else {
            data = try await Self.smallPicture(from: url, source: one.source)
            // Kept while the search is: a new one meanwhile has other results.
            if found[id].results.contains(where: { $0.id == result }) { found[id].pictures[url] = data }
        }
        return Response(status: .ok, headers: [.contentType: Media.pictureType(data), .cacheControl: "private, max-age=3600"],
                        body: .init(byteBuffer: ByteBuffer(bytes: data)))
    }

    /// A catalogue's picture made small, away from the engine's thread; what isn't a picture is refused.
    private nonisolated static func smallPicture(from url: URL, source: String) async throws -> Data {
        let bytes: Data
        do { bytes = try await Web.data(from: url, service: source) } catch {
            throw HTTPError(.badGateway, message: "\(source)'s picture couldn't be downloaded: \(error.localizedDescription)")
        }
        guard let small = PictureSize.prepared(bytes, longestSide: 240) else {
            throw HTTPError(.badGateway, message: "\(source)'s picture isn't one that can be read.")
        }
        return small.data
    }

    /// Which picked result each detail is taken from: the page's choice ("keep" for none,
    /// "all" for genres merged), else the catalogue preferred in Settings, else the catalogues'
    /// own preference, else the first result that has it. As Find Book Info on the Mac.
    func taken(_ field: BookField, among picked: [PickedResult], choice: [String: String], for book: Book) throws -> String? {
        let offered = picked.filter { has(field, $0) }
        if let chosen = choice[field.rawValue] {
            if chosen == Self.keep { return nil }
            if chosen == Self.all { return offered.count > 1 ? chosen : offered.first?.result.id }
            guard picked.contains(where: { $0.result.id == chosen }) else { throw Asked.missing("“\(field.rawValue)” names a result that wasn't picked.") }
            if offered.contains(where: { $0.result.id == chosen }) { return chosen }
        }
        // A chapter list that would replace the book's own chapters with a different number of
        // them is only used when chosen.
        let candidates = field == .chapters ? offered.filter { chapterSuggestion($0.chapterCount, for: book) != .keep } : offered
        let preferred = (AppSettings.shared.preferredSources[field.rawValue].map { [$0] } ?? [])
            + BookLookup.preferred(field, among: Plugins.catalogues).map(\.rawValue)
        for source in preferred { if let one = candidates.first(where: { $0.result.source == source }) { return one.result.id } }
        if field == .genres && candidates.count > 1 { return Self.all }
        return candidates.first?.result.id
    }

    /// Finding a book's details in the catalogues (Find Book Info).
    func addFindingRoutes(to router: Router<ServerContext>) {
        action(router, "/api/books/{id}/find") { asked in
            let book = try asked.book()
            let query = try asked.string("query").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty, query.count <= 500 else { throw Asked.wrong("Type what to search for: a title, an author, or both.") }
            // Fetch Chapters (from Edit Chapters) asks only the catalogues with chapter lists.
            let chaptersOnly = try asked.bool("chaptersOnly", or: false)
            let catalogues = AppSettings.shared.searchedCatalogues.filter { !chaptersOnly || $0.offers.contains(.chapters) }
            guard !catalogues.isEmpty else {
                throw Asked.cannot(chaptersOnly ? "No catalogue with chapter lists is switched on to search. Settings → Metadata lists them."
                                   : "No catalogue is switched on to search. Settings → Metadata lists them.")
            }
            let found = await BookLookup.search(query, in: catalogues)
            // Names written properly, kept for putting misheard ones right later.
            asked.engine.rememberNames(in: found.results)
            asked.server.found[book.id] = FoundBooks.Search(results: found.results)
            // Clicking a result ticks these with it: the same book in the other catalogues that
            // have something the book lacks. The rest (`more`) are looked at whole when clicked.
            let missing = asked.engine.lacking(book)
            var same: [String: [String]] = [:], more: [String: [String]] = [:], lines: [String: String] = [:]
            for result in found.results {
                let split = BookMatch.sameBook(as: result, in: found.results, lacking: missing)
                if split.ticked.count > 1 { same[result.id] = split.ticked.map(\.id) }
                if !split.others.isEmpty { more[result.id] = split.others.map(\.id) }
                // The line under its title, as the Mac's list has it.
                lines[result.id] = [result.author, result.edition ?? "", result.narrator.map { "read by \($0)" } ?? "", result.seriesLine,
                                    result.year.map(String.init) ?? "", result.language.map(BookLanguage.name) ?? ""]
                    .filter { !$0.isEmpty }.joined(separator: " · ")
            }
            let lists = Plugins.catalogues.filter { $0.offers.contains(.chapters) }.map(\.name)
            return ["results": try Wire.object(found.results), "problems": found.problems, "same": same, "more": more, "lines": lines,
                    "chapterSources": lists]
        }

        router.get("/api/books/{id}/found/picture") { [self] request, context in
            try await foundPicture(context.parameters.get("id") ?? "", result: request.uri.queryParameters.get("result") ?? "")
        }

        // A picked result's chapter list beside the book's chapters, line by line.
        action(router, "/api/books/{id}/found/compare") { asked in
            let one = try await asked.server.pickedOne(asked, for: try asked.book())
            let book = try asked.book()
            guard !one.chapters.isEmpty, let recording = one.recording else { throw Asked.cannot("This recording has no chapter list.") }
            let view = ComparisonView(book: book, marks: one.chapters, source: one.result.source, recording: recording,
                                      inOrder: try asked.bool("inOrder", or: false))
            return ["comparison": try Wire.object(view)]
        }

        // A chapter the book's list lacks, put in from a picked result's list where it starts.
        action(router, "/api/books/{id}/found/add-chapter") { asked in
            let one = try await asked.server.pickedOne(asked, for: try asked.book())
            let book = try asked.book()
            let index = try asked.int("index")
            guard ChapterComparison.missing(index, ours: ChapterComparison.timeline(book.chapters), theirs: one.chapters) != nil else {
                throw Asked.missing("The book has that chapter already, or the list has no such chapter.")
            }
            try asked.open(book)
            asked.engine.addMissingChapter(index, of: one.chapters)
            return [:]
        }

        // Of the same book left unticked by a click, those whose full details have something
        // the book lacks after all (a search answer leaves out AudioSilo's readers and chapters).
        // One whose details can't be loaded stays unticked: ticking it loads it again, and says why.
        action(router, "/api/books/{id}/found/fills") { asked in
            let book = try asked.book()
            guard let ids = asked.body["results"] as? [String], ids.count <= 20 else {
                throw Asked.wrong("“results” is needed, as a list of the books found.")
            }
            let missing = asked.engine.lacking(book)
            var fills: [String] = []
            for id in ids {
                guard let details = try? await asked.server.full(id, for: book), details.fills(missing) else { continue }
                fills.append(id)
            }
            return ["fills": fills]
        }

        action(router, "/api/books/{id}/found") { asked in
            let book = try asked.book()
            let server = asked.server
            let picked = try await server.picked(asked, for: book)
            var take: [String: String] = [:]
            for field in BookField.allCases { take[field.rawValue] = try server.taken(field, among: picked, choice: [:], for: book) }
            let missing = book.metadata.missingDetails(hasCover: book.coverArtName != nil).map(\.rawValue).sorted()
            return ["picked": try Wire.object(picked), "take": take, "missing": missing,
                    "ours": try Wire.object(ChapterComparison.timeline(book.chapters)), "duration": book.duration]
        }

        action(router, "/api/books/{id}/use-found") { asked in
            var book = try asked.book()
            let server = asked.server
            let picked = try await server.picked(asked, for: book)
            // The book as it is now: loading the details took a moment.
            book = try asked.book()
            let choice = asked.body["take"] as? [String: String] ?? [:]
            let missingOnly = try asked.bool("missingOnly", or: false)
            let missing = book.metadata.missingDetails(hasCover: book.coverArtName != nil)
            @MainActor func from(_ field: BookField) throws -> PickedResult? {
                if missingOnly, !missing.contains(field) { return nil }
                guard let id = try server.taken(field, among: picked, choice: choice, for: book) else { return nil }
                return picked.first { $0.result.id == id }
            }
            var sources: [BookField: String] = [:]
            // The cover is downloaded first: when it can't be, nothing is changed.
            var cover: Data?
            if let one = try from(.cover), let url = one.result.coverURL {
                do {
                    cover = try await Web.picture(from: url, service: one.result.source)
                    sources[.cover] = one.result.source
                } catch {
                    throw HTTPError(.badGateway, message: "The cover from \(one.result.source) couldn't be downloaded: \(error.localizedDescription)")
                }
                // The download took a moment too: the book is taken as another page has left
                // it, and one removed meanwhile gets nothing (nor does another in its place).
                book = try asked.book()
            }
            let combine = try server.taken(.genres, among: picked, choice: choice, for: book) == Self.all
            let wantsGenres = !missingOnly || missing.contains(.genres)
            let genreBooks = !wantsGenres ? [] : combine ? picked.filter { !$0.result.genres.isEmpty } : try from(.genres).map { [$0] } ?? []
            var m = book.metadata
            if let one = try from(.title) { m.title = one.result.title; sources[.title] = one.result.source }
            if let one = try from(.author) { m.author = one.result.author; sources[.author] = one.result.source }
            if let one = try from(.narrator), let reader = one.narrator { m.narratedBy = reader; sources[.narrator] = one.result.source }
            if let one = try from(.series), m.takeSeries(of: one.result, onlyMissing: missingOnly) { sources[.series] = one.result.source }
            if !genreBooks.isEmpty {
                m.genres = m.realGenres + genreBooks.flatMap(\.result.genres)
                var names: [String] = []
                for name in genreBooks.map(\.result.source) where !names.contains(name) { names.append(name) }
                sources[.genres] = names.count > 1 ? names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1] : names.first
            }
            if let one = try from(.year), let year = one.result.year { m.year = year; sources[.year] = one.result.source }
            if let one = try from(.language), let language = one.result.language { m.language = language; sources[.language] = one.result.source }
            if let one = try from(.description) { m.description = one.result.description; sources[.description] = one.result.source }
            // Fetch Chapters changes the chapters alone, as on the Mac.
            if m.copyright.isEmpty, try !asked.bool("chaptersOnly", or: false), let one = picked.first(where: { !$0.result.copyright.isEmpty }) {
                m.copyright = one.result.copyright
            }
            // The edition the cover and title came from: its ISBNs find covers later.
            for one in [try from(.cover), try from(.title)].compactMap({ $0 }) { m.addISBNs(of: one.result) }

            var marks: (marks: [SourceChapter], namesOnly: Bool)?
            if let one = try from(.chapters), !book.chapters.isEmpty, !one.chapters.isEmpty {
                let useTimes = try asked.has("useTimes") ? asked.bool("useTimes") : server.chapterSuggestion(one.chapterCount, for: book) != .rename
                let useNames = try asked.bool("useNames", or: true)
                switch (useTimes, useNames) {
                case (false, false): break
                case (false, true): marks = (one.chapters, true)
                case (true, true): marks = (one.chapters, false)
                case (true, false):
                    // Its times with the book's own names: kept in order when the counts agree, else numbered.
                    let own = book.chapters.map(\.name)
                    marks = (one.chapters.enumerated().map { i, mark in
                        SourceChapter(title: own.count == one.chapters.count ? own[i] : "Chapter \(i + 1)", start: mark.start, duration: mark.duration)
                    }, false)
                }
                if marks != nil { sources[.chapters] = one.result.source }
            }
            try asked.open(book)
            asked.engine.useFoundDetails(cover: cover, metadata: m, chapters: marks, sources: sources)
            var used: [String: String] = [:]
            for (field, source) in sources { used[field.rawValue] = source }
            return ["sources": used]
        }
    }
}
