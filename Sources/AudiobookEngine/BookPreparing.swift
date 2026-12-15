import Foundation
import Observation
import AudiobookCore
// Preparing books by themselves and reviewing them once: looking a book up in the catalogues
// (by what was heard at its start, else by its title and author as its files' tags gave them)
// and keeping what they said with the book until its review.
extension LibraryEngine {
    /// The catalogues' answer for a book: the match (nil for none) and whether they answered
    /// (a catalogue that couldn't be reached and found nothing hasn't). Another match than the
    /// one before is offered afresh: not set aside, its chapter list still to look up.
    package func keepLookup(_ match: BookResult?, answered: Bool, inBook id: UUID) {
        keepPreparation(ofBook: id) { found in
            if match?.id != found.suggested?.id, match != nil || answered {
                found.notThisBook = nil
                found.chaptersLookedUp = nil
                found.chapterList = nil
                found.chapterListSetAside = nil
            }
            if match != nil || answered { found.suggested = match }
            if answered { found.lookedUp = true }
        }
    }

    /// Whether the catalogues are being asked about a book now.
    package func isLookingUp(_ id: UUID) -> Bool { namesBeingChecked.contains(id) || chaptersBeingLooked.contains(id) }

    /// Looks a book up in the catalogues, once: by what was heard at its start when names were
    /// heard there (`checkHeardNames`), else by its title and author as they are, which for a
    /// book just added are its files' tags. The book found waits with the book for its review.
    package func lookUp(book id: UUID) {
        guard let book = data.books.first(where: { $0.id == id }) else { return }
        if let opening = detectedOpening(of: book), !opening.authors.isEmpty || !opening.narrators.isEmpty {
            checkHeardNames(inBook: id)
            return
        }
        let title = book.metadata.title.trimmingCharacters(in: .whitespaces), author = book.metadata.author
        let catalogues = AppSettings.shared.searchedCatalogues
        guard AppSettings.shared.checkHeardNames, !title.isEmpty, !catalogues.isEmpty, prepared(book).lookedUp != true,
              !namesBeingChecked.contains(id) else { return }
        namesBeingChecked.insert(id)
        Task {
            var found = await Self.search(title: title, author: author, in: catalogues)
            found.match = await withCDSet(found.match, title: title, author: author, inBook: id)
            keepTagLookup(found, inBook: id)
        }
    }

    /// The catalogues' answer to a search by a book's tags: kept with the book, its chapter
    /// list looked for, and the book settled for its review when nothing else is awaited.
    package func keepTagLookup(_ found: (match: BookResult?, answered: Bool), inBook id: UUID) {
        namesBeingChecked.remove(id)
        rememberNames(in: found.match.map { [$0] } ?? [])
        keepLookup(found.match, answered: found.answered, inBook: id)
        suggestChapters(inBook: id)
        settleReview(ofBook: id)
    }

    /// The catalogues searched for a written title and author (tags, or typed in a review): the
    /// title with the author's first name, then the author, until one gives the book
    /// (`BookSuggestion.bestForTags`), with its details. `answered` is false when nothing was
    /// found and a catalogue couldn't be reached.
    package static func search(title: String, author: String, in catalogues: [any BookInfoProvider]) async -> (match: BookResult?, answered: Bool) {
        var problems: [String] = []
        var match: BookResult?
        for query in BookSuggestion.queries(title: title, authors: NameMatcher.people(in: author)) {
            let found = await BookLookup.search(query, in: catalogues)
            problems += found.problems
            match = BookSuggestion.bestForTags(title: title, author: author, among: found.results)
            if match != nil { break }
        }
        if let found = match, let catalogue = Plugins.catalogue(named: found.source) {
            do { match = try await catalogue.details(for: found) } catch {
                problems.append("\(found.source): \(error.localizedDescription)")
            }
        }
        return (match, match != nil || problems.isEmpty)
    }

    /// A book made of CD rips (an earlier rip, #18) is looked up among the catalogues' CD sets
    /// too, as an inserted CD is: the one set that fits its discs completes the match with its
    /// number of discs, reader and cover, or is the match when the catalogues gave none.
    func withCDSet(_ match: BookResult?, title: String, author: String, inBook id: UUID) async -> BookResult? {
        guard let book = data.books.first(where: { $0.id == id }), let highest = book.importedDiscs.max() else { return match }
        let finders = Plugins.shared.enabled((any EditionFinder).self)
        let title = DiscMatch.stripDisc((match.map { BookSuggestion.bookTitle($0.title) } ?? title).trimmingCharacters(in: .whitespaces))
        let author = match.map { BookSuggestion.bookAuthor($0.author) } ?? author
        guard !finders.isEmpty, !title.isEmpty else { return match }
        let sets = await CDSetSearch.find(title: title, author: author, with: finders).sets
            .filter { BookMatch.isSameBook(title: title, author: author, as: $0) }
        guard let set = BookSuggestion.cdSet(among: sets, discs: highest, known: book.discCount) else { return match }
        return match?.completed(byCDSet: set) ?? set
    }

