import Foundation

// Where a book stands: its chapters, what it still lacks, whether the library lists it. The
// views add only colours and symbols.

/// Where a book's chapters stand, for the library list and the details panel: whether they have
/// been found (and how), are being listened for, or the book is still the tracks it came as.
package enum ChapterState: Equatable, Sendable {
    case noAudio
    case listening
    case waitingToListen
    /// The book was analysed in the background and what was found waits for Review.
    case toReview
    /// Real chapters: from a catalogue, from listening, from the files' own marks, or made by hand.
    case found(count: Int, source: String?)
    /// Files added as they were, a chapter each: they may well be the chapters.
    case perFile(count: Int)
    /// CD tracks or one long file: no chapters yet.
    case notFound(tracks: Int, fromCD: Bool)

    /// The name chapters found by listening are recorded under, beside the catalogues' names.
    package static let listeningSource = "Listening"
    /// The name chapters found at the book's longest pauses are recorded under (#9).
    package static let pausesSource = "Pauses"

    package var needsChapters: Bool {
        switch self {
        case .notFound, .toReview: return true
        default: return false
        }
    }

    package var text: String {
        switch self {
        case .noAudio: return "No audio yet"
        case .listening: return "Analysing for chapters…"
        case .waitingToListen: return "Waiting to be analysed"
        case .toReview: return "Ready to review"
        case .found(let count, let source):
            let chapters = "\(Format.counted(count, "chapter"))"
            guard let source else { return chapters }
            return source == Self.listeningSource ? "\(chapters), found by analysing the book" : "\(chapters) from \(source)"
        case .perFile(let count): return "\(count) chapters, one per file"
        case .notFound(let tracks, let fromCD):
            return fromCD ? "No chapters yet: \(Format.counted(tracks, "CD track"))" : "No chapters yet: one long file"
        }
    }

    /// What the person can do next about the chapters, wherever the state is shown.
    package var action: ChapterAction? {
        switch self {
        case .notFound, .perFile: return .find
        case .toReview: return .review
        case .found: return .edit
        case .noAudio, .listening, .waitingToListen: return nil
        }
    }
}

/// The next step for a book's chapters.
package enum ChapterAction: Sendable {
    /// Listen to the book for its chapter headings.
    case find
    /// Look at the chapters heard and use them (Review).
    case review
    /// Open the book to rename, join, split and reorder its chapters.
    case edit
}

/// Where Find Chapters by Listening is with a book, when it is busy with it.
package enum ChapterHearingState: Sendable {
    case now, waiting, toReview
}

/// Something a book still lacks before it is a finished audiobook.
package enum BookIssue: String, CaseIterable, Sendable {
    case title = "No title", author = "No author", cover = "No cover", chapters = "No chapters yet"
}

/// The one thing to do next for a book, in the order its checklist reads: who it is by, its
/// cover, its chapters, then the audiobook itself.
package enum BookStep: Equatable, Sendable {
    /// Look the book up: it has no title or no author.
    case details
    case cover
    case findChapters
    /// What was found for the book (details, cover, chapters) waits to be looked at and used.
    case reviewChapters
    case create
    /// Only the details changed since the audiobook was made: write them into its files.
    case updateDetails
    /// A book that already is an M4B: write its details into its own files and call it done.
    case markComplete
    /// A book that already is an M4B, done before, whose details changed since.
    case updateOriginals
}

extension Book {
    /// The book's next step, nil when there is nothing to do: it is finished, has no audio,
    /// is being analysed for chapters, or waits in the queue (`queued`). A book ready to review
    /// is reviewed before anything else, since the review fills in its details and cover; one
    /// being prepared by itself (`preparing`) has no step until it is ready. The library says
    /// whether the made files can take new details (`canUpdateDetails`) and whether the M4B
    /// files it was added from can (`canUpdateOriginals`); both need the files on disk.
    package func nextStep(chapterState: ChapterState, queued: Bool = false, canUpdateDetails: Bool = false,
                          canUpdateOriginals: Bool = false, preparing: Bool = false) -> BookStep? {
        if preparing { return nil }
        if chapterState == .toReview { return .reviewChapters }
        let lacking = issues(chapterState: chapterState)
        if lacking.contains(.title) || lacking.contains(.author) { return .details }
        if lacking.contains(.cover) { return .cover }
        switch chapterState {
        case .noAudio, .listening, .waitingToListen: return nil
        case .toReview: return .reviewChapters
        case .notFound: return .findChapters
        case .found, .perFile: break
        }
        if queued { return nil }
        let alreadyM4B = OriginalFiles.isAlreadyM4B(self)
        guard lastCreated != nil else {
            if alreadyM4B { return canUpdateOriginals ? .markComplete : nil }
            return .create
        }
        switch createdState {
        case .detailsChanged:
            if alreadyM4B { return canUpdateOriginals ? .updateOriginals : nil }
            return canUpdateDetails ? .updateDetails : .create
        case .audioChanged, .notCreated: return readsItsAudiobook ? nil : .create
        case .upToDate: return nil
        }
    }

