import Foundation
import Testing
import AudiobookCore
import AudiobookEngine

/// Importing CDs through the engine, with a stand-in drive. One test at a time: there is one drive.
@MainActor @Suite(.serialized) struct RippingDiscs {
    /// How long a rip is waited for. A wait ends as soon as what it waits for is true, so this
    /// costs nothing when all is well; the shared machines the tests also run on are several
    /// times slower than a desk, and 30 seconds was not always enough there.
    static let patience: Double = 120

    @Test func aDiscPutInIsExaminedAndRippedIntoANewBook() async throws {
        let (engine, front, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        let session = engine.cdImport
        #expect(session.cd == nil && !session.canImport)
        let disc = FakeDiscReader.shared.insert(tracks: 3)
        defer { FakeDiscReader.shared.removeAll() }
        // The session hears of the disc from the drive's watcher, reads its table and looks it up.
        #expect(await FakePlatform.wait { session.cd?.url == disc.url && session.toc != nil && !session.working })
        #expect(session.tracks.count == 3)
        session.title = "Ripped Book"
        session.author = "Its Author"
        #expect(session.canImport)
        session.rip()
        #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && engine.data.books.contains { $0.metadata.title == "Ripped Book" && $0.chapters.count == 3 } })
        let book = try #require(engine.data.books.first { $0.metadata.title == "Ripped Book" })
        #expect(book.metadata.author == "Its Author")
        let files = book.chapters.flatMap(\.files)
        #expect(files.allSatisfy { $0.disc == 1 && $0.discKey != nil })
        #expect(files.allSatisfy { FileManager.default.fileExists(atPath: engine.audioURL($0).path) })
        #expect(await FakePlatform.wait { FakeDiscReader.shared.ejected == [disc.url] }, "the disc is ejected once it is in")
        #expect(front.notes.contains { $0.contains("is imported") })
        #expect(engine.waitingRips.isEmpty, "nothing is left to continue")
        engine.closeLibrary()
    }

    /// With ejecting after a rip switched off the disc stays in the drive: it is the disc in
    /// the drive again once its rip ends, so it can be ejected from the window or the page.
    @Test func aDiscLeftInAfterItsRipIsStillTheDiscInTheDrive() async throws {
        let (engine, _, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        let ejects = AppSettings.shared.ejectAfterCD
        AppSettings.shared.ejectAfterCD = false
        defer { AppSettings.shared.ejectAfterCD = ejects }
        let session = engine.cdImport
        let disc = FakeDiscReader.shared.insert(tracks: 2)
        defer { FakeDiscReader.shared.removeAll() }
        #expect(await FakePlatform.wait { session.cd?.url == disc.url && session.toc != nil && !session.working })
        session.title = "Left In"
        session.rip()
        #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && engine.data.books.contains { $0.metadata.title == "Left In" } })
        #expect(FakeDiscReader.shared.ejected.isEmpty)
        #expect(await FakePlatform.wait(seconds: 5) { session.cd?.url == disc.url }, "the disc is still in the drive, and known to be")
        #expect(engine.rips.isEmpty, "and it isn't ripped a second time")
        // The disc left in is being examined again. That work reads the engine when it comes
        // back, so the drive is emptied and the session let finish before the engine goes.
        FakeDiscReader.shared.removeAll()
        _ = await FakePlatform.wait(seconds: 10) { session.cd == nil && !session.working && !session.checkingChannels }
        try? await Task.sleep(for: .milliseconds(300))
        engine.closeLibrary()
    }

    /// A disc left in whose table is read at once (as a Linux drive's is) isn't taken for a paused
    /// rip of itself when its rip ends: its journal is gone by then. Found on the server: with
    /// ejecting off, a disc's 17 tracks went into its book 203 times, and Stop on the rip that
    /// kept starting again deleted them.
    @Test func aDiscLeftInIsntContinuedAsAPausedRipOfItself() async throws {
        let (engine, _, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        let ejects = AppSettings.shared.ejectAfterCD
        AppSettings.shared.ejectAfterCD = false
        defer { AppSettings.shared.ejectAfterCD = ejects }
        let session = engine.cdImport
        let disc = FakeDiscReader.shared.insert(tracks: 2, table: 41)
        defer { FakeDiscReader.shared.removeAll() }
        #expect(await FakePlatform.wait { session.cd?.url == disc.url && session.toc != nil && !session.working })
        session.title = "Left In With Its Table"
        session.rip()
        #expect(await FakePlatform.wait(seconds: Self.patience) {
            engine.rips.isEmpty && engine.data.books.contains { $0.metadata.title == "Left In With Its Table" }
        })
        #expect(await FakePlatform.wait(seconds: 5) { session.cd?.url == disc.url }, "the disc is the disc in the drive again")
        try? await Task.sleep(for: .seconds(2))
        let book = try #require(engine.data.books.first { $0.metadata.title == "Left In With Its Table" })
        #expect(book.chapters.count == 2, "its tracks are in the book once (got \(book.chapters.count))")
        #expect(engine.rips.isEmpty && engine.pausedRips.isEmpty, "and it isn't ripped again from a journal left behind")
        FakeDiscReader.shared.removeAll()
        _ = await FakePlatform.wait(seconds: 10) { session.cd == nil && !session.working && !session.checkingChannels && engine.rips.isEmpty }
        try? await Task.sleep(for: .milliseconds(300))
        engine.closeLibrary()
    }

    /// A disc taken out before it is imported takes its book's details with it: the next disc
    /// may be another book's, and isn't to be named after the first.
    @Test func aDiscTakenOutTakesItsBookDetailsWithIt() async throws {
        let (engine, _, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        let session = engine.cdImport
        let first = FakeDiscReader.shared.insert(tracks: 3, table: 3)
        #expect(await FakePlatform.wait { session.cd?.url == first.url && session.toc != nil && !session.working })
        session.title = "The Lantern Keeper"
        session.author = "Ada Marsh"
        session.narrator = "June Hale"
        session.discCountText = "11"
        FakeDiscReader.shared.removeAll()
        let second = FakeDiscReader.shared.insert(tracks: 4, table: 4)
        #expect(await FakePlatform.wait { session.cd?.url == second.url && session.toc != nil && !session.working })
        #expect(session.title.isEmpty && session.author.isEmpty && session.narrator.isEmpty && session.discCountText.isEmpty,
                "got “\(session.title)”, “\(session.author)”, “\(session.narrator)”, “\(session.discCountText)”")
        #expect(session.disc == 1 && session.editions.isEmpty && session.edition == nil)
        // The disc's examination reads the engine when it comes back: the drive is emptied and
        // the session let finish before the engine goes.
        FakeDiscReader.shared.removeAll()
        _ = await FakePlatform.wait(seconds: 10) { session.cd == nil && !session.working && !session.checkingChannels }
        try? await Task.sleep(for: .milliseconds(300))
        engine.closeLibrary()
    }

    /// A disc the lookup services don't know is named by what it says at its start: the title,
    /// author and reader said before the book begins, heard once by a recogniser that tells
    /// the language itself.
    @Test func anUnrecognisedDiscIsNamedByWhatItsStartSays() async throws {
        let (engine, _, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        let session = engine.cdImport
        var whisper = FakeRecogniser(words: spoken("Penguin Random House Audio Presents. Save the Goose Girl. The Tales of Wendmoor. by Marian T. Holloway and Owen Gary. Read for you by Colin Avery. Chapter one. In a cellar"))
        whisper.tellsLanguage = "en"
        // The work the disc starts keeps the recogniser it was started with.
        let examined = await ChapterListener.with(recogniser: whisper) { await Self.examine(session, tracks: 3, table: 6) }
        #expect(examined)
        #expect(session.title == "Save the Goose Girl" && session.narrator == "Colin Avery" && session.author.contains("Holloway"),
                "got “\(session.title)”, “\(session.author)”, “\(session.narrator)”")
        #expect(whisper.asked.all == ["own 0+60"], "the start of track 1 is heard once")
        FakeDiscReader.shared.removeAll()
        _ = await FakePlatform.wait(seconds: 10) { session.cd == nil && !session.working && !session.checkingChannels }
        try? await Task.sleep(for: .milliseconds(300))
        engine.closeLibrary()
    }

    /// Names are often misheard: the CD sets are looked up by the title heard alone, and a
    /// set's spelling of the author comes before what was heard.
    @Test func aCDSetFoundByTheTitleHeardSpellsTheNames() async throws {
        let (engine, _, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        let session = engine.cdImport
        var set = BookResult(id: "set-goose", source: "Fake Catalogue", title: "Save the Goose Girl", author: "Marian T. Holloway, Owen Garry",
                             narrator: "Colin Avery", genres: [], description: "", copyright: "")
        set.discCount = 9
        FakeCatalogue.shared.cdSets = [set]
        defer { FakeCatalogue.shared.cdSets = [] }
        var whisper = FakeRecogniser(words: spoken("Penguin Random House Audio Presents. Save the Goose Girl. The Tales of Wendmoor. by Marian T. Holloway and Owen Gary. Read for you by Colin Avery. Chapter one. In a cellar"))
        whisper.tellsLanguage = "en"
        let examined = await ChapterListener.with(recogniser: whisper) { await Self.examine(session, tracks: 3, table: 7) }
        #expect(examined)
        #expect(session.title == "Save the Goose Girl" && session.author == "Marian T. Holloway, Owen Garry" && session.discCountText == "9",
                "got “\(session.title)”, “\(session.author)”, “\(session.discCountText)”")
        #expect(FakeCatalogue.shared.cdSetsAsked == [["Save the Goose Girl", ""]])
        FakeDiscReader.shared.removeAll()
        _ = await FakePlatform.wait(seconds: 10) { session.cd == nil && !session.working && !session.checkingChannels }
        try? await Task.sleep(for: .milliseconds(300))
        engine.closeLibrary()
    }

    /// The CD set's series is the book's from its first disc on, as its year and genres are.
    @Test func aRippedBookGetsItsSetsSeries() async throws {
        let (engine, _, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        let session = engine.cdImport
        var set = BookResult(id: "set-lantern", source: "Fake Catalogue", title: "The Lantern Road", author: "Ada Marsh", narrator: "Colin Avery",
                             year: 2010, genres: ["Crime"], description: "", copyright: "", series: "The Lantern Keeper", seriesNumber: "2")
        set.discCount = 9
        FakeCatalogue.shared.cdSets = [set]
        defer { FakeCatalogue.shared.cdSets = []; session.endSet(); FakeDiscReader.shared.removeAll() }
        let examined = await ChapterListener.with(recogniser: nil) { await Self.examine(session, tracks: 2, table: 171) }
        #expect(examined)
        session.title = "The Lantern Road"
        session.findEditions()
        #expect(await FakePlatform.wait { session.chosenEdition != nil })
        session.confirm()
        #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && engine.data.books.contains { $0.importedDiscs == [1] } })
        let book = try #require(engine.data.books.first { $0.importedDiscs == [1] })
        #expect(book.metadata.year == 2010 && book.metadata.seriesLine == "The Lantern Keeper, Book 2", "got “\(book.metadata.seriesLine)”")
        #expect(book.metadata.detailSources?[BookField.series.rawValue]?.source == "Fake Catalogue")
        engine.closeLibrary()
    }

    /// Puts a disc in and waits until the session has worked it out.
    static func examine(_ session: CDImportSession, tracks: Int, table: Int) async -> Bool {
        let disc = FakeDiscReader.shared.insert(tracks: tracks, table: table)
        return await FakePlatform.wait { session.cd?.url == disc.url && session.toc != nil && !session.working }
    }

    @Test func aSecondDiscOfASetJoinsTheFirst() async throws {
        let (engine, front, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        AppSettings.shared.continueDiscs = true
        let session = engine.cdImport
        defer { session.endSet(); FakeDiscReader.shared.removeAll() }
        let first = FakeDiscReader.shared.insert(tracks: 3, table: 1)
        #expect(await FakePlatform.wait { session.cd?.url == first.url && session.toc != nil && !session.working })
        session.title = "A Set Of Two"
        session.author = "Its Author"
        session.discCountText = "2"
        session.rip()
        #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && FakeDiscReader.shared.ejected == [first.url] })
        #expect(front.notes.contains { $0.contains("Disc 1 of 2 is imported") }, "got \(front.notes)")
        // The next disc goes in by itself, into the same book, as disc 2.
        let second = FakeDiscReader.shared.insert(tracks: 2, table: 2)
        #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && FakeDiscReader.shared.ejected == [first.url, second.url] })
        let books = engine.data.books.filter { $0.metadata.title == "A Set Of Two" }
        let book = try #require(books.first)
        #expect(books.count == 1 && book.chapters.count == 5 && book.discCount == 2)
        #expect(book.chapters.flatMap(\.files).map(\.disc) == [1, 1, 1, 2, 2])
        #expect(book.missingDiscs.isEmpty && session.errorText == nil)
        #expect(front.notes.contains { $0.contains("All 2 discs are imported") }, "got \(front.notes)")
        engine.closeLibrary()
    }

    /// The session with disc 1 of a set of eleven ripped and out of the drive, and the numbers
    /// `done` in the book: the set that `body` puts another disc of in.
    private static func withSet(_ title: String, table: Int, done: [Int] = [1],
                                _ body: @MainActor (LibraryEngine, CDImportSession) async throws -> Void) async throws {
        let (engine, _, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        // The set's first discs are given their numbers here; those after them go in by themselves.
        AppSettings.shared.continueDiscs = false
        let session = engine.cdImport
        defer { AppSettings.shared.continueDiscs = true; session.endSet(); FakeDiscReader.shared.removeAll(); FakeCatalogue.shared.discs = [] }
        for (i, number) in done.enumerated() {
            #expect(await examine(session, tracks: 2, table: table + i))
            if i == 0 {
                session.title = title
                session.discCountText = "11"
            }
            session.disc = number
            session.rip()
            #expect(await FakePlatform.wait(seconds: Self.patience) {
                engine.rips.isEmpty && engine.data.books.first { $0.metadata.title == title }?.importedDiscs == Set(done.prefix(i + 1))
            })
            FakeDiscReader.shared.removeAll()
            #expect(await FakePlatform.wait { session.cd == nil && !session.working })
        }
        if let book = engine.data.books.firstIndex(where: { $0.metadata.title == title }) { engine.data.books[book].metadata.language = "fi" }
        AppSettings.shared.continueDiscs = true
        AppSettings.shared.listenWhileRipping = true
        defer { AppSettings.shared.listenWhileRipping = false }
        try await body(engine, session)
        FakeDiscReader.shared.removeAll()
        _ = await FakePlatform.wait(seconds: 10) { session.cd == nil && !session.working && !session.checkingChannels && engine.rips.isEmpty }
        try? await Task.sleep(for: .milliseconds(300))
        engine.closeLibrary()
    }

    private static func imported(_ title: String, _ engine: LibraryEngine) -> Set<Int> {
        engine.data.books.first { $0.metadata.title == title }?.importedDiscs ?? []
    }

    /// Found on the server: disc 10 of a set whose discs 8, 9 and 10 were missing, unknown to
    /// the databases, was offered as disc 8, though its reader says "disc ten" at its start.
    @Test func aDiscOfASetGoesInUnderTheNumberItSays() async throws {
        try await Self.withSet("Harmaakortteli", table: 101, done: [1, 2, 4]) { engine, session in
            let heard = FakeRecogniser(words: spoken("Kari Vuoristo, harmaakortteli, levykymmenen. Kahdeskymmenesviides luku."))
            let disc = await ChapterListener.with(recogniser: heard) { FakeDiscReader.shared.insert(tracks: 2, table: 110) }
            #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && FakeDiscReader.shared.ejected == [disc.url] },
                    "it goes in by itself (\(session.errorText ?? "nothing said"))")
            #expect(Self.imported("Harmaakortteli", engine) == [1, 2, 4, 10])
            #expect(heard.asked.all.first == "0+30", "heard in the book's language: \(heard.asked.all)")
        }
    }

    /// With discs 1 and 2 in, the next one was taken for disc 3 without a word.
    @Test func aDiscPutInEarlyIsntTakenForTheNext() async throws {
        try await Self.withSet("Harmaakortteli", table: 121, done: [1, 2]) { engine, session in
            let heard = FakeRecogniser(words: spoken("Kari Vuoristo, harmaakortteli, levy viisi. Yhdestoista luku."))
            let disc = await ChapterListener.with(recogniser: heard) { FakeDiscReader.shared.insert(tracks: 2, table: 125) }
            #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && FakeDiscReader.shared.ejected == [disc.url] },
                    "\(session.errorText ?? "nothing said")")
            #expect(Self.imported("Harmaakortteli", engine) == [1, 2, 5])
        }
    }