    // MARK: Added books prepare themselves

    /// The books waiting to be reviewed, in the order they became ready: analysed for chapters,
    /// and the catalogues' answer in.
    package var booksToReview: [UUID] {
        let here = Set(data.books.map(\.id))
        return chapterHearing.toReview.filter { here.contains($0) && !isLookingUp($0) }
    }

    /// Which of these books the language question is about: those with audio, no language of
    /// their own, and none told from their sound (`guessed`, by book).
    package static func needsLanguage(_ books: [Book], guessed: [UUID: String]) -> [UUID] {
        books.filter { !$0.chapters.isEmpty && $0.metadata.language == nil && guessed[$0.id] == nil }.map(\.id)
    }

    /// A book's audio is filed into its folder soon after it is added, which can happen while
    /// it is being listened to and makes the listening fail: what the old place couldn't
    /// answer is asked again of the new one.
    package static func whereItIsNow<T>(_ place: () -> URL?, _ ask: (URL) async -> T?) async -> T? {
        var asked: URL?
        while let url = place(), url != asked {
            if let answer = await ask(url) { return answer }
            asked = url
        }
        return nil
    }

    /// Gives the books of `ids` that have none their language, which speech recognition must be
    /// told: from each one's sound, among the languages whose speech model is on this Mac; for
    /// all the rest together, the person is asked once. Returns the books whose language is
    /// known now. Cancelling the question leaves the books it was about out.
    func settleLanguages(of ids: [UUID]) async -> [UUID] {
        func books() -> [Book] { data.books.filter { ids.contains($0.id) && !$0.chapters.isEmpty } }
        let unknown = Self.needsLanguage(books(), guessed: [:])
        var guessed: [UUID: String] = [:]
        for (n, id) in unknown.enumerated() {
            guard let book = data.books.first(where: { $0.id == id }), book.chapters.first?.files.first != nil else { continue }
            status = StatusNote(text: unknown.count == 1 ? "Working out the language “\(book.displayTitle)” is read in…"
                                                         : "Working out the language of \(unknown.count) books… \(n + 1) of \(unknown.count)")
            func first() -> AudioFile? { data.books.first { $0.id == id }?.chapters.first?.files.first }
            let guess = await Self.whereItIsNow({ first().map(audioURL) }) { url -> ChapterListener.Language? in
                guard let file = first() else { return nil }
                return await ChapterListener.guessLanguage(of: url, name: file.name, duration: file.startInFile + file.duration)
            }
            guessed[id] = guess?.locale.language.languageCode?.identifier
        }
        // A language chosen in the meantime (the book's Language menu) stands.
        let asking = data.books.filter { Self.needsLanguage(books(), guessed: guessed).contains($0.id) }
        let answer = asking.isEmpty ? nil : await front.askLanguage(of: asking, in: self)
        let codes = guessed.merging(Dictionary(uniqueKeysWithValues: asking.compactMap { book in answer.map { (book.id, $0) } })) { told, _ in told }
        let fresh = codes.filter { id, _ in data.books.first { $0.id == id }?.metadata.language == nil }
        if !fresh.isEmpty {
            edit { d in
                for (id, code) in fresh { if let i = d.bookIndex(of: id) { d.books[i].metadata.language = code } }
            }
            if answer == nil, let (id, code) = fresh.first, let book = data.books.first(where: { $0.id == id }) {
                status = StatusNote(text: fresh.count == 1 ? "“\(book.displayTitle)” is read in \(BookLanguage.name(code)), by its sound"
                                                           : "The language of \(fresh.count) books told by their sound")
            }
        }
        return books().filter { $0.metadata.language != nil }.map(\.id)
    }

    /// Books just added from files are prepared by themselves (Settings → Book Info): their
    /// language settled, their opening heard and looked up, then analysed for chapters. Not on a
    /// Mac without speech recognition, nor in the app's own self-test.
    func prepareAdded(_ ids: [UUID]) {
        guard !ids.isEmpty, !CommandLine.arguments.contains("--self-test") else { return }
        Task {
            guard !(await ChapterListener.languages()).isEmpty else { return }
            chapterHearing.prepare(inBooks: await settleLanguages(of: ids))
        }
    }

