import Foundation
import AudiobookCore
import PlatformMac

/// `--demo-books [mode]`, used with `--screenshot`: fills the library with three made-up books
/// (details and chapter lengths only, no audio), so pictures of the library can be taken
/// without adding real files.
/// `importcd` opens the Import CD window over it, waiting for a disc; `cdset` makes the first
/// book a two-disc CD set; `discs` makes it three discs of a five-disc set with their traffic
/// lights, shown open under the book in the library; `suggested` shows a book heard at its start
/// with the book and chapter names the catalogues suggest for it; `changed` a created book
/// whose title was put right since, to update; `fetch` opens Fetch Metadata for the first book;
/// `services` shows the toolbar's icons for a server that is there and one that isn't.
@MainActor
enum DemoBooks {
    static var requested: Bool { CommandLine.arguments.contains("--demo-books") }
    private static var added = false

    static var mode: String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--demo-books"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// `--demo-books editions`: the Import CD window looks up this book's CD sets in Finna, as
    /// it does when a disc is recognised, so the edition choice can be pictured without a disc.
    static var editionsDemo: (title: String, author: String)? {
        guard let i = CommandLine.arguments.firstIndex(of: "--demo-books"), i + 1 < CommandLine.arguments.count,
              CommandLine.arguments[i + 1] == "editions" else { return nil }
        return ("Tuntematon sotilas", "Väinö Linna")
    }