    /// A disc that doesn't say its number is asked about, not imported as the first one missing.
    @Test func aDiscThatDoesntSayItsNumberIsAskedAbout() async throws {
        try await Self.withSet("Harmaakortteli", table: 131, done: [1, 3]) { engine, session in
            let heard = FakeRecogniser(words: spoken("Yhdestoista luku. Ylimääräinen vuoro alkaa."))
            #expect(await ChapterListener.with(recogniser: heard) { await Self.examine(session, tracks: 2, table: 135) })
            #expect(session.errorText == "Is this disc 2 of “Harmaakortteli”? It is the next in order, but nothing says the disc's number. Choose another if it isn't, then Import.",
                    "got \(session.errorText ?? "-")")
            #expect(engine.rips.isEmpty && Self.imported("Harmaakortteli", engine) == [1, 3])
            #expect(session.disc == 2 && session.canImport, "the next in order is recommended")
            // Chosen in the row of discs.
            session.choose(disc: 5)
            #expect(session.canImport && session.errorText == nil && session.disc == 5)
            session.confirm()
            #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && Self.imported("Harmaakortteli", engine) == [1, 3, 5] })
        }
    }

    /// A database that takes the disc for another album is passed over when the disc itself
    /// says this book's title and its number.
    @Test func aDiscThatSaysTheBookIsntAnotherAlbum() async throws {
        try await Self.withSet("Harmaakortteli", table: 141, done: [1, 3]) { engine, session in
            FakeCatalogue.shared.discs = [DiscMatch(service: "Fake Catalogue", album: "Songs for a Harbour", artist: "The Pilots", discNumber: 1, discCount: 1,
                                                    tracks: ["Low Tide", "High Tide"])]
            let heard = FakeRecogniser(words: spoken("Kari Vuoristo, harmaakorteli, levekuusi. Neljästoista luku."))
            let disc = await ChapterListener.with(recogniser: heard) { FakeDiscReader.shared.insert(tracks: 2, table: 146) }
            #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && FakeDiscReader.shared.ejected == [disc.url] },
                    "\(session.errorText ?? "nothing said")")
            let book = try #require(engine.data.books.first { $0.metadata.title == "Harmaakortteli" })
            #expect(book.importedDiscs == [1, 3, 6])
            #expect(!book.chapters.contains { $0.name == "Low Tide" }, "its tracks aren't named after the other album")
        }
    }

    /// With chapters not listened for, discs aren't listened to for their number either: the next
    /// in order is recommended, and one that has to be it goes in by itself.
    @Test func withoutListeningTheNextDiscInOrderIsRecommended() async throws {
        try await Self.withSet("Harmaakortteli", table: 161, done: [1, 3]) { engine, session in
            AppSettings.shared.listenWhileRipping = false
            let heard = FakeRecogniser(words: spoken("Kari Vuoristo, harmaakortteli, levy viisi."))
            #expect(await ChapterListener.with(recogniser: heard) { await Self.examine(session, tracks: 2, table: 165) })
            #expect(session.disc == 2 && session.canImport && session.errorText?.hasPrefix("Is this disc 2 of") == true, "got \(session.errorText ?? "-")")
            #expect(heard.asked.all.isEmpty && engine.rips.isEmpty)
            session.confirm()
            #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && Self.imported("Harmaakortteli", engine) == [1, 2, 3] })
            let next = await ChapterListener.with(recogniser: heard) { FakeDiscReader.shared.insert(tracks: 2, table: 166) }
            #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && FakeDiscReader.shared.ejected.last == next.url })
            #expect(Self.imported("Harmaakortteli", engine) == [1, 2, 3, 4])
        }
    }

    /// "Start by itself when a disc goes in" doesn't guess a disc's number either.
    @Test func aDiscThatDoesntSayItsNumberWaitsWhenDiscsStartByThemselves() async throws {
        try await Self.withSet("Harmaakortteli", table: 151, done: [1, 3]) { engine, session in
            session.unattended = true
            defer { session.unattended = false }
            #expect(await Self.examine(session, tracks: 2, table: 155))
            #expect(session.errorText?.hasPrefix("Is this disc 2 of “Harmaakortteli”?") == true, "got \(session.errorText ?? "-")")
            #expect(engine.rips.isEmpty && Self.imported("Harmaakortteli", engine) == [1, 3] && FakeDiscReader.shared.ejected.isEmpty)
        }
    }

    /// A disc of a set taken out takes its number with it: the next disc, with nothing to say
    /// its own, starts from the lowest disc still missing. Found on the server: disc 2, named
    /// "CD02" by its information, was taken out, and disc 1 went in as "disc 2 is already in".
    @Test func theNextDiscOfASetDoesntKeepTheNumberOfTheOneTakenOut() async throws {
        let (engine, _, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        let ejects = AppSettings.shared.ejectAfterCD
        AppSettings.shared.ejectAfterCD = false
        defer { AppSettings.shared.ejectAfterCD = ejects }
        let session = engine.cdImport
        defer { session.endSet(); FakeDiscReader.shared.removeAll() }
        #expect(await Self.examine(session, tracks: 2, table: 51))
        session.title = "A Set Of Three"
        session.discCountText = "3"
        session.disc = 2
        session.rip()
        #expect(await FakePlatform.wait(seconds: Self.patience) {
            engine.rips.isEmpty && engine.data.books.contains { $0.metadata.title == "A Set Of Three" }
        })
        #expect(await FakePlatform.wait(seconds: 5) { session.cd != nil && !session.working })
        // The disc left in is disc 2 again, as its information says.
        session.disc = 2
        FakeDiscReader.shared.removeAll()
        #expect(await FakePlatform.wait { session.cd == nil })
        #expect(await Self.examine(session, tracks: 3, table: 52))
        #expect(session.disc == 1, "the next disc is the lowest still missing (got \(session.disc))")
        #expect(session.errorText?.contains("already in") != true, "got \(session.errorText ?? "-")")
        FakeDiscReader.shared.removeAll()
        _ = await FakePlatform.wait(seconds: 10) { session.cd == nil && !session.working && !session.checkingChannels }
        try? await Task.sleep(for: .milliseconds(300))
        engine.closeLibrary()
    }

    /// Rips disc 1 of a set of three and waits until the disc, still in the drive, is worked
    /// out again.
    private static func ripFirstOfThree(_ engine: LibraryEngine, title: String, table: Int) async {
        let session = engine.cdImport
        #expect(await examine(session, tracks: 2, table: table))
        session.title = title
        session.discCountText = "3"
        session.rip()
        #expect(await FakePlatform.wait(seconds: patience) {
            engine.rips.isEmpty && engine.data.books.contains { $0.metadata.title == title }
        })
        #expect(await FakePlatform.wait(seconds: 10) { session.cd != nil && !session.working })
        try? await Task.sleep(for: .milliseconds(300))
    }

    /// With ejecting switched off, the disc just ripped is still in the drive: it is said to be
    /// done and to be taken out, under its own number, not taken for the next disc of the set.
    /// Found on the server: disc 5 left in was said not to be disc 6.
    @Test func aDiscLeftInAfterItsRipIsToBeTakenOut() async throws {
        let (engine, _, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        let ejects = AppSettings.shared.ejectAfterCD
        AppSettings.shared.ejectAfterCD = false
        defer { AppSettings.shared.ejectAfterCD = ejects }
        let session = engine.cdImport
        defer { session.endSet(); FakeDiscReader.shared.removeAll() }
        await Self.ripFirstOfThree(engine, title: "Left In Of Three", table: 71)
        let said = session.errorText ?? "-"
        #expect(said.hasPrefix("Disc 1 is imported. Take it out and insert another disc of “Left In Of Three”."), "got \(said)")
        #expect(said.contains("Still to go: 2, 3."), "got \(said)")
        #expect(said.contains("Eject each CD when it's imported"), "says what ejects it by itself: \(said)")
        #expect(session.disc == 1, "the disc in the drive has its own number (got \(session.disc))")
        // Taken out, the next disc goes in as the next of the set, by itself.
        FakeDiscReader.shared.removeAll()
        #expect(await FakePlatform.wait { session.cd == nil })
        #expect(session.disc == 2 && session.errorText == nil)
        FakeDiscReader.shared.insert(tracks: 3, table: 72)
        #expect(await FakePlatform.wait(seconds: Self.patience) {
            engine.rips.isEmpty && engine.data.books.first { $0.metadata.title == "Left In Of Three" }?.importedDiscs == [1, 2]
        })
        FakeDiscReader.shared.removeAll()
        _ = await FakePlatform.wait(seconds: 10) { session.cd == nil && !session.working && !session.checkingChannels }
        try? await Task.sleep(for: .milliseconds(300))
        engine.closeLibrary()
    }

    /// A drive that won't let go of the disc says why, and goes on saying it once the disc,
    /// still in, has been looked at again.
    @Test func whyADiscCouldntBeEjectedStaysSaid() async throws {
        let (engine, _, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        let session = engine.cdImport
        defer { session.endSet(); FakeDiscReader.shared.removeAll() }
        FakeDiscReader.shared.wontEject = "The drive is holding the disc: its tray is locked."
        await Self.ripFirstOfThree(engine, title: "Held Of Three", table: 73)
        let said = session.errorText ?? "-"
        #expect(said.hasPrefix("Disc 1 is imported, but the disc couldn't be ejected: The drive is holding the disc: its tray is locked. Take it out"), "got \(said)")
        #expect(!said.contains("Eject each CD"), "ejecting is on already: \(said)")
        #expect(session.disc == 1)
        FakeDiscReader.shared.removeAll()
        _ = await FakePlatform.wait(seconds: 10) { session.cd == nil && !session.working && !session.checkingChannels }
        try? await Task.sleep(for: .milliseconds(300))
        engine.closeLibrary()
    }

    /// Re-check looks at the drive anew: it finds a disc the drive didn't tell of, and the disc
    /// shown, still there, stays the disc shown and is looked up again.
    @Test func reCheckFindsADiscTheDriveDidntTellOf() async throws {
        let (engine, _, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        let session = engine.cdImport
        defer { FakeDiscReader.shared.removeAll() }
        let disc = FakeDiscReader.shared.insert(tracks: 2, table: 61, telling: false)
        try? await Task.sleep(for: .milliseconds(300))
        #expect(session.cd == nil, "the drive didn't tell of the disc")
        session.recheck()
        #expect(await FakePlatform.wait { session.cd?.url == disc.url && session.toc != nil && !session.working })
        let table = session.toc
        session.disc = 3
        session.recheck()
        #expect(await FakePlatform.wait { !session.working })
        #expect(session.cd?.url == disc.url && session.toc == table && session.disc == 3,
                "the same disc stays, with what was set for it")
        FakeDiscReader.shared.removeAll()
        _ = await FakePlatform.wait(seconds: 10) { session.cd == nil && !session.working && !session.checkingChannels }
        try? await Task.sleep(for: .milliseconds(300))
        engine.closeLibrary()
    }

    @Test func aStoppedRipContinuesFromItsJournal() async throws {
        let (engine, _, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        defer { FakeDiscReader.shared.removeAll() }
        let disc = FakeDiscReader.shared.insert(tracks: 3, table: 3)
        let session = engine.cdImport
        #expect(await FakePlatform.wait { session.cd?.url == disc.url && session.toc != nil && !session.working })
        session.title = "Cut Short"
        session.author = "Its Author"
        // The program is quit while the second track is being read.
        FakeDiscReader.shared.holdAt = 2
        session.rip()
        #expect(await FakePlatform.wait(seconds: Self.patience) { FakeDiscReader.shared.isHolding })
        engine.quitting = true
        for rip in engine.rips { rip.canceled = true }
        #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty })
        let journal = try #require(engine.waitingRips.first)
        #expect(journal.title == "Cut Short" && journal.done.map(\.job) == [1], "the first track is kept")
        #expect(FakeDiscReader.shared.ejected.isEmpty, "a paused disc stays in")
        engine.closeLibrary()

        // Opened again with the disc in: it goes on where it stopped, into the same book.
        FakeDiscReader.shared.removeAll()
        let again = LibraryEngine(library: Library(root: root))
        again.frontEnd = RecordingFrontEnd()
        #expect(again.waitingRips.map(\.discKey) == [journal.discKey])
        // The front end asks for the session when it opens the library; that starts the watching.
        _ = again.cdImport
        let back = FakeDiscReader.shared.insert(tracks: 3, table: 3)
        #expect(await FakePlatform.wait(seconds: Self.patience) {
            again.rips.isEmpty && again.waitingRips.isEmpty && again.data.books.contains { $0.metadata.title == "Cut Short" && $0.chapters.count == 3 }
        })
        #expect(FakeDiscReader.shared.reads == [2, 3], "the track already in isn't read again")
        #expect(again.data.books.filter { $0.metadata.title == "Cut Short" }.count == 1)
        #expect(await FakePlatform.wait { FakeDiscReader.shared.ejected == [back.url] })
        again.closeLibrary()
    }

    /// A disc being ripped keeps a journal as it goes, but it isn't a half-ripped disc to
    /// continue: it isn't listed as one, and throwing it away as one does nothing, so the
    /// tracks already ripped stay and the rip goes on.
    @Test func aDiscRippingNowCantBeThrownAwayAsHalfRipped() async throws {
        let (engine, _, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        defer { FakeDiscReader.shared.removeAll() }
        let disc = FakeDiscReader.shared.insert(tracks: 3, table: 5)
        let session = engine.cdImport
        #expect(await FakePlatform.wait { session.cd?.url == disc.url && session.toc != nil && !session.working })
        session.title = "Still Ripping"
        session.author = "Its Author"
        FakeDiscReader.shared.holdAt = 2
        session.rip()
        #expect(await FakePlatform.wait(seconds: Self.patience) { FakeDiscReader.shared.isHolding })
        let journal = try #require(engine.pausedRips.first, "the rip keeps its journal as it goes")
        #expect(engine.waitingRips.isEmpty, "a disc ripping now isn't a disc to continue")
        let first = try #require(journal.done.first?.file)
        engine.discardPausedRip(journal.discKey)
        #expect(FileManager.default.fileExists(atPath: first), "the track ripped already stays")
        #expect(engine.pausedRip(for: journal.discKey) != nil, "and so does the journal")
        FakeDiscReader.shared.holdAt = nil
        #expect(await FakePlatform.wait(seconds: Self.patience) {
            engine.rips.isEmpty && engine.data.books.contains { $0.metadata.title == "Still Ripping" && $0.chapters.count == 3 }
        })
        engine.closeLibrary()
    }

    @Test func unattendedEjectsADiscItCannotPlace() async throws {
        let (engine, _, root) = FakePlatform.engine()
        defer { try? FileManager.default.removeItem(at: root) }
        let session = engine.cdImport
        defer { session.unattended = false; FakeDiscReader.shared.removeAll() }
        // Nobody at the window: a disc put in is ripped as it is.
        session.unattended = true
        let disc = FakeDiscReader.shared.insert(tracks: 2, table: 4)
        #expect(await FakePlatform.wait(seconds: Self.patience) { engine.rips.isEmpty && FakeDiscReader.shared.ejected == [disc.url] })
        #expect(engine.data.books.filter { $0.chapters.count == 2 }.count == 1)
        // The same disc again is in the library already: it comes straight back out.
        let same = FakeDiscReader.shared.insert(tracks: 2, table: 4)
        #expect(await FakePlatform.wait(seconds: Self.patience) { FakeDiscReader.shared.ejected == [disc.url, same.url] })
        #expect(session.errorText?.hasSuffix(": ejected.") == true, "got \(session.errorText ?? "nothing")")
        #expect(FakeDiscReader.shared.reads == [1, 2], "it wasn't read a second time")
        #expect(engine.data.books.flatMap(\.chapters).count == 2 && engine.rips.isEmpty)
        engine.closeLibrary()
    }

    @Test func theDrivesConnectedAreListedForSettings() {
        _ = FakePlatform.installed
        DriveCheck.run()
        #expect(AppSettings.shared.drives.map(\.name) == ["FAKE DRIVE 1.0"])
        #expect(AppSettings.shared.drives.map(\.state) == [.lookupOff], "tests ask nothing of the internet")
    }

    /// A disc ripped with the drive's own reader and the fakes for the careful reader and a rip
    /// check turned on; the rip's outcome, and the careful reader's tracks read by the time the
    /// disc was done (it comes out only then).
    private func ripChecked(_ title: String, tracks: Int = 3) async -> (engine: LibraryEngine, root: URL, outcome: CDImportOutcome?, readByThen: [Int]?) {
        let (engine, _, root) = FakePlatform.engine()
        Plugins.registry.setOn(FakeCarefulReader.shared, true)
        Plugins.registry.setOn(FakeDoubtingCheck.shared, true)
        // A disc not put in the drive: the session doesn't take it up as well.
        let url = URL(fileURLWithPath: "/fake-drive/\(title)", isDirectory: true)
        let disc = AudioCD(url: url, name: title, tracks: (1...tracks).map { CDTrack(url: url.appendingPathComponent("\($0) Audio Track.aiff"), name: "Audio Track", number: $0) })
        let toc = DiscTOC(firstTrack: 1, offsets: (0..<tracks).map { 150 + $0 * 20_000 }, leadout: 150 + tracks * 20_000)
        var outcome: CDImportOutcome?, readByThen: [Int]?
        engine.importCD(disc, CDImport(tracks: disc.tracks, stereo: false, title: title, author: "Tester", toc: toc), reader: FakeDiscReader.shared) {
            outcome = $0
            readByThen = FakeCarefulReader.shared.reads
        }
        _ = await FakePlatform.wait(seconds: Self.patience) { outcome != nil && engine.rips.isEmpty }
        Plugins.registry.setOn(FakeCarefulReader.shared, false)
        Plugins.registry.setOn(FakeDoubtingCheck.shared, false)
        return (engine, root, outcome, readByThen)
    }

    /// A track the rip checks doubt is read again with the careful reader before the disc is
    /// done, so while it is still in the drive: its file is made again from the careful
    /// reading and the disc is checked again, and nothing is left to report.
    @Test func aTrackTheChecksDoubtIsReadAgainCarefully() async throws {
        FakeCarefulReader.shared.reset()
        FakeDoubtingCheck.shared.doubt([2])
        defer { FakeDoubtingCheck.shared.doubt([]); FakeDiscReader.shared.removeAll() }
        let (engine, root, outcome, readByThen) = await ripChecked("Doubted")
        defer { try? FileManager.default.removeItem(at: root) }
        guard case .imported(_, let skipped) = outcome else { Issue.record("not imported: \(String(describing: outcome))"); return }
        #expect(skipped.isEmpty)
        #expect(readByThen == [2], "only the doubted track is read again, before the disc is done")
        #expect(FakeDiscReader.shared.reads == [1, 2, 3])
        let book = try #require(engine.data.books.first { $0.metadata.title == "Doubted" })
        #expect(book.chapters.count == 3 && book.chapters.flatMap(\.files).allSatisfy { FileManager.default.fileExists(atPath: engine.audioURL($0).path) })
        #expect(book.discChecks?["1"]?.level == .good, "checked again, the disc is good")
        #expect(engine.alert == nil, "nothing is left to report (got \(engine.alert?.message ?? ""))")
        engine.closeLibrary()
    }

    /// A track the drive's reader can't read is read with the careful reader straight away,
    /// rather than left out of the book.
    @Test func aTrackThatCantBeReadIsReadCarefully() async throws {
        FakeCarefulReader.shared.reset()
        FakeDiscReader.shared.failAt = 2
        defer { FakeDiscReader.shared.removeAll() }
        let (engine, root, outcome, readByThen) = await ripChecked("Unreadable")
        defer { try? FileManager.default.removeItem(at: root) }
        guard case .imported(_, let skipped) = outcome else { Issue.record("not imported: \(String(describing: outcome))"); return }
        #expect(skipped.isEmpty, "every track is in (got \(skipped))")
        #expect(readByThen == [2])
        let book = try #require(engine.data.books.first { $0.metadata.title == "Unreadable" })
        #expect(book.chapters.count == 3)
        #expect(engine.alert == nil, "got \(engine.alert?.message ?? "")")
        engine.closeLibrary()
    }

    /// When careful reading doesn't settle the doubt (the disc is damaged there), the doubt is
    /// reported, saying the track was read carefully. With the careful reader's re-reading
    /// switched off, a doubted track stays as the drive's reader read it.
    @Test func aDoubtCarefulReadingDoesntSettleIsReported() async throws {
        FakeCarefulReader.shared.reset()
        FakeDoubtingCheck.shared.doubt([2], stubborn: true)
        defer { FakeDoubtingCheck.shared.doubt([]); FakeDiscReader.shared.removeAll() }
        let (engine, root, _, readByThen) = await ripChecked("Damaged")
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(readByThen == [2])
        #expect(engine.alert?.message == """
            Track 2 doesn't match Doubting Database.
            They were already read carefully. Clean the disc and import it again.
            """, "got \(engine.alert?.message ?? "")")
        let damaged = try #require(engine.data.books.first { $0.metadata.title == "Damaged" })
        #expect(damaged.discChecks?["1"]?.level == .minor)
        // The report track by track, for the page, and each file knows its track.
        let report = try #require(engine.alert?.discs.first)
        #expect(report.book == damaged.id && report.disc == 1 && report.title == "Disc 1 may have read errors")
        #expect(report.tracks.map(\.track) == [2] && report.tracks.first?.services == [ServiceVerdict(service: "Doubting Database", verdict: .differs)])
        #expect(damaged.chapters.flatMap(\.files).map(\.track) == [1, 2, 3])
        engine.closeLibrary()

        FakeCarefulReader.shared.reset()
        FakeCarefulReader.shared.rereads = false
        defer { FakeCarefulReader.shared.reset() }
        let (left, leftRoot, _, readThen) = await ripChecked("Left As Read")
        defer { try? FileManager.default.removeItem(at: leftRoot) }
        #expect(readThen == [], "the careful reader's re-reading is switched off")
        #expect(left.alert?.message.contains("Track 2 doesn't match Doubting Database.") == true
                && left.alert?.message.contains("carefully") == false, "got \(left.alert?.message ?? "")")
        left.closeLibrary()
    }
}