    /// A lookup, or the last file of a book, is finished. A book prepared by itself is settled
    /// once it is analysed and the catalogues have answered: with something to show it waits
    /// for its review (kept with the book, so it still waits when the library opens again);
    /// with nothing it leaves quietly. The status display says how many are ready when the last
    /// one settles.
    package func settleReview(ofBook id: UUID) {
        let hearing = chapterHearing
        guard hearing.automatic.contains(id), hearing.toReview.contains(id), !isLookingUp(id), !hearing.isHearing(id),
              let book = data.books.first(where: { $0.id == id }) else { return }
        let ready = book.reviewOffers(headings: hearing.headings(for: book)?.count ?? 0)
        let count = hearing.settled(id, ready: ready)
        if ready { keepPreparation(ofBook: id) { $0.awaitsReview = true } } else { hearing.setAside(id) }
        if let count { announceReady(count, last: count == 1 ? book : nil) }
    }

    // MARK: Reviewing a prepared book

    /// Searches the catalogues for a title and author typed in a book's review. The book they
    /// give (or none) becomes the book's match, and its chapter list is looked up. Catalogues
    /// that couldn't be reached leave the match as it was, and the review says so.
    @discardableResult
    package func searchAgain(title: String, author: String, inBook id: UUID) async -> ReviewSearch {
        let title = title.trimmingCharacters(in: .whitespaces)
        let catalogues = AppSettings.shared.searchedCatalogues
        guard !title.isEmpty, !catalogues.isEmpty, data.books.contains(where: { $0.id == id }) else { return .nothing }
        namesBeingChecked.insert(id)
        var found = await Self.search(title: title, author: author, in: catalogues)
        found.match = await withCDSet(found.match, title: title, author: author, inBook: id)
        namesBeingChecked.remove(id)
        let outcome = keepSearch(found, inBook: id)
        await lookUpChapters(inBook: id)
        return outcome
    }

    /// The catalogues' answer to a search from a book's review, kept with the book unless a
    /// catalogue couldn't be reached and none gave the book.
    package func keepSearch(_ found: (match: BookResult?, answered: Bool), inBook id: UUID) -> ReviewSearch {
        rememberNames(in: found.match.map { [$0] } ?? [])
        guard found.answered else { return .unreachable }
        keepLookup(found.match, answered: true, inBook: id)
        return found.match == nil ? .nothing : .found
    }

    /// Leaves a book of the review walk for the next one waiting that is still in the library.
    /// After the last, the review closes and the status display says how many books were
    /// filled in. An answer for a book the walk isn't on (a Use that finished after its
    /// review was closed) changes nothing.
    package func advanceReview(from id: UUID, filled: Bool) {
        guard var session = review, session.current == id else { return }
        if filled { session.filled += 1 }
        repeat { session.index += 1 } while session.current.map { next in !data.books.contains { $0.id == next } } ?? false
        guard session.current != nil else {
            if session.filled > 0 {
                status = StatusNote(text: "Details and chapters filled in for \(Format.counted(session.filled, "book")) · Undo takes the last one back")
            }
            review = nil
            if requestedSheet == .review { requestedSheet = nil }
            return
        }
        review = session
        showReviewedBook()
    }

    /// The library behind the Review sheet selects the book the sheet is on, so the window and
    /// the sheet never show two different books. Not while a book is open: its own view stays.
    private func showReviewedBook() {
        guard openBookID == nil, let current = review?.current else { return }
        selectedBooks = [current]
    }

    /// Books prepared by themselves are ready: the status display (and a notification when the
    /// app isn't in front) says how many, once the last of them has settled.
    func announceReady(_ count: Int, last book: Book? = nil) {
        guard count > 0 else { return }
        let waiting = max(booksToReview.count, count)
        status = StatusNote(text: waiting == 1 && book != nil ? "“\(book?.displayTitle ?? "")” is ready to review"
                                                             : "\(Format.counted(waiting, "book")) ready to review")
        // No app object in a command-line mode.
        if !front.isInFront, AppSettings.shared.notifyPrepared {
            front.notify(title: "Ready to review", body: count == 1 && book != nil
                                 ? "\(book?.displayTitle ?? ""): its details and chapters are ready to look at."
                                 : "\(Format.counted(count, "book")) prepared. Review shows what was found for each.")
        }
    }

    /// Don't Use: the chapters found in a book and the catalogue's chapter list for it are put
    /// away, and the book leaves the review. Find Chapters brings the chapters found back.
    package func dontUseChapters(inBook id: UUID) {
        chapterHearing.turnDown(id)
        keepPreparation(ofBook: id) { $0.chapterListSetAside = true }
    }