    static func fill(_ doc: LibraryDocument) {
        // `--library <folder> --add <file or folder>`: a trial run of adding files, as if dropped
        // on the window, into a library that isn't the person's.
        let args = CommandLine.arguments
        if args.contains("--library"), let i = args.firstIndex(of: "--add"), i + 1 < args.count, !added {
            added = true
            doc.addFiles([URL(fileURLWithPath: args[i + 1])], into: .newBooks)
        }
        // `--library <folder> --add-made <file or folder>` lists made audiobooks the same way.
        if args.contains("--library"), let i = args.firstIndex(of: "--add-made"), i + 1 < args.count, !added {
            added = true
            doc.addMadeAudiobooks([URL(fileURLWithPath: args[i + 1])])
        }
        guard requested, doc.data.allChapters.isEmpty else { return }
        // `--demo-books services`: the toolbar's icons for services, one there and one not.
        if mode == "services" {
            RemoteCD.shared.picture(ServiceStatus(id: "sonuslibri", name: "SonusLibri Server", standing: .up, words: "Connected", lastSeen: Date()))
            doc.services.picture([ServiceStatus(id: "audiobookshelf", name: "Audiobookshelf", standing: .trouble, words: "Not answering", detail: "It refused the connection")])
        }
        // `--demo-books update`: the notice that there is a newer version.
        if mode == "update" {
            doc.updates.picture(NewerVersion(version: "2.2 (43)", page: URL(string: "https://github.com/mleinus/sonuslibri/releases")!))
        }
        func chapters(_ prefix: String, _ count: Int, minutes: Double) -> [Chapter] {
            (1...count).map { n in
                let name = "\(prefix) \(n)"
                return Chapter(name: name, files: [AudioFile(name: name, storedName: "\(name).mp3", duration: minutes * 60,
                                                             formatID: 0, formatDescriptionCount: 1, bitRate: 64_000,
                                                             channels: 2, sampleRate: 44_100)])
            }
        }
        var first = Metadata(title: "The Lantern Road")
        first.author = "Ada Marsh"; first.series = "Harbour Lights"; first.seriesPosition = "1"; first.seriesTotal = "3"
        var second = Metadata(title: "Winter Harbour")
        second.author = "Ada Marsh"; second.series = "Harbour Lights"; second.seriesPosition = "2"; second.seriesTotal = "3"
        var third = Metadata(title: "Quiet Engines")
        third.author = "Tomas Reyes"
        first.language = "en"; second.language = "en"; third.language = "fi"
        var data = LibraryData()
        data.books = [Book(metadata: first, chapters: chapters("Chapter", 4, minutes: 42)),
                      Book(metadata: second, chapters: chapters("Chapter", 3, minutes: 55)),
                      Book(metadata: third, chapters: chapters("Part", 2, minutes: 70))]
        data.currentBook = 1
        if let i = args.firstIndex(of: "--demo-books"), i + 1 < args.count, args[i + 1] == "cdset" {
            // The first book as a two-disc CD set, for pictures of the Book → Disc → Track list.
            for c in data.books[0].chapters.indices {
                data.books[0].chapters[c].files[0].disc = c < 2 ? 1 : 2
                data.books[0].chapters[c].name = "Disc \(c < 2 ? 1 : 2), Track \(c % 2 + 1)"
            }
            data.books[0].discsImported = 2
            data.books[0].discCount = 2
            data.currentBook = 0
        }
        if mode == "discs" || mode == "discs-open" {
            // Discs 1, 2 and 4 of 5 ripped (in any order): one clean, one doubtful, one with sound missing.
            var tracks: [Chapter] = []
            for disc in [1, 2, 4] {
                for n in 1...3 {
                    var ch = chapters("Disc \(disc), Track", 3, minutes: 24)[n - 1]
                    ch.files[0].disc = disc
                    tracks.append(ch)
                }
            }
            data.books[0].chapters = tracks
            data.books[0].discCount = 5
            data.books[0].discLengths = ["1": 72 * 60, "2": 72 * 60, "4": 72 * 60 + 41]
            data.books[0].discChecks = ["1": DiscCheck(level: .good),
                                        "2": DiscCheck(level: .minor, notes: ["Track 3 doesn't match AccurateRip"]),
                                        "4": DiscCheck(level: .severe, notes: ["Track 2: 41 s of sound missing"])]
            data.currentBook = 0
        }
        if mode == "options" || mode == "options-long" {
            // A book of about 20 hours, so the Parts slider has a split to show; `options-long`
            // picks a 32 kHz quality, to show how the quality changes the longest part.
            data.books[1].chapters = chapters("Chapter", 20, minutes: 61)
            if mode == "options-long" { data.books[1].audiobookOptions.audio.applyPreset(.monoLong) }
        }
        if ["chapters-waiting", "queued", "queue"].contains(mode) {
            // The three books heard in the queue: a heading at the start of each file of the
            // first, one more inside the second's middle file, none in the third.
            let heard: [[[(String, Double)]]] = [
                [[("Chapter 1", 0)], [("Chapter 2", 0)], [("Chapter 3", 0)], [("Chapter 4", 0)]],
                [[("Prologue", 0)], [("Chapter 1", 0), ("Chapter 2", 1500)], [("Chapter 3", 0)]],
                [[], []],
            ]
            for b in data.books.indices {
                for c in data.books[b].chapters.indices {
                    let headings = heard[b][c].map { HeardChapter(kind: $0.0 == "Prologue" ? .named : .chapter, title: $0.0, start: $0.1, heard: $0.0) }
                    data.books[b].chapters[c].files[0].heard = HeardInFile(language: b == 2 ? "fi_FI" : "en_US", headings: headings)
                }
            }
            // The third's reader says no headings, and AudioSilo's chapter list waits for it.
            var opening = HeardOpening(title: nil, authors: [], narrators: [], said: "")
            opening.chaptersLookedUp = true
            opening.chapterList = CatalogueChapterList(source: "AudioSilo", recording: "Mia Lund · 2 h 20 min · 2021 · 2 chapters",
                                                       marks: [SourceChapter(title: "The Night Shift", start: 0, duration: 4200),
                                                               SourceChapter(title: "Morning Pressure", start: 4200, duration: 4200)])
            data.books[2].chapters[0].files[0].heard?.opening = opening
        }
        if ["review", "chapters-found", "chapters-check"].contains(mode) {
            // Three books prepared and waiting for review. The first: no details typed, its
            // opening heard, the catalogues' book and chapter list for it, a heading at the start
            // of each file. The second: its headings pass over a number. The third: nothing found.
            let heard: [[[(String, Double, Int)]]] = [
                [[("Chapter 1", 0, 1)], [("Chapter 2", 0, 2)], [("Chapter 3", 0, 3)], [("Chapter 4", 0, 4)]],
                [[("Chapter 1", 0, 1)], [("Chapter 2", 0, 2), ("Chapter 4", 1500, 4)], [("Chapter 5", 0, 5)]],
                [[], []],
            ]
            for b in data.books.indices {
                for c in data.books[b].chapters.indices {
                    let headings = heard[b][c].map { HeardChapter(title: $0.0, start: $0.1, heard: "\($0.0). The rain had not stopped since the night before", number: $0.2) }
                    data.books[b].chapters[c].files[0].heard = HeardInFile(language: b == 2 ? "fi_FI" : "en_US", headings: headings)
                }
            }
            var opening = HeardOpening(title: "Quiet Engins", authors: ["Thomas Rays"], narrators: ["Mia Lund"], edition: .unabridged,
                                       said: "Quiet Engins by Thomas Rays, read by Mia Lund. Unabridged.")
            opening.namesChecked = true
            data.books[0].metadata = Metadata()
            data.books[0].coverArtName = nil
            data.books[0].chapters[0].files[0].heard?.opening = opening
            var found = BookPreparation()
            var book = BookResult(id: "demo", source: "AudioSilo", title: "Quiet Engines (Unabridged)", author: "Tomas Reyes",
                                  narrator: "Mia Lund", year: 2021, genres: ["Science Fiction"], description: "Two engineers keep a city running.",
                                  copyright: "", series: "The Foundry", seriesNumber: "1")
            book.edition = "Online, 2 h 48 min"
            found.suggested = book
            found.lookedUp = true
            found.chaptersLookedUp = true
            found.chapterList = CatalogueChapterList(source: "AudioSilo", recording: "Mia Lund · 2 h 48 min · 2021 · 4 chapters",
                                                     marks: ["The Night Shift", "Morning Pressure", "A Borrowed Wrench", "Steam"].enumerated().map {
                                                         SourceChapter(title: $0.element, start: Double($0.offset) * 2520, duration: 2520) })
            data.books[0].preparation = found
            for b in data.books.indices where b > 0 {
                var nothing = BookPreparation()
                nothing.lookedUp = true
                nothing.chaptersLookedUp = true
                data.books[b].preparation = nothing
            }
            data.books[2].coverArtName = nil
        }
        if mode == "preparing" {
            // The third book just added and being prepared: its opening heard and looked up,
            // two of its five files analysed, nothing filled in.
            var only = HeardInFile(language: "en_US", headings: [],
                                   opening: HeardOpening(title: "Quiet Engins", authors: ["Thomas Rays"], narrators: ["Mia Lund"],
                                                         said: "Quiet Engins by Thomas Rays, read by Mia Lund."))
            only.openingOnly = true
            only.opening?.namesChecked = true
            data.books[2].metadata = Metadata()
            data.books[2].chapters[0].files[0].heard = only
            var found = BookPreparation()
            found.suggested = BookResult(id: "demo", source: "AudioSilo", title: "Quiet Engines (Unabridged)", author: "Tomas Reyes",
                                         narrator: "Mia Lund", year: 2021, genres: [], description: "", copyright: "")
            found.lookedUp = true
            data.books[2].preparation = found
            data.currentBook = 2
        }
        if mode == "suggested" {
            // The third book as just heard: no details typed, the title and author heard at its
            // start, the book the catalogues give for them, and that book's chapter list.
            var opening = HeardOpening(title: "Quiet Engins", authors: ["Thomas Rays"], narrators: ["Mia Lund"], edition: .unabridged,
                                       said: "Quiet Engins by Thomas Rays, read by Mia Lund. Unabridged.")
            var book = BookResult(id: "demo", source: "AudioSilo", title: "Quiet Engines (Unabridged)", author: "Tomas Reyes",
                                  narrator: "Mia Lund", year: 2021, genres: ["Science Fiction"], description: "Two engineers keep a city running.",
                                  copyright: "", series: "The Foundry", seriesNumber: "1")
            book.edition = "Online, 2 h 20 min"
            opening.suggested = book
            opening.lookedUp = true
            opening.namesChecked = true
            opening.chapterList = CatalogueChapterList(source: "AudioSilo", recording: "Mia Lund · 2 h 20 min · 2021 · 2 chapters",
                                                       marks: [SourceChapter(title: "The Night Shift", start: 0, duration: 4200),
                                                               SourceChapter(title: "Morning Pressure", start: 4200, duration: 4200)])
            data.books[2].metadata = Metadata()
            data.books[2].chapters[0].files[0].heard = HeardInFile(language: "en_US", headings: [], opening: opening)
            data.currentBook = 2
        }
        doc.data = data
        if let i = args.firstIndex(of: "--demo-books"), i + 1 < args.count {
            switch args[i + 1] {
            case "importcd", "editions": doc.requestedSheet = .importCD
            // The book's Audiobook Options and Rename Chapters windows.
            case "options", "options-long": doc.requestedSheet = .audiobookOptions
            case "rename": doc.requestedSheet = .rename
            case "remove":
                // Remove's question for a mixed selection: one book made, with its file to hand.
                let made = FileManager.default.temporaryDirectory.appendingPathComponent("Demo Made \(UUID().uuidString).m4b")
                FileManager.default.createFile(atPath: made.path, contents: Data())
                doc.data.books[0].createdFiles = [made.path]
                doc.data.books[0].lastCreated = Date()
                doc.selectedBooks = Set(doc.data.books.map(\.id))
                // Asked once the window is up, so the question is its sheet.
                Task { try? await Task.sleep(for: .seconds(1)); doc.removeBooksAsking(doc.selectedBooks) }
            case "made":
                // The question after making, as for a big batch of added folders.
                let paths = (1...37).flatMap { n in ["a.mp3", "b.mp3"].map { "/Volumes/Storage/Books/To Do/100\(n)-book/\($0)" } }
                doc.askAboutSources(doc.data.books, originals: paths)
            case "fetch": doc.requestedSheet = .findInfo
            case "fetch-chapters":
                doc.openBook(doc.data.books[0].id)
                doc.requestedSheet = .fetchChapters
            case "pauses":
                doc.openBook(doc.data.books[0].id)
                doc.requestedSheet = .pauses
            // A book just added, part way through being prepared.
            case "preparing":
                doc.chapterHearing.showPreparing(doc.data.books[2].id, done: 2, total: 5)
                doc.selectedBooks = [doc.data.books[2].id]
            // Review on the three books, as after they were prepared.
            case "review", "chapters-found", "chapters-check":
                doc.chapterHearing.showFound(doc.data.books.map(\.id))
                doc.openReview()
            // The library as it opens with chapters found earlier and not used: the cards say
            // so, and the selected book's are listed under it with Use Chapters.
            case "chapters-waiting":
                doc.chapterHearing.showFound(doc.data.books.filter(\.awaitsReview).map(\.id))
                doc.selectedBooks = [doc.data.books[1].id]
            // All three books selected while the first is made: the second waits to be made, the
            // third's chapters are found.
            case "queued", "queue":
                let ids = doc.data.books.map(\.id)
                doc.selectedBooks = Set(ids)
                let activity = Activity(.creating, title: "Creating “The Lantern Road”")
                activity.step = "Book 1 of 2 · Part 1 of 1"
                activity.fraction = 0.4
                doc.activity = activity
                doc.creatingBooks = [ids[0]]
                doc.queuedAudiobooks = [ids[1]]
                if mode == "queue" { doc.showsQueue = true }
                doc.chapterHearing.showFound([ids[2]])
            // Choose Cover for a book the cover plugins know.
            case "covers":
                doc.setMetadata { $0.title = "Emma"; $0.author = "Jane Austen" }
                doc.requestedSheet = .chooseCover
            // The CD set opened from the library, as after a double-click.
            case "cdset": doc.openBook(doc.data.books[0].id)
            case "discs": doc.selectedBooks = [doc.data.books[0].id]
            // The CD set opened at disc 2, its tracks selected for the play controls.
            case "discs-open": doc.openBook(doc.data.books[0].id, disc: 2)
            // The status display while a disc is ripped.
            case "ripping":
                let activity = Activity(.ripping, title: "Importing disc 1 from “The Lantern Road”")
                activity.step = "Disc 2 of 11 · Track 14 of 18"
                activity.fraction = 0.62
                doc.rips = [activity]
                doc.selectedBooks = [doc.data.books[0].id]
            // The status display while a plugin works, and while this Mac listens for the server:
            // the first of them in the display, or both beside the Mac's own work.
            case "lent", "lent-busy", "plugin":
                ServerSharing.shared.picture([.init(id: "1", name: "The Lantern Road 03.mp3", fraction: 0.4)])
                if mode != "lent" { doc.pluginWork = [PluginWork(name: "Book Club Upload", text: "Sending part 3 of 8", fraction: 0.37)] }
                if mode == "lent-busy" {
                    let activity = Activity(.creating, title: "Creating “Winter Harbour”")
                    activity.step = "Part 1 of 1 · chapter 8 of 24"
                    activity.fraction = 0.33
                    doc.activity = activity
                }
            // The status display while discs rip in two drives (#16).
            case "ripping2":
                let book = doc.data.books[0].id
                for (n, (step, fraction)) in [("Disc 2 of 11 · Track 14 of 18", 0.62), ("Disc 3 of 11 · Track 3 of 16", 0.12)].enumerated() {
                    let activity = Activity(.ripping, title: "Ripping “The Lantern Road”")
                    activity.step = step
                    activity.fraction = fraction
                    activity.disc = n + 2
                    activity.bookID = book
                    doc.rips.append(activity)
                }
                doc.selectedBooks = [book]
            // The book heard at its start, its suggested book and chapter list in its details.
            case "suggested":
                doc.selectedBooks = [doc.data.books[2].id]
                doc.showBookPanel = true
            // Long names everywhere they are shown: rows, the details panel, the player bar.
            case "long":
                doc.edit { d in
                    d.books[0].metadata.title = "Tuntemattoman sotilaan päiväkirjat ja muut kertomukset sodasta"
                    d.books[0].metadata.author = "Väinö Linna-Kallioniemi"
                    d.books[0].metadata.narratedBy = "Kristiina Halttu-Pöllänen"
                }
                doc.selectedBooks = [doc.data.books[0].id]
                doc.showBookPanel = true
            // The player bar while a book plays, its scrubber part-way: a minute of silence, so
            // the picture makes no sound.
            case "playing":
                let file = FileManager.default.temporaryDirectory.appendingPathComponent("demo-playing-\(UUID().uuidString).m4a")
                try? SelfTest.tone(file, seconds: 60, hz: 0)
                let audio = AudioFile(name: "Chapter 2", storedName: file.lastPathComponent, duration: 60, formatID: 0,
                                      formatDescriptionCount: 1, bitRate: 64_000, channels: 1, sampleRate: 32_000)
                let track = PreviewTrack(name: "Chapter 2", clips: [PreviewClip(file, audio)])
                doc.selectedBooks = [doc.data.books[1].id]
                doc.preview.toggle([track], title: doc.data.books[0].displayTitle, cover: doc.cover(of: doc.data.books[0]))
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    doc.preview.seek(to: 23)
                }
            // The first book created as “The Lantern Rd”, its title put right since: Update
            // Details rewrites its file (three seconds of tone in a temporary folder).
            case "changed":
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent("demo-created-\(UUID().uuidString)", isDirectory: true)
                let file = folder.appendingPathComponent("The Lantern Rd.m4b")
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try? SelfTest.tone(file, seconds: 3, hz: 440)
                doc.edit { d in
                    d.books[0].audiobookOptions.partCount = 1
                    var before = d.books[0]
                    before.metadata.title = "The Lantern Rd"
                    d.books[0].createdAs = before.createdKey
                    d.books[0].lastCreated = Date(timeIntervalSinceNow: -86_400)
                    d.books[0].createdFiles = [file.path]
                }
                doc.selectedBooks = [doc.data.books[0].id]
                doc.showBookPanel = true
            default: break
            }
        }
    }
}
