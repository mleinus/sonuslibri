import Foundation
import Observation
import AudiobookCore
extension LibraryEngine {
    /// Rips one CD into a book (a new one when none is given), as separate files (one chapter
    /// each) or one joined file, as AAC at the import quality or as Apple Lossless. The files
    /// go in a folder per disc inside the book's folder in the library (Author / Title / CD n),
    /// each tagged with the book, track and disc numbers. The disc's chapters are placed in disc
    /// order. The title and author in the Import CD window name the book; disc information
    /// fills its empty language and year. A track that can't be read is skipped and the rest
    /// still come in.
    ///
    /// Progress is written to the disc's journal after each track (RipJournal). Stop drops the
    /// disc; quitting keeps what is done, and the rip continues here when the disc goes back in
    /// (with the plan it started with, whatever is passed in).
    ///
    /// A disc in each drive rips at the same time (#16): each has its own activity in `rips`,
    /// folder and journal; their encoding takes turns. Returns the book the disc goes into.
    @discardableResult
    package func importCD(_ cd: AudioCD, _ requested: CDImport, reader chosenReader: (any DiscReader)? = nil,
                  completion: @escaping (CDImportOutcome) -> Void) -> UUID? {
        // Not while files are added or audiobooks made, nor the same disc twice (in one drive, or
        // a copy in the other: they would share a journal and folder).
        guard activity == nil, !requested.tracks.isEmpty, rip(of: cd) == nil,
              !rips.contains(where: { $0.discKey != nil && $0.discKey == requested.toc?.key }) else { return nil }
        let journal = requested.toc.flatMap { pausedRip(for: $0.key) }
        let plan = journal?.plan ?? requested
        if let holder = lockHolder {
            alert = WindowAlert(title: "Discs can't be imported here",
                                 message: "The library is open in another copy of SonusLibri (on \(holder.host)). Import the disc there.")
            completion(.failed)
            return nil
        }
        let activity = Activity(.ripping, title: "Importing disc \(plan.disc) from “\(cd.shownName)”")
        activity.resumable = plan.toc != nil
        activity.discURL = cd.url
        activity.discKey = plan.toc?.key
        activity.disc = plan.disc
        // The quality chosen is remembered for the next disc of its kind (audiobook or music);
        // that isn't an edit to undo.
        if plan.isMusic {
            if AppSettings.shared.musicImportAudio != plan.settings { AppSettings.shared.musicImportAudio = plan.settings }
        } else if data.importAudio != plan.settings {
            data.importAudio = plan.settings
        }
        var encode = plan.settings.preset == .source ? plan.settings.matchingDisc(stereo: plan.stereo ?? true) : plan.settings
        if plan.lossless { encode.channels = 2; encode.sampleRate = 44_100 }
        // A new library's empty first book is used rather than adding a second one.
        let untouched = !data.hasManyBooks && data.book.isBlank
        let existing = (journal?.bookID ?? plan.bookID ?? (untouched ? data.book.id : nil))
            .flatMap { data.bookIndex(of: $0) }.map { data.books[$0] }
        let targetID = existing?.id ?? journal?.bookID ?? UUID()
        activity.bookID = targetID
        rips.append(activity)
        // With Match the Disc, a disc of a set already started is made like the set's other
        // discs, so the book can still be joined without encoding again.
        if plan.settings.preset == .source, !plan.lossless, let earlier = existing.flatMap({ AudioSettings.matching($0.chapters.flatMap(\.files)) }) {
            encode = earlier
        }
        let cdName = cd.ownName ?? ""
        let title = [journal?.title ?? "", plan.title, existing?.metadata.title ?? "", plan.match?.bookTitle ?? "", cdName]
            .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
        let author = [journal?.author ?? "", plan.author, existing?.metadata.author ?? "", plan.match?.artist ?? ""]
            .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
        let discCount = plan.discCount ?? existing?.discCount
        // The status display's line while ripping: "Ripping “Myrskylyhty”".
        activity.title = "Ripping “\(title.isEmpty ? cd.shownName : title)”"
        let folderName = existing?.folderName ?? newCDBookFolder(title: title, author: author)
        let subfolder = "\(folderName)/\(CDRip.discFolder(plan.disc, of: discCount))"
        let language = existing?.metadata.language ?? plan.match?.language
        let tracks = plan.tracks
        // The book is there, named, from the first disc's start, so the set's other discs find
        // it even while this one is paused. (A new library's empty first book is named here.)
        let placeholder = existing?.isBlank ?? false
        let madeBook = existing == nil || placeholder
        if madeBook {
            edit { d in
                if d.bookIndex(of: targetID) == nil { d.books.append(Book(id: targetID, audiobookOptions: d.audiobookOptions)) }
                guard let i = d.bookIndex(of: targetID) else { return }
                d.books[i].metadata.title = title
                d.books[i].metadata.author = author
                d.books[i].folderName = folderName
                d.books[i].discCount = discCount
                // A music album becomes one M4A per track, tagged as music.
                if plan.isMusic {
                    d.books[i].audiobookOptions.format = .m4a
                    d.books[i].audiobookOptions.partStyle = .perChapter
                    if d.books[i].metadata.realGenres.isEmpty {
                        d.books[i].metadata.genre = ""
                    }
                }
            }
            sessionBooks.insert(targetID)
        }
        Task {
            var chapters: [Chapter] = []
            var skipped: [String] = []
            // The disc's tracks in what was skipped, for the disc's report.
            var unread: Set<Int> = []
            var canceled = false
            let discLabel = CDRip.discName(plan.disc, of: discCount)
            let trackCount = plan.asSingleFile ? 1 : cd.tracks.count
            // One file per track, or the whole disc as one file.
            let jobs: [(name: String, file: String, number: Int, tracks: [CDTrack])] = plan.asSingleFile
                ? [(discLabel, discLabel, 1, tracks)]
                : tracks.map { t in (t.name, String(format: "%02d ", t.number) + AudiobookFiles.safeFileName(t.name), t.number, [t]) }
            var ripped: [URL] = []
            var checked: [RippedDisc.Track] = []
            // Each job's file, to make again from repaired tracks (CTDB repair).
            var made: [Int: URL] = [:]
            let reader = chosenReader ?? Plugins.discReader
            // A careful reader standing by for a reader that doesn't read carefully: it reads a
            // track that reader can't read, and those the rip checks doubt, while the disc is in.
            let careful = reader.readsCarefully ? nil : Plugins.registry.enabled((any DiscReader).self).first {
                $0.readsCarefully && $0.rereadsDoubtedTracks && $0.id != reader.id
            }
            var carefully: Set<Int> = reader.readsCarefully ? Set(jobs.flatMap(\.tracks).map(\.number)) : []
            // The reader reads each track into the disc's folder; the encoder and the rip checks
            // read it there, so the disc is read once. The journal beside it records each track
            // read and done; both go when the disc is in its book.
            var log = journal ?? RipJournal(discKey: plan.toc?.key ?? UUID().uuidString, discName: cd.name, plan: plan,
                                            bookID: targetID, title: title, author: author, jobCount: jobs.count)
            let reading = ripFolder(for: log.discKey)
            try? FileManager.default.createDirectory(at: reading, withIntermediateDirectories: true)
            // What a paused rip already did: its finished tracks (their files still there) come in.
            for done in log.done where FileManager.default.fileExists(atPath: done.file) {
                chapters.append(done.chapter)
                ripped.append(URL(fileURLWithPath: done.file))
            }
            log.done.removeAll { !FileManager.default.fileExists(atPath: $0.file) }
            if plan.toc != nil { saveJournal(log) }
            for (i, job) in jobs.enumerated() {
                if activity.canceled { canceled = true; break }
                if let done = log.done.first(where: { $0.job == job.number }) {
                    let url = URL(fileURLWithPath: done.file)
                    made[job.number] = url
                    for t in job.tracks {
                        if let read = log.read.first(where: { $0.track == t.number }) {
                            checked.append(RippedDisc.Track(number: t.number, source: reading.appendingPathComponent(read.source),
                                                            file: plan.asSingleFile ? nil : url,
                                                            duration: plan.asSingleFile ? 0 : done.chapter.duration))
                        }
                    }
                    continue
                }
                // "Disc 11 of 11 · Track 10 of 21": the book's title is the line above; the track's
                // own name ("Myrskylyhty CD11.10") would only repeat the numbers.
                activity.step = plan.asSingleFile ? "\(discLabel) · as one file"
                    : "\(discLabel) · Track \(job.number) of \(trackCount)"
                do {
                    let base = Double(i) / Double(jobs.count), count = Double(jobs.count)
                    // Reading takes most of the time (the drive is slower than the encoder).
                    let readShare = 0.8
                    var segments: [WriterSegment] = []
                    var sources: [(number: Int, url: URL)] = []
                    for (k, t) in job.tracks.enumerated() {
                        let part = Double(k) / Double(job.tracks.count), size = 1 / Double(job.tracks.count)
                        let source: URL
                        if let read = log.read.first(where: { $0.track == t.number }),
                           FileManager.default.fileExists(atPath: reading.appendingPathComponent(read.source).path) {
                            source = reading.appendingPathComponent(read.source)
                        } else {
                            let progress: @Sendable (Double) -> Void = { f in
                                Task { @MainActor in activity.fraction = base + (part + f * size) * readShare / count }
                            }
                            do {
                                source = try await reader.readTrack(t, of: cd, into: reading, cancel: activity.stop, progress: progress)
                            } catch {
                                if case WriterError.canceled = error { throw error }
                                guard let careful, !activity.canceled else { throw error }
                                let shown = activity.step
                                activity.step = shown + " · reading it carefully"
                                source = try await careful.readTrack(t, of: cd, into: reading, cancel: activity.stop, progress: progress)
                                activity.step = shown
                                carefully.insert(t.number)
                            }
                            log.read.removeAll { $0.track == t.number }
                            log.read.append(RipJournal.Read(track: t.number, source: source.lastPathComponent))
                            if plan.toc != nil { saveJournal(log) }
                        }
                        sources.append((t.number, source))
                        let seconds = try await AudioProbe.duration(of: source)
                        segments.append(WriterSegment(url: source, start: 0, duration: seconds))
                    }
                    // A file this track left half-written (the app stopped running) goes first.
                    let leftover = Self.audioURL("\(subfolder)/\(job.file).m4a", in: importedFolder)
                    if !log.done.contains(where: { $0.file == leftover.path }) { try? FileManager.default.removeItem(at: leftover) }
                    let dest = try reserveImportedURL(named: "\(job.file).m4a", in: subfolder)
                    let tags = CDRip.tags(track: job.name, number: job.number, of: trackCount, title: title, author: author,
                                          disc: plan.disc, discs: discCount, language: language,
                                          genre: plan.isMusic ? "" : "Audiobooks")
                    let writer = AudioWriter(segments: segments, metadata: tags, settings: encode, passthrough: false,
                                             lossless: plan.lossless, language: language, cancel: activity.stop) { f in
                        Task { @MainActor in activity.fraction = base + (readShare + f * (1 - readShare)) / count }
                    }
                    // Encoding takes turns with the other drive's disc, so the Mac stays responsive;
                    // reading goes on in both drives.
                    let shown = activity.step
                    if EncodeTurns.shared.busy { activity.step = shown + " · waiting to encode" }
                    guard await EncodeTurns.shared.take(unless: activity) else { throw WriterError.canceled }
                    activity.step = shown
                    defer { EncodeTurns.shared.give() }
                    try await Task.detached { try await writer.write(to: dest) }.value
                    ripped.append(dest)
                    made[job.number] = dest
                    let probed = try await AudioProbe.probe(dest)
                    let stored = folderName.hasPrefix("/") ? dest.path : "\(subfolder)/\(dest.lastPathComponent)"
                    // The disc was listened to once before ripping (`plan.stereo`), so no file is checked again.
                    var file = AudioFile(probed: probed, name: job.name, storedName: stored,
                                         monoContent: probed.channels == 2 ? plan.stereo.map { !$0 } : nil, disc: plan.disc)
                    file.discKey = plan.toc?.key
                    if job.tracks.count == 1 { file.track = job.tracks[0].number }
                    file.loudness = try await Self.loudness(of: sources.map(\.url), cancel: activity.stop)
                    let chapter = Chapter(name: job.name, files: [file])
                    chapters.append(chapter)
                    log.done.append(RipJournal.Done(job: job.number, chapter: chapter, file: dest.path))
                    if plan.toc != nil { saveJournal(log) }
                    for source in sources {
                        checked.append(plan.asSingleFile ? RippedDisc.Track(number: source.number, source: source.url)
                                       : RippedDisc.Track(number: source.number, source: source.url, file: dest, duration: probed.duration))
                    }
                } catch WriterError.canceled {
                    canceled = true
                    break
                } catch {
                    skipped.append("\(job.name): \(error.localizedDescription)")
                    unread.formUnion(job.tracks.map(\.number))
                }
            }
            // Quitting pauses the disc: what is done stays, with its journal, for when the disc
            // goes back in.
            if canceled, quitting, plan.toc != nil {
                saveJournal(log)
                rips.removeAll { $0 === activity }
                completion(.paused)
                return
            }
            // Stopping drops the whole disc: half a disc would count as imported and leave a
            // gap in the set. Its tracks are deleted, and the disc can be ripped again.
            if canceled {
                for url in ripped { try? FileManager.default.removeItem(at: url) }
                chapters = []
                skipped = []
                unread = []
            }
            // Another drive ripping into the same book keeps the book and its folders.
            let shared = rips.contains { $0 !== activity && $0.bookID == targetID }
            // A disc that brought nothing in leaves no empty folders behind (CD 01, and the
            // book's and author's folders when they were made for it).
            if chapters.isEmpty {
                let own = Self.audioURL(subfolder, in: importedFolder)
                if shared {
                    if (try? FileManager.default.contentsOfDirectory(atPath: own.path))?.isEmpty == true { try? FileManager.default.removeItem(at: own) }
                } else {
                    removeEmptyFolders(from: own)
                }
            }
            // A book made for this disc that got nothing goes again (the first book is emptied).
            if chapters.isEmpty, madeBook, !shared, let i = data.bookIndex(of: targetID), data.books[i].chapters.isEmpty {
                if placeholder {
                    edit { d in
                        d.books[i].metadata.title = ""
                        d.books[i].metadata.author = ""
                        d.books[i].folderName = nil
                        d.books[i].discCount = nil
                    }
                } else {
                    edit { $0.remove([targetID]) }
                }
            }
            // The rip check plugins look the tracks over (a track cut short, AccurateRip), from
            // the tracks as read, before the reading folder goes.
            var ripProblems: [RipProblem] = []
            var ripNotes: [String] = []
            // The databases of other people's rips asked, with the tracks each matched, and the
            // tracks read carefully: the disc's report says which said what.
            var services: [(name: String, matched: Set<Int>)] = []
            var readCarefully = carefully
            /// A checker's report taken in: its problems named after its database, if it has one.
            @MainActor func take(_ report: RipReport, of checker: any RipChecker) {
                ripProblems += report.problems.map { problem in
                    var problem = problem
                    problem.service = checker.service
                    return problem
                }
                if let note = report.note { ripNotes.append(note) }
                if let name = checker.service { services.append((name, report.matched)) }
            }
            if !canceled, !checked.isEmpty {
                activity.step = "\(discLabel) · checking the rip"
                var disc = RippedDisc(toc: plan.toc, drive: reader.driveName(of: cd), tracks: checked, repairFolder: reading,
                                      carefullyRead: carefully)
                var repaired: [Int: URL] = [:]
                // What was put right (repaired, read again), kept when the disc is checked again.
                var fixNotes: [String] = []
                var checking = RipChecking()
                for checker in Plugins.registry.enabled((any RipChecker).self) {
                    guard let report = await activity.saying(checker, of: discLabel, { await checking.ask(checker, about: disc) }) else { continue }
                    take(report, of: checker)
                    if !report.repaired.isEmpty, repaired.isEmpty {
                        repaired = report.repaired
                        fixNotes = report.note.map { [$0] } ?? []
                        break
                    }
                }
                // Tracks' files made again from new copies of the tracks (repaired, or read again),
                // the rest of each file's tracks as read. The tracks put in, and what went wrong.
                @MainActor func putIn(_ copies: [Int: URL]) async -> (done: Set<Int>, failure: String?) {
                    var done: Set<Int> = []
                    for job in jobs where job.tracks.contains(where: { copies[$0.number] != nil }) {
                        guard let dest = made[job.number] else { return (done, "\(job.name) wasn't made") }
                        do {
                            var segments: [WriterSegment] = []
                            for t in job.tracks {
                                guard let source = copies[t.number] ?? disc.tracks.first(where: { $0.number == t.number })?.source else { throw WriterError.canceled }
                                segments.append(WriterSegment(url: source, start: 0, duration: try await AudioProbe.duration(of: source)))
                            }
                            let tags = CDRip.tags(track: job.name, number: job.number, of: trackCount, title: title, author: author,
                                                  disc: plan.disc, discs: discCount, language: language,
                                                  genre: plan.isMusic ? "" : "Audiobooks")
                            let writer = AudioWriter(segments: segments, metadata: tags, settings: encode, passthrough: false,
                                                     lossless: plan.lossless, language: language, cancel: activity.stop) { _ in }
                            let temp = dest.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).m4a")
                            guard await EncodeTurns.shared.take(unless: activity) else { throw WriterError.canceled }
                            defer { EncodeTurns.shared.give() }
                            do { try await Task.detached { try await writer.write(to: temp) }.value } catch {
                                try? FileManager.default.removeItem(at: temp)
                                throw error
                            }
                            // A rename over the file swaps it in at once. FileManager's replaceItemAt
                            // on Linux deletes the file first and then fails, losing the track.
                            guard rename(temp.path, dest.path) == 0 else {
                                let why = String(cString: strerror(errno))
                                try? FileManager.default.removeItem(at: temp)
                                throw WriterError.cannotWrite("\(dest.lastPathComponent) couldn't be replaced: \(why)")
                            }
                            for t in job.tracks where copies[t.number] != nil { done.insert(t.number) }
                        } catch {
                            return (done, "\(job.name): \(error.localizedDescription)")
                        }
                    }
                    return (done, nil)
                }
                // Checked again as the files now are, so the problems shown are the real ones.
                @MainActor func checkAgain(_ copies: [Int: URL], putIn done: Set<Int>) async {
                    disc.tracks = disc.tracks.map { t in
                        var t = t
                        if done.contains(t.number), let url = copies[t.number] { t.source = url }
                        return t
                    }
                    disc.repairFolder = nil
                    ripProblems = []
                    ripNotes = fixNotes
                    services = []
                    var again = RipChecking()
                    for checker in Plugins.registry.enabled((any RipChecker).self) {
                        guard let report = await activity.saying(checker, of: discLabel, { await again.ask(checker, about: disc) }) else { continue }
                        take(report, of: checker)
                    }
                }
                // A checker put tracks right: their files are made again from the repaired tracks.
                if !repaired.isEmpty {
                    activity.step = "\(discLabel) · putting the repaired tracks in"
                    let (done, failure) = await putIn(repaired)
                    if let failure { fixNotes = ["CTDB: the repaired tracks couldn't all be put in (\(failure)), so those stay as read"] }
                    await checkAgain(repaired, putIn: done)
                }
                // Tracks the checks still doubt are read again with the careful reader while the
                // disc is in, rather than leaving that to be done by hand. Stop ends the reading
                // again; the tracks stay as first read.
                let doubted = Set(ripProblems.compactMap(\.track)).subtracting(disc.carefullyRead)
                    .intersection(disc.tracks.map(\.number)).sorted()
                if let careful, !doubted.isEmpty {
                    let folder = reading.appendingPathComponent("careful", isDirectory: true)
                    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    var reread: [Int: URL] = [:]
                    for (k, number) in doubted.enumerated() {
                        guard !activity.canceled, let t = jobs.flatMap(\.tracks).first(where: { $0.number == number }) else { break }
                        activity.step = "\(discLabel) · reading track \(number) again, carefully"
                        activity.fraction = Double(k) / Double(doubted.count)
                        do {
                            reread[number] = try await careful.readTrack(t, of: cd, into: folder, cancel: activity.stop) { f in
                                Task { @MainActor in activity.fraction = (Double(k) + f) / Double(doubted.count) }
                            }
                        } catch {
                            if case WriterError.canceled = error { break }
                            fixNotes.append("Track \(number) couldn't be read again carefully (\(error.localizedDescription))")
                        }
                    }
                    if !reread.isEmpty, !activity.canceled {
                        activity.step = "\(discLabel) · putting the tracks read again in"
                        let (done, failure) = await putIn(reread)
                        disc.carefullyRead.formUnion(done)
                        if let failure { fixNotes.append("The tracks read again couldn't all be put in (\(failure)), so those stay as first read") }
                        await checkAgain(reread, putIn: done)
                    } else if !fixNotes.isEmpty {
                        ripNotes = fixNotes + ripNotes.filter { !fixNotes.contains($0) }
                    }
                }
                readCarefully = disc.carefullyRead
            }
            // What the checks found, for the disc's light, its tracks' marks and its report.
            let check = DiscCheck.from(skipped: skipped, problems: ripProblems, trackCount: tracks.count,
                                       services: services, unread: unread, carefully: readCarefully)
            // The edition's cover, when the book has none yet.
            var cover: String?
            if !chapters.isEmpty, let url = plan.coverURL ?? plan.edition?.coverURL, existing?.coverArtName == nil,
               let image = try? await Web.picture(from: url) {
                cover = storeImage(image)
            }
            if !chapters.isEmpty {
                let added = chapters
                let addedIDs = Set(added.map(\.id))
                // A disc ripped again replaces its earlier tracks in the book. Their files that
                // weren't written over by the new ones go to the Trash.
                let earlier = data.bookIndex(of: targetID).map { i in
                    data.books[i].chapters.filter { $0.disc == plan.disc && !addedIDs.contains($0.id) }
                } ?? []
                let newPaths = Set(ripped.map(\.standardizedFileURL.path))
                for file in earlier.flatMap(\.files) {
                    let url = audioURL(file).standardizedFileURL
                    if !newPaths.contains(url.path), FileManager.default.fileExists(atPath: url.path) {
                        try? Trash.move(url)
                    }
                }
                edit { d in
                    let index: Int
                    if let i = d.bookIndex(of: targetID) {
                        index = i
                    } else {
                        d.books.append(Book(id: targetID, audiobookOptions: d.audiobookOptions))
                        index = d.books.count - 1
                    }
                    // Once a second disc arrives, a lone first disc's "Track 3" reads "Disc 1, Track 3".
                    for ci in d.books[index].chapters.indices {
                        guard let disc = d.books[index].chapters[ci].disc, disc != plan.disc else { continue }
                        if let name = CDRip.setTrackName(d.books[index].chapters[ci].name, disc: disc) {
                            d.books[index].chapters[ci].name = name
                        }
                        for fi in d.books[index].chapters[ci].files.indices {
                            if let name = CDRip.setTrackName(d.books[index].chapters[ci].files[fi].name, disc: disc) {
                                d.books[index].chapters[ci].files[fi].name = name
                            }
                        }
                    }
                    // The disc's tracks are in the book once, whatever was there before.
                    d.books[index].chapters.removeAll { $0.disc == plan.disc || addedIDs.contains($0.id) }
                    let at = CDRip.insertionIndex(disc: plan.disc, in: d.books[index].chapters)
                    d.books[index].chapters.insert(contentsOf: added, at: at)
                    d.books[index].folderName = folderName
                    d.books[index].discsImported = max(d.books[index].discsImported ?? 0, plan.disc)
                    d.books[index].discCount = discCount
                    var m = d.books[index].metadata
                    if !title.isEmpty { m.title = title }
                    if !author.isEmpty { m.author = author }
                    let reader = plan.narrator.trimmingCharacters(in: .whitespaces)
                    if !reader.isEmpty { m.narratedBy = reader }
                    if m.language == nil, let language { m.language = language }
                    // The library edition fills what is still empty, so the details are in
                    // place from the first disc instead of being looked up after ripping.
                    var filled: [BookField] = []
                    if let e = plan.edition {
                        if m.narratedBy.isEmpty, let reader = e.narrator { m.narratedBy = reader; filled.append(.narrator) }
                        if m.takeSeries(of: e, onlyMissing: true) { filled.append(.series) }
                        if m.date == nil, let year = e.year { m.year = year; filled.append(.year) }
                        if m.language == nil, let language = e.language { m.language = language; filled.append(.language) }
                        if m.realGenres.isEmpty, !e.genres.isEmpty { m.genres = e.genres; filled.append(.genres) }
                        if m.description.isEmpty, !e.description.isEmpty { m.description = e.description; filled.append(.description) }
                        if m.copyright.isEmpty { m.copyright = e.copyright }
                        m.addISBNs(of: e)
                    }
                    if m.date == nil, let year = plan.match?.year { m.year = year }
                    d.books[index].metadata = m
                    if let cover, d.books[index].coverArtName == nil { d.books[index].coverArtName = cover; filled.append(.cover) }
                    // The disc's own length and its rip checks' verdict, for its light and for
                    // comparing what was ripped with what is on the disc.
                    let number = String(plan.disc)
                    if let toc = plan.toc {
                        var lengths = d.books[index].discLengths ?? [:]
                        lengths[number] = Double(toc.leadout - (toc.offsets.first ?? 150)) / 75
                        d.books[index].discLengths = lengths
                    }
                    var checks = d.books[index].discChecks ?? [:]
                    checks[number] = check
                    d.books[index].discChecks = checks
                    d.currentBook = index
                    // Shown in the side panel as found in the CD set's catalogue (or another, for the
                    // details it added), like Find Book Info's details.
                    if let e = plan.edition, !filled.isEmpty {
                        var found = d.metadata.detailSources ?? [:]
                        for field in filled { found[field.rawValue] = FoundDetail(source: e.source(of: field), value: d.detailValue(field)) }
                        d.metadata.detailSources = found
                    }
                }
                selection = Set(added.map(\.id))
                sessionBooks.insert(targetID)
                selectedBooks = [targetID]
                let disc = CDRip.discName(plan.disc, of: discCount).lowercased()
                status = StatusNote(text: (["Ripped \(disc) of “\(title.isEmpty ? cd.shownName : title)”"] + ripNotes).joined(separator: " · "))
                front.play(sound: AppSettings.shared.addedSound)
                if !plan.isMusic, AppSettings.shared.listenWhileRipping {
                    chapterHearing.joinAutomatic(targetID)
                    chapterHearing.hear(added.flatMap(\.files).map(\.id), ofBook: targetID)
                }
            }
            // The disc is in (or dropped): its journal and tracks as read go once it is checked,
            // before the rip ends. The disc may still be in the drive, looked at again as the
            // rip ends; a journal still there would have it continued as a paused rip of itself.
            dropJournal(log.discKey)
            rips.removeAll { $0 === activity }
            var said: (title: String, message: String, report: DiscReport?)?
            if !chapters.isEmpty, check.level != .good {
                // Of a track by its number when the check has one; skipped tracks of no number
                // (one file for the whole disc) and problems of no track are said as they are.
                let general = (unread.isEmpty ? skipped : []) + ripProblems.filter { $0.track == nil }.map(\.message)
                let report = DiscReport(book: targetID, disc: plan.disc, check: check, skipped: !skipped.isEmpty, general: general)
                said = (report.title, report.text, report)
            } else if !skipped.isEmpty || !ripProblems.isEmpty {
                said = ("The disc couldn't be imported", (skipped + ripProblems.map(\.message)).joined(separator: "\n"), nil)
            }
            if let said {
                // The other drive's report, if still shown, is kept above this one.
                if let shown = alert {
                    alert = WindowAlert(title: "Some discs may not have been read completely",
                                        message: shown.title + "\n" + shown.message + "\n\n" + said.title + "\n" + said.message,
                                        discs: shown.discs + (said.report.map { [$0] } ?? []))
                } else {
                    alert = WindowAlert(title: said.title, message: said.message, discs: said.report.map { [$0] } ?? [])
                }
            }
            if !chapters.isEmpty {
                completion(.imported(book: targetID, skipped: skipped))
            } else {
                completion(canceled ? .canceled : .failed)
            }
        }
        return targetID
    }

    /// Removes a folder and the folders above it while they are empty (a Finder .DS_Store
    /// doesn't count), stopping at the library folder or the import folder.
    package func removeEmptyFolders(from folder: URL) {
        let fm = FileManager.default
        let stops = [library.root, importedFolder].map(\.standardizedFileURL.path)
        var url = folder.standardizedFileURL
        while !stops.contains(url.path), stops.contains(where: { url.path.hasPrefix($0 + "/") }) {
            guard let items = try? fm.contentsOfDirectory(atPath: url.path), items.allSatisfy({ $0 == ".DS_Store" }) else { return }
            guard (try? fm.removeItem(at: url)) != nil else { return }
            url.deleteLastPathComponent()
        }
    }

    /// How loud a ripped track is (#11), from the drive's reading of it (CD audio: 44.1 kHz
    /// stereo), so the side panel can show each disc's loudness and levelling needn't measure
    /// it again. nil when it can't be read: it is then measured when the book is levelled.
    package static func loudness(of readings: [URL], cancel: CancelFlag) async throws -> Loudness? {
        do {
            let parts = try await Task.detached {
                var parts: [Loudness] = []
                for url in readings { parts.append(try await LoudnessMeasure.loudness(of: url, sampleRate: 44_100, channels: 2, cancel: cancel)) }
                return parts
            }.value
            return Loudness.combined(parts)
        } catch WriterError.canceled {
            throw WriterError.canceled
        } catch {
            return nil
        }
    }
}

/// Encoding takes turns between discs ripping at once: one encoder at a time keeps the Mac
/// responsive, and encoding a track takes seconds while reading it takes a minute.
@MainActor
package final class EncodeTurns {
    package static let shared = EncodeTurns()
    package private(set) var busy = false
    /// Most encoders running at once so far (for the self-test).
    package private(set) var mostAtOnce = 0
    private var running = 0

    /// Waits for the turn; false when the rip was stopped meanwhile.
    package func take(unless activity: Activity) async -> Bool {
        while busy {
            if activity.canceled { return false }
            try? await Task.sleep(for: .milliseconds(200))
        }
        if activity.canceled { return false }
        busy = true
        running += 1
        mostAtOnce = max(mostAtOnce, running)
        return true
    }

    func give() {
        busy = false
        running -= 1
    }
}