    /// Opens the Review sheet on the books waiting, at the book given (else at the first).
    package func openReview(at id: UUID? = nil) {
        // A book asked for by name joins the walk (one from before the walk, with details
        // heard or a match waiting).
        if let id, !chapterHearing.toReview.contains(id), data.books.contains(where: { $0.id == id }) { chapterHearing.showFound([id]) }
        let books = booksToReview
        review = ReviewSession(books: books, index: id.flatMap(books.firstIndex(of:)) ?? 0)
        showReviewedBook()
        reviewReturn = nil
        requestedSheet = .review
    }

    /// A sheet closed. A sheet opened from a book's review (Fetch Metadata, Choose Cover) comes
    /// back to that review; the review itself closing ends the walk.
    package func sheetDismissed() {
        // One sheet taking another's place: nothing closed yet.
        guard requestedSheet == nil else { return }
        if let id = reviewReturn, review != nil {
            // A title or author chosen in Fetch Metadata: the match the review showed isn't
            // this book's any more, and the catalogues are asked for the one that is.
            if let typed = review?.typed, typed.book == id, let book = data.books.first(where: { $0.id == id }),
               typed.had != [book.metadata.title, book.metadata.author], suggestedBook(for: book) != nil || prepared(book).suggested != nil {
                setSuggestedBookAside(inBook: id)
                if !CommandLine.arguments.contains("--self-test") {
                    Task { await searchAgain(title: book.metadata.title, author: book.metadata.author, inBook: id) }
                }
            }
            reviewReturn = nil
            requestedSheet = .review
        } else {
            reviewReturn = nil
            review = nil
        }
    }

    /// Keeps what is typed in a book's review while another sheet is opened from it, with what
    /// the catalogues were last searched for. It comes back unless the book's own title or
    /// author changed meanwhile (chosen in Fetch Metadata), which is then what shows.
    package func keepTyped(title: String, author: String, searched: (title: String, author: String), inBook id: UUID) {
        guard let book = data.books.first(where: { $0.id == id }) else { return }
        review?.typed = ReviewSession.Typed(book: id, title: title, author: author, searched: [searched.title, searched.author],
                                            had: [book.metadata.title, book.metadata.author])
    }

    /// What the Title and Author fields of a book's review start with: what the book has
    /// (typed, or from its files' tags); an empty one takes the catalogue match's, written as a
    /// book's, else what was heard at its start.
    package func reviewFields(for book: Book) -> (title: String, author: String) {
        if let typed = review?.typed, typed.book == book.id, typed.had == [book.metadata.title, book.metadata.author] {
            return (typed.title, typed.author)
        }
        let found = prepared(book)
        let match = found.notThisBook == true ? nil : found.suggested
        let opening = detectedOpening(of: book)
        func own(_ text: String, _ written: String?, _ heard: String?) -> String {
            let text = text.trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { return text }
            if let written, !written.isEmpty { return written }
            return heard ?? ""
        }
        return (own(book.metadata.title, match.map { BookSuggestion.bookTitle($0.title) }, opening?.title),
                own(book.metadata.author, match.map { BookSuggestion.bookAuthor($0.author) }, opening?.author))
    }

