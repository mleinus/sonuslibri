import Foundation
import Observation
import AudiobookCore
import ServerPlugins

/// Creates audiobooks: turns books into finished part files, with their tags, chapters and
/// pictures, and hands them to the output plugins.
@MainActor
package enum AudiobookCreator {
    /// The book's folders inside the chosen folder, named by the folder pattern in Settings,
    /// when Settings asks for them (not for the Music app's automatic folder, which files its
    /// own way). Added at the person's request.
    package nonisolated static func bookSubfolder(_ m: Metadata, format: OutputFormat, location: OutputLocation) -> String {
        guard location != .musicMedia, AppSettings.organizeInFolders else { return "" }
        return NamePattern.folders(AppSettings.folders(), for: m)
    }

    /// The book's Author/Title folder inside the chosen output folder (not created yet: that
    /// waits until the space check has passed).
    static func bookFolder(in base: URL, format: OutputFormat, metadata: Metadata) -> URL {
        let s = AppSettings.shared
        let location = format == .m4b ? s.audiobookLocation : s.musicLocation
        let sub = bookSubfolder(metadata, format: format, location: location)
        return sub.isEmpty ? base : base.appendingPathComponent(sub, isDirectory: true)
    }

    /// The disk a folder is on (its volume), found from the nearest folder that exists.
    private static func disk(of folder: URL) -> (id: String, name: String, existing: URL) {
        var url = folder
        while !FileManager.default.fileExists(atPath: url.path), url.pathComponents.count > 1 { url.deleteLastPathComponent() }
        let values = try? url.resourceValues(forKeys: [.volumeIdentifierKey, .volumeLocalizedNameKey])
        let id = values?.volumeIdentifier.map { "\($0)" } ?? "/"
        return (id, values?.volumeLocalizedName ?? "the disk", url)
    }

    /// Room on each disk the books go to, checked before anything is written: every finished
    /// file plus the largest part once more (see SpaceNeeded). nil when there is room, else what
    /// to tell the person.
    private static func spaceProblem(_ jobs: [Job]) -> String? {
        var disks: [String: (name: String, existing: URL, books: [(total: Int64, largestPart: Int64)])] = [:]
        for job in jobs {
            let d = disk(of: job.folder)
            let share = SpaceNeeded.book(totalBytes: job.book.estimatedOutputBytes, parts: job.parts)
            disks[d.id, default: (d.name, d.existing, [])].books.append(share)
        }
        let short = disks.values.compactMap { d -> String? in
            let needed = SpaceNeeded.onDisk(d.books)
            guard let available = DiskSpace.available(at: d.existing), available < needed else { return nil }
            return "“\(d.name)” needs \(Format.bytes(needed)) and has \(Format.bytes(available)) free."
        }
        return short.isEmpty ? nil : short.sorted().joined(separator: "\n")
    }

    /// The output folder from Settings, or asked for.
    static func baseFolder(for format: OutputFormat) -> URL? {
        let s = AppSettings.shared
        let location = format == .m4b ? s.audiobookLocation : s.musicLocation
        let path = format == .m4b ? s.audiobookPath : s.musicPath
        switch location {
        case .path where !path.isEmpty:
            return URL(fileURLWithPath: path, isDirectory: true)
        case .musicMedia:
            let auto = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Music/Music/Media.localized/Automatically Add to Music.localized", isDirectory: true)
            if FileManager.default.fileExists(atPath: auto.path) { return auto }
            fallthrough
        default:
            return LibraryEngine.sharedFrontEnd.chooseOutputFolder()
        }
    }

    /// Creates the selected book's audiobook.
    package static func create(_ doc: LibraryEngine) { create(doc, books: [doc.data.current]) }

    /// One book ready to write.
    private struct Job {
        var book: Book
        var parts: [PartPlan]
        var folder: URL
        var coverJPEG: Data?
        var chapterImages: [Int: Data]
        var passthrough: Bool
    }

    /// Creates the audiobooks of these books (by index), one after another, in one go.
    package static func create(_ doc: LibraryEngine, books: [Int]) {
        guard !doc.busy else { return }
        var jobs: [Job] = []
        var bases: [OutputFormat: URL] = [:]
        for i in books where doc.data.books.indices.contains(i) {
            let book = doc.data.books[i]
            let options = book.audiobookOptions
            let parts = book.plannedParts
            guard !parts.isEmpty else { continue }
            // The output folder is asked for once per format, not once per book.
            guard let base = bases[options.format] ?? baseFolder(for: options.format) else { return }
            bases[options.format] = base
            let folder = bookFolder(in: base, format: options.format, metadata: book.metadata)
            jobs.append(Job(book: book, parts: parts, folder: folder, coverJPEG: coverJPEG(doc: doc, name: book.coverArtName),
                            chapterImages: makeChapterImages(doc: doc, book: book),
                            passthrough: book.joinsUnchanged))
        }
        guard !jobs.isEmpty else {
            doc.alert = WindowAlert(title: "Nothing to create", message: "The selected books have no audio yet: add files or import a CD into them first.")
            return
        }
        if let problem = spaceProblem(jobs) {
            doc.alert = WindowAlert(title: "Not enough space", message: problem
                + "\nEach part is briefly written twice as it is finished, so the largest part is counted once more.")
            return
        }
        // Only now, with room on every disk, are the book folders made.
        for job in jobs {
            do {
                try FileManager.default.createDirectory(at: job.folder, withIntermediateDirectories: true)
            } catch {
                doc.alert = WindowAlert(title: "The folder for “\(job.book.displayTitle)” can't be created",
                                         message: error.localizedDescription)
                return
            }
        }

        let title = jobs.count > 1 ? "Creating \(jobs.count) audiobooks"
            : "Creating “\(jobs[0].book.displayTitle)”"
        let activity = Activity(.creating, title: title)
        doc.activity = activity
        let settings = AppSettings.shared
        doc.creatingBooks = jobs.map(\.book.id)

        Task {
            var written: [Written] = []
            var current = ""
            var made: [UUID] = []
            var madeTitle = ""
            // The files of the books already made: Stop drops only what comes after them.
            var finished = 0
            do {
                for (j, job) in jobs.enumerated() {
                    var book = job.book
                    let options = book.audiobookOptions
                    let parts = job.parts
                    // Taken out of the queue while the books before it were made.
                    guard doc.creatingBooks.contains(book.id) else { continue }
                    // The queue was paused: the next book waits here until it is resumed.
                    while doc.queuePaused, !activity.canceled {
                        activity.step = "Paused · next: \(book.displayTitle)"
                        try await Task.sleep(for: .milliseconds(300))
                        guard doc.creatingBooks.contains(book.id) else { break }
                    }
                    if activity.canceled { throw WriterError.canceled }
                    guard doc.creatingBooks.contains(book.id) else { continue }
                    current = book.displayTitle
                    // Several books: the status display shows the one being made, its bar and
                    // time left its own, so one book's time isn't read as the whole queue's.
                    if jobs.count > 1 { activity.begin("Creating “\(current)”") }
                    let bookStep = jobs.count > 1 ? "Book \(j + 1) of \(jobs.count) · " : ""
                    let firstOfBook = written.count
                    if options.levels, !book.unmeasuredFiles.isEmpty {
                        book = try await measureLoudness(of: book, doc: doc, activity: activity, step: bookStep)
                    }
                    for plan in parts {
                        let name = AudiobookFiles.partName(plan: plan, count: parts.count, book: book, style: options.partStyle,
                                                           names: settings.perChapterPartNames)
                        activity.step = bookStep + (parts.count > 1 ? "part \(plan.index + 1) of \(parts.count)" : "writing the audiobook")
                        let share = 1 / Double(parts.count)
                        let base = Double(plan.index) / Double(parts.count)
                        let writer = partWriter(plan, name: name, of: parts.count, book: book, imported: doc.importedFolder,
                                                coverJPEG: job.coverJPEG, chapterImages: job.chapterImages, passthrough: job.passthrough,
                                                authorSlot: settings.authorSlot, narratorSlot: settings.narratorSlot,
                                                cancel: activity.stop) { f in
                            Task { @MainActor in activity.fraction = base + f * share }
                        }
                        let folder = job.folder, format = options.format
                        let file = AudiobookFiles.fileName(plan: plan, count: parts.count, book: book, style: options.partStyle,
                                                           names: settings.perChapterPartNames, pattern: settings.fileNames)
                        let dest = try await Task.detached { try await write(writer, name: file, format: format, into: folder) }.value
                        written.append(Written(url: dest, format: options.format, book: book.metadata, cover: job.coverJPEG))
                    }
                    // Each book is marked as made as soon as its last part is written.
                    doc.markCreated(book.id, files: written[firstOfBook...].map(\.url), key: Book.createdKey(of: book, parts: parts))
                    doc.creatingBooks.removeAll { $0 == book.id }
                    made.append(book.id)
                    madeTitle = current
                    finished = written.count
                }
                doc.creatingBooks = []
                if written.isEmpty {
                    doc.activity = nil
                    doc.status = StatusNote(text: "Nothing was created: the books were taken out of the queue")
                    doc.startQueuedAudiobooks()
                } else {
                    finish(doc: doc, written: written, books: made, title: made.count == 1 ? current : nil)
                }
            } catch {
                doc.creatingBooks = []
                doc.activity = nil
                if case WriterError.canceled = error {
                    // The book being made is dropped; those made before it in this run stay
                    // made, and go on as made books do (sent, added to Books, cleared).
                    for item in written[finished...] { try? FileManager.default.removeItem(at: item.url) }
                    doc.queuedAudiobooks = []
                    if made.isEmpty {
                        doc.status = StatusNote(text: "Creating “\(current)” was stopped")
                    } else {
                        let kept = Array(written[..<finished])
                        finish(doc: doc, written: kept, books: made, title: made.count == 1 ? madeTitle : nil)
                        let before = made.count == 1 ? "“\(madeTitle)” was made before it" : "\(made.count) audiobooks were made before it"
                        doc.status = StatusNote(text: "Creating “\(current)” was stopped; \(before)", files: kept.map(\.url))
                    }
                } else {
                    doc.alert = WindowAlert(title: "“\(current)” couldn't be created", message: error.localizedDescription)
                    doc.status = StatusNote(text: "“\(current)” couldn't be created")
                }
            }
        }
    }

    /// Measures the book's files not measured yet (#11), for levelling; keeps what it finds
    /// with the files in the library and returns the book with it.
    private static func measureLoudness(of book: Book, doc: LibraryEngine, activity: Activity, step: String) async throws -> Book {
        let missing = book.unmeasuredFiles
        var found: [String: Loudness] = [:]
        defer { doc.keepLoudness(found) }
        for (i, file) in missing.enumerated() {
            activity.step = step + "measuring the volume" + (missing.count > 1 ? " · file \(i + 1) of \(missing.count)" : "")
            let url = doc.audioURL(file), rate = file.sampleRate, channels = file.channels, stop = activity.stop
            found[file.storedName] = try await Task.detached {
                try await LoudnessMeasure.loudness(of: url, sampleRate: rate, channels: channels, cancel: stop)
            }.value
        }
        var measured = book
        for c in measured.chapters.indices {
            for f in measured.chapters[c].files.indices {
                if let l = found[measured.chapters[c].files[f].storedName] { measured.chapters[c].files[f].loudness = l }
            }
        }
        return measured
    }

    /// The writer of one part of a book: its pieces of files, chapter marks with their pictures,
    /// and tags in the slots Settings chose. `imported` is the library's folder of added files.
    /// `fromCreated` is the part's file made before (and its length): its audio is copied as it
    /// is, under the details given now (Update Details).
    package nonisolated static func partWriter(_ plan: PartPlan, name: String, of count: Int, book: Book, imported: URL,
                                       coverJPEG: Data?, chapterImages: [Int: Data], passthrough: Bool,
                                       authorSlot: TagSlot, narratorSlot: TagSlot, fromCreated: (url: URL, duration: Double)? = nil,
                                       cancel: CancelFlag? = nil,
                                       progress: @escaping @Sendable (Double) -> Void = { _ in }) -> AudioWriter {
        let options = book.audiobookOptions
        let gains = options.levels && !passthrough && fromCreated == nil ? book.levellingGains : [:]
        let segments = fromCreated.map { [WriterSegment(url: $0.url, start: 0, duration: $0.duration)] } ?? plan.segments.map {
            WriterSegment(url: LibraryEngine.audioURL($0.file.storedName, in: imported), start: $0.start, duration: $0.duration,
                          gain: gains[$0.file.id] ?? 0)
        }
        var chapters = plan.chapters.map { ch in
            WriterChapter(title: ch.title, start: ch.start, duration: ch.duration, image: chapterImages[ch.chapterIndex])
        }
        // Marks past the end of the file made before would leave the writer waiting for audio.
        if let length = fromCreated?.duration {
            chapters = chapters.filter { $0.start < length - PartPlanner.slack }
            if let last = chapters.indices.last { chapters[last].duration = length - chapters[last].start }
        }
        let meta = AudiobookFiles.metadataItems(metadata: book.metadata, partTitle: name, part: plan.index + 1,
                                                of: count, coverJPEG: coverJPEG, format: options.format,
                                                authorSlot: authorSlot, narratorSlot: narratorSlot)
        return AudioWriter(segments: segments, chapters: chapters, metadata: meta,
                           settings: options.audio.resolved(for: book.chapters.flatMap(\.files)),
                           passthrough: passthrough || fromCreated != nil, language: book.metadata.language, cancel: cancel, progress: progress)
    }

    // MARK: Updating details

    /// One book whose files get its details as they are now.
    private struct Update {
        var book: Book
        var parts: [PartPlan]
        var old: [URL]
        var folder: URL
        /// The output folder from Settings: only folders inside it are removed when emptied.
        var base: URL?
        var coverJPEG: Data?
        var chapterImages: [Int: Data]
    }

    /// Update Details: rewrites the created files of books whose details alone changed since
    /// (tags, cover, chapter names and marks), copying the audio already in them as it is, so
    /// it takes seconds instead of hours. Each part is written beside the old one, which goes
    /// to the Trash once the new one is finished; the files get the folder and names the
    /// details give now. The copies in Books or Music aren't sent again: they would be added
    /// a second time.
    package static func updateDetails(_ doc: LibraryEngine, books ids: [UUID]) {
        guard !doc.busy else { return }
        let s = AppSettings.shared
        let updates: [Update] = ids.compactMap { id in
            guard let book = doc.data.books.first(where: { $0.id == id }), doc.canUpdateDetails(book),
                  let old = doc.createdFilesInPlace(book) else { return nil }
            let format = book.audiobookOptions.format
            let location = format == .m4b ? s.audiobookLocation : s.musicLocation
            let path = format == .m4b ? s.audiobookPath : s.musicPath
            // Files in the chosen output folder go where Create would put the book now; files
            // anywhere else stay where they are.
            let chosen = location == .path && !path.isEmpty ? URL(fileURLWithPath: path, isDirectory: true) : nil
            let base = chosen.flatMap { isInside(old[0], $0) ? $0 : nil }
            let folder = base.map { bookFolder(in: $0, format: format, metadata: book.metadata) } ?? old[0].deletingLastPathComponent()
            return Update(book: book, parts: book.plannedParts, old: old, folder: folder, base: base,
                          coverJPEG: coverJPEG(doc: doc, name: book.coverArtName), chapterImages: makeChapterImages(doc: doc, book: book))
        }
        guard !updates.isEmpty else { return }
        let activity = Activity(.creating, title: updates.count > 1 ? "Updating \(updates.count) audiobooks"
                                                                    : "Updating “\(updates[0].book.displayTitle)”")
        doc.activity = activity
        Task {
            var current = ""
            var made: [URL] = []
            for (j, update) in updates.enumerated() {
                let book = update.book, options = book.audiobookOptions, parts = update.parts
                current = book.displayTitle
                var files = update.old
                do {
                    try FileManager.default.createDirectory(at: update.folder, withIntermediateDirectories: true)
                    for plan in parts {
                        if activity.canceled { throw WriterError.canceled }
                        let name = AudiobookFiles.partName(plan: plan, count: parts.count, book: book, style: options.partStyle,
                                                           names: s.perChapterPartNames)
                        let bookStep = updates.count > 1 ? "Book \(j + 1) of \(updates.count) · \(current) · " : ""
                        activity.step = bookStep + (parts.count > 1 ? "part \(plan.index + 1) of \(parts.count)" : "updating the details")
                        let old = update.old[plan.index]
                        let length = try await AudioProbe.probe(old).duration
                        let share = 1 / Double(updates.count) / Double(parts.count)
                        let base = (Double(j) + Double(plan.index) / Double(parts.count)) / Double(updates.count)
                        let writer = partWriter(plan, name: name, of: parts.count, book: book, imported: doc.importedFolder,
                                                coverJPEG: update.coverJPEG, chapterImages: update.chapterImages, passthrough: true,
                                                authorSlot: s.authorSlot, narratorSlot: s.narratorSlot, fromCreated: (old, length),
                                                cancel: activity.stop) { f in
                            Task { @MainActor in activity.fraction = base + f * share }
                        }
                        let folder = update.folder, format = options.format
                        let file = AudiobookFiles.fileName(plan: plan, count: parts.count, book: book, style: options.partStyle,
                                                           names: s.perChapterPartNames, pattern: s.fileNames)
                        files[plan.index] = try await Task.detached { try await replace(old, with: writer, name: file, format: format, into: folder) }.value
                    }
                    doc.markCreated(book.id, files: files, key: Book.createdKey(of: book, parts: parts))
                    if let base = update.base {
                        removeEmptyFolders(Set(update.old.map { $0.deletingLastPathComponent() }).subtracting([update.folder]), inside: base)
                    }
                    made += files
                } catch {
                    // Parts already updated are kept; the book still shows its details changed.
                    doc.markCreated(book.id, files: files, key: nil)
                    doc.activity = nil
                    if case WriterError.canceled = error {
                        doc.status = StatusNote(text: "Updating “\(current)” was stopped")
                    } else {
                        doc.alert = WindowAlert(title: "“\(current)” couldn't be updated", message: error.localizedDescription)
                        doc.status = StatusNote(text: "“\(current)” couldn't be updated")
                    }
                    doc.startQueuedAudiobooks()
                    return
                }
            }
            doc.activity = nil
            doc.front.play(sound: s.createdSound)
            let what = updates.count == 1 ? "“\(current)”" : "\(updates.count) audiobooks"
            let sent = Plugins.registry.enabled((any OutputTarget).self)
                .filter { target in updates.contains { target.formats.contains($0.book.audiobookOptions.format) } }
            let note = sent.isEmpty ? "" : " · not sent again to \(sent.map(\.name).joined(separator: ", "))"
            doc.status = StatusNote(text: "Updated the details of \(what): \(Format.counted(made.count, "file"))\(note)", files: made)
            doc.startQueuedAudiobooks()
        }
    }

    // MARK: Updating original files

    /// Update Original Files: the files the books were added from get the books' details and
    /// cover as they are now, and their chapter marks when `chapters` is on (otherwise each file
    /// keeps its own). The audio is copied as it is, so it takes seconds. Each file is written
    /// beside the original, which goes to the Trash once the new one is finished; the new one
    /// takes the original's name.
    package static func updateOriginals(_ doc: LibraryEngine, books ids: [UUID], chapters: Bool) {
        guard !doc.busy else { return }
        let s = AppSettings.shared
        let books: [(book: Book, files: [OriginalFile], cover: Data?, images: [Int: Data])] = ids.compactMap { id in
            guard let book = doc.data.books.first(where: { $0.id == id }) else { return nil }
            let plan = doc.originals(of: book)
            guard plan.canUpdate else { return nil }
            return (book, plan.files, coverJPEG(doc: doc, name: book.coverArtName), chapters ? makeChapterImages(doc: doc, book: book) : [:])
        }
        guard !books.isEmpty else { return }
        let activity = Activity(.creating, title: books.count > 1 ? "Updating the original files of \(books.count) books"
                                                                  : "Updating the original files of “\(books[0].book.displayTitle)”")
        doc.activity = activity
        let (authorSlot, narratorSlot) = (s.authorSlot, s.narratorSlot)
        Task {
            var current = ""
            var made: [URL] = []
            do {
                for (j, item) in books.enumerated() {
                    current = item.book.displayTitle
                    for (i, file) in item.files.enumerated() {
                        if activity.canceled { throw WriterError.canceled }
                        let url = URL(fileURLWithPath: file.path)
                        let bookStep = books.count > 1 ? "Book \(j + 1) of \(books.count) · \(current) · " : ""
                        activity.step = bookStep + (item.files.count > 1 ? "file \(i + 1) of \(item.files.count)" : url.lastPathComponent)
                        let probed = try await AudioProbe.probe(url)
                        let share = 1 / Double(books.count) / Double(item.files.count)
                        let base = (Double(j) + Double(i) / Double(item.files.count)) / Double(books.count)
                        let writer = originalWriter(file, length: probed.duration, keeping: chapters ? nil : probed.chapters,
                                                    number: i, of: item.files.count, book: item.book, coverJPEG: item.cover,
                                                    chapterImages: item.images, authorSlot: authorSlot, narratorSlot: narratorSlot,
                                                    cancel: activity.stop) { f in
                            Task { @MainActor in activity.fraction = base + f * share }
                        }
                        try await Task.detached { try await overwrite(url, with: writer) }.value
                        made.append(url)
                    }
                    // A book that already is an M4B is finished once its own files carry its
                    // details: it counts as made (Mark as Complete), its files as the result.
                    if OriginalFiles.isAlreadyM4B(item.book) {
                        doc.markCreated(item.book.id, files: item.files.map { URL(fileURLWithPath: $0.path) },
                                        key: Book.createdKey(of: item.book, parts: item.book.plannedParts))
                    }
                }
            } catch {
                doc.activity = nil
                let done = made.isEmpty ? "" : " (\(Format.counted(made.count, "file")) already updated)"
                if case WriterError.canceled = error {
                    doc.status = StatusNote(text: "Updating the original files of “\(current)” was stopped\(done)", files: made)
                } else {
                    doc.alert = WindowAlert(title: "The original files of “\(current)” couldn't be updated",
                                            message: error.localizedDescription + done)
                    doc.status = StatusNote(text: "The original files of “\(current)” couldn't be updated\(done)", files: made)
                }
                doc.startQueuedAudiobooks()
                return
            }
            doc.activity = nil
            doc.front.play(sound: s.createdSound)
            let what = books.count == 1 ? "“\(current)”" : "\(books.count) books"
            doc.status = StatusNote(text: "Updated the original files of \(what): \(Format.counted(made.count, "file"))", files: made)
            doc.startQueuedAudiobooks()
        }
    }

    /// The writer for one original file: its whole audio as it is, under the book's details, with
    /// the book's chapter marks for it, or `keeping` the file's own marks.
    package nonisolated static func originalWriter(_ file: OriginalFile, length: Double, keeping: [SourceChapter]?, number: Int, of count: Int,
                                           book: Book, coverJPEG: Data?, chapterImages: [Int: Data],
                                           authorSlot: TagSlot, narratorSlot: TagSlot, cancel: CancelFlag? = nil,
                                           progress: @escaping @Sendable (Double) -> Void = { _ in }) -> AudioWriter {
        let url = URL(fileURLWithPath: file.path)
        var chapters = keeping.map { $0.map { WriterChapter(title: $0.title, start: $0.start, duration: $0.duration, image: nil) } }
            ?? file.chapters.map { WriterChapter(title: $0.title, start: $0.start, duration: $0.duration, image: chapterImages[$0.chapterIndex]) }
        // Marks past the end would leave the writer waiting for audio that isn't there.
        chapters = chapters.filter { $0.start < length - PartPlanner.slack }
        for i in chapters.indices { chapters[i].duration = min(chapters[i].duration, length - chapters[i].start) }
        let plan = PartPlan(index: number, segments: [], chapters: file.chapters)
        // Named as Create names a book's files one per source file (the naming setting is for One File per Chapter).
        let name = AudiobookFiles.partName(plan: plan, count: count, book: book, style: .betweenFiles, names: .titleAndNumber)
        let format: OutputFormat = url.pathExtension.lowercased() == "m4b" ? .m4b : .m4a
        let meta = AudiobookFiles.metadataItems(metadata: book.metadata, partTitle: name, part: number + 1, of: count,
                                                coverJPEG: coverJPEG, format: format, authorSlot: authorSlot, narratorSlot: narratorSlot)
        return AudioWriter(segments: [WriterSegment(url: url, start: 0, duration: length)], chapters: chapters, metadata: meta,
                           settings: AudioSettings(preset: .source), passthrough: true, language: book.metadata.language,
                           cancel: cancel, progress: progress)
    }

    /// Writes the file anew beside itself, then puts the old one in the Trash and gives the new one
    /// its name, so a stopped or failed update leaves the old file as it was. The old file is never
    /// deleted outright: on a disk without a Trash the update stops instead.
    /// `discard` puts the old file away (the self-test removes its own instead).
    package nonisolated static func overwrite(_ url: URL, with writer: AudioWriter,
                                      discard: @Sendable (URL) throws -> Void = { try Trash.move($0) }) async throws {
        let temp = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).m4a")
        do {
            try await writer.write(to: temp)
            do { try discard(url) } catch {
                throw WriterError.cannotWrite("“\(url.lastPathComponent)” can't be moved to the Trash (\(error.localizedDescription)), so it was left as it was.")
            }
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
        try FileManager.default.moveItem(at: temp, to: url)
    }

    /// Writes the new part beside the old one, then puts the old one in the Trash and gives the
    /// new one its name, so a stopped or failed update leaves the old file as it was. The old
    /// file is never deleted outright: on a disk without a Trash the update stops instead.
    nonisolated static func replace(_ old: URL, with writer: AudioWriter, name: String, format: OutputFormat, into folder: URL) async throws -> URL {
        let temp = folder.appendingPathComponent(".\(UUID().uuidString).m4a")
        do {
            try await writer.write(to: temp)
            do { try Trash.move(old) } catch {
                throw WriterError.cannotWrite("“\(old.lastPathComponent)” can't be moved to the Trash (\(error.localizedDescription)), so it was left as it was. Create the audiobook again instead.")
            }
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
        let dest = Library.unique(in: folder, preferred: "\(AudiobookFiles.safeFileName(name)).\(format.fileExtension)")
        try FileManager.default.moveItem(at: temp, to: dest)
        return dest
    }

    /// Whether a file or folder is somewhere inside a folder (not the folder itself).
    nonisolated static func isInside(_ url: URL, _ folder: URL) -> Bool {
        let root = folder.standardizedFileURL.path
        return url.standardizedFileURL.path.hasPrefix(root.hasSuffix("/") ? root : root + "/")
    }

    /// Removes the folders the files were moved out of when nothing is left in them (a
    /// renamed book's old Title folder), and their Author folder when that is empty too; never
    /// the output folder itself or anything outside it.
    package nonisolated static func removeEmptyFolders(_ folders: Set<URL>, inside base: URL) {
        let fm = FileManager.default
        func removeIfEmpty(_ folder: URL) -> Bool {
            guard isInside(folder, base),
                  let items = try? fm.contentsOfDirectory(atPath: folder.path),
                  items.allSatisfy({ $0 == ".DS_Store" }) else { return false }
            return (try? fm.removeItem(at: folder)) != nil
        }
        for folder in folders where removeIfEmpty(folder) {
            _ = removeIfEmpty(folder.deletingLastPathComponent())
        }
    }

    /// Writes a part into the folder: to a hidden file first, moved to its safe, unique name
    /// only when finished, so a part stopped or failed halfway leaves no file behind.
    package nonisolated static func write(_ writer: AudioWriter, name: String, format: OutputFormat, into folder: URL) async throws -> URL {
        let temp = folder.appendingPathComponent(".\(UUID().uuidString).m4a")
        do { try await writer.write(to: temp) } catch {
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
        let dest = Library.unique(in: folder, preferred: "\(AudiobookFiles.safeFileName(name)).\(format.fileExtension)")
        try FileManager.default.moveItem(at: temp, to: dest)
        return dest
    }

    /// One finished file, with the book it belongs to.
    package struct Written {
        package var url: URL
        package var format: OutputFormat
        package var book: Metadata
        /// The cover as JPEG, for targets that write it beside the files.
        package var cover: Data?
    }

    private static func finish(doc: LibraryEngine, written: [Written], books: [UUID], title: String?) {
        let settings = AppSettings.shared
        doc.activity = nil
        doc.front.play(sound: settings.createdSound)
        let sending = Task { await deliver(written, doc: doc) }
        // The status display says it (click to show the files); a notification reaches the
        // person away from the Mac.
        let what = title.map { "“\($0)”" } ?? "\(books.count) audiobooks"
        let files = written.count == 1 ? "1 file" : "\(written.count) files"
        doc.status = StatusNote(text: "Created \(what): \(files)", files: written.map(\.url))
        if settings.notifyCreated {
            doc.front.notify(title: "\(title ?? "\(books.count) audiobooks") \(books.count > 1 ? "are" : "is") ready",
                                 body: written.map(\.url.lastPathComponent).joined(separator: ", "))
        }
        // Queued books start first: what the made ones were made from is then asked about (or
        // cleared, as Settings → General says) while the next one is being made.
        doc.startQueuedAudiobooks()
        // Books that are to leave once sent wait for the upload; the rest are cleared as before.
        guard settings.afterSending == .remove, !LibraryEngine.serversSentTo.isEmpty else { return doc.cleanUpSources(of: books) }
        Task {
            let arrived = await sending.value
            let sent = Set(doc.data.books.filter { books.contains($0.id) && arrived.contains($0.metadata) }.map(\.id))
            doc.cleanUpSources(of: doc.removeSent(sent: sent, of: books, removing: true))
        }
    }

    /// Hands each book's files to the output plugins that are on and take their format (Add
    /// to Books, Send to Music, …), a book at a time. A plugin that fails says so in an alert.
    /// Returns the books (by their details) that reached every home server they were sent to.
    private static func deliver(_ written: [Written], doc: LibraryEngine) async -> [Metadata] {
        var groups: [[Written]] = []
        for item in written {
            if let last = groups.last?.last, last.format == item.format, last.book == item.book {
                groups[groups.count - 1].append(item)
            } else {
                groups.append([item])
            }
        }
        // A home server switched on before its settings were filled in is passed over.
        let targets = Plugins.registry.enabled((any OutputTarget).self).filter { ($0 as? HomeServerTarget)?.isReady != false }
        // How many home servers each book reached, and the books that missed one.
        var reached = groups.map { _ in 0 }
        var missed: Set<Int> = []
        func hand(_ i: Int, to target: any OutputTarget, replacing: Bool = false) async {
            let (files, format, book, cover) = (groups[i].map(\.url), groups[i][0].format, groups[i][0].book, groups[i][0].cover)
            let server = target as? HomeServerTarget
            do {
                try await doc.atWork(target) {
                    if let server {
                        try await server.send(files, book: book, cover: cover, replacing: replacing) { _ in }
                    } else {
                        try await target.deliver(files, format: format, book: book, cover: cover)
                    }
                }
                if server != nil { reached[i] += 1 }
            } catch {
                if server != nil { missed.insert(i) }
                if error is CancellationError {
                    doc.status = StatusNote(text: "\(target.name) stopped")
                } else {
                    doc.alert = WindowAlert(title: "\(target.name) didn't get “\(book.title)”", message: error.localizedDescription)
                }
            }
        }
        // Nobody may be there to answer, so what a server has already is asked about last, at once.
        var there: [(server: HomeServerTarget, books: [Int])] = []
        for (i, group) in groups.enumerated() {
            for target in targets where target.formats.contains(group[0].format) {
                if let server = target as? HomeServerTarget, (try? await server.place(of: group[0].book)) == .taken {
                    if let known = there.firstIndex(where: { $0.server.id == server.id }) { there[known].books.append(i) } else { there.append((server, [i])) }
                } else {
                    await hand(i, to: target)
                }
            }
        }
        for (server, books) in there {
            if await doc.front.askToReplace(books.map { groups[$0][0].book.title }, on: server.name) {
                for i in books { await hand(i, to: server, replacing: true) }
            } else {
                missed.formUnion(books)
            }
        }
        return groups.indices.filter { reached[$0] > 0 && !missed.contains($0) }.map { groups[$0][0].book }
    }

    // MARK: Pictures

    /// The cover for the files' tags, as JPEG: the stored picture as it is when it is already a
    /// JPEG within the size limit (so it isn't compressed again), else made into one.
    static func coverJPEG(doc: LibraryEngine, name: String?) -> Data? {
        guard let name, let data = try? Data(contentsOf: doc.imageURL(name)) else { return nil }
        if let picture = PictureSize.prepared(data, longestSide: AppSettings.shared.largestPicture), picture.fileExtension == "jpg" {
            return picture.data
        }
        return Platform.pictures.jpeg(data, quality: AudiobookFiles.coverQuality)
    }

    /// Pictures for the chapters' picture track: each chapter's picture fitted and centred on a
    /// square of the background colour (Settings → General), as large as the largest picture's
    /// long side but no larger than the picture size setting. A chapter without a picture
    /// shows the one before it; chapters before the first picture show the book's cover (the
    /// first picture when there is no cover). No chapter pictures, no picture track.
    static func makeChapterImages(doc: LibraryEngine, book: Book) -> [Int: Data] {
        let chapters = book.chapters.filter { !$0.files.isEmpty }
        let tools = Platform.pictures
        let pictures = chapters.map { $0.artName.map { doc.imageURL($0) } }
        // A file that is no picture counts as no picture, as before it was read.
        let sizes = pictures.map { $0.flatMap { tools.size(ofPictureAt: $0) } }
        guard let first = sizes.firstIndex(where: { $0 != nil }) else { return [:] }
        let longest = sizes.compactMap { $0.map { max($0.width, $0.height) } }.max() ?? 0
        let limit = AppSettings.shared.largestPicture
        let side = limit > 0 ? min(longest, limit) : longest
        let background = AppSettings.shared.chapterArtBackgroundHex
        let cover = book.coverArtName.map { doc.imageURL($0) }.flatMap { tools.size(ofPictureAt: $0) == nil ? nil : $0 }
        var showing = cover ?? pictures[first]
        var made: [URL: Data] = [:]
        var out: [Int: Data] = [:]
        for (i, picture) in pictures.enumerated() {
            if let picture, sizes[i] != nil { showing = picture }
            guard let url = showing else { continue }
            if made[url] == nil {
                made[url] = tools.squareJPEG(ofPictureAt: url, side: side, backgroundHex: background, quality: AudiobookFiles.coverQuality)
            }
            out[i] = made[url]
        }
        return out
    }
}