    /// Its audio is the audiobook it was made into (its working audio was cleared, or it was
    /// added as a made audiobook): making it again would write over the file it reads.
    package var readsItsAudiobook: Bool {
        guard let made = createdFiles, !made.isEmpty else { return false }
        let files = chapters.flatMap(\.files)
        return !files.isEmpty && files.allSatisfy { made.contains($0.storedName) }
    }

    /// Shown in the library: it has audio or at least a title.
    package var isListed: Bool { !isBlank }

    /// Nothing in it yet: no audio and no title (a new book waiting to be filled).
    package var isBlank: Bool { chapters.isEmpty && metadata.title.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Still the files it came as: every chapter one whole file.
    package var hasOnlyWholeFiles: Bool {
        !chapters.isEmpty && chapters.allSatisfy { $0.files.count == 1 && $0.files[0].clipStart == nil }
    }

    /// Where the chapters came from, while they still carry the names they were given then.
    package var chapterSource: String? {
        guard let found = metadata.detailSources?[BookField.chapters.rawValue], !found.value.isEmpty,
              found.value == chapters.map(\.name).joined(separator: "\n") else { return nil }
        return found.source
    }

    /// Where the chapters stand, given what Find Chapters by Listening is doing with the book.
    package func chapterState(hearing: ChapterHearingState? = nil) -> ChapterState {
        guard !chapters.isEmpty else { return .noAudio }
        switch hearing {
        case .now: return .listening
        case .waiting: return .waitingToListen
        case .toReview: return .toReview
        case nil: break
        }
        if let source = chapterSource { return .found(count: chapters.count, source: source) }
        guard hasOnlyWholeFiles else { return .found(count: chapters.count, source: nil) }
        let fromCD = chapters.contains { $0.disc != nil }
        if fromCD || chapters.count == 1 { return .notFound(tracks: chapters.count, fromCD: fromCD) }
        return .perFile(count: chapters.count)
    }

    /// Chapter headings heard in the book wait to be used: every file is analysed, headings
    /// were heard, the book is still the files it came as, and they weren't turned down. What
    /// the library goes by when it opens, so a book analysed earlier still says so.
    package var hasHeadingsWaiting: Bool {
        guard headingsSetAside != true, !chapters.isEmpty, chapterSource == nil, hasOnlyWholeFiles else { return false }
        return !(ChapterSpotter.heardInBook(chapters)?.headings.isEmpty ?? true)
    }

    /// What the book still lacks, given where its chapters stand.
    package func issues(chapterState: ChapterState) -> [BookIssue] {
        var issues: [BookIssue] = []
        if metadata.title.trimmingCharacters(in: .whitespaces).isEmpty { issues.append(.title) }
        if metadata.author.trimmingCharacters(in: .whitespaces).isEmpty { issues.append(.author) }
        if coverArtName == nil { issues.append(.cover) }
        if chapterState.needsChapters { issues.append(.chapters) }
        return issues
    }
}

extension Chapter {
    /// Re-cuts the whole book into the given chapters by time, splitting files where a
    /// chapter starts inside one. A mark within `snap` seconds of a file boundary moves to
    /// it, so books whose files already match their chapters aren't cut a moment off.
    /// Marks past the end of the book are dropped; pictures follow the chapter a new one
    /// starts in.
    package static func rechapter(_ chapters: [Chapter], marks: [SourceChapter], snap: Double = 2) -> [Chapter] {
        var pieces: [(file: AudioFile, start: Double, art: String?)] = []
        var total = 0.0
        for ch in chapters {
            for f in ch.files {
                pieces.append((f, total, ch.artName))
                total += f.duration
            }
        }
        let boundaries = pieces.map(\.start) + [total]
        let sorted = marks.sorted { $0.start < $1.start }.filter { $0.start < total - 1 }
        guard !sorted.isEmpty else { return chapters }
        var cuts: [Double] = [0]
        for mark in sorted.dropFirst() {
            var t = mark.start
            if let near = boundaries.min(by: { abs($0 - t) < abs($1 - t) }), abs(near - t) <= snap { t = near }
            if t > cuts[cuts.count - 1] + PartPlanner.slack && t < total - PartPlanner.slack { cuts.append(t) }
        }
        var titles: [String] = [sorted[0].title]
        for mark in sorted.dropFirst() where titles.count < cuts.count { titles.append(mark.title) }
        var out: [Chapter] = []
        for (i, from) in cuts.enumerated() {
            let to = i + 1 < cuts.count ? cuts[i + 1] : total
            var files: [AudioFile] = []
            var art: String?
            for p in pieces {
                let a = max(from, p.start), b = min(to, p.start + p.file.duration)
                guard b - a > PartPlanner.slack / 2 else { continue }
                if files.isEmpty { art = p.art }
                var piece = p.file
                if a > p.start || b < p.start + p.file.duration {
                    piece.id = UUID()
                    piece.clipStart = p.file.startInFile + (a - p.start)
                    piece.duration = b - a
                }
                files.append(piece)
            }
            if !files.isEmpty { out.append(Chapter(name: titles[i], files: files, artName: art)) }
        }
        return out
    }

