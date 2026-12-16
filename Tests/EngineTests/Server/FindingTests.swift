#if canImport(SonusLibriServer)
import Foundation
import Synchronization
import Testing
import HummingbirdTesting
import AudiobookCore
import AudiobookEngine
import SonusLibriServer

/// Finding a book's details and chapters from a page: the catalogues, the review of a prepared
/// book, listening for chapter headings, comparing chapters and Check Library. One stand-in
/// catalogue and one recogniser for all of them, so they run one at a time.
@MainActor @Suite(.serialized) struct FindingThroughTheAPI {
    init() {
        FakePlatform.installed
        FakeCatalogue.shared.forgetAll()
        AppSettings.shared.searchCatalogues = [FakeCatalogue.shared.name]
    }

    static func book(_ id: UUID, in engine: LibraryEngine) throws -> Book {
        try #require(engine.data.books.first { $0.id == id })
    }

    /// Four chapters over the twenty minutes of a two-file book.
    static let marks = [SourceChapter(title: "Alku", start: 0, duration: 300), SourceChapter(title: "Matka", start: 300, duration: 300),
                        SourceChapter(title: "Perillä", start: 600, duration: 300), SourceChapter(title: "Loppu", start: 900, duration: 300)]

    @Test func searchingTheCataloguesGivesWhatTheyKnow() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Seitsemän veljestä", to: engine)
            _ = FakeCatalogue.shared.know("Seitsemän veljestä", by: "Aleksis Kivi", narrator: "Lasse Kuusela", year: 1870)
            _ = FakeCatalogue.shared.know("Nummisuutarit", by: "Aleksis Kivi")
            let found = try await client.ask(.post, "/api/books/\(id)/find", json: ["query": "veljestä kivi"])
            #expect(found.status == .ok, "\(found.words)")
            let results = found.json["results"] as? [[String: Any]]
            #expect(results?.count == 1 && results?.first?["title"] as? String == "Seitsemän veljestä" && results?.first?["source"] as? String == "Fake Catalogue")
            #expect((found.json["problems"] as? [String])?.isEmpty == true)
            let nothing = try await client.ask(.post, "/api/books/\(id)/find", json: ["query": "eipä löydy"])
            #expect((nothing.json["results"] as? [Any])?.isEmpty == true)
            FakeCatalogue.shared.unreachable = true
            let down = try await client.ask(.post, "/api/books/\(id)/find", json: ["query": "kivi"])
            #expect(down.status == .ok && (down.json["problems"] as? [String])?.first?.contains("Fake Catalogue") == true, "a catalogue that can't be reached is said, not hidden")
            let empty = try await client.ask(.post, "/api/books/\(id)/find", json: ["query": "  "])
            let gone = try await client.ask(.post, "/api/books/\(UUID())/find", json: ["query": "kivi"])
            #expect(empty.status == .badRequest && gone.status == .notFound)
        }
    }

    @Test func whatWasPickedFillsTheBookAndUndoTakesItBack() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Veljekset", to: engine)
            let known = FakeCatalogue.shared.know("Seitsemän veljestä", by: "Kivi, Aleksis", narrator: "Lasse Kuusela", year: 1870, marks: Self.marks)
            _ = try await client.ask(.post, "/api/books/\(id)/find", json: ["query": "veljestä"])
            // Picking a result loads its recording's chapter list and says what would be taken.
            let picked = try await client.ask(.post, "/api/books/\(id)/found", json: ["results": [known.id]])
            #expect(picked.status == .ok, "\(picked.words)")
            let first = (picked.json["picked"] as? [[String: Any]])?.first
            #expect((first?["chapters"] as? [Any])?.count == 4 && first?["narrator"] as? String == "Lasse Kuusela")
            #expect(first?["chapterUse"] as? String == "split", "a book that is still its files is cut at the list's times")
            let take = picked.json["take"] as? [String: String]
            #expect(take?["Title"] == known.id && take?["Chapters"] == known.id)

            let used = try await client.ask(.post, "/api/books/\(id)/use-found", json: ["results": [known.id]])
            #expect(used.status == .ok, "\(used.words)")
            var book = try Self.book(id, in: engine)
            #expect(book.metadata.title == "Seitsemän veljestä" && book.metadata.narratedBy == "Lasse Kuusela" && book.metadata.year == 1870)
            #expect(book.chapters.map(\.name) == ["Alku", "Matka", "Perillä", "Loppu"])
            #expect(book.metadata.detailSources?[BookField.title.rawValue]?.source == "Fake Catalogue", "where a detail came from is kept")
            _ = try await client.ask(.post, "/api/undo")
            book = try Self.book(id, in: engine)
            #expect(book.metadata.title == "Veljekset" && book.chapters.count == 2)

            // Only what the book has nothing for; "keep" leaves a detail alone.
            let missing = try await client.ask(.post, "/api/books/\(id)/use-found", json: ["results": [known.id], "missingOnly": true])
            #expect(missing.status == .ok, "\(missing.words)")
            book = try Self.book(id, in: engine)
            #expect(book.metadata.title == "Veljekset" && book.metadata.narratedBy == "Lasse Kuusela" && book.chapters.count == 2)
            _ = try await client.ask(.post, "/api/undo")
            let kept = try await client.ask(.post, "/api/books/\(id)/use-found",
                                            json: ["results": [known.id], "take": ["Title": "keep", "Chapters": "keep"]])
            book = try Self.book(id, in: engine)
            #expect(kept.status == .ok && book.metadata.title == "Veljekset" && book.metadata.year == 1870 && book.chapters.count == 2)
        }
    }

    @Test func fetchChaptersAsksTheChapterCataloguesAndChangesOnlyTheChapters() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Veljekset", to: engine)
            let known = FakeCatalogue.shared.know("Seitsemän veljestä", by: "Kivi, Aleksis", narrator: "Lasse Kuusela", year: 1870, marks: Self.marks)
            let search = try await client.ask(.post, "/api/books/\(id)/find", json: ["query": "veljestä", "chaptersOnly": true])
            #expect(search.status == .ok && (search.json["results"] as? [[String: Any]])?.first?["id"] as? String == known.id, "\(search.words)")

            // Every detail kept but the chapters, as Fetch Chapters sends it.
            let take = Dictionary(uniqueKeysWithValues: BookField.allCases.map { ($0.rawValue, $0 == .chapters ? known.id : "keep") })
            let used = try await client.ask(.post, "/api/books/\(id)/use-found",
                                            json: ["results": [known.id], "take": take, "useTimes": true, "useNames": true, "chaptersOnly": true])
            #expect(used.status == .ok && used.json["sources"] as? [String: String] == ["Chapters": "Fake Catalogue"], "\(used.words)")
            let book = try Self.book(id, in: engine)
            #expect(book.chapters.map(\.name) == ["Alku", "Matka", "Perillä", "Loppu"])
            #expect(book.metadata.title == "Veljekset" && book.metadata.narratedBy.isEmpty && book.metadata.year == nil, "the details are left alone")

            let settings = try await client.ask(.get, "/api/settings")
            #expect((settings.json["chapterCatalogues"] as? [String])?.contains(FakeCatalogue.shared.catalogue.rawValue) == true,
                    "the page's Fetch Chapters offers the catalogues with chapter lists")
        }
    }

    /// A cover takes a moment to download, and another page may act meanwhile: what is then
    /// written is written into the book as it is after the download, or not at all.
    @Test func whatHappensDuringTheCoverDownloadIsKept() async throws {
        let arrived = Mutex(0)
        let gate = DispatchSemaphore(value: 0)
        let covers = try TinyServer { _ in
            arrived.withLock { $0 += 1 }
            gate.wait()
            return .init(type: "image/jpeg", body: Data("kansi".utf8))
        }
        defer { covers.stop() }
        @MainActor func downloading(_ count: Int) async throws {
            for _ in 0..<400 where arrived.withLock({ $0 }) < count { try await Task.sleep(for: .milliseconds(10)) }
            #expect(arrived.withLock { $0 } == count, "the cover is being downloaded")
        }
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Veljekset", to: engine)
            let other = try await TestServer.addBook("Toinen", to: engine)
            let known = FakeCatalogue.shared.know("Seitsemän veljestä", by: "Kivi, Aleksis", year: 1870, cover: URL(string: covers.address + "/kansi.jpg"))
            _ = try await client.ask(.post, "/api/books/\(id)/find", json: ["query": "veljestä"])

            // Another page renames the book while the cover is on its way: the new name stays.
            async let kept = client.ask(.post, "/api/books/\(id)/use-found", json: ["results": [known.id], "take": ["Title": "keep"]])
            try await downloading(1)
            _ = try await client.ask(.post, "/api/books/\(id)/metadata", json: ["title": "Veljekset, uusi nimi"])
            gate.signal()
            #expect(try await kept.status == .ok)
            let book = try Self.book(id, in: engine)
            #expect(book.metadata.title == "Veljekset, uusi nimi" && book.metadata.year == 1870, "\(book.metadata.title)")

            // Another page removes the book meanwhile: nothing is written, least of all into another book.
            _ = try await client.ask(.post, "/api/books/\(id)/find", json: ["query": "veljestä"])
            async let gone = client.ask(.post, "/api/books/\(id)/use-found", json: ["results": [known.id]])
            try await downloading(2)
            _ = try await client.ask(.post, "/api/books/remove", json: ["ids": [id.uuidString]])
            gate.signal()
            #expect(try await gone.status == .notFound)
            let left = try Self.book(other, in: engine)
            #expect(left.metadata.title == "Toinen" && left.metadata.year == nil && left.coverArtName == nil, "\(left.metadata.title)")
        }
    }

    @Test func whatEachDetailWouldBeIsShownWithTheChapterLists() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Veljekset", to: engine)
            // The list's second chapter starts a minute late, the book's files at 0 and 10 minutes.
            let late = [Self.marks[0], SourceChapter(title: "Matka", start: 360, duration: 240), Self.marks[2], Self.marks[3]]
            let known = FakeCatalogue.shared.know("Seitsemän veljestä", by: "Kivi, Aleksis", narrator: "Lasse Kuusela", year: 1870, marks: late,
                                                  cover: URL(string: "http://127.0.0.1:9/kansi.jpg"))
            let search = try await client.ask(.post, "/api/books/\(id)/find", json: ["query": "veljestä"])
            #expect((search.json["chapterSources"] as? [String])?.contains("Fake Catalogue") == true, "which catalogues have chapter lists")
            #expect((search.json["same"] as? [String: Any])?.isEmpty == true, "a book found in one catalogue only has no others to tick with it")
            let line = (search.json["lines"] as? [String: String])?[known.id]
            #expect(line?.hasPrefix("Kivi, Aleksis · read by Lasse Kuusela · 1870 · ") == true, "\(line ?? "")")
            let picked = try await client.ask(.post, "/api/books/\(id)/found", json: ["results": [known.id]])
            let first = try #require((picked.json["picked"] as? [[String: Any]])?.first)
            let values = try #require(first["values"] as? [String: String])
            #expect(values["Title"] == "Seitsemän veljestä" && values["Narrator"] == "Lasse Kuusela" && values["Year"] == "1870")
            #expect(values["Cover"] == "Cover picture" && values["Genres"] == "Kaunokirjallisuus" && values["Series"] == nil)
            #expect(values["Language"]?.isEmpty == false && values["Language"] != "fi", "a language by its name")
            // The book's own chapters on the same scale, and those that don't line up.
            let ours = try #require(picked.json["ours"] as? [[String: Any]])
            #expect(ours.count == 2 && ours[1]["start"] as? Double == 600 && picked.json["duration"] as? Double == 1200)
            let off = try #require(first["offTimes"] as? [String: [Int]])
            #expect(off["theirs"]?.contains(1) == true && off["theirs"]?.contains(0) == true, "\(off)")

            // Line by line: by time with where a missing chapter would go, or in order for names.
            let byTime = try await client.ask(.post, "/api/books/\(id)/found/compare", json: ["result": known.id])
            #expect(byTime.status == .ok, "\(byTime.words)")
            let compared = try #require(byTime.json["comparison"] as? [String: Any])
            let lines = try #require(compared["lines"] as? [[String: Any]])
            #expect(lines.count == 4 && (compared["summary"] as? String)?.isEmpty == false && compared["source"] as? String == "Fake Catalogue")
            let missing = try #require(lines.first { $0["ours"] is NSNull && ($0["theirs"] as? [String: Any])?["title"] as? String == "Matka" })
            #expect(missing["at"] as? Double == 360)
            let inOrder = try await client.ask(.post, "/api/books/\(id)/found/compare", json: ["result": known.id, "inOrder": true])
            let named = try #require((inOrder.json["comparison"] as? [String: Any])?["lines"] as? [[String: Any]])
            #expect(named.count == 4 && named.allSatisfy { $0["at"] is NSNull } && !(named[1]["ours"] is NSNull))

            // A chapter only the list has goes into the book where it starts; Undo takes it back.
            let index = try #require((missing["theirs"] as? [String: Any])?["index"] as? Int)
            let added = try await client.ask(.post, "/api/books/\(id)/found/add-chapter", json: ["result": known.id, "index": index])
            #expect(added.status == .ok, "\(added.words)")
            #expect(try Self.book(id, in: engine).chapters.map(\.name).contains("Matka"))
            let again = try await client.ask(.post, "/api/books/\(id)/found/add-chapter", json: ["result": known.id, "index": index])
            let unknown = try await client.ask(.post, "/api/books/\(id)/found/compare", json: ["result": "made-up"])
            #expect(again.status == .notFound && unknown.status == .notFound)
        }
    }

    @Test func aClickTicksOnlyTheCataloguesThatHaveSomethingTheBookLacks() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Seitsemän veljestä", to: engine)
            // The book has its title and author, and lacks the rest. A library's record of it has
            // only those two; the fake catalogue's search answer too, but its book has a reader.
            let library = FakeCatalogue.shared.knowBare("Seitsemän veljestä", by: "Kivi, Aleksis", source: "Kirjasto")
            var reader = FakeCatalogue.shared.knowBare("Seitsemän veljestä", by: "Aleksis Kivi")
            reader.narrator = "Lasse Kuusela"
            let fake = FakeCatalogue.shared.knowBare("Seitsemän veljestä", by: "Aleksis Kivi", details: reader)
            let search = try await client.ask(.post, "/api/books/\(id)/find", json: ["query": "veljestä"])
            let same = search.json["same"] as? [String: [String]], more = search.json["more"] as? [String: [String]]
            #expect(same?[library.id] == nil && more?[library.id] == [fake.id], "neither search answer has anything the book lacks")

            let fills = try await client.ask(.post, "/api/books/\(id)/found/fills", json: ["results": [fake.id, library.id]])
            #expect(fills.status == .ok && fills.json["fills"] as? [String] == [fake.id], "the fake catalogue's book has a reader: \(fills.words)")
            let stranger = try await client.ask(.post, "/api/books/\(id)/found/fills", json: ["results": ["not-found"]])
            #expect(stranger.json["fills"] as? [String] == [], "a result the search didn't find fills nothing")

            // A search answer with a reader, a year and a description fills a gap: ticked at once.
            FakeCatalogue.shared.forgetAll()
            _ = FakeCatalogue.shared.knowBare("Seitsemän veljestä", by: "Kivi, Aleksis", source: "Kirjasto")
            let full = FakeCatalogue.shared.know("Seitsemän veljestä", by: "Aleksis Kivi", narrator: "Lasse Kuusela", year: 1870)
            let again = try await client.ask(.post, "/api/books/\(id)/find", json: ["query": "veljestä"])
            #expect((again.json["same"] as? [String: [String]])?[library.id] == [library.id, full.id])
            #expect((again.json["more"] as? [String: [String]])?[library.id] == nil)
        }
    }

    @Test func aFoundBooksPictureComesThroughTheServer() async throws {
        let picture = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3])
        let pictures = try TinyServer { request in
            request.path.hasSuffix("/kansi.png") ? .init(type: "image/png", body: picture) : .init(type: "text/html", body: Data())
        }
        defer { pictures.stop() }
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Kuvallinen", to: engine)
            let shown = FakeCatalogue.shared.know("Kuvallinen kirja", by: "Kuvaaja", cover: URL(string: pictures.address + "/kansi.png"))
            let broken = FakeCatalogue.shared.know("Kuvallinen virhe", by: "Kuvaaja", cover: URL(string: pictures.address + "/tyhja.jpg"))
            let bare = FakeCatalogue.shared.know("Kuvallinen tyhjä", by: "Kuvaaja")
            let local = FakeCatalogue.shared.know("Kuvallinen tiedosto", by: "Kuvaaja", cover: URL(fileURLWithPath: "/etc/hostname"))
            let before = try await client.ask(.get, "/api/books/\(id)/found/picture?result=\(shown.id)")
            #expect(before.status == .notFound, "only what a search for this book found")
            _ = try await client.ask(.post, "/api/books/\(id)/find", json: ["query": "kuvallinen"])

            let got = try await client.ask(.get, "/api/books/\(id)/found/picture?result=\(shown.id)")
            #expect(got.status == .ok && got.headers[.contentType] == "image/png" && Data(buffer: got.body) == picture)
            _ = try await client.ask(.get, "/api/books/\(id)/found/picture?result=\(shown.id)")
            #expect(pictures.requests.count == 1, "a picture is downloaded once")
            let notAPicture = try await client.ask(.get, "/api/books/\(id)/found/picture?result=\(broken.id)")
            let none = try await client.ask(.get, "/api/books/\(id)/found/picture?result=\(bare.id)")
            #expect(notAPicture.status == .badGateway && none.status == .notFound)
            let file = try await client.ask(.get, "/api/books/\(id)/found/picture?result=\(local.id)")
            #expect(file.status == .notFound, "only a web address is fetched")
            let used = try await client.ask(.post, "/api/books/\(id)/use-found", json: ["results": [local.id]])
            #expect(used.status == .badGateway && used.words.contains("isn't on the web"), "nor as the book's cover: \(used.status) \(used.words)")
        }
    }

    @Test func onlyWhatASearchFoundCanBeUsed() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Tuntematon", to: engine)
            let other = try await TestServer.addBook("Toinen", to: engine)
            let known = FakeCatalogue.shared.know("Tuntematon sotilas", by: "Väinö Linna")
            _ = try await client.ask(.post, "/api/books/\(id)/find", json: ["query": "sotilas"])
            // A result is named by its id; one no search for this book gave isn't taken on a page's word.
            let unknown = try await client.ask(.post, "/api/books/\(id)/use-found", json: ["results": ["made-up"]])
            let elsewhere = try await client.ask(.post, "/api/books/\(other)/use-found", json: ["results": [known.id]])
            let odd = try await client.ask(.post, "/api/books/\(id)/use-found", json: ["results": [known.id], "take": ["Title": "made-up"]])
            #expect(unknown.status == .notFound && elsewhere.status == .notFound && odd.status == .notFound)
            #expect(try Self.book(id, in: engine).metadata.title == "Tuntematon")
        }
    }

    @Test func aBooksReviewIsSearchedUsedAndSetAside() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Sinuhe", to: engine)
            _ = FakeCatalogue.shared.know("Sinuhe egyptiläinen", by: "Mika Waltari", narrator: "Lasse Kuusela", year: 1945, marks: Self.marks)
            let search = try await client.ask(.post, "/api/books/\(id)/review/search", json: ["title": "Sinuhe egyptiläinen", "author": "Mika Waltari"])
            #expect(search.status == .ok && search.json["outcome"] as? String == "found", "\(search.words)")
            let review = try await client.ask(.get, "/api/books/\(id)/review")
            #expect(review.status == .ok)
            #expect((review.json["match"] as? [String: Any])?["title"] as? String == "Sinuhe egyptiläinen")
            let list = review.json["list"] as? [String: Any]
            #expect(list?["count"] as? Int == 4 && list?["length"] as? String == "same length")
            let options = (review.json["options"] as? [[String: Any]])?.compactMap { $0["id"] as? String }
            #expect(options?.contains("catalogue") == true && options?.contains("keep") == true)

            let nothing = try await client.ask(.post, "/api/books/\(id)/review/search", json: ["title": "Ei tällaista", "author": ""])
            #expect(nothing.json["outcome"] as? String == "nothing")
            FakeCatalogue.shared.unreachable = true
            let down = try await client.ask(.post, "/api/books/\(id)/review/search", json: ["title": "Sinuhe egyptiläinen", "author": "Mika Waltari"])
            #expect(down.json["outcome"] as? String == "unreachable")
            FakeCatalogue.shared.unreachable = false
            _ = try await client.ask(.post, "/api/books/\(id)/review/search", json: ["title": "Sinuhe egyptiläinen", "author": "Mika Waltari"])

            let odd = try await client.ask(.post, "/api/books/\(id)/review/use", json: ["title": "Sinuhe egyptiläinen", "author": "Mika Waltari", "chapters": "arvaa"])
            #expect(odd.status == .badRequest)
            let used = try await client.ask(.post, "/api/books/\(id)/review/use",
                                            json: ["title": "Sinuhe egyptiläinen", "author": "Mika Waltari", "chapters": "catalogue"])
            #expect(used.status == .ok, "\(used.words)")
            var book = try Self.book(id, in: engine)
            #expect(book.metadata.title == "Sinuhe egyptiläinen" && book.metadata.author == "Mika Waltari" && book.metadata.narratedBy == "Lasse Kuusela")
            #expect(book.chapters.map(\.name) == ["Alku", "Matka", "Perillä", "Loppu"] && book.prepared.reviewed == true)
            _ = try await client.ask(.post, "/api/undo")
            book = try Self.book(id, in: engine)
            #expect(book.metadata.title == "Sinuhe" && book.chapters.count == 2)

            let aside = try await client.ask(.post, "/api/books/\(id)/review/not-this-book")
            let after = try await client.ask(.get, "/api/books/\(id)/review")
            #expect(aside.status == .ok && after.json["match"] is NSNull)
        }
    }

    @Test func theBooksChaptersAreComparedWithTheCatalogues() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Kalevala", to: engine)
            let none = try await client.ask(.get, "/api/books/\(id)/compare-chapters")
            #expect(none.status == .conflict && !none.words.isEmpty, "nothing to compare with yet, said in words")
            _ = FakeCatalogue.shared.know("Kalevala", by: "Elias Lönnrot", marks: Self.marks)
            _ = try await client.ask(.post, "/api/books/\(id)/review/search", json: ["title": "Kalevala", "author": "Elias Lönnrot"])
            let compared = try await client.ask(.get, "/api/books/\(id)/compare-chapters")
            #expect(compared.status == .ok, "\(compared.words)")
            let lines = try #require(compared.json["lines"] as? [[String: Any]])
            // The book's two files start at 0 and 10 minutes; the list has chapters at 5 and 15 too.
            #expect(lines.count == 4 && lines.filter { $0["ours"] is NSNull }.count == 2)
            let missing = try #require(lines.firstIndex { $0["ours"] is NSNull })
            let theirs = try #require((lines[missing]["theirs"] as? [String: Any])?["index"] as? Int)
            let added = try await client.ask(.post, "/api/books/\(id)/compare-chapters/add", json: ["index": theirs])
            #expect(added.status == .ok, "\(added.words)")
            #expect(try Self.book(id, in: engine).chapters.map(\.name).contains("Matka"))
            let far = try await client.ask(.post, "/api/books/\(id)/compare-chapters/add", json: ["index": 40])
            #expect(far.status == .notFound)
        }
    }

    @Test func withNoRecogniserListeningIsNotOffered() async throws {
        try await ChapterListener.with(recogniser: nil) {
            try await TestServer.with { client, engine in
                let id = try await TestServer.addBook("Kuulematon", to: engine)
                let state = try await client.ask(.get, "/api/state")
                let finding = state.json["finding"] as? [String: Any]
                #expect(finding?["canListen"] as? Bool == false && (finding?["whyNot"] as? String)?.isEmpty == false)
                let asked = try await client.ask(.post, "/api/listen", json: ["books": [id.uuidString]])
                #expect(asked.status == .conflict && asked.words.contains("speech"))
                #expect(!engine.chapterHearing.isHearing(id))
            }
        }
    }

    @Test func headingsHeardAreReviewedAndBecomeChapters() async throws {
        // Every file "says" the same: a heading at its start and one five minutes in.
        let words = spoken("Chapter one. It began like this", from: 2) + spoken("Chapter two. It went on", from: 300)
        let fake = FakeRecogniser(words: words)
        try await ChapterListener.with(recogniser: fake) {
            try await TestServer.with { client, engine in
                let id = try await TestServer.addBook("Heard Book", to: engine)
                _ = try await client.ask(.post, "/api/books/\(id)/metadata", json: ["language": "en"])
                let state = try await client.ask(.get, "/api/state")
                #expect((state.json["finding"] as? [String: Any])?["canListen"] as? Bool == true)
                let asked = try await client.ask(.post, "/api/listen", json: ["books": [id.uuidString]])
                #expect(asked.status == .ok, "\(asked.words)")
                #expect(await FakePlatform.wait(seconds: 30) { engine.chapterHearing.toReview.contains(id) })
                let waiting = try await client.ask(.get, "/api/state")
                #expect(((waiting.json["finding"] as? [String: Any])?["review"] as? [String])?.contains(id.uuidString) == true)

                let heard = try await client.ask(.get, "/api/books/\(id)/headings")
                let headings = try #require(heard.json["headings"] as? [[String: Any]])
                #expect(headings.count >= 2 && headings.first?["title"] as? String == "Chapter 1")
                let review = try await client.ask(.get, "/api/books/\(id)/review")
                let found = try #require(review.json["found"] as? Int)
                #expect(found == headings.count && (review.json["options"] as? [[String: Any]])?.contains { $0["id"] as? String == "analysed" } == true)

                // One heading left out, one named by hand.
                let last = try #require(headings.last?["id"] as? String), firstID = try #require(headings.first?["id"] as? String)
                let edited = try await client.ask(.post, "/api/books/\(id)/headings", json: ["skipped": [last], "names": [firstID: "Prologi"]])
                #expect(edited.status == .ok, "\(edited.words)")
                let used = try await client.ask(.post, "/api/listen/use", json: ["books": [id.uuidString]])
                #expect(used.status == .ok && used.json["changed"] as? Int == 1, "\(used.words)")
                let book = try Self.book(id, in: engine)
                // One heading fewer than were found (and perhaps a part before the first one).
                #expect(book.chapters.map(\.name).contains("Prologi") && (found - 1...found).contains(book.chapters.count))
                #expect(!engine.chapterHearing.toReview.contains(id), "used: it doesn't wait for its review any more")
                let unknown = try await client.ask(.post, "/api/books/\(id)/headings", json: ["skipped": [UUID().uuidString]])
                #expect(unknown.status == .notFound)
            }
        }
    }

    /// The Queue lists the chapters as they are heard, before the book is done.
    @Test func chaptersHeardSoFarAreInTheState() async throws {
        let words = spoken("Chapter one. It began like this", from: 2) + spoken("Chapter two. It went on", from: 300)
        try await ChapterListener.with(recogniser: FakeRecogniser(words: words, takes: 3)) {
            try await TestServer.with { client, engine in
                let id = try await TestServer.addBook("Slowly Heard", to: engine)
                _ = try await client.ask(.post, "/api/books/\(id)/metadata", json: ["language": "en"])
                _ = try await client.ask(.post, "/api/listen", json: ["books": [id.uuidString]])
                var found: [[String: Any]] = []
                // From the same reply as the headings: the book may be done by the next one.
                var beingHeard = false
                let until = Date().addingTimeInterval(20)
                while found.isEmpty, engine.chapterHearing.isHearing(id), Date() < until {
                    let finding = (try await client.ask(.get, "/api/state")).json["finding"] as? [String: Any]
                    found = finding?["found"] as? [[String: Any]] ?? []
                    beingHeard = (finding?["hearing"] as? [[String: Any]])?.contains { $0["book"] as? String == id.uuidString && $0["now"] as? Bool == true } == true
                    try await Task.sleep(for: .milliseconds(50))
                }
                #expect(beingHeard, "shown while it is still being heard")
                #expect((found.first?["title"] as? String)?.hasPrefix("Chapter 1") == true && (found.first?["heard"] as? String)?.contains("began") == true, "\(found)")
                #expect(await FakePlatform.wait(seconds: 30) { !engine.chapterHearing.isHearing(id) })
                let after = (try await client.ask(.get, "/api/state")).json["finding"] as? [String: Any]
                #expect((after?["found"] as? [Any])?.isEmpty == true, "nothing is being heard any more")
            }
        }
    }

    /// Found on a Mac: the reader was heard right, and the catalogue has the book read by them, but
    /// a like-sounding reader of another book took their place.
    @Test func aNameTheCatalogueHasAsHeardIsKept() async throws {
        let words = spoken("Penguin Random House Audio Presents. The Lantern Road. by Ada Marsh. Read for you by Nina Laurila. Chapter one. In a cellar")
        try await ChapterListener.with(recogniser: FakeRecogniser(words: words)) {
            try await TestServer.with { client, engine in
                let other = FakeCatalogue.shared.know("Another Book", by: "Tom Archer", narrator: "Manna Lauri")
                engine.rememberNames(in: [other])
                _ = FakeCatalogue.shared.know("The Lantern Road", by: "Ada Marsh", narrator: "Nina Laurila")
                let id = try await TestServer.addBook("The Lantern Road", to: engine)
                _ = try await client.ask(.post, "/api/books/\(id)/metadata", json: ["language": "en"])
                _ = try await client.ask(.post, "/api/listen", json: ["books": [id.uuidString]])
                #expect(await FakePlatform.wait(seconds: 10) {
                    engine.data.books.first { $0.id == id }.flatMap(engine.detectedOpening)?.namesChecked == true
                })
                let opening = try #require(engine.detectedOpening(of: try Self.book(id, in: engine)))
                #expect(opening.narrators == ["Nina Laurila"] && opening.heardNarrators == nil, "got \(opening.narrators)")
            }
        }
    }

    /// The reader heard, when a like-sounding one reads another book, or another edition of this
    /// one; and when the catalogue writes nearly what was heard.
    @Test(arguments: [(String?.none, "Nina Laurila"), ("Manna Lauri", "Nina Laurila"), ("Nina Laurilla", "Nina Laurilla")])
    func theReaderHeardIsTakenUnlessTheBooksOwnIsNearlyThat(edition: String?, reader: String) async throws {
        let words = spoken("Penguin Random House Audio Presents. The Lantern Keeper. by Ada Marsh. Read for you by Nina Laurila. Chapter one. In a cellar")
        try await ChapterListener.with(recogniser: FakeRecogniser(words: words)) {
            try await TestServer.with { client, engine in
                engine.rememberNames(in: [FakeCatalogue.shared.know("Another Book", by: "Tom Archer", narrator: "Manna Lauri")])
                if let edition { _ = FakeCatalogue.shared.know("The Lantern Keeper", by: "Ada Marsh", narrator: edition) }
                let id = try await TestServer.addBook("The Lantern Keeper", to: engine)
                _ = try await client.ask(.post, "/api/books/\(id)/metadata", json: ["language": "en"])
                _ = try await client.ask(.post, "/api/listen", json: ["books": [id.uuidString]])
                #expect(await FakePlatform.wait(seconds: 10) {
                    engine.data.books.first { $0.id == id }.flatMap(engine.detectedOpening)?.namesChecked == true
                })
                let opening = try #require(engine.detectedOpening(of: try Self.book(id, in: engine)))
                #expect(opening.narrators == [reader] && opening.narratorsAsHeard == ["Nina Laurila"], "got \(opening.narrators)")
            }
        }
    }

    /// How many of a book's files Find Chapters has `recogniser` hear.
    private static func heard(by recogniser: FakeRecogniser, _ id: UUID, _ engine: LibraryEngine, _ client: any TestClientProtocol) async throws -> Int {
        try await ChapterListener.with(recogniser: recogniser) {
            let before = recogniser.asked.all.count
            let asked = try await client.ask(.post, "/api/listen", json: ["books": [id.uuidString]])
            #expect(asked.status == .ok, "\(asked.words)")
            #expect(await FakePlatform.wait(seconds: 10) { !engine.chapterHearing.isHearing(id) && engine.chapterHearing.toReview.contains(id) })
            return recogniser.asked.all.count - before
        }
    }

    /// Found on the server: a set was heard by a small model, a better one was chosen, and Find
    /// Chapters went on from 81%, with what the small one had made of the rest.
    @Test func anotherModelHearsTheBookFromItsStart() async throws {
        let words = spoken("Chapter one. It began like this", from: 2)
        let small = FakeRecogniser(words: words, hears: "fake-speech small"), large = FakeRecogniser(words: words, hears: "fake-speech large")
        try await ChapterListener.with(recogniser: small) {
            try await TestServer.with { client, engine in
                let id = try await TestServer.addBook("Twice Heard", to: engine)
                _ = try await client.ask(.post, "/api/books/\(id)/metadata", json: ["language": "en"])
                #expect(await FakePlatform.wait(seconds: 10) { !engine.chapterHearing.isHearing(id) })
                let files = try Self.book(id, in: engine).chapters.flatMap(\.files)
                _ = try await Self.heard(by: small, id, engine, client)
                #expect(try await Self.heard(by: small, id, engine, client) == 0, "the same model isn't asked twice")
                #expect(try await Self.heard(by: large, id, engine, client) >= files.count, "another hears every file")
                #expect(try await Self.heard(by: large, id, engine, client) == 0)
                #expect(try Self.book(id, in: engine).chapters.flatMap(\.files).allSatisfy { $0.heard?.by == "fake-speech large" })
            }
        }
    }

    /// What an earlier version heard doesn't say by what. A book heard whole is shown as it is; one
    /// heard only in part is heard from its start.
    @Test func aBookHalfHeardByAnUnknownModelIsHeardFromItsStart() async throws {
        let one = FakeRecogniser(words: spoken("Chapter one. It began like this", from: 2))
        try await ChapterListener.with(recogniser: one) {
            try await TestServer.with { client, engine in
                let id = try await TestServer.addBook("Half Heard", to: engine)
                _ = try await client.ask(.post, "/api/books/\(id)/metadata", json: ["language": "en"])
                #expect(await FakePlatform.wait(seconds: 10) { !engine.chapterHearing.isHearing(id) })
                _ = try await Self.heard(by: one, id, engine, client)
                let i = try #require(engine.data.books.firstIndex { $0.id == id })
                for c in engine.data.books[i].chapters.indices { engine.data.books[i].chapters[c].files[0].heard?.by = nil }
                #expect(try await Self.heard(by: one, id, engine, client) == 0, "heard whole: shown at once")
                let last = engine.data.books[i].chapters.count - 1
                engine.data.books[i].chapters[last].files[0].heard = nil
                #expect(try await Self.heard(by: one, id, engine, client) >= last + 1)
            }
        }
    }

    @Test func aBookBeingHeardIsStopped() async throws {
        let words = spoken("Chapter one. It began like this", from: 2)
        // Slow enough that the stop arrives while the book is being heard, not after.
        try await ChapterListener.with(recogniser: FakeRecogniser(words: words, takes: 30)) {
            try await TestServer.with { client, engine in
                let id = try await TestServer.addBook("Stopped Book", to: engine)
                _ = try await client.ask(.post, "/api/books/\(id)/metadata", json: ["language": "en"])
                _ = try await client.ask(.post, "/api/listen", json: ["books": [id.uuidString]])
                let stopped = try await client.ask(.post, "/api/listen/stop", json: ["books": [id.uuidString]])
                #expect(stopped.status == .ok, "\(stopped.words)")
                // The file being heard is given up at once; its task takes a moment to end.
                #expect(await FakePlatform.wait(seconds: 10) { !engine.chapterHearing.isHearing(id) })
                #expect(!engine.chapterHearing.toReview.contains(id) && engine.chapterHearing.waitingBooks.isEmpty)
                let none = try await client.ask(.post, "/api/listen", json: ["books": [UUID().uuidString]])
                #expect(none.status == .notFound)
            }
        }
    }

    @Test func theLibraryCheckFindsWhatIsWrongAndPutsItRight() async throws {
        try await TestServer.with { client, engine in
            let id = try await TestServer.addBook("Tarkastettava", to: engine)
            let clean = try await client.ask(.post, "/api/library/check")
            #expect(clean.status == .ok && (clean.json["findings"] as? [Any])?.isEmpty == true, "\(clean.words) \(clean.json)")

            // A file a book lists goes missing; a file no book uses turns up.
            let book = try Self.book(id, in: engine)
            let lost = LibraryEngine.audioURL(book.chapters[1].files[0].storedName, in: engine.importedFolder)
            try FileManager.default.removeItem(at: lost)
            let stray = engine.importedFolder.appendingPathComponent("jäänne.mp3")
            try Data("left behind".utf8).write(to: stray)
            let checked = try await client.ask(.post, "/api/library/check")
            let findings = try #require(checked.json["findings"] as? [[String: Any]])
            let missing = try #require(findings.first { $0["kind"] as? String == "missingFiles" })
            #expect(missing["books"] as? [String] == [id.uuidString] && missing["paths"] as? [String] == [lost.path])
            #expect((missing["kindTitle"] as? String) == "Missing Files" && (missing["explanation"] as? String)?.isEmpty == false)
            let leftovers = try #require(findings.first { $0["kind"] as? String == "leftovers" })
            #expect((leftovers["paths"] as? [String])?.contains(stray.path) == true)

            // Only what is inside the library is thrown away, whatever a page names.
            let outside = FileManager.default.temporaryDirectory.appendingPathComponent("outside-\(UUID().uuidString).txt")
            try Data("not the library's".utf8).write(to: outside)
            defer { try? FileManager.default.removeItem(at: outside) }
            let trashed = try await client.ask(.post, "/api/library/check/trash", json: ["paths": [stray.path, outside.path]])
            #expect(trashed.status == .ok, "\(trashed.words)")
            #expect((trashed.json["failed"] as? [String]) == [outside.lastPathComponent])
            #expect(!FileManager.default.fileExists(atPath: stray.path) && FileManager.default.fileExists(atPath: outside.path))

            let removed = try await client.ask(.post, "/api/library/check/remove-missing", json: ["book": id.uuidString, "paths": [lost.path]])
            #expect(removed.status == .ok, "\(removed.words)")
            #expect(try Self.book(id, in: engine).chapters.count == 1)
            let again = try await client.ask(.post, "/api/library/check")
            #expect((again.json["findings"] as? [[String: Any]])?.contains { ["missingFiles", "leftovers"].contains($0["kind"] as? String ?? "") } == false)
            _ = try await client.ask(.post, "/api/undo")
            #expect(try Self.book(id, in: engine).chapters.count == 2)
        }
    }

    @Test func missingFilesAreCopiedBackFromASource() async throws {
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("find-source-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: source.appendingPathComponent("varmuuskopio"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: source) }
        try await TestServer.withServer(sources: [source]) { client, server in
            let engine = server.engine
            let id = try await TestServer.addBook("Palautettava", to: engine)
            let book = try Self.book(id, in: engine)
            let lost = LibraryEngine.audioURL(book.chapters[0].files[0].storedName, in: engine.importedFolder)
            try FileManager.default.copyItem(at: lost, to: source.appendingPathComponent("varmuuskopio/\(lost.lastPathComponent)"))
            try FileManager.default.removeItem(at: lost)
            let located = try await client.ask(.post, "/api/library/check/locate", json: ["paths": [lost.path], "source": 0, "path": "varmuuskopio"])
            #expect(located.status == .ok && located.json["restored"] as? Int == 1, "\(located.words) \(located.json)")
            #expect(FileManager.default.fileExists(atPath: lost.path))
            let out = try await client.ask(.post, "/api/library/check/locate", json: ["paths": [lost.path], "source": 0, "path": "../.."])
            #expect(out.status == .forbidden)
        }
    }
}
#endif