    /// Use and Next: gives a book what its review shows, as one step that Undo takes back. The
    /// title and author typed are what the book gets; the match fills in only what the book has
    /// nothing for (its cover too, when it can be downloaded), or what was heard at its start
    /// does when there is no match; its chapters become the ones chosen. The book leaves the
    /// review. False, and nothing changed, when the book is gone.
    @discardableResult
    package func useReview(_ use: ReviewUse, inBook id: UUID) async -> Bool {
        guard let book = data.books.first(where: { $0.id == id }) else { return false }
        let opening = detectedOpening(of: book)
        var cover: String?
        var note = ""
        if book.coverArtName == nil, let url = use.match?.coverURL {
            do { cover = storeImage(try await Web.picture(from: url)) } catch {
                note = " · the cover couldn't be downloaded: \(error.localizedDescription)"
            }
        }
        guard data.books.contains(where: { $0.id == id }) else { return false }
        let list = suggestedChapters(for: book)
        let spokenTitles = chapterHearing.spokenTitles
        var usedHeadings = false
        edit { d in
            guard let i = d.bookIndex(of: id) else { return }
            func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespaces) }
            let title = trimmed(use.title), author = trimmed(use.author)
            if !title.isEmpty { d.books[i].metadata.title = title }
            if !author.isEmpty { d.books[i].metadata.author = author }
            var sources: [BookField: String] = [:]
            if let match = use.match {
                sources = d.books[i].metadata.fill(from: match, heard: opening ?? HeardOpening())
                // Typed or kept as it was, a title or author written as the catalogue writes it is the catalogue's.
                if title == BookSuggestion.bookTitle(match.title) { sources[.title] = match.source }
                if author == BookSuggestion.bookAuthor(match.author) { sources[.author] = match.source }
                if let count = d.books[i].discCountToFill(from: match) { d.books[i].discCount = count }
                if let cover, d.books[i].coverArtName == nil {
                    d.books[i].coverArtName = cover
                    sources[.cover] = match.source(of: .cover)
                }
            } else if let opening, let fill = opening.filling(d.books[i].metadata) {
                d.books[i].metadata.fill(from: opening)
                if fill.title != nil { sources[.title] = ChapterState.listeningSource }
                if !fill.authors.isEmpty { sources[.author] = ChapterState.listeningSource }
                if !fill.narrators.isEmpty { sources[.narrator] = ChapterState.listeningSource }
            }
            d.books[i].recordSources(sources)
            // Reviewed: what was offered here isn't a reason to offer the review again.
            var found = d.books[i].prepared
            found.reviewed = true
            d.books[i].preparation = found
            switch use.chapters {
            case .keep: break
            case .analysed: usedHeadings = useHeadings(in: &d.books[i], spokenTitles: spokenTitles)
            case .analysedWithNames: if let list { self.use(list, .onHeard, in: &d.books[i]) }
            case .namesOnOwn: if let list { self.use(list, .onOwn, in: &d.books[i]) }
            case .catalogue: if let list { self.use(list, .cut, in: &d.books[i]) }
            }
        }
        // Headings found and not wanted aren't offered again; Find Chapters brings them back.
        if use.chapters == .keep || (use.chapters == .analysed && !usedHeadings) { chapterHearing.turnDown(id) } else { chapterHearing.setAside(id) }
        if !note.isEmpty { status = StatusNote(text: "“\(data.books.first { $0.id == id }?.displayTitle ?? "")” filled in\(note)") }
        return true
    }
}

/// How a search from a book's review ended.
package enum ReviewSearch: Equatable {
    case found, nothing
    /// A catalogue couldn't be reached and none gave the book: the match is as it was.
    case unreachable
}

/// A walk through the books waiting for review, one at a time. Kept on the document, so it
/// survives a detour through Fetch Metadata or Choose Cover.
package struct ReviewSession: Equatable {
    package var books: [UUID]
    package var index: Int
    /// How many books Use and Next has filled in so far.
    package var filled = 0
    /// The fields of the book another sheet was opened from, to come back to.
    package var typed: Typed?
    package struct Typed: Equatable {
        package var book: UUID
        package var title: String
        package var author: String
        package var searched: [String]
        /// The book's own title and author when it was left.
        var had: [String]
    }
    package var current: UUID? { books.indices.contains(index) ? books[index] : nil }
}

/// What Use and Next gives a book: the title and author as typed in its review, the catalogue
/// match shown there (nil without one), and what to do about its chapters.
package struct ReviewUse {
    package var title: String
    package var author: String
    package var match: BookResult?
    package var chapters: ReviewChapterChoice

    package init(title: String, author: String, match: BookResult?, chapters: ReviewChapterChoice) {
        self.title = title
        self.author = author
        self.match = match
        self.chapters = chapters
    }
}

/// The catalogues' CD sets of a book (EditionFinder plugins: Finna, for example).
package enum CDSetSearch {
    /// Asks every finder at once, then lets each add to the sets found (a larger cover, a
    /// description) or offer its own. `unreachable` says which couldn't be asked, and why.
    package static func find(title: String, author: String, with finders: [any EditionFinder]) async -> (sets: [BookResult], unreachable: [String]) {
        var found: [BookResult] = []
        var unreachable: [String] = []
        await withTaskGroup(of: (Int, Result<[BookResult], Error>).self) { group in
            for (i, finder) in finders.enumerated() {
                group.addTask { (i, await Result { try await finder.findEditions(title: title, author: author) }) }
            }
            var answers: [Int: [BookResult]] = [:]
            for await (i, outcome) in group {
                switch outcome {
                case .success(let sets): answers[i] = sets
                case .failure(let error): unreachable.append("\(finders[i].name) couldn't be reached: \(error.localizedDescription)")
                }
            }
            found = finders.indices.flatMap { answers[$0] ?? [] }
        }
        for finder in finders { found = await finder.improve(found, title: title, author: author) }
        return (found, unreachable)
    }
}