    /// The chapters with one more, named `name`, starting `seconds` into the book: the chapter
    /// it falls in ends there, and a file is cut when the break lands inside one (a break
    /// within `snap` seconds of a file boundary moves to it). Every other chapter stays as it
    /// is. nil when the break is outside the book or where a chapter already starts.
    package static func addingBreak(to chapters: [Chapter], at seconds: Double, named name: String, snap: Double = 2) -> [Chapter]? {
        let slack = PartPlanner.slack
        var start = 0.0
        for (index, chapter) in chapters.enumerated() {
            let end = start + chapter.duration
            defer { start = end }
            guard seconds > start + slack, seconds < end - slack else { continue }
            var inner: [Double] = []
            var at = start
            for file in chapter.files.dropLast() {
                at += file.duration
                inner.append(at)
            }
            var t = seconds
            if let near = inner.min(by: { abs($0 - t) < abs($1 - t) }), abs(near - t) <= snap { t = near }
            var before: [AudioFile] = [], after: [AudioFile] = []
            var fileStart = start
            for file in chapter.files {
                let fileEnd = fileStart + file.duration
                if fileEnd <= t + slack {
                    before.append(file)
                } else if fileStart >= t - slack {
                    after.append(file)
                } else {
                    var head = file, tail = file
                    head.duration = t - fileStart
                    tail.id = UUID()
                    tail.clipStart = file.startInFile + (t - fileStart)
                    tail.duration = fileEnd - t
                    before.append(head)
                    after.append(tail)
                }
                fileStart = fileEnd
            }
            guard !before.isEmpty, !after.isEmpty else { return nil }
            var out = chapters
            out[index].files = before
            out.insert(Chapter(name: name, files: after), at: index + 1)
            return out
        }
        return nil
    }
}

extension Metadata {
    /// Fills only the details that are still empty from the first file's tags: title from the
    /// album, author from the artist (or album artist), narrator from the composer, or from
    /// the album artist when the artist is someone else (where this app writes the reader,
    /// unless set otherwise), series, genres, language, year, description and copyright.
    /// Nothing the person typed is replaced.
    package mutating func fillEmpty(from tags: BookTags) {
        if title.isEmpty, let album = tags.album { title = album }
        if author.isEmpty, let artist = tags.artist ?? tags.albumArtist { author = artist }
        if narratedBy.isEmpty {
            if let composer = tags.composer, composer != author {
                narratedBy = composer
            } else if let artist = tags.artist, let reader = tags.albumArtist, reader != artist, reader != author {
                narratedBy = reader
            }
        }
        if description.isEmpty, let text = tags.description { description = text }
        if copyright.isEmpty, let text = tags.copyright { copyright = text }
        if series.isEmpty, let tagSeries = tags.series {
            series = tagSeries
            if seriesPosition.isEmpty, let part = tags.seriesPart { seriesPosition = part }
            if seriesTotal.isEmpty, let total = tags.seriesTotal { seriesTotal = total }
        }
        if !tags.genres.isEmpty { genres = realGenres + tags.genres }
        if language == nil, let tagLanguage = tags.language { language = tagLanguage }
        if date == nil, let tagYear = tags.year { year = tagYear }
    }
}

extension LibraryData {
    /// The same library with files and pictures at their new places: `files` by file id,
    /// `images` by old name, `folders` (books' folders renamed) by old path, after books are
    /// written into their folders.
    package func relocated(files: [UUID: String], images: [String: String], folders: [String: String] = [:]) -> LibraryData {
        var d = self
        for b in d.books.indices {
            let before = d.books[b]
            defer { if d.books[b] != before { d.books[b] = d.books[b].keepingCreatedState(of: before) } }
            if let folder = d.books[b].folderName, let new = folders[folder] { d.books[b].folderName = new }
            for c in d.books[b].chapters.indices {
                for f in d.books[b].chapters[c].files.indices {
                    if let new = files[d.books[b].chapters[c].files[f].id] { d.books[b].chapters[c].files[f].storedName = new }
                }
                if let art = d.books[b].chapters[c].artName, let new = images[art] { d.books[b].chapters[c].artName = new }
            }
            if let cover = d.books[b].coverArtName, let new = images[cover] { d.books[b].coverArtName = new }
        }
        return d
    }
}
