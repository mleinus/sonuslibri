import AVFoundation
import AppKit
import Foundation
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import AudiobookCore
import AudiobookEngine
import PlatformMac
import CDPlugins
import CataloguePlugins
import MacPlugins
import FinnishPlugins
import ServerClient
import ServerPlugins

/// `--self-test`: checks the app's rules (presets, part limits, part
/// splitting, chapter renaming) and makes real audiobooks, both re-encoded and passed
/// through, then exits with 0 when everything holds. Used by `make test`.
enum SelfTest {
    private static var failures = 0

    private static func expect(_ ok: Bool, _ what: String) {
        print(ok ? "ok   \(what)" : "FAIL \(what)")
        if !ok { failures += 1 }
    }

    /// Several books in the library: telling them apart when added, old projects, moving
    /// chapters between books, separating and removing.
    /// The settings store Core and the plugins read is the Mac's preferences, under the same
    /// keys as before there was a store.
    static func checkSettingsStore() {
        let key = "selfTest.store", defaults = UserDefaults.standard
        defaults.set("x", forKey: key)
        defer { defaults.removeObject(forKey: key) }
        expect(Platform.settings.string(forKey: key) == "x", "settings: the store reads what the Mac's preferences hold")
        expect(Platform.settings.bool(forKey: "selfTest.unset") == false && Platform.settings.object(forKey: "selfTest.unset") == nil,
               "settings: a key never set reads as off, and as nothing")
        Platform.settings.set(["a", "b"], forKey: key)
        expect(defaults.stringArray(forKey: key) == ["a", "b"], "settings: what the store is given reaches the Mac's preferences")
        Platform.settings.set(nil, forKey: key)
        expect(defaults.object(forKey: key) == nil, "settings: nothing given removes the key")
    }

    static func checkBooks() {
        func file(_ name: String) -> AudioFile {
            AudioFile(name: name, storedName: name, duration: 60, formatID: 0, formatDescriptionCount: 1,
                      bitRate: 64_000, channels: 2, sampleRate: 44_100, originalPath: "/x/" + name)
        }
        func added(_ name: String, source: String?, album: String?) -> AddedFile {
            AddedFile(source: source, chapters: [Chapter(name: name, files: [file(name)])], cover: nil, tags: BookTags(album: album))
        }
        expect(BookGrouping.source(of: "/d/Books/Dune/CD 2/01.mp3", droppedFolder: "/d/Books") == "/d/Books/Dune"
               && BookGrouping.source(of: "/d/Books/Emma/01.mp3", droppedFolder: "/d/Books") == "/d/Books/Emma"
               && BookGrouping.source(of: "/d/Dune/01.mp3", droppedFolder: "/d/Dune") == "/d/Dune",
               "each folder of audio in a dropped folder is a book, and disc folders stay with their book")
        let grouped = BookGrouping.group([
            added("a1", source: "/d/Dune", album: "Dune"), added("a2", source: "/d/Dune", album: "Dune (Disc 2)"),
            added("b1", source: "/d/Emma", album: nil),
            added("c1", source: "/d/Dune CD2", album: "dune"),
            added("x1", source: nil, album: "Persuasion"), added("x2", source: nil, album: nil), added("y1", source: nil, album: "Ivanhoe")])
        expect(grouped.map(\.name) == ["Dune", "Emma", nil, nil] && grouped.map { $0.chapters.map(\.name) }
               == [["a1", "a2", "c1"], ["b1"], ["x1", "x2"], ["y1"]],
               "added files split into books by folder and album tag, keeping a folder together (got \(grouped.map { $0.chapters.map(\.name) }))")
        expect(BookGrouping.group([added("1", source: nil, album: nil), added("2", source: nil, album: nil)]).count == 1,
               "loose files without album tags stay one book")
        checkDiscSets(file: file)

        var p = LibraryData(metadata: Metadata(title: "One"), chapters: [Chapter(name: "1a", files: [file("1a")]), Chapter(name: "1b", files: [file("1b")])])
        p.books.append(Book(metadata: Metadata(title: "Two"), chapters: [Chapter(name: "2a", files: [file("2a")])]))
        p.currentBook = 1
        expect(p.chapters.map(\.name) == ["2a"] && p.metadata.title == "Two" && p.books[0].metadata.title == "One",
               "details and chapters are the selected book's")

        var moved = p
        let one = moved.books[0].id, two = moved.books[1].id
        moved.moveChapters([moved.books[0].chapters[1].id], toBook: two, at: 0)
        expect(moved.books.map { $0.chapters.map(\.name) } == [["1a"], ["1b", "2a"]] && moved.book.id == two,
               "a chapter dragged onto another book moves into it")
        moved.moveChapters(Set(moved.books[1].chapters.map(\.id)), toBook: one, at: nil)
        expect(moved.books.count == 1 && moved.chapters.map(\.name) == ["1a", "1b", "2a"],
               "moving every chapter out of a book merges it into the other")

        var split = p
        split.currentBook = 0
        let newID = split.separate([split.books[0].chapters[1].id])
        expect(newID != nil && split.books.map { $0.chapters.map(\.name) } == [["1a"], ["1b"], ["2a"]] && split.book.id == newID,
               "selected chapters can become a book of their own, right after their book")

        var removed = p
        removed.remove([removed.books[1].id])
        expect(removed.books.map(\.metadata.title) == ["One"] && removed.current == 0, "removing a book's row removes the book")
        var emptied = p
        emptied.remove(Set(emptied.books[1].chapters.map(\.id)))
        expect(emptied.books.count == 2 && emptied.books[1].chapters.isEmpty, "removing a book's chapters keeps its details")

    }

    /// CD lookups: disc IDs, the disc's own table, the services' answers, and quality presets.
    static func checkDiscs() {
        expect(CDLibrary.mayHoldAudioCD(type: "cddafs", isLocal: true) && CDLibrary.mayHoldAudioCD(type: "apfs", isLocal: true),
               "a disc and any volume of this Mac are looked into for audio tracks")
        expect(!CDLibrary.mayHoldAudioCD(type: "smbfs", isLocal: false) && !CDLibrary.mayHoldAudioCD(type: "nfs", isLocal: nil),
               "a network share is never listed while looking for CDs: one that has stopped answering would hold the app up")
        let sample = DiscTOC(firstTrack: 1, offsets: [150, 15363, 32314, 46592, 63414, 80489], leadout: 95462)
        expect(sample.musicBrainzID == "49HHV7Eb8UKF3aQiNmu1GR8vKTY-" && sample.cddbID == "3404f606",
               "disc IDs match MusicBrainz's documented example and the CDDB formula (got \(sample.musicBrainzID), \(sample.cddbID))")
        let plist: [String: Any] = ["Sessions": [["Session Number": 1, "First Track": 1, "Last Track": 3, "Leadout Block": 30000,
                                                  "Track Array": [["Point": 1, "Start Block": 0, "Data": false],
                                                                  ["Point": 2, "Start Block": 10000, "Data": false],
                                                                  ["Point": 3, "Start Block": 20000, "Data": false]]],
                                                 ["Session Number": 2, "Leadout Block": 90000,
                                                  "Track Array": [["Point": 4, "Start Block": 41400, "Data": true]]]]]
        let read = (try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)).flatMap(DiscTOC.parse)
        expect(read == DiscTOC(firstTrack: 1, offsets: [150, 10150, 20150], leadout: 30150, dataTrack: 41550, discLeadout: 90150),
               "the CD's own table gives the first session's audio tracks, counted from the lead-in, and an enhanced CD's data track")
        // Ladyhawke, Ladyhawke: an enhanced CD, with the IDs whipper's tests give for it (#5).
        let enhanced = DiscTOC(firstTrack: 1, offsets: [150, 15687, 31841, 51016, 66616, 81352, 99559, 116070, 133243, 149997, 161710, 177832],
                               leadout: 195856, dataTrack: 207256, discLeadout: 210535)
        let enhancedIDs = AccurateRip.ids(enhanced)
        expect(enhanced.cddbID == "c60af50d" && enhanced.musicBrainzID == "KnpGsLhvH.lPrNc1PBL21lb9Bg4-"
               && String(format: "%08x-%08x", enhancedIDs.id1, enhancedIDs.id2) == "0013bd5a-00b8d489",
               "an enhanced CD gets the disc IDs CDDB, MusicBrainz and AccurateRip know it by (got \(enhanced.cddbID), \(enhanced.musicBrainzID), \(String(format: "%08x-%08x", enhancedIDs.id1, enhancedIDs.id2)))")
        expect(DiscTOC.fromDurations([2, 4]) == DiscTOC(firstTrack: 1, offsets: [150, 300], leadout: 600),
               "without the table, track lengths give the offsets")
        // A real disc's table as macOS writes it (an audiobook's CD 1): blocks already count
        // the lead-in. freedb knows the disc by these IDs.
        let realDisc = [150, 22012, 42861, 67174, 88925, 110421, 131876, 151326, 171062, 185846, 204940,
                        221919, 236843, 253170, 273221, 293311, 311552, 327633]
        let realPlist: [String: Any] = ["Sessions": [["Session Number": 1, "First Track": 1, "Last Track": 18, "Leadout Block": 344694,
                                                      "Track Array": realDisc.enumerated().map { ["Point": $0.offset + 1, "Start Block": $0.element, "Data": false] }]]]
        let real = (try? PropertyListSerialization.data(fromPropertyList: realPlist, format: .xml, options: 0)).flatMap(DiscTOC.parse)
        expect(real?.offsets == realDisc && real?.leadout == 344694 && real?.cddbID == "1711f112"
               && real?.musicBrainzID == "agV1HHkB9pYUROPSNolgW6JBAM0-",
               "a real disc's table gives the offsets its track lengths give, and the disc IDs the services know (got \(real?.cddbID ?? "-"))")
        let json: [String: Any] = ["releases": [[
            "title": "The Long Book", "date": "2011-05-02", "text-representation": ["language": "fin", "script": "Latn"],
            "artist-credit": [["name": "Jane Doe", "joinphrase": " & "], ["name": "John Roe", "joinphrase": ""]],
            "media": [["position": 1, "track-count": 2, "discs": [["id": "other"]], "tracks": [["title": "A"], ["title": "B"]]],
                      ["position": 2, "track-count": 2, "discs": [["id": "mine"]], "tracks": [["title": "C"], ["title": "D"]]]]]]]
        let mb = DiscLookup.parseMusicBrainz(json, discID: "mine", trackCount: 2, service: "MusicBrainz")
        expect(mb.count == 1 && mb[0].tracks == ["C", "D"] && mb[0].discNumber == 2 && mb[0].discCount == 2
               && mb[0].artist == "Jane Doe & John Roe" && mb[0].year == 2011 && mb[0].language == "fi",
               "a MusicBrainz answer gives the right disc of a set, its track names, the author, year and language")
        let multi = try? DiscLookup.parseCDDBQuery("211 Found inexact matches\nmisc 0a0b0c03 Doe / Book (Disc 1)\nrock 0a0b0c04 Roe / Other\n.\n")
        let none = try? DiscLookup.parseCDDBQuery("202 No match found\n")
        var refused = false
        do { _ = try DiscLookup.parseCDDBQuery("210 Found\ndata 4a05f26 500 Unknown application / developer email\n.\n") } catch { refused = true }
        expect(multi?.map(\.discID) == ["0a0b0c03", "0a0b0c04"] && none?.isEmpty == true && refused,
               "CDDB answers list their matches, and a server wanting an email in its greeting says so")
        let xmcd = DiscLookup.parseXMCD("210 misc 0a0b0c03\n# xmcd\nDTITLE=Jane Doe / The Long \nDTITLE=Book (Disc 1 of 3)\nDYEAR=2004\nTTITLE0=Part One\nTTITLE1=Part Two\n.\n", service: "gnudb")
        expect(xmcd?.artist == "Jane Doe" && xmcd?.album == "The Long Book (Disc 1 of 3)" && xmcd?.bookTitle == "The Long Book"
               && xmcd?.discNumber == 1 && xmcd?.discCount == 3 && xmcd?.tracks == ["Part One", "Part Two"] && xmcd?.year == 2004,
               "a CDDB record gives the author, the book title without its disc number, the disc number and track names")
        expect(DiscLookup.hello("me@example.com").hasPrefix("me+example.com+SonusLibriForMac+v")
               && DiscLookup.hello("").hasPrefix("sonuslibri+localhost+SonusLibriForMac+v")
               && DiscLookup.clientVersion.split(separator: ".").count == 3,
               "the CDDB greeting carries the email given in Settings (or a generic one) and the app's full name and version")
        expect(DiscMatch.stripDisc("Saga, CD 3") == "Saga" && DiscMatch.stripDisc("Disc 1") == "Disc 1",
               "disc markers are taken off album names")
        let gnudb = DiscLookup.parseXMCD("210 misc 8a0b7c09\nDTITLE=Aarni Vuorela / Myrskylyhty Levy 3\nTTITLE0=Raita 1", service: "GnuDB")
        expect(DiscMatch.stripDisc("Myrskylyhty (Skiva 2 av 9)") == "Myrskylyhty" && DiscMatch.stripDisc("Dune CD-03") == "Dune"
               && DiscMatch.discNumber(in: "Myrskylyhty Levy 3")?.number == 3 && DiscMatch.discNumber(in: "Saga (Disc 2 of 9)")?.count == 9
               && gnudb?.discNumber == 3 && gnudb?.bookTitle == "Myrskylyhty" && DiscMatch.stripDisc("Pulp, Disco 2000") == "Pulp, Disco 2000"
               && DiscMatch.stripDisc("Myrskylyhty CD02.") == "Myrskylyhty" && DiscMatch.discNumber(in: "Myrskylyhty CD02.")?.number == 2,
               "album titles lose disc markers in every language folders know (Levy, Skiva, CD-03), also from CDDB")
        var stereo = AudioSettings()
        stereo.applyPreset(.stereo)
        var small = AudioSettings()
        small.applyPreset(.stereoSmall)
        expect(stereo.channels == 2 && stereo.encoder == .aac && small.channels == 2 && small.encoder == .heAAC
               && QualityPreset.menuOrder.filter { $0.isStereo && $0 != .music }.count == 3 && QualityPreset.menuOrder.filter(\.isMono).count == 3
               && QualityPreset.music.settings?.channels == 2 && QualityPreset.music.settings?.dataRate == 256_000,
               "stereo and mono each have a full, a smaller and a long-book choice, and music CDs their own")
        expect(AudioSettings().matchingDisc(stereo: true).channels == 2 && AudioSettings().matchingDisc(stereo: false).channels == 1,
               "Match the Disc imports a stereo disc in stereo and a mono one in mono")
        var monoInStereo = file("m", 10)
        monoInStereo.channels = 2
        monoInStereo.monoContent = true
        var source = AudioSettings()
        source.applyPreset(.source)
        expect(source.resolved(for: [monoInStereo]).channels == 1 && AudioFile.channelSummary([monoInStereo]) == "Mono",
               "Same as Source makes a book mono when its stereo files carry the same sound in both channels")
        var spaces = Book()
        spaces.metadata.title = "   "
        var tracks = Book()
        tracks.chapters = [Chapter(name: "Track 1", files: [file("1", 60)]), Chapter(name: "Track 2", files: [file("2", 60)])]
        tracks.chapters[0].files[0].disc = 1
        expect(spaces.isBlank && !spaces.isListed && !tracks.isBlank && tracks.isListed,
               "a book whose title is only spaces is blank, and isn't listed anywhere")
        let ripped = tracks.chapterState()
        expect(ripped == .notFound(tracks: 2, fromCD: true) && ripped.action == .find
               && tracks.chapterState(hearing: .now) == .listening && tracks.chapterState(hearing: .toReview).action == .review
               && Book().chapterState() == .noAudio && Book().chapterState().action == nil
               && tracks.issues(chapterState: ripped) == [.title, .author, .cover, .chapters],
               "a book's chapter state, its next step and what it lacks come from the book and what listening is doing")
        var named = tracks
        named.recordSources([.chapters: ChapterState.listeningSource])
        expect(named.chapterState() == .found(count: 2, source: ChapterState.listeningSource) && named.chapterState().action == .edit,
               "chapters named by listening count as found, and their next step is Edit")
    }

    /// Book languages: codes and names from tags and catalogues.
    static func checkLanguages() {
        let given = ["fi", "fin", "ger", "deu", "es-MX", "English", "suomi", "español", "und", "", "Klingonish"]
        let codes = given.map { BookLanguage.code(from: $0) ?? "-" }
        expect(codes == ["fi", "fi", "de", "de", "es", "en", "fi", "es", "-", "-", "-"],
               "languages are understood from two- and three-letter codes and from names (got \(codes))")
        expect(BookLanguage.trackCode("fi") == "fin" && BookLanguage.trackCode("es") == "spa",
               "the audio track gets the three-letter language code")
        expect(BookLanguage.all.contains("fi") && BookLanguage.all.count > 100, "the language menu lists every language")
        let menu = BookLanguage.menu(current: "la")
        let commonCount = BookLanguage.common.count
        expect(Array(menu.prefix(2)) == [.notSet, .line] && Array(menu[2..<(2 + commonCount)]) == BookLanguage.common.map { .language($0) },
               "the language menu starts with Not Set, a line and the common languages")
        expect(menu[2 + commonCount] == .language("la") && menu[3 + commonCount] == .line,
               "a book's uncommon language is listed with the common ones, before the line")
        expect(menu.filter { $0 == .language("fi") }.count == 1 && menu.count > 100,
               "the language menu lists every language once")
        expect(BookLanguage.menu(current: "fi").count == menu.count - 1 && BookLanguage.menu(current: nil).count == menu.count - 1,
               "only a book's uncommon language adds a line to the language menu")
        var chosenLanguage: String? = "la"
        let popUp = LanguagePopUp.Coordinator(LanguagePopUp(selection: Binding(get: { chosenLanguage }, set: { chosenLanguage = $0 })))
        let languageButton = NSPopUpButton(frame: .zero, pullsDown: false)
        popUp.attach(to: languageButton)
        expect(languageButton.numberOfItems == 1 && languageButton.titleOfSelectedItem == BookLanguage.label("la"),
               "the language menu holds only the book's language until it is opened")
        if let languages = languageButton.menu {
            popUp.menuNeedsUpdate(languages)
            expect(languageButton.numberOfItems == menu.count && languageButton.selectedItem?.representedObject as? String == "la",
                   "opened, the language menu lists every language with the book's own chosen (\(languageButton.numberOfItems) items)")
            languageButton.selectItem(at: languages.items.firstIndex { $0.representedObject as? String == "fi" } ?? 0)
            popUp.chosen(languageButton)
            expect(chosenLanguage == "fi", "choosing a language in the menu sets the book's language")
            popUp.show(languageButton.selectedItem?.representedObject as? String, in: languageButton)
            expect(languageButton.numberOfItems == 1 && languageButton.titleOfSelectedItem == BookLanguage.label("fi"),
                   "closed again, the language menu holds only the chosen language")
            popUp.menuNeedsUpdate(languages)
            languageButton.selectItem(at: 0)
            popUp.chosen(languageButton)
            expect(chosenLanguage == nil, "Not Set in the language menu clears the book's language")
        }
        var tagged = Metadata()
        tagged.fillEmpty(from: BookTags(album: "T", language: "sv"))
        var kept = Metadata()
        kept.language = "fi"
        kept.fillEmpty(from: BookTags(album: "T", language: "sv"))
        expect(tagged.language == "sv" && kept.language == "fi", "a file's language tag fills the language only when it isn't set")
    }

    /// Ripping CDs: disc folders, track names, disc order, the rip folder and lossless rips.
    static func checkCDRips() {
        expect(CDRip.discFolder(3, of: nil) == "CD 3" && CDRip.discFolder(3, of: 30) == "CD 03" && CDRip.discFolder(12, of: nil) == "CD 12",
               "disc folders are numbered so they sort in order (CD 03 in a set of 30)")
        expect(CDRip.trackName("Audio Track", track: 4, disc: 1, discs: nil) == "Track 4"
               && CDRip.trackName("Audio Track", track: 4, disc: 2, discs: 30) == "Disc 2, Track 4"
               && CDRip.trackName("Chapter One", track: 1, disc: 2, discs: 30) == "Chapter One",
               "tracks without names are numbered, with the disc in a set; real names stay")
        func chapter(_ disc: Int?) -> Chapter {
            var f = file("d", 60)
            f.disc = disc
            return Chapter(name: "c", files: [f])
        }
        let book = [chapter(1), chapter(1), chapter(3), chapter(3)]
        expect(CDRip.insertionIndex(disc: 2, in: book) == 2 && CDRip.insertionIndex(disc: 4, in: book) == 4
               && CDRip.insertionIndex(disc: 1, in: [chapter(nil)]) == 1,
               "a disc imported out of order goes between the discs before and after it")
        let imported = URL(fileURLWithPath: "/Library/.sonuslibri/Audio")
        expect(LibraryDocument.audioURL("Book/CD 1/01 Track 1.m4a", in: imported).path == "/Library/.sonuslibri/Audio/Book/CD 1/01 Track 1.m4a"
               && LibraryDocument.audioURL("/Library/A/B/CD 1/01.m4a", in: imported).path == "/Library/A/B/CD 1/01.m4a",
               "files in a book's folder are found by their full path, files waiting to be written in the staging folder")
        expect(CDRip.discData(3, of: 30) == Data([0, 0, 0, 3, 0, 30]), "the disc number tag says disc 3 of 30")
        let ripTags = CDRip.tags(track: "Part 1", number: 2, of: 300, title: "Myrskylyhty", author: "Aarni Vuorela", disc: 3, discs: 30, language: nil)
        expect(ripTags.first { $0.key == .atom(TagAtom.trackNumber) }?.value == .bytes(Data([0, 0, 0, 2, 1, 44, 0, 0])),
               "a ripped track's number tag says track 2 of 300")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: folder.appendingPathComponent("Myrskylyhty.m4b").path, contents: Data())
        expect(Library.unique(in: folder, preferred: "Myrskylyhty.m4b").lastPathComponent == "Myrskylyhty 2.m4b"
               && Library.unique(in: folder, preferred: "Vol. 1.m4b").lastPathComponent == "Vol. 1.m4b"
               && Library.authorFolder("  ") == "Unknown Author" && Library.authorFolder("AC/DC") == "AC-DC",
               "a taken file name gets a number; a book without an author goes in Unknown Author")
        try? FileManager.default.removeItem(at: folder)
        expect(CDRip.setTrackName("Track 3", disc: 1) == "Disc 1, Track 3" && CDRip.setTrackName("Track 12", disc: 1) == "Disc 1, Track 12"
               && CDRip.setTrackName("Disc 1, Track 3", disc: 1) == nil && CDRip.setTrackName("Chapter One", disc: 1) == nil
               && CDRip.setTrackName("Track", disc: 1) == nil,
               "a lone first disc's numbered tracks are renamed once the book becomes a set; real names stay")
        var started = Book()
        started.chapters = [chapter(1)]
        var complete = started
        complete.discCount = 1
        var counted = started
        counted.discCount = 5
        expect(started.awaitsMoreDiscs && counted.awaitsMoreDiscs && !complete.awaitsMoreDiscs && !Book().awaitsMoreDiscs,
               "a book waits for more discs until its count is reached (or forever when no count was given)")
        // Discs in any order: 2 and 5 of 6 in, so 1, 3, 4 and 6 are still to go, 1 first.
        var scattered = Book()
        scattered.chapters = [chapter(2), chapter(2), chapter(5)]
        scattered.discCount = 6
        var unsized = scattered
        unsized.discCount = nil
        expect(scattered.missingDiscs == [1, 3, 4, 6] && scattered.nextDisc == 1 && scattered.awaitsMoreDiscs
               && unsized.missingDiscs.isEmpty && unsized.nextDisc == 6,
               "discs can come in any order: the missing ones are known, the lowest is expected next")
        expect(CDRip.discList([1, 3, 4, 5, 6, 9, 11, 12]) == "1, 3–6, 9, 11, 12" && CDRip.discList([2]) == "2",
               "discs still to go are listed with runs shortened")
        expect(scattered.discsRippedText == "2 of 6 discs ripped; still to go: 1, 3, 4, 6" && unsized.discsRippedText == nil
               && CDRip.discName(3, of: 12) == "Disc 3 of 12" && CDRip.discName(3, of: nil) == "Disc 3",
               "a set's discs are named and counted the same way everywhere")
        let blank = AudioCD(url: URL(fileURLWithPath: "/Volumes/Audio CD 1"), name: "Audio CD 1", tracks: [])
        let named = AudioCD(url: URL(fileURLWithPath: "/Volumes/Myrskylyhty CD03"), name: "Myrskylyhty CD03", tracks: [])
        expect(blank.ownName == nil && blank.shownName == "Audio CD" && named.ownName == "Myrskylyhty CD03" && named.shownName == "Myrskylyhty CD03",
               "a disc macOS calls “Audio CD” has no name of its own, and shows as “Audio CD”")
        expect(Format.counted(1, "chapter") == "1 chapter" && Format.counted(0, "file") == "0 files"
               && Format.playTime(minutes: 773) == "12 h 53 min" && Format.playTime(minutes: 480) == "8 h"
               && Format.playTime(seconds: 2700) == "45 min" && Book().displayAuthor == Book.unknownAuthor,
               "counts, lengths and a missing author read the same everywhere")
        expect(DiscMatch.titleKey("Myrskylyhty CD03") == DiscMatch.titleKey("Myrskylyhty") && DiscMatch.discNumber(in: "Myrskylyhty CD03")?.number == 3,
               "a disc's title with its disc marker matches its book, and tells which disc it is")
        // Two discs without CD-Text: both mount as "Audio CD", only their tables tell them apart.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("toc-\(UUID().uuidString)")
        func table(_ blocks: [Int], leadout: Int) -> DiscTOC? {
            let plist: [String: Any] = ["Sessions": [["Session Number": 1, "Leadout Block": leadout,
                                                      "Track Array": blocks.enumerated().map { ["Point": $0.offset + 1, "Start Block": $0.element, "Data": false] }]]]
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                .write(to: dir.appendingPathComponent(".TOC.plist"))
            return DiscTOC.table(of: dir)
        }
        let first = table([0, 20000, 41000], leadout: 60000), second = table([0, 18000, 39500], leadout: 61234)
        try? FileManager.default.removeItem(at: dir)
        expect(first != nil && second != nil && first?.key != second?.key && DiscTOC.table(of: dir) == nil,
               "each disc's own table is read straight away and gives each disc of a set its own key")
        var lossless = file("l", 60)
        lossless.formatID = kAudioFormatAppleLossless
        lossless.bitRate = 800_000
        lossless.channels = 2
        var source = AudioSettings()
        source.applyPreset(.source)
        var full = AudioSettings()
        full.applyPreset(.stereo)
        expect(source.resolved(for: [lossless]).dataRate == full.dataRate,
               "a book from Apple Lossless rips is made at the Stereo choice's rate with Same as Source")
        let ripped = [file("cd1-01", 300), file("cd1-02", 300)]
        let set = AudioSettings.matching(ripped)
        expect(set?.encoder == .aac && set?.channels == 1 && set?.sampleRate == 32_000 && set?.dataRate == 64_000
               && AudioSettings.matching([ripped[0], lossless]) == nil,
               "a disc added to a set is made in the format of the set's other discs")
    }

    /// Ripping a set in any order: a disc counts as ripped only while its files are there, disc
    /// information may name the book a little differently, music rips aren't tagged as
    /// audiobooks, the play controls' format line, and who the drive watcher's page answers.
    static func checkRippingASet() {
        var kept = file("kept", 60)
        kept.disc = 2
        kept.discKey = "toc-2"
        var deleted = file("deleted", 60)
        deleted.disc = 3
        deleted.discKey = "toc-3"
        var book = Book(metadata: Metadata(title: "Myrskylyhty", author: "Aarni Vuorela"),
                        chapters: [Chapter(name: "Two", files: [kept]), Chapter(name: "Three", files: [deleted])])
        book.discCount = 5
        let onDisk: (AudioFile) -> Bool = { $0.name == "kept" }
        expect(CDImportSession.holder(of: "toc-2", in: [book], exists: onDisk)?.disc == 2
               && CDImportSession.holder(of: "toc-3", in: [book], exists: onDisk) == nil
               && CDImportSession.has(disc: 2, in: book, exists: onDisk)
               && !CDImportSession.has(disc: 3, in: book, exists: onDisk) && !CDImportSession.has(disc: 1, in: book, exists: onDisk),
               "a disc counts as ripped only while its files are there: one whose files were deleted can be ripped again")
        let fuller = DiscMatch(service: "t", album: "Myrskylyhty: romaani CD 3", artist: "Vuorela, Aarni", discNumber: 3, discCount: 5, tracks: [])
        let renamed = DiscMatch(service: "t", album: "Kolme kirjaa", artist: "Aarni Vuorela", discNumber: 3, discCount: 5, tracks: [])
        let other = DiscMatch(service: "t", album: "Kolme kirjaa", artist: "Sanni Ollila", discNumber: 3, discCount: 5, tracks: [])
        let longer = DiscMatch(service: "t", album: "Kolme kirjaa", artist: "Aarni Vuorela", discNumber: 3, discCount: 9, tracks: [])
        expect(CDImportSession.sameBook(fuller, book) && CDImportSession.sameBook(renamed, book)
               && !CDImportSession.sameBook(other, book) && !CDImportSession.sameBook(longer, book),
               "a disc whose information gives a fuller title, or the same author and number of discs, belongs to the book")
        let audiobook = CDRip.tags(track: "One", number: 1, of: 2, title: "T", author: "A", disc: 1, discs: 2, language: nil)
        let music = CDRip.tags(track: "One", number: 1, of: 2, title: "T", author: "A", disc: 1, discs: 2, language: nil, genre: "")
        let genre = Tag.Key.atom(TagAtom.genre)
        expect(audiobook.contains(Tag(genre, .text("Audiobooks"))) && !music.contains { $0.key == genre },
               "ripped audiobook tracks are tagged Audiobooks, music tracks get no genre of their own")
        var stereo = file("s", 60)
        stereo.bitRate = 128_000
        stereo.channels = 2
        stereo.sampleRate = 44_100
        var mono = file("m", 60)
        mono.sampleRate = 22_050
        expect(AudioFile.formatLine([file("a", 60), file("b", 60)]) == "MPEG-4 Audio · 64 Kbps · Mono · 32 kHz"
               && AudioFile.formatLine([stereo, mono]) == "MPEG-4 Audio · 64–128 Kbps · Mono and Stereo · 22.05/44.1 kHz"
               && AudioFile.formatLine([]).isEmpty,
               "the play controls show the selection's bit rate, mono or stereo and sample rate, with ranges when its files differ (got \(AudioFile.formatLine([stereo, mono])))")
        func request(_ text: String) -> WatcherRequest? { WatcherRequest(Data(text.replacingOccurrences(of: "\n", with: "\r\n").utf8)) }
        let page = request("GET / HTTP/1.1\nHost: 127.0.0.1:8642\n\n")
        let posted = request("POST /settings HTTP/1.1\nHost: localhost:8642\nOrigin: http://localhost:8642\nContent-Length: 27\n\nmode=music&musicLossless=on")
        let partial = request("POST /settings HTTP/1.1\nHost: localhost:8642\nContent-Length: 27\n\nmode=mus")
        let rebound = request("GET / HTTP/1.1\nHost: evil.example:8642\n\n")
        let crossSite = request("POST /quit HTTP/1.1\nHost: 127.0.0.1:8642\nOrigin: http://evil.example\nContent-Length: 0\n\n")
        let otherPort = request("POST /quit HTTP/1.1\nHost: 127.0.0.1:8642\nOrigin: http://127.0.0.1:86420\nContent-Length: 0\n\n")
        let unsigned = request("POST /eject HTTP/1.1\nHost: 127.0.0.1:8642\nContent-Length: 0\n\n")
        expect(page?.path == "/" && posted.map { WatcherRequest.form($0.body) } == ["mode": "music", "musicLossless": "on"] && partial == nil,
               "the drive watcher's page reads requests once all of them has arrived, and posted settings by name")
        expect([page, posted].allSatisfy { $0.map { DriveWatcher.allowed($0, port: 8642) } == true }
               && [rebound, crossSite, otherPort, unsigned].allSatisfy { $0.map { DriveWatcher.allowed($0, port: 8642) } == false },
               "the drive watcher answers only its own address, and takes changes only from its own page")
    }

    /// Finna library records, shaped as real ones read (the books made up): editions, disc
    /// counts, readers, and copies of one set merged.
    static func checkFinna() {
        func record(_ id: String, title: String, people: [(String, String?)], presenters: [(String, String)] = [],
                    format: String, physical: String, year: String = "2011", publisher: String = "WSOY",
                    genres: [String] = [], subjects: [[String]] = []) -> [String: Any] {
            ["id": id, "title": title, "year": year, "publishers": [publisher], "languages": ["fin"],
             "physicalDescriptions": [physical], "formats": [["value": "0/Book/"], ["value": format]],
             "nonPresenterAuthors": people.map { p -> [String: Any] in
                 var a: [String: Any] = ["name": p.0, "type": "Personal Name"]
                 if let role = p.1 { a["role"] = role }
                 return a
             } + [["name": "Werner Söderström osakeyhtiö", "type": "Corporate Name"]],
             "presenters": ["presenters": presenters.map { ["name": $0.0, "role": $0.1] }],
             "genres": genres, "subjects": subjects]
        }
        let named = FinnaLookup.edition(record("kuopio.1", title: "Myrskylyhty", people: [("Vuorela, Aarni", nil)],
                                               presenters: [("Rinne, Toivo", "esittäjä")], format: "2/Book/AudioBook/CD/",
                                               physical: "11 CD-äänilevyä (13 h 41 min)",
                                               subjects: [["Halme, Iisakki"], ["historialliset romaanit"], ["romaanit"]]))
        let roleless = FinnaLookup.edition(record("anders.1", title: "Myrskylyhty", people: [("Vuorela, Aarni", nil), ("Rinne, Toivo", nil)],
                                                  format: "2/Book/AudioBook/CD/", physical: "11 CD-äänilevyä (13 h 41 min)"))
        let online = FinnaLookup.edition(record("jykdok.1", title: "Myrskylyhty", people: [("Vuorela, Aarni", "kirjoittaja"), ("Rinne, Toivo", "lukija")],
                                                format: "2/Book/AudioBook/Online/", physical: "1 verkkoaineisto ([12 t 49 min])"))
        let mp3 = FinnaLookup.edition(record("celia.1", title: "Vedenjakaja / romaani", people: [("Ollila, Sanni", "kirjoittaja"), ("Tamminen, Elina", "lukija")],
                                             format: "2/Book/AudioBook/CD/", physical: "1 CD (10 h 8 min)", publisher: "Celia"))
        expect(named?.title == "Myrskylyhty" && named?.author == "Aarni Vuorela" && named?.narrator == "Toivo Rinne"
               && named?.discCount == 11 && named?.playMinutes == 821 && named?.edition == "11 CDs, 13 h 41 min"
               && named?.copyright == "℗ 2011 WSOY" && named?.language == "fi" && named?.genres == ["Historialliset romaanit"],
               "a library record gives the author, reader, number of CDs, playing time, publisher, language and genre (got \(named?.edition ?? "-"), \(named?.genres ?? []))")
        expect(roleless?.author == "Aarni Vuorela" && roleless?.narrator == "Toivo Rinne",
               "in a record without roles the writer comes first and the reader after")
        expect(online?.discCount == nil && online?.edition == "Online, 12 h 49 min" && online?.narrator == "Toivo Rinne"
               && mp3?.title == "Vedenjakaja",
               "online editions have no discs; subtitles are left off the title")
        let sets = FinnaLookup.cdSets([named, roleless, online, mp3].compactMap { $0 })
        expect(sets.count == 1 && sets[0].discCount == 11 && sets[0].narrator == "Toivo Rinne",
               "copies of one CD set are one choice; online editions and MP3 discs (10 h on 1 CD) aren't CD sets")
        var other = named!
        other.narrator = "Someone Else"
        other.discCount = 12
        other.playMinutes = 900
        expect(FinnaLookup.cdSets([named!, other]).count == 2, "CD sets that differ in discs, time or reader stay apart, to choose from")
        expect(ISBN.normalized("951-0-12345-5") == "9789510123454" && ISBN.normalized("978-951-0-12345-4 kovakantinen") == "9789510123454"
               && ISBN.normalized("1 CD") == nil,
               "old ten-digit ISBNs become the same thirteen digits, so both forms of one product match")
        func book(_ title: String, _ author: String) -> (title: String, author: String) { (title, author) }
        expect(BookMatch.isSameBook(title: "The Hobbit", author: "J. R. R. Tolkien", as: book("Hobbit: or There and Back Again", "Tolkien, J. R. R."))
               && BookMatch.isSameBook(title: "Tuntematon sotilas", author: "Väinö Linna", as: book("Tuntematon sotilas [Äänite]", "Linna, Vaino"))
               && BookMatch.isSameBook(title: "Dune", author: "", as: book("Dune", "Frank Herbert")),
               "one book matches across catalogues whatever the case, accents, articles, subtitle or name order")
        expect(!BookMatch.isSameBook(title: "Dune", author: "Frank Herbert", as: book("Dune Messiah", "Frank Herbert"))
               && !BookMatch.isSameBook(title: "It", author: "Stephen King", as: book("It", "Kingsley Amis"))
               && !BookMatch.isSameBook(title: "", author: "", as: book("", "")),
               "a sequel, another author or no title at all isn't the same book")
        expect(CoverQuery(title: "x", author: "y", isbns: ["951-0-12345-5", "9789510123454", "1 CD"]).isbns == ["9789510123454"],
               "a cover search's ISBNs are thirteen digits, each once")
        var reissue = named!
        reissue.isbn = "9789510123454"
        reissue.year = 2004
        var original = named!
        original.isbn = "9789510123454"
        original.year = 1983
        expect(FinnaLookup.cdSets([original, reissue]).count == 1, "records of one ISBN are one set, whatever year each library gave")
        expect(FinnaLookup.mainTitle("Tuntematon sotilas [Äänite]. / Osa 1 /.") == "Tuntematon sotilas",
               "the libraries' [Äänite] mark and volume part are left off the title")
        // Cassettes filed as CDs (Tuntematon sotilas 1990: "6 äänikasettia") aren't CD sets.
        let cassettes = FinnaLookup.edition(record("helle.1", title: "Tuntematon sotilas [Äänite]. / Osa 1 /.", people: [("Linna, Väinö", nil)],
                                                   format: "2/Book/AudioBook/CD/", physical: "6 äänikasettia", year: "1990"))
        expect(cassettes?.discCount == nil && cassettes?.edition == "Cassettes", "audio cassettes aren't counted as CDs")
        expect(FinnaLookup.discCount("31 CD-äänilevyä,15 CD-äänilevyä") == 31 && FinnaLookup.discCount("16 CD-levyä (16-31)") == 31
               && FinnaLookup.discCount("15 cd-äänilevyä yht.,(tässä kotelossa 9-15) ; 9-15 cd") == 15
               && FinnaLookup.discCount("Osa 2/2 CD 16-31 ( 16 CD-äänilevyä) 16 CD-äänilevyä kotelossa") == 31
               && FinnaLookup.boxes("31 CD-äänilevyä kahdessa kotelossa") == 2 && FinnaLookup.boxes("22 cd-äänilevyä 11 pahvikotelossa") == 11,
               "a set's total discs and boxes are read however the library writes them")
        // Sinuhe egyptiläinen, WSOY 2005: every record names a box, some the whole set's 31 discs.
        func box(_ id: String, _ section: String, _ physical: String, year: String = "2005") -> BookResult? {
            var r = record(id, title: "Sinuhe egyptiläinen", people: [("Waltari, Mika", nil)], format: "2/Book/AudioBook/CD/",
                           physical: physical, year: year)
            r["titleSection"] = section
            return FinnaLookup.edition(r)
        }
        let sinuhe = FinnaLookup.cdSets([box("a", "1 /", "31 CD-äänilevyä kahdessa kotelossa"), box("b", "Osa 1/2 CD 1-15 (15 CD-äänilevyä)", "15 CD-äänilevyä kotelossa"),
                                         box("c", "Osa 2/2 CD 16-31 ( 16 CD-äänilevyä)", "16 CD-äänilevyä kotelossa", year: "2006"),
                                         box("d", "2 :", "16 CD-levyä (16-31)", year: "2008")].compactMap { $0 })
        expect(sinuhe.count == 1 && sinuhe[0].discCount == 31 && sinuhe[0].boxes == 2 && sinuhe[0].edition == "31 CDs in 2 boxes",
               "a set catalogued box by box is one choice with all its discs (got \(sinuhe.map { $0.edition ?? "-" }))")
        let lone = FinnaLookup.cdSets([named!, box("e", "Osa 2/2", "16 CD-äänilevyä")].compactMap { $0 })
        expect(lone.count == 1 && lone[0].discCount == 11, "a lone box of another set isn't offered as a set of its own")
        // Series as the libraries' records give them (the books made up): numbered,
        // bracketed, a publisher's list, or left out.
        func inSeries(_ id: String, _ title: String, _ author: String, _ series: [[String: Any]], format: String = "2/Book/AudioBook/Online/") -> BookResult? {
            var r = record(id, title: title, people: [(author, nil)], format: format, physical: "1 äänikirja")
            r["series"] = series
            return FinnaLookup.edition(r)
        }
        let seuraaja = inSeries("s1", "Seuraaja", "Lindvall, Erik", [["name": "[Ebba Lund]", "additional": "[5]."], ["name": "[Ebba Lund]", "additional": "[5]"]])
        expect(seuraaja?.seriesLine == "Ebba Lund, Book 5", "a library record gives the series and the book's number, without the cataloguer's brackets (got \(seuraaja?.seriesLine ?? "-"))")
        let list = inSeries("s2", "Unohdettu merkki", "Archer, Tom", [["name": "WSOY äänikirja"]], format: "2/Book/AudioBook/CD/")
        expect(list?.series == nil, "a publisher's list, which has no number, isn't taken for the book's series")
        let shared = FinnaLookup.withSeries([
            list, inSeries("s3", "Unohdettu merkki", "Archer, Tom", [["name": "Adam Kessler", "additional": "3", "issn": "300198765"]]),
            inSeries("s4", "Kellot ja kahleet", "Archer, Tom", [])].compactMap { $0 })
        expect(shared.map(\.seriesLine) == ["Adam Kessler, Book 3", "Adam Kessler, Book 3", ""],
               "an edition whose record leaves the series out takes it from another edition of the same book only (got \(shared.map(\.seriesLine)))")
        // The bookshop's product for the Myrskylyhty audiobook, as its search answers.
        let product: [String: Any] = [
            "id": NSNumber(value: 2036360118424), "title": "Myrskylyhty", "type": "Äänikirja", "vendor": "WSOY",
            "body": "Sen myrskyn jälkeen kukaan ei enää puhunut majakasta.<br><br>Laajassa historiallisessa romaanissa…",
            "tags": ["ISBN:9789510473207", "Kesto:124500", "Kieli:Suomi", "Kirjoittaja:Aarni Vuorela", "Lukija:Toivo Rinne",
                     "Thema-luokitus:Historialliset romaanit", "Thema-luokitus:Moderni kirjallisuus ja nykykirjallisuus",
                     "Tuotemuoto:Äänikirja", "Vuosi:2013"],
            "featured_image": ["url": "https://cdn.shopify.com/s/files/1/0061/0372/8217/files/9789510473207_1-myrskylyhty.jpg?v=1712345678",
                               "width": 1400, "height": 1424]]
        let shop = SuomalainenLookup.product(product)
        expect(shop?.author == "Aarni Vuorela" && shop?.narrator == "Toivo Rinne" && shop?.edition == "Audiobook, 12 h 45 min"
               && shop?.isbn == "9789510473207" && shop?.language == "fi" && shop?.genres == ["Historialliset romaanit"]
               && shop?.description.hasPrefix("Sen myrskyn") == true && shop?.coverSize?.width == 1400
               && shop?.coverURL?.absoluteString.hasSuffix("&width=1600") == true,
               "a bookshop product gives the author, reader, playing time, ISBN, language, genre, description and a large cover")
        // The shop's series and number, as it tags a crime series' third book; an audiobook
        // it left unnumbered (Kirje kukkaruukun alla) takes the number of its e-book.
        func shopBook(_ id: Int, _ title: String, _ author: String, _ format: String, _ more: [String]) -> BookResult? {
            SuomalainenLookup.product(["id": NSNumber(value: id), "title": title,
                                       "tags": ["Kirjoittaja:\(author)", "Tuotemuoto:\(format)"] + more])
        }
        let merkki = shopBook(1, "Unohdettu merkki", "Tom Archer", "Äänikirja", ["Sarja:Adam Kessler", "Sarjanumero:3"])
        expect(merkki?.series == "Adam Kessler" && merkki?.seriesNumber == "3" && merkki?.seriesLine == "Adam Kessler, Book 3",
               "a bookshop product gives the book's number in its series (got \(merkki?.seriesLine ?? "-"))")
        let editions = SuomalainenLookup.withSeriesNumbers([
            shopBook(2, "Kirje kukkaruukun alla", "Sanna Lehtonen", "Äänikirja", ["Sarja:Hilja Kangas"]),
            shopBook(3, "Kirje kukkaruukun alla", "Sanna Lehtonen", "E-kirja", ["Sarja:Hilja Kangas", "Sarjanumero:2"]),
            shopBook(4, "Aamukaste", "Sanna Lehtonen", "Äänikirja", ["Sarja:Tyyne Laine ratkaisee", "Sarjanumero:3"]),
            shopBook(5, "Nainen lautalla", "Fiona Calder", "Äänikirja", ["Sarja:Otavan äänikirja"])].compactMap { $0 })
        expect(editions.map { $0.seriesNumber ?? "-" } == ["2", "2", "3", "-"],
               "an audiobook the shop left unnumbered takes its number from another edition of the same book, never from another book (got \(editions.map { $0.seriesNumber ?? "-" }))")
        // What the shop files under "Sarja" that is no series: Viimeinen kirje is in
        // "Otavan äänikirja", its publisher's list of audiobooks.
        func listed(_ series: String, number: String? = nil, author: String = "Ingrid Malmberg", publisher: String = "Otava") -> String {
            var r = BookResult(id: "l", source: "Shop", title: "Viimeinen kirje", author: author, genres: [], description: "",
                               copyright: "℗ 2018 \(publisher)", series: series, seriesNumber: number)
            r = r.withoutListAsSeries
            return r.seriesLine
        }
        expect(listed("Otavan äänikirja") == "" && listed("WSOY äänikirja", number: "12", publisher: "Werner Söderström") == ""
               && listed("Minerva Crime", publisher: "Minerva Kustannus") == "" && listed("Otavan kirjasto") == "",
               "a publisher's list isn't a book's series: one named for the product, or unnumbered with the publisher's name in it")
        expect(listed("Ingrid Malmberg") == "" && listed("Malmberg", number: "2") == "" && listed("Lindvall", author: "Erik Lindvall, Outi Laine") == "",
               "the author's name isn't a book's series")
        expect(listed("Hilja Kangas") == "Hilja Kangas" && listed("Nightwalker", publisher: "Crime Time") == "Nightwalker"
               && listed("Otavan saaga", number: "3") == "Otavan saaga, Book 3" && listed("Ingrid Malmbergin sukutarina") == "Ingrid Malmbergin sukutarina",
               "a real series stays: unnumbered, numbered with the publisher's name in it, or with the author's name and more")
        var kessler = Metadata(title: "Unohdettu merkki", author: "Tom Archer")
        kessler.series = "Adam Kessler"
        let kesslerSources = kessler.fill(from: merkki!, heard: HeardOpening())
        expect(kessler.seriesLine == "Adam Kessler, Book 3" && kesslerSources[.series] == SuomalainenLookup.source,
               "a book that has its series and no number gets the number when found again (got \(kessler.seriesLine))")
        var renamedSeries = Metadata(title: "Unohdettu merkki", author: "Tom Archer")
        renamedSeries.series = "Kessler-sarja"; renamedSeries.seriesPosition = ""
        _ = renamedSeries.fill(from: merkki!, heard: HeardOpening())
        expect(renamedSeries.seriesLine == "Kessler-sarja", "a series named otherwise keeps its own name and takes no number from another")
        // Fetch Metadata's Fill Missing Only: what a book lacks, and the series it may take.
        var partly = Metadata(title: "Unohdettu merkki", author: "Tom Archer")
        partly.series = "Adam Kessler"; partly.seriesPosition = "3"; partly.genres = ["Jännitys"]
        expect(partly.missingDetails(hasCover: true) == [.narrator, .series, .year, .language, .description]
               && Metadata().missingDetails(hasCover: false).count == 9 && !Metadata().missingDetails(hasCover: false).contains(.chapters),
               "a book's missing details are those it has nothing for; a series without its size still counts, chapters never do (got \(partly.missingDetails(hasCover: true).map(\.rawValue).sorted()))")
        var sized = merkki!
        sized.seriesNumber = "9"; sized.seriesTotal = "6"
        expect(partly.takeSeries(of: sized, onlyMissing: true) && partly.seriesLine == "Adam Kessler, Book 3 of 6",
               "filling only what is missing adds a series' size and keeps the number the book has (got \(partly.seriesLine))")
        expect(partly.takeSeries(of: sized, onlyMissing: false) && partly.seriesLine == "Adam Kessler, Book 9 of 6"
               && !partly.takeSeries(of: sized, onlyMissing: true),
               "using the chosen details replaces the series, number and size; nothing is left to fill after")
        let completed = SuomalainenLookup.complete(named!, with: shop)
        expect(completed.discCount == 11 && completed.coverURL == shop?.coverURL && completed.source(of: .cover) == SuomalainenLookup.source
               && completed.source(of: .year) == FinnaLookup.source && !completed.description.isEmpty,
               "the library's CD set keeps its discs and gets the bookshop's large cover and description, credited to the shop")
        var alone = named!, inSeries = shop!
        (alone.series, alone.seriesNumber) = (nil, nil)
        (inSeries.series, inSeries.seriesNumber) = ("Adam Kessler", "3")
        let placed = SuomalainenLookup.complete(alone, with: inSeries)
        expect(placed.seriesLine == "Adam Kessler, Book 3" && placed.source(of: .series) == SuomalainenLookup.source,
               "a CD set the library has in no series gets the bookshop's (got \(placed.seriesLine))")
        var tiny = shop!
        tiny.coverSize = PixelSize(width: 235, height: 239)
        expect(SuomalainenLookup.complete(named!, with: tiny).coverURL == named!.coverURL, "a cover smaller than 500 px isn't taken")
        var sharp = named!
        sharp.coverURL = URL(string: "https://www.finna.fi/Cover/Show?isbn=9789510123454&size=large")
        sharp.coverSize = PixelSize(width: 1800, height: 1800)
        var library596 = sharp
        library596.coverSize = PixelSize(width: 596, height: 600)
        expect(SuomalainenLookup.complete(sharp, with: shop).coverURL == sharp.coverURL
               && SuomalainenLookup.complete(library596, with: shop).coverURL == shop?.coverURL,
               "the shop's cover replaces the library's only when it is larger")
        expect(BookLookup.year(in: "2004-05-01") == 2004 && BookLookup.year(in: "[2004]") == 2004 && BookLookup.year(in: "c2004.") == 2004
               && BookLookup.year(in: "12345") == nil && BookLookup.year(in: "0000") == nil && BookLookup.year(in: nil) == nil,
               "a year is read from catalogue dates, bracketed and copyright years, and nothing else")
        expect(BookLookup.tidyGenres([" fantasy", "Fantasy", "", "crime", "humour", "history", "poetry"]) == ["Fantasy", "Crime", "Humour", "History"]
               && SuomalainenLookup.genres(["Historialliset romaanit", "historialliset romaanit", "Klassikot"]) == ["Historialliset romaanit"],
               "genres are trimmed, capitalised, each once, at most four, in every catalogue")
        let header: [UInt8] = [0x12, 0x34, 0x56, 0x78]
        expect(header.bigEndian(at: 0, count: 4) == 0x12345678 && header.littleEndian(at: 0, count: 2) == 0x3412
               && [UInt8](littleEndian: 0x12345678, count: 4) == [0x78, 0x56, 0x34, 0x12],
               "numbers in file headers are read and written in both byte orders")
        expect(FinnaLookup.discCount("2 CD-skivor (2 tim 10 min)") == 2 && FinnaLookup.minutes("2 CD-skivor (2 tim 10 min)") == 130
               && FinnaLookup.discCount("10 audio discs") == 10 && FinnaLookup.minutes("11 t 13 min.") == 673,
               "disc counts and playing times are read in Finnish, Swedish and English")
    }

    /// Audible's answers, shaped as real ones for a novel and The Kalevala read: the book's
    /// own series among those it is listed under, translators left out, chapters inside parts.
    static func checkAudible() {
        let product: [String: Any] = [
            "asin": "B0Q4N7XW2K", "title": "The Glass Meridian", "subtitle": "Book One of the Tidewright Cycle",
            "content_type": "Product", "format_type": "unabridged", "language": "english",
            "release_date": "2013-04-16", "runtime_length_min": NSNumber(value: 2412),
            "authors": [["asin": "B0Q8M3TR5P", "name": "Corin Ashdown"]],
            "narrators": [["name": "Simon Ashgrove"], ["name": "Lena Parrish"]],
            "series": [["asin": "B0Q2LK9VZE", "sequence": "", "title": "The Ninefold"],
                       ["asin": "B0Q6HD4JNC", "sequence": "1", "title": "The Tidewright Cycle"]],
            "publisher_summary": "<p><b>From #1 <i>New York Times</i> bestselling author Corin Ashdown.</b><br /><br />Velmara is a world of glass and tides.</p>",
            "product_images": ["500": "https://m.media-amazon.com/images/I/51qZtRk8vDL._SL500_.jpg",
                               "2400": "https://m.media-amazon.com/images/I/91mWcYp3HsL._SL2400_.jpg"],
            "category_ladders": [["root": "Genres", "ladder": [["name": "Science Fiction & Fantasy"], ["name": "Fantasy"], ["name": "Epic"]]],
                                 ["root": "Genres", "ladder": [["name": "Science Fiction & Fantasy"], ["name": "Fantasy"], ["name": "Military"]]]]]
        let book = AudibleLookup.product(product, store: "uk")
        expect(book?.id == "audible-uk-B0Q4N7XW2K" && book?.source == "Audible" && book?.title == "The Glass Meridian"
               && book?.author == "Corin Ashdown" && book?.narrator == "Simon Ashgrove, Lena Parrish" && book?.year == 2013
               && book?.language == "en" && book?.playMinutes == 2412 && book?.edition == "Audiobook, 40 h 12 min"
               && book?.description.hasPrefix("From #1 New York Times bestselling author") == true
               && book?.coverURL?.absoluteString.hasSuffix("_SL2400_.jpg") == true && book?.thumbnailURL?.absoluteString.hasSuffix("_SL500_.jpg") == true,
               "an Audible book gives its title, author, readers, year, language, description and large cover (got \(String(describing: book)))")
        expect(book?.seriesLine == "The Tidewright Cycle, Book 1" && book?.genres == ["Science Fiction & Fantasy", "Fantasy", "Epic", "Military"],
               "an Audible book's series is the one it has a number in, not the shared world listed first; its genres are the broad ones first")
        expect(book.flatMap(AudibleLookup.storeAndASIN).map { "\($0.store) \($0.asin)" } == "uk B0Q4N7XW2K"
               && AudibleLookup.api("uk") == "https://api.audible.co.uk/1.0" && AudibleLookup.api("") == "https://api.audible.com/1.0",
               "an Audible result remembers its store and Audible ID, and each store has its own address")
        var episode = product
        episode["content_type"] = "Podcast"
        expect(AudibleLookup.product(episode, store: "us") == nil
               && AudibleLookup.names([["name": "Elias Lönnrot"], ["name": "Hanna Lind - translator"], ["name": "Margaret Ellwood — Editor"]]) == "Elias Lönnrot"
               && AudibleLookup.series([["title": "The Ninefold", "sequence": ""]]) == ("The Ninefold", nil) && AudibleLookup.series(nil).0 == nil,
               "Audible's podcasts aren't books, translators and editors aren't authors, and a series without a number is kept as such")
        let chapters: [String: Any] = ["content_metadata": ["chapter_info": ["is_accurate": true, "chapters": [
            ["title": "Opening Credits", "start_offset_ms": 0, "length_ms": 59303],
            ["title": "Book One", "start_offset_ms": 59303, "length_ms": 4000, "chapters": [
                ["title": "Chapter 1", "start_offset_ms": 59303, "length_ms": 600000],
                ["title": "", "start_offset_ms": 659303, "length_ms": 500000]]],
            ["title": "Book Two", "start_offset_ms": 1159303, "length_ms": 3000, "chapters": [
                ["title": "Chapter 3", "start_offset_ms": 1162303, "length_ms": 400000]]]]]]]
        let list = AudibleLookup.chapterList(chapters)
        expect(list.map(\.title) == ["Opening Credits", "Book One: Chapter 1", "Chapter 3", "Book Two", "Chapter 3"]
               && abs(list[1].start - 59.303) < 0.0001 && abs(list[1].duration - 600) < 0.0001 && abs(list[3].start - 1159.303) < 0.0001
               && AudibleLookup.chapterList([:]).isEmpty,
               "Audible chapter lists become chapter times in seconds, a part and the chapter it opens with as one (got \(list.map(\.title)))")
        let plugin = Plugins.registry.plugins((any BookInfoProvider).self).first { $0.id == "audible" }
        expect(plugin?.onByDefault == true && plugin?.section == .bookInfo && plugin is any CoverProvider
               && plugin?.settings.map(\.key) == ["store"] && plugin?.about.contains("Unofficial") == true,
               "Audible is a catalogue with a store to choose, on like every feature until switched off, and says it is unofficial")
    }

    /// The library folder: books written into Author / Title folders with their files, read
    /// back, told apart, forgotten; loose folders of audio found.
    static func checkLibrary() {
        let fm = FileManager.default
        let library = Library(root: fm.temporaryDirectory.appendingPathComponent("library-\(UUID().uuidString)", isDirectory: true))
        let root = library.root
        defer { try? fm.removeItem(at: root) }
        let audio = library.stagedAudio
        let images = library.stagedPictures
        try? fm.createDirectory(at: audio, withIntermediateDirectories: true)
        try? fm.createDirectory(at: images, withIntermediateDirectories: true)
        fm.createFile(atPath: audio.appendingPathComponent("01 Myrskylyhty.m4a").path, contents: Data("audio".utf8))
        fm.createFile(atPath: images.appendingPathComponent("1234.png").path, contents: Data("png".utf8))
        var book = Book(metadata: Metadata(title: "Myrskylyhty"), coverArtName: "1234.png",
                        chapters: [Chapter(name: "One", files: [file("01 Myrskylyhty.m4a", 60)])])
        book.metadata.author = "Aarni Vuorela"
        let saved = try? library.write(book, stagedAudio: audio, stagedImages: images)
        let folder = root.appendingPathComponent("Aarni Vuorela/Myrskylyhty", isDirectory: true)
        let json = (try? Data(contentsOf: folder.appendingPathComponent("book.json"))).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        expect(saved?.folderName == folder.path && saved?.chapters[0].files[0].storedName == folder.appendingPathComponent("01 Myrskylyhty.m4a").path
               && saved?.coverArtName == folder.appendingPathComponent("cover.png").path
               && fm.fileExists(atPath: folder.appendingPathComponent("01 Myrskylyhty.m4a").path)
               && !fm.fileExists(atPath: audio.appendingPathComponent("01 Myrskylyhty.m4a").path)
               && json.contains("\"storedName\" : \"01 Myrskylyhty.m4a\"") && json.contains("\"coverArtName\" : \"cover.png\"")
               && !json.contains(root.path),
               "a new book gets an Author / Title folder: its audio and cover move in, book.json keeps paths relative to it")
        let read = library.books()
        expect(read.count == 1 && read[0].id == book.id && read[0] == saved,
               "the library reads its books back with their full paths and folder (got \(read.first?.folderName ?? "-"), \(read.first?.coverArtName ?? "-") for \(saved?.folderName ?? "-"))")
        var twin = Book(metadata: Metadata(title: "Myrskylyhty"))
        twin.metadata.author = "Aarni Vuorela"
        let second = try? library.write(twin, stagedAudio: audio, stagedImages: images)
        expect(second?.folderName == root.appendingPathComponent("Aarni Vuorela/Myrskylyhty 2", isDirectory: true).path && library.books().count == 2,
               "another book of the same name gets a folder of its own")
        if let path = second?.folderName { library.forget(folder: URL(fileURLWithPath: path)) }
        expect(library.books().count == 1, "a book taken out is no longer listed (its folder waits for the Trash)")
        // Audio put in the library without a book.json: a book folder with CD folders, a plain one.
        let loose = root.appendingPathComponent("Väinö Linna/Tuntematon sotilas", isDirectory: true)
        for disc in ["CD 01", "CD 02"] {
            try? fm.createDirectory(at: loose.appendingPathComponent(disc), withIntermediateDirectories: true)
            fm.createFile(atPath: loose.appendingPathComponent("\(disc)/01 Track 1.m4a").path, contents: Data("a".utf8))
        }
        let plain = root.appendingPathComponent("Sanni Ollila/Vedenjakaja", isDirectory: true)
        try? fm.createDirectory(at: plain, withIntermediateDirectories: true)
        fm.createFile(atPath: plain.appendingPathComponent("01.mp3").path, contents: Data("a".utf8))
        let found = Set(library.looseBookFolders().map(\.lastPathComponent))
        expect(found == ["Tuntematon sotilas", "Vedenjakaja"],
               "folders of audio without a book.json are found as books, a set's CD folders with it (got \(found.sorted()))")
        // Undo and Redo follow files the library moved.
        var before = LibraryData()
        before.books = [book]
        let moved = before.relocated(files: [book.chapters[0].files[0].id: "/Library/Myrskylyhty/01.m4a"], images: ["1234.png": "/Library/Myrskylyhty/cover.png"])
        expect(moved.books[0].chapters[0].files[0].storedName == "/Library/Myrskylyhty/01.m4a" && moved.books[0].coverArtName == "/Library/Myrskylyhty/cover.png",
               "undo history follows files moved into the library")
    }

    /// A book's folder follows a change of its author or title (#1), Undo brings the old name
    /// back, and a paused rip finds its tracks at the new place.
    @MainActor static func checkFolderRenaming() {
        let fm = FileManager.default
        let library = Library(root: fm.temporaryDirectory.appendingPathComponent("rename-\(UUID().uuidString)", isDirectory: true))
        defer { try? fm.removeItem(at: library.root) }
        let root = library.root
        let doc = LibraryDocument(library: library)
        let staged = doc.reserveImportedURL(named: "01 Track.m4a")
        fm.createFile(atPath: staged.path, contents: Data("audio".utf8))
        var book = Book(metadata: Metadata(title: "Kesäkirja"), chapters: [Chapter(name: "Track 1", files: [file(staged.lastPathComponent, 60)])])
        book.metadata.author = "Tove Jansson"
        doc.add(books: [book])
        doc.writeLibrary()
        let first = root.appendingPathComponent("Tove Jansson/Kesäkirja", isDirectory: true)
        expect(doc.data.books[0].folderName == first.path, "the book is first written to Author / Title")
        let finished = first.appendingPathComponent("CD 02/01 Track.m4a").path
        doc.saveJournal(RipJournal(discKey: "rename-test", discName: "Disc 2", plan: CDImport(tracks: []), bookID: book.id, title: "Kesäkirja",
                                   author: "Tove Jansson", jobCount: 2,
                                   done: [.init(job: 1, chapter: Chapter(name: "Track 1", files: [file(finished, 60)]), file: finished)]))
        defer { doc.dropJournal("rename-test") }

        doc.edit { $0.books[0].metadata.title = "Sommarboken" }
        doc.writeLibrary()
        let second = root.appendingPathComponent("Tove Jansson/Sommarboken", isDirectory: true)
        let reread = library.books()
        expect(doc.data.books[0].folderName == second.path && !fm.fileExists(atPath: first.path)
               && fm.fileExists(atPath: second.appendingPathComponent("01 Track.m4a").path)
               && doc.data.books[0].chapters[0].files[0].storedName == second.appendingPathComponent("01 Track.m4a").path
               && reread.count == 1 && reread[0].folderName == second.path,
               "a new title moves the book's folder, with its audio and book.json, to Author / New Title")
        expect(doc.pausedRip(for: "rename-test")?.done.first?.file == second.appendingPathComponent("CD 02/01 Track.m4a").path,
               "a paused rip of the book finds its finished tracks in the renamed folder")

        doc.edit { $0.books[0].metadata.author = "Tove Marika Jansson" }
        doc.writeLibrary()
        let third = root.appendingPathComponent("Tove Marika Jansson/Sommarboken", isDirectory: true)
        expect(doc.data.books[0].folderName == third.path && !fm.fileExists(atPath: root.appendingPathComponent("Tove Jansson").path),
               "a new author moves the folder under the author's name, and the old author's empty folder goes")

        doc.undo()
        doc.writeLibrary()
        expect(doc.data.books[0].folderName == second.path && fm.fileExists(atPath: second.appendingPathComponent("01 Track.m4a").path)
               && !fm.fileExists(atPath: third.path) && library.books().count == 1,
               "Undo brings the old author's folder name back")

        doc.edit { $0.books[0].metadata.title = "sommarboken" }
        doc.writeLibrary()
        let names = (try? fm.contentsOfDirectory(atPath: root.appendingPathComponent("Tove Jansson").path)) ?? []
        expect(names == ["sommarboken"] && library.books().count == 1, "a change of case alone renames the folder (got \(names))")

        // Folders the app didn't name are left as they are.
        let hand = root.appendingPathComponent("Väinö Linna/Tuntematon sotilas (2019)", isDirectory: true)
        try? fm.createDirectory(at: hand, withIntermediateDirectories: true)
        var found = Book(metadata: Metadata(title: "Tuntematon sotilas"))
        found.folderName = hand.path
        doc.add(books: [found])
        doc.writeLibrary()
        expect(fm.fileExists(atPath: hand.appendingPathComponent("book.json").path), "a folder named by hand keeps its name when its book is written")
        var twin = Book(metadata: Metadata(title: "Myrskylyhty"))
        twin.folderName = root.appendingPathComponent("Unknown Author/Myrskylyhty 2").path
        try? fm.createDirectory(atPath: twin.folderName!, withIntermediateDirectories: true)
        expect(library.renamedFolder(for: twin) == nil, "a second book's “Title 2” folder counts as its title")
    }

    /// A book removed and added again before the library closes: the files its folder already
    /// holds are used, not copied beside themselves as "Name 2", and what the removed book
    /// alone listed has left the folder once the library closes.
    @MainActor static func checkAddingAgain() {
        let fm = FileManager.default
        let library = Library(root: fm.temporaryDirectory.appendingPathComponent("again-\(UUID().uuidString)", isDirectory: true))
        defer { try? fm.removeItem(at: library.root) }
        let doc = LibraryDocument(library: library)
        let folder = library.root.appendingPathComponent("Aarni Vuorela/Myrskylyhty", isDirectory: true)
        func names() -> [String] { ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0 != "book.json" }.sorted() }
        func add(_ files: [(name: String, content: String)], cover: String?) -> UUID {
            var book = Book(metadata: Metadata(title: "Myrskylyhty"), chapters: files.map { item in
                let staged = doc.reserveImportedURL(named: item.name)
                fm.createFile(atPath: staged.path, contents: Data(item.content.utf8))
                return Chapter(name: item.name, files: [file(staged.lastPathComponent, 60)])
            })
            book.metadata.author = "Aarni Vuorela"
            if let cover {
                let picture = doc.imagesFolder.appendingPathComponent("\(UUID().uuidString).jpg")
                fm.createFile(atPath: picture.path, contents: Data(cover.utf8))
                book.coverArtName = picture.lastPathComponent
            }
            doc.add(books: [book])
            doc.writeLibrary()
            return book.id
        }
        let first = add([("01 Track.m4a", "one"), ("02 Track.m4a", "two")], cover: "picture")
        doc.removeBooks([first])
        doc.writeLibrary()
        let second = add([("01 Track.m4a", "one"), ("02 Track.m4a", "two")], cover: "picture")
        let stored = doc.data.books.first { $0.id == second }?.chapters.flatMap(\.files).map { URL(fileURLWithPath: $0.storedName).lastPathComponent } ?? []
        expect(names() == ["01 Track.m4a", "02 Track.m4a", "cover.jpg"] && stored == ["01 Track.m4a", "02 Track.m4a"]
               && (try? fm.contentsOfDirectory(atPath: doc.importedFolder.path))?.isEmpty == true,
               "a book removed and added again uses the files its folder already holds (folder: \(names()), book: \(stored))")
        // Undo takes the second book out and brings the first back: one book, its files in place.
        doc.undo()
        doc.undo()
        doc.writeLibrary()
        expect(library.books().map(\.id) == [first] && names() == ["01 Track.m4a", "02 Track.m4a", "cover.jpg"],
               "Undo brings the first book back into the folder the second one shared (books: \(library.books().count), folder: \(names()))")
        doc.removeBooks([first])
        doc.writeLibrary()
        // The same names with other audio: a different recording, kept beside until the old one goes.
        _ = add([("01 Track.m4a", "one"), ("02 Track.m4a", "another")], cover: "another picture")
        doc.closeLibrary()
        let kept = library.books().first?.chapters.flatMap(\.files).map { URL(fileURLWithPath: $0.storedName).lastPathComponent } ?? []
        expect(names() == ["01 Track.m4a", "02 Track 2.m4a", "cover 2.jpg"] && kept == ["01 Track.m4a", "02 Track 2.m4a"],
               "files only the removed book listed leave the folder when the library closes (folder: \(names()), book: \(kept))")
    }

    /// The window's library document: changes reach the folder, removals can be undone,
    /// reopening shows the same books.
    /// A library written before the engine existed (Tests/Fixtures, handed over by `make test`)
    /// is not changed by being opened, written and closed.
    @MainActor static func checkEarlierLibrary() {
        guard let fixtures = ProcessInfo.processInfo.environment["SONUSLIBRI_FIXTURES"] else { return }
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("earlier-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        func contents() -> [String: Data] {
            var found: [String: Data] = [:]
            let base = root.standardizedFileURL.path
            for case let url as URL in fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]) ?? .init() {
                guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                found[String(url.standardizedFileURL.path.dropFirst(base.count + 1))] = try? Data(contentsOf: url)
            }
            return found
        }
        do {
            try fm.copyItem(at: URL(fileURLWithPath: fixtures).appendingPathComponent("library-before-engine", isDirectory: true), to: root)
        } catch {
            expect(false, "the earlier library's fixture is at \(fixtures) (\(error.localizedDescription))")
            return
        }
        let before = contents()
        let doc = LibraryDocument(library: Library(root: root))
        let titles = doc.data.books.map(\.metadata.title).sorted()
        doc.writeLibrary()
        doc.closeLibrary()
        let after = contents()
        let changed = Set(before.keys).symmetricDifference(after.keys).sorted() + before.keys.filter { after[$0] != nil && after[$0] != before[$0] }.sorted()
        expect(before.count == 6 && titles == ["A Second Book", "Tähtien äänet"] && changed.isEmpty,
               "a library written before the engine existed opens with its books and is not changed by a byte (\(titles), changed: \(changed))")
    }

    @MainActor static func checkLibraryDocument() {
        let fm = FileManager.default
        let library = Library(root: fm.temporaryDirectory.appendingPathComponent("librarydoc-\(UUID().uuidString)", isDirectory: true))
        defer { try? fm.removeItem(at: library.root) }
        let doc = LibraryDocument(library: library)
        // A disc stopped before its first track leaves no empty folders; others stay.
        let stopped = library.root.appendingPathComponent("Aarni Vuorela/Myrskylyhty/CD 01", isDirectory: true)
        let other = library.root.appendingPathComponent("Aarni Vuorela/Talvipelto/CD 01", isDirectory: true)
        try? fm.createDirectory(at: stopped, withIntermediateDirectories: true)
        try? fm.createDirectory(at: other, withIntermediateDirectories: true)
        fm.createFile(atPath: stopped.deletingLastPathComponent().appendingPathComponent(".DS_Store").path, contents: Data())
        fm.createFile(atPath: other.appendingPathComponent("01.m4a").path, contents: Data("audio".utf8))
        doc.removeEmptyFolders(from: stopped)
        expect(!fm.fileExists(atPath: stopped.deletingLastPathComponent().path) && fm.fileExists(atPath: other.path)
               && fm.fileExists(atPath: library.root.path),
               "a stopped disc's empty CD and book folders go; the author's folder with another book stays")
        try? fm.removeItem(at: library.root.appendingPathComponent("Aarni Vuorela"))
        doc.removeEmptyFolders(from: stopped)
        expect(fm.fileExists(atPath: library.root.path), "the library folder itself is never removed")
        let staged = doc.reserveImportedURL(named: "01 Track.m4a")
        fm.createFile(atPath: staged.path, contents: Data("audio".utf8))
        var book = Book(metadata: Metadata(title: "Myrskylyhty"), chapters: [Chapter(name: "Track 1", files: [file(staged.lastPathComponent, 60)])])
        book.metadata.author = "Aarni Vuorela"
        doc.add(books: [book])
        doc.writeLibrary()
        let folder = library.root.appendingPathComponent("Aarni Vuorela/Myrskylyhty", isDirectory: true)
        expect(doc.data.books.count == 1 && fm.fileExists(atPath: folder.appendingPathComponent("01 Track.m4a").path)
               && !fm.fileExists(atPath: staged.path) && doc.data.books[0].chapters[0].files[0].storedName.hasPrefix(folder.path),
               "an added book is written into the library: its file moves from staging into its folder")
        doc.setMetadata { $0.narratedBy = "Toivo Rinne" }
        doc.writeLibrary()
        expect(library.books().first?.metadata.narratedBy == "Toivo Rinne", "a change to a book is written to its book.json")
        doc.selection = [doc.data.books[0].id]
        doc.edit { $0.books.removeAll() }
        doc.writeLibrary()
        let goneAfterRemove = library.books().isEmpty
        doc.undo()
        doc.writeLibrary()
        expect(goneAfterRemove && library.books().count == 1 && fm.fileExists(atPath: folder.appendingPathComponent("01 Track.m4a").path),
               "a removed book leaves the library, and Undo brings it back with its files")
        // Create Audiobook: the open book, else the selected books; while work runs they wait.
        let id = doc.data.books[0].id
        doc.selectedBooks = [id]
        let fromSelection = doc.booksToCreate
        doc.openBook(id)
        let fromOpen = doc.booksToCreate
        doc.closeBook()
        doc.rips = [Activity(.ripping, title: "Importing disc 1 from “Something”")]
        expect(doc.rips.first?.kind == .ripping && doc.rips.first?.kind.symbol == "opticaldisc" && doc.busy && doc.activity == nil,
               "a CD import counts as ripping whatever its title says, apart from adding and creating")
        doc.createAudiobooks([id])
        doc.createAudiobooks([id])
        expect(fromSelection == [id] && fromOpen == [id] && doc.queuedAudiobooks == [id] && doc.selectedBooks == [id],
               "Create Audiobook takes the open or selected books, and while a disc rips they wait in the queue, once each")
        expect(doc.queueCount == 2, "the Queue button counts the work running and each book waiting (got \(doc.queueCount))")
        let blank = Book(metadata: Metadata(title: "Empty"))
        doc.add(books: [blank])
        doc.openBook(blank.id)
        let emptyOpen = (doc.booksToCreate, doc.booksForChapters)
        doc.closeBook()
        let menuRows = doc.booksWithAudio([id, blank.id])
        doc.edit { $0.books.removeAll { $0.id == blank.id } }
        expect(emptyOpen.0.isEmpty && emptyOpen.1.isEmpty && menuRows == [id],
               "an open book with no audio can't be created or analysed, and a menu on several rows takes only those with audio")
        doc.queuedAudiobooks = []
        doc.rips = []
        checkFindChapters(doc)
        let reopened = LibraryDocument(library: library)
        expect(reopened.data.books.map(\.metadata.title) == ["Myrskylyhty"] && reopened.data.books[0].metadata.narratedBy == "Toivo Rinne",
               "the library opens again with the same books")
    }

    /// Find Chapters on selected books, and Review using what was heard in them.
    @MainActor private static func checkFindChapters(_ doc: LibraryDocument) {
        let id = doc.data.books[0].id
        doc.selectedBooks = [id, UUID()]
        let selected = doc.booksForChapters
        doc.selectedBooks = []
        expect(selected == [id] && !doc.canFindChapters, "Find Chapters takes the selected books that have audio")
        let fileID = doc.data.books[0].chapters[0].files[0].id
        doc.keepHeard(HeardInFile(language: "fi_FI", headings: [HeardChapter(title: "Luku 1", start: 0, heard: "Luku yksi", number: 1),
                                                                 HeardChapter(title: "Luku 2", start: 30, heard: "Luku kaksi", number: 2)]),
                      likeFile: fileID)
        doc.chapterHearing.showFound([id])
        let counted = doc.queueCount
        let changed = doc.useHeardChapters(in: [id, UUID()])
        let used = doc.data.books[0].chapters.map(\.name)
        doc.chapterHearing.setAside(id)
        expect(counted == 1 && changed == 1 && used == ["Luku 1", "Luku 2"] && doc.queueCount == 0,
               "Review uses the headings heard in a book as its chapters, and the book leaves the queue (got \(used))")
        doc.undo()
        expect(doc.data.books[0].chapters.map(\.name) == ["Track 1"] && doc.data.books[0].chapters[0].files[0].heard?.headings.count == 2,
               "one Undo takes the chapters back, and what was heard stays with the file")
        doc.edit { $0.books[0].chapters[0].files[0].channels = 2; $0.books[0].chapters[0].files[0].monoContent = nil }
        let storedStereo = doc.data.books[0].chapters[0].files[0].storedName
        let waiting = doc.data.stereoFilesUnchecked
        doc.keepMonoContent([storedStereo: true])
        let afterCheck = doc.data.stereoFilesUnchecked
        doc.undo()
        expect(waiting == [storedStereo] && afterCheck.isEmpty && doc.data.books[0].chapters[0].files[0].monoContent == true,
               "stereo files never checked are listened to once, and what was found stays with the file through Undo")

        // Use as Chapter Marks (Find Chapters) and Apply (Find Book Info): one Undo each takes
        // back the chapters, the details and the note of where they came from together.
        let before = doc.data.books[0]
        let marks = [SourceChapter(title: "Luku 1", start: 0, duration: 30), SourceChapter(title: "Luku 2", start: 30, duration: 30)]
        doc.applyChapterMarks(marks, source: ChapterState.listeningSource)
        let cut = doc.data.chapters.map(\.name)
        let notedCut = doc.data.metadata.detailSources?[BookField.chapters.rawValue]?.source
        doc.undo()
        expect(cut == ["Luku 1", "Luku 2"] && notedCut == ChapterState.listeningSource && doc.data.books[0] == before,
               "one Undo takes back Use as Chapter Marks: the chapters and the note that they were found by analysing (got \(cut))")
        var found = doc.data.metadata
        found.title = "Myrskylyhty (found)"
        doc.useFoundDetails(cover: nil, metadata: found, chapters: (marks, namesOnly: true),
                            sources: [.title: "AudioSilo", .chapters: "AudioSilo"])
        let applied = (doc.data.metadata.title, doc.data.chapters.map(\.name), doc.data.metadata.detailSources?[BookField.title.rawValue]?.source)
        doc.undo()
        expect(applied == ("Myrskylyhty (found)", ["Luku 1"], "AudioSilo") && doc.data.books[0] == before && doc.canRedo,
               "one Undo takes back Fetch Metadata's Apply: details, chapter names and sources together")
        doc.addChapter(named: "Luku 2", at: 30)
        let withMissed = doc.data.chapters.map { "\($0.name) \(Int($0.duration))" }
        doc.undo()
        expect(withMissed == ["\(before.chapters[0].name) 30", "Luku 2 30"] && doc.data.books[0] == before,
               "Compare Chapter Names' Add puts a missed chapter in where it starts, and one Undo takes it back (got \(withMissed))")
        let list = [SourceChapter(title: before.chapters[0].name, start: 0, duration: 20), SourceChapter(title: "Kaksi", start: 20, duration: 20),
                    SourceChapter(title: "Kolme", start: 40, duration: 20)]
        doc.addMissingChapter(2, of: list)
        doc.addMissingChapter(1, of: list)
        doc.addMissingChapter(1, of: list)
        let inOrder = doc.data.chapters.map { "\($0.name) \(Int($0.duration))" }
        doc.undo()
        doc.undo()
        expect(inOrder == ["\(before.chapters[0].name) 20", "Kaksi 20", "Kolme 20"] && doc.data.books[0] == before,
               "missed chapters added last first still land in their places, and one added already isn't added again (got \(inOrder))")
        doc.useFoundDetails(cover: nil, metadata: doc.data.metadata, chapters: nil, sources: [:])
        expect(doc.canRedo, "applying nothing new adds no Undo step (Redo is still there)")
    }

    /// The title, author and reader said before a book begins (OpeningSpotter). The same checks
    /// are in CoreTests for Linux; these run with the app's self-test on the Mac.
    /// The book suggested for what was heard at its start (BookSuggestion), with results shaped
    /// as the catalogues gave them for misheard titles, and its chapter list used on a book.
    /// Update Details (#12): telling a book whose details alone changed since it was created
    /// from one whose audio changed.
    @MainActor private static func checkCreatedKeys() {
        var book = Book(metadata: Metadata(), chapters: [Chapter(name: "One", files: [file("1.m4a", 60)]),
                                                         Chapter(name: "Two", files: [file("2.m4a", 60)])])
        book.metadata.title = "Quiet Engines"
        expect(book.createdState == .notCreated, "a book not made yet isn't created")
        book.lastCreated = Date()
        expect(book.createdState == .upToDate, "a book created before keys were kept counts as up to date")
        book.createdAs = book.createdKey
        let created = book
        expect(book.createdState == .upToDate && Book.createdKey(of: book, parts: book.plannedParts) == book.createdAs,
               "a book just created is up to date, and its key is the same each time")
        book.metadata.detailSources = ["title": FoundDetail(source: "AudioSilo", value: "Quiet Engines")]
        expect(book.createdState == .upToDate, "where a detail came from isn't a change to the files")
        var edition = BookResult(id: "f1", source: "Finna", title: "Quiet Engines", author: "Tomas Reyes", genres: [], description: "",
                                 copyright: "", isbn: "9789510123454", otherISBNs: ["951-0-12345-5", "978-952-04-1234-5"])
        book.metadata.addISBNs(of: edition)
        expect(book.metadata.isbns == ["9789510123454", "9789520412345"] && book.createdState == .upToDate,
               "a CD set's ISBNs are kept with the book, own first, each once as thirteen digits, without changing the files (#3)")
        edition.isbn = "9781234567897"
        edition.otherISBNs = []
        var filled = Metadata()
        filled.isbnList = ["951-0-12345-5 kovakantinen", "not an isbn"]
        _ = filled.fill(from: edition, heard: HeardOpening())
        expect(filled.isbnList == ["9789510123454", "9781234567897"],
               "ISBNs typed by hand are tidied, and a book found later adds its own after them")
        book.metadata.title = "Quiet Engines, Renamed"
        expect(book.createdState == .detailsChanged, "a new title is a change of details only")
        book = created
        book.chapters[1].name = "The Night Shift"
        book.coverArtName = "cover.jpg"
        expect(book.createdState == .detailsChanged, "a chapter renamed and a new cover are changes of details only")
        book = created
        book.chapters.append(Chapter(name: "Three", files: [file("3.m4a", 60)]))
        expect(book.createdState == .audioChanged, "a file added changes the audio")
        book = created
        book.audiobookOptions.audio.passthrough.toggle()
        expect(book.createdState == .audioChanged, "other audio settings change the audio")

        let fm = FileManager.default
        let library = Library(root: fm.temporaryDirectory.appendingPathComponent("update-\(UUID().uuidString)", isDirectory: true))
        defer { try? fm.removeItem(at: library.root) }
        try? fm.createDirectory(at: library.root, withIntermediateDirectories: true)
        let doc = LibraryDocument(library: library)
        var made = created
        made.audiobookOptions.partStyle = .betweenFiles
        made.audiobookOptions.partCount = 1
        made.audiobookOptions.format = .m4b
        made.createdAs = made.createdKey
        let part = library.root.appendingPathComponent("Quiet Engines.m4b")
        fm.createFile(atPath: part.path, contents: Data())
        made.createdFiles = [part.path]
        doc.add(books: [made])
        let id = doc.data.books[0].id
        expect(!doc.canUpdateDetails(doc.data.books[0]), "an unchanged book has nothing to update")
        doc.edit { $0.books[0].metadata.title = "Quiet Engines, Renamed" }
        expect(doc.canUpdateDetails(doc.data.books[0]), "a book whose title changed since created can be updated in place")
        let notAudiobook = library.root.appendingPathComponent("notes.txt")
        fm.createFile(atPath: notAudiobook.path, contents: Data())
        doc.markCreated(id, files: [notAudiobook], key: nil)
        expect(!doc.canUpdateDetails(doc.data.books[0]), "a created file that isn't an audiobook of the book's format is never touched")
        doc.markCreated(id, files: [part], key: nil)
        try? fm.removeItem(at: part)
        expect(!doc.canUpdateDetails(doc.data.books[0]) && doc.data.books[0].createdState == .detailsChanged,
               "a book whose files were moved away is made again instead")
        doc.markCreated(id, files: [part], key: nil)
        expect(doc.data.books[0].createdState == .detailsChanged, "a stopped update keeps the book marked as changed")

        let base = library.root.appendingPathComponent("Out", isDirectory: true)
        let oldTitle = base.appendingPathComponent("Tomas Reyes/Quiet Engins", isDirectory: true)
        let outside = library.root.appendingPathComponent("Desktop", isDirectory: true)
        for folder in [oldTitle, outside] { try? fm.createDirectory(at: folder, withIntermediateDirectories: true) }
        AudiobookCreator.removeEmptyFolders([oldTitle, outside, base], inside: base)
        expect(!fm.fileExists(atPath: oldTitle.path) && !fm.fileExists(atPath: oldTitle.deletingLastPathComponent().path)
               && fm.fileExists(atPath: outside.path) && fm.fileExists(atPath: base.path),
               "an emptied old book folder and its author folder are removed, never the output folder or one outside it")
    }

    @MainActor private static func checkBookSuggestion() {
        func result(_ id: String, _ source: String, _ title: String, _ author: String, reader: String? = nil, cover: Bool = true) -> BookResult {
            BookResult(id: id, source: source, title: title, author: author, narrator: reader, genres: [], description: "",
                       copyright: "", coverURL: cover ? URL(string: "https://example.com/\(id).jpg") : nil)
        }
        expect(BookSuggestion.queries(title: "And Nora Kings", authors: ["Rhys Penrose"]) == ["And Nora Kings Rhys", "Rhys Penrose"]
               && BookSuggestion.queries(title: "Out of the Hollow Country", authors: ["R. J. Hale"]) == ["Out of the Hollow Country Hale", "R. J. Hale"],
               "the catalogues are asked for the title with the author's first name, then for the author")
        let anorak = [result("ol1", "Open Library", "Novels (Paper Saints / Anorak Kings)", "Rhys Penrose"),
                      result("ab1", "Apple Books", "Anorak Kings (Unabridged)", "Rhys Penrose"),
                      result("sk1", "Suomalainen Kirjakauppa", "Hello Kings and Queens!", "Rob Tanner")]
        expect(BookSuggestion.best(title: "And Nora Kings", authors: ["Rhys Penrose"], narrators: ["Marcus Oduya"], among: anorak)?.id == "ab1",
               "a misheard title is found by its letters and sound when the author agrees (And Nora Kings → Anorak Kings)")
        let symbol = [result("sk2", "Suomalainen Kirjakauppa", "Unohdettu", "Siri Halvorsen", reader: "Noora Kekäle"),
                      result("sk3", "Suomalainen Kirjakauppa", "Unohdettu merkki", "Tom Archer", reader: "Lasse Kuusela"),
                      result("sk4", "Suomalainen Kirjakauppa", "Unohdettu merkki", "Tom Archer", cover: false)]
        expect(BookSuggestion.best(title: "Unohdettu merkki", authors: ["Tim Archer"], narrators: ["Lasse Kuusela"], among: symbol)?.id == "sk3",
               "a misheard author still agrees by sound, and the edition read by the reader heard is taken")
        expect(BookSuggestion.best(title: "Defend Her", authors: ["Grant Ashby"], narrators: [],
                                   among: [result("a", "AudioSilo", "Defender", "Grant Ashby")])?.id == "a",
               "a title misheard as two words is found (Defend Her → Defender)")
        expect(BookSuggestion.best(title: "Anorak Kings", authors: ["Robert Burns"], narrators: [], among: anorak) == nil,
               "a title alike is no match when its author isn't the one heard")
        let hunts = [result("t1", "Apple Books", "The Hunt", "Ann Smith"), result("t2", "Open Library", "The Hunter", "Ann Smith")]
        let twins = [result("t1", "Apple Books", "The Hunt", "Ann Smith"), result("t3", "Open Library", "The Hunt", "Anne Smyth")]
        expect(BookSuggestion.best(title: "The Hunt", authors: ["Ann Smith"], narrators: [], among: hunts)?.id == "t1"
               && BookSuggestion.best(title: "The Hunt", authors: ["Ann Smith"], narrators: [], among: twins) == nil,
               "nothing is suggested when two different books are about as likely")
        expect(BookSuggestion.best(title: "Warlord, the walls of Carthage", authors: ["Bram Olafson"], narrators: [],
                                   among: [result("e", "Apple Books", "Warlord: The Walls of Carthage", "Bram Olafsen")])?.id == "e",
               "a title heard running on into its subtitle matches")
        expect(BookSuggestion.bookTitle("Keeper of the Nine Lanterns, A") == "A Keeper of the Nine Lanterns"
               && BookSuggestion.bookTitle("Anorak Kings (Unabridged)") == "Anorak Kings"
               && BookSuggestion.bookTitle("A Winter of Wolves (Part Two)") == "A Winter of Wolves"
               && BookSuggestion.bookTitle("GADGET FUTURE") == "Gadget Future"
               && BookSuggestion.bookAuthor("Whitlock, Anne, Anne Whitlock") == "Anne Whitlock",
               "a catalogue's title and author line are written as a book's")
        expect(BookSuggestion.best(title: "And Nora Kings, a Story", authors: ["Rhys Penrose"], narrators: [], among: anorak)?.id == "ab1",
               "what is said after a comma in the title heard may be left off")
        expect(BookSuggestion.best(title: "Warlord, the Walls of Carthage", authors: ["Bram Olafson"], narrators: [],
                                   among: [result("em", "Apple Books", "Warlock", "Bram Olafsen")]) == nil,
               "a subtitle after the comma isn't left off, so the short title before it doesn't match by sound alone")
        let thornbury = [result("ob", "AudioSilo", "Accession", "Celia Thornbury")]
        expect(BookSuggestion.best(title: "Ascension", authors: ["Celia Thornbury"], narrators: [], among: thornbury) != nil
               && BookSuggestion.best(title: "Ascension", authors: ["Celia Thornbury"], narrators: [], among: thornbury,
                                      least: BookSuggestion.closeTitleByAuthor) == nil,
               "among all of an author's books a title must be closer (Ascension isn't Accession)")
        let wolves = [result("p2", "AudioSilo", "A Winter of Wolves (Part Two)", "Edwin T.T. Marchbank", reader: "Rolf Degrasse"),
                      result("p0", "AudioSilo", "A Winter of Wolves", "Edwin T.T. Marchbank", reader: "Rolf Degrasse")]
        expect(BookSuggestion.best(title: "A Winter of Wolves", authors: ["Edwin T. T. Marchbank"], narrators: ["Rolf De Grasse"], among: wolves)?.id == "p0",
               "the edition titled as heard is taken over a part of it")
        let recordings = [CatalogRecording(id: "abr", narrators: ["Gareth Lowe"], minutes: 384, year: 2012, publisher: "", chapterCount: 5),
                          CatalogRecording(id: "full", narrators: ["Gareth Lowe"], minutes: 1052, year: 2012, publisher: "", chapterCount: 121)]
        expect(BookSuggestion.recording(recordings, bookSeconds: 1060 * 60)?.id == "full"
               && BookSuggestion.recording(recordings, bookSeconds: 720 * 60) == nil,
               "only a recording as long as the book (within 2%) gives its chapter list")
        var metadata = Metadata(title: "Typed Title")
        let heard = HeardOpening(title: "And Nora Kings", authors: ["Rhys Penrose"], narrators: ["Marcus Oduya"], edition: .unabridged)
        var picked = result("ab1", "Apple Books", "Anorak Kings (Unabridged)", "Rhys Penrose", reader: "Someone Else")
        picked.description = "A story."
        picked.year = 2005
        let sources = metadata.fill(from: picked, heard: heard)
        var lower = Metadata()
        _ = lower.fill(from: result("ol", "Open Library", "The other side of night", "Frederik Vahn"),
                       heard: HeardOpening(title: "The Other Side of Night", authors: ["Frederick Vane"]))
        expect(lower.title == "The Other Side of Night", "a library's title in small letters is written as heard")
        expect(metadata.title == "Typed Title" && metadata.author == "Rhys Penrose" && metadata.narratedBy == "Marcus Oduya"
               && metadata.edition == .unabridged && metadata.description == "A story." && metadata.year == 2005
               && sources[.title] == nil && sources[.author] == "Apple Books" && sources[.narrator] == ChapterState.listeningSource,
               "using the suggested book fills only what is empty, the reader as heard")

        let fm = FileManager.default
        let library = Library(root: fm.temporaryDirectory.appendingPathComponent("suggest-\(UUID().uuidString)", isDirectory: true))
        defer { try? fm.removeItem(at: library.root) }
        let doc = LibraryDocument(library: library)
        var opening = heard
        opening.suggested = picked
        opening.chapterList = CatalogueChapterList(source: "AudioSilo", recording: "Marcus Oduya · 3 min",
                                                   marks: ["Opening", "Anorak", "Lantern"].enumerated().map { SourceChapter(title: $1, start: Double($0) * 60, duration: 60) })
        var files = (1...3).map { file("\($0).m4a", 60) }
        files[0].heard = HeardInFile(language: "en_US", headings: [], opening: opening)
        doc.add(books: [Book(metadata: Metadata(), chapters: files.enumerated().map { Chapter(name: "Track \($0 + 1)", files: [$1]) })])
        let id = doc.data.books[0].id
        expect(doc.suggestedBook(for: doc.data.books[0])?.id == "ab1" && doc.suggestedChapters(for: doc.data.books[0]) != nil,
               "a book heard and looked up offers the suggested book and its chapter list")
        let detecting = AppSettings.shared.detectBookDetails
        AppSettings.shared.detectBookDetails = false
        expect(doc.suggestedBook(for: doc.data.books[0]) == nil && doc.suggestedChapters(for: doc.data.books[0]) == nil
               && doc.heardDetails(for: doc.data.books[0]) == nil,
               "with detecting turned off in Settings, nothing detected from the book is offered")
        AppSettings.shared.detectBookDetails = detecting
        let said = TryListen.heardWords("Anorak Kings by Rhys Penrose read by Marcus Oduya chapter one")
        let english = ChapterListener.Language(locale: Locale(identifier: "en_US"), name: "English", installed: true)
        expect(ChapterListener.heard(said, language: english).opening != nil
               && ChapterListener.heard(said, language: english, detectOpening: false).opening == nil,
               "with detecting turned off, listening doesn't look for the title, author and reader")
        if let list = doc.suggestedChapters(for: doc.data.books[0]) {
            doc.edit { d in doc.use(list, .onOwn, in: &d.books[0]) }
        }
        expect(doc.data.books[0].chapters.map(\.name) == ["Opening", "Anorak", "Lantern"] && doc.data.books[0].chapterSource == "AudioSilo"
               && doc.suggestedChapters(for: doc.data.books[0]) == nil,
               "the chapter list names as many chapters, and isn't offered again once used")
        doc.setSuggestedBookAside(inBook: id)
        expect(doc.suggestedBook(for: doc.data.books[0]) == nil, "a book set aside as not this book isn't offered again")
    }

    private static func checkOpenings() {
        func words(_ text: String, from start: Double = 0) -> [HeardWord] {
            text.split(separator: " ").enumerated().map { i, word in
                HeardWord(String(word), start: start + Double(i) * 0.33, end: start + Double(i) * 0.33 + 0.3)
            }
        }
        let english = OpeningSpotter.opening(in: words("Penguin Random House Audio Presents. Save the Goose Girl. The Tales of Wendmoor. by Marian T. Holloway and Owen Gary. Read for you by Colin Avery. Chapter one. In a cellar"),
                                             before: nil, language: "en_US")
        expect(english?.title == "Save the Goose Girl" && english?.authors ?? [] == ["Marian T. Holloway", "Owen Gary"] && english?.narrators ?? [] == ["Colin Avery"],
               "an English opening gives the title, both authors and the reader (got \(english?.summary ?? "nothing"))")
        let own = OpeningSpotter.opening(in: words("This is Audible. The Long Way Home by Anna Maria de la Cruz, read by the author."), before: nil, language: "en")
        expect(own?.title == "The Long Way Home" && own?.authors ?? [] == ["Anna Maria de la Cruz"] && own?.narrators ?? [] == ["Anna Maria de la Cruz"],
               "“Title by Author, read by the author” gives the title and the author as the reader (got \(own?.summary ?? "nothing"))")
        let marked = OpeningSpotter.opening(in: words("Myrskylyhty. Kirjoittanut Aarni Vuorela. Lukija Pertti Vainio."), before: nil, language: "fi_FI")
        expect(marked?.title == "Myrskylyhty" && marked?.authors ?? [] == ["Aarni Vuorela"] && marked?.narrators ?? [] == ["Pertti Vainio"],
               "a Finnish opening with kirjoittanut and lukija is read (got \(marked?.summary ?? "nothing"))")
        let colon = OpeningSpotter.opening(in: words("Aarni Vuorela: Myrskylyhty. Lukijana toimii Pertti Vainio ja Leila Hovi."), before: nil, language: "fi")
        expect(colon?.title == "Myrskylyhty" && colon?.authors ?? [] == ["Aarni Vuorela"] && colon?.narrators ?? [] == ["Pertti Vainio", "Leila Hovi"],
               "“Author: Title” with two readers is read (got \(colon?.summary ?? "nothing"))")
        // Openings as the recogniser heard them on real audiobooks: the publisher, a lead-in and
        // ", a … novel" aren't the title; a title heard in lowercase or capitals is written as one;
        // "Red View by" is the reader misheard; the copyright notice spells the author better but
        // isn't the title; "A Novel", "Book one of …" and a cassette's side aren't titles either.
        let real: [(String, String, String?, [String], [String])] = [
            ("en", "This is Audible. Audible Frontiers presents Grey Coats, written by Paul Varnie, narrated by Sam Whitcombe.",
             "Grey Coats", ["Paul Varnie"], ["Sam Whitcombe"]),
            ("en", "Penguin Random House audio presents a river of glass by Hugh Calloway, read for you by Owen Lacey. To Harriet.",
             "A River of Glass", ["Hugh Calloway"], ["Owen Lacey"]),
            ("en", "Clipper Audio presents an unabridged recording of The Cartographer by Ross K. May. Narrated by Graham Tulley. This work is copyrighted 2006 by Ross K. Mayne.",
             "The Cartographer", ["Ross K. Mayne"], ["Graham Tulley"]),
            ("en", "Penguin Random House Audio presents Cold Harbor, a Sam Kestrel novel by Grant Ashby. Red View by Adam Rusk. For Nora and Bea. My crew.",
             "Cold Harbor", ["Grant Ashby"], ["Adam Rusk"]),
            ("en", "THE CROWN OF Meridian. A Novel. By Rory MacAlister. Narrated by Felix Hartley. Copyright 2012 by Rory McAllister.",
             "The Crown of Meridian", ["Rory McAllister"], ["Felix Hartley"]),
            ("en", "This is Audible. Audible Studios presents Hold Fast, a novel, written by Paul Varney narrated by Sam Whitcombe. Marlow Syndrome.",
             "Hold Fast", ["Paul Varney"], ["Sam Whitcombe"]),
            ("en", "Penguin Random House Audio presents the Silent Hour, a Sam Kestrel novel by Grant Ashby, read for you by Roy Castell. Long ago in our valley,",
             "The Silent Hour", ["Grant Ashby"], ["Roy Castell"]),
            ("en", "Brilliant audio presents the unabridged recording of. Point of Launch by Nicholas Prune, performed by Colin Avery.",
             "Point of Launch", ["Nicholas Prune"], ["Colin Avery"]),
            ("en", "The Tomb of Ashes. A Novel by Rory MacAlister. Narrated by Felix Hartley.",
             "The Tomb of Ashes", ["Rory MacAlister"], ["Felix Hartley"]),
            ("en", "Audible Inc. and Harlequin, present Night Vows, Book One, The Waking. By Celia Thornbery. Read by Grace Penhallow.",
             "The Waking", ["Celia Thornbery"], ["Grace Penhallow"]),
            ("en", "Out of the hollow country by r j Hale, all rights reserved 1952 by r j Hale. This recording of the reading of out of the hollow country was published by arrangement",
             "Out of the Hollow Country", ["R. J. Hale"], []),
            ("en", "Audible Frontiers presents the fall of Caldera. Written by Neil Stanmore, and read by Hugo Bellamy. On the day the Fleet went off to war,",
             "The Fall of Caldera", ["Neil Stanmore"], ["Hugo Bellamy"]),
            ("en", "Milo Fenwick's Curious Salvage Bureau, written and read by Gerald Pomfrey.",
             "Milo Fenwick's Curious Salvage Bureau", ["Gerald Pomfrey"], ["Gerald Pomfrey"]),
            ("en", "This is Audible. Random Health Audio presents Forty Days of Rain, by K.T. Marlowe, read for you by Tessa Langley.",
             "Forty Days of Rain", ["K.T. Marlowe"], ["Tessa Langley"]),
            ("en", "Books on tape presents a Winter of Wolves. Book one of the song of Salt and Stone, by Edwin T. T. Marchbank, read by Rolf De Grasse.",
             "A Winter of Wolves", ["Edwin T. T. Marchbank"], ["Rolf De Grasse"]),
            ("en", "Random house audio presents a dance of herons, book 4 of A Song of Salt and Stone, by Edwin T. T. Marchbank. Read for you by Owen Lacey.",
             "A Dance of Herons", ["Edwin T. T. Marchbank"], ["Owen Lacey"]),
            ("en", "Drifters by Carl R. Vantz. published by G.P. Putnam Sons. Copyright 1991 by Hollin Incorporated All Rights Reserved. The author's Dedication.",
             "Drifters", ["Carl R. Vantz"], []),
            ("en", "Presents an unabridged recording of \"the road to Marisol\" by hugh Calloway, narrated by Peter Lindgren. This book is copyrighted 1983 and 1984 by Brightwater NV.",
             "The Road to Marisol", ["Hugh Calloway"], ["Peter Lindgren"]),
            ("en", "Hugh Calloway. William Morrow and Co. Inc. New York. Copyright 1994 by Hugh Calloway. A note from Hugh Calloway. One day in 1981 or 1982,",
             nil, ["Hugh Calloway"], []),
            ("en", "A village called Ember by hugh calloway, read by Shawn Talbot. I did a lot of fishing when I first moved into Low Fell House,",
             "A Village Called Ember", ["Hugh Calloway"], ["Shawn Talbot"]),
            ("en", "Side one r c 40217, the near edge of night by Frederick vane, read by rick vane, read by rick rowley. This book contains 289 pages on six sides.",
             "The Near Edge of Night", ["Frederick Vane"], ["Rick Rowley"]),
            ("en", "From the studios of books in motion in Spokane, Washington, this is Marisa Doyle, reading Silver Duke, by Christine Varela. Now, let's begin with Silver Duke, chapter one.",
             "Silver Duke", ["Christine Varela"], []),
            ("fi", "WSOY:n äänikirja Aarni Vuorela myrskylyhty lukija toivo Rinne levy yksi",
             "Myrskylyhty", ["Aarni Vuorela"], ["Toivo Rinne"]),
            ("fi", "Tammen äänikirja 2 0 16 Veli Kaartinen nappi Noora äänitys Kaikula Tampere kertoja Jari Lounela Eetu lle Kaisalle jannelle",
             "Nappi Noora", ["Veli Kaartinen"], ["Jari Lounela"]),
            ("fi", "Kari Vuoristo harmaa kortteli kustantaja Crime time lukija toivo Rinne henkilöitä tapahtumat ovat keksittyjä maanantai 3. 2.",
             "Harmaa kortteli", ["Kari Vuoristo"], ["Toivo Rinne"]),
            ("fi", "Sanna lehtonen ja Riitta Salo kirje kukkaruukun alla kustantaja Bašar 2 0 19 lukija Elina Hovila Lontoo 2 0 16 nainen",
             "Kirje kukkaruukun alla", ["Sanna Lehtonen", "Riitta Salo"], ["Elina Hovila"]),
            ("fi", "Marjut Kivelä tuulen laulu äänikirjan on julkaissut kustannusosakeyhtiö Otava vuonna 2 0 15 lukijat Marjut Kivelä ja Pentti Uusitalo lukijalle lähes",
             "Tuulen laulu", ["Marjut Kivelä"], ["Marjut Kivelä", "Pentti Uusitalo"]),
            ("fi", "Tammen äänikirja Erik Lindvall seuraaja äänitys Kaikula Tampere 2 0 17 kertoja Jukka TK Rantala vasta kun ensimmäinen",
             "Seuraaja", ["Erik Lindvall"], ["Jukka TK Rantala"]),
            ("fi", "Tammen äänikirja Leena Aaltola hopea kello kertojana näyttelijä Anni Kuusela Holm ensimmäinen Iida Harju dekkari",
             "Hopea kello", ["Leena Aaltola"], ["Anni Kuusela"]),
            ("fi", "Tammen äänikirja Veli Kaartinen Ainon kaukoputki äänitys Kaikula Tampere 2 0 11 kertoja Kalle granqvist",
             "Ainon kaukoputki", ["Veli Kaartinen"], ["Kalle Granqvist"]),
            ("fi", "Helmi Kataja hopeinen kreivitär tammen äänikirja lukija Paula Heikura edellisten tytär",
             "Hopeinen kreivitär", ["Helmi Kataja"], ["Paula Heikura"]),
            ("fi", "Nightwalker kirjoittanut Sami lukija Juha-Matti Laaksola", nil, [], ["Juha-Matti Laaksola"]),
        ]
        let wrong = real.compactMap { language, said, title, authors, narrators -> String? in
            let found = OpeningSpotter.opening(in: words(said), before: nil, language: language)
            return found?.title == title && found?.authors ?? [] == authors && found?.narrators ?? [] == narrators
                ? nil : "\(title ?? "?"): got \(found?.summary ?? "nothing")"
        }
        expect(wrong.isEmpty, "openings heard on real audiobooks give their title, author and reader (\(wrong.joined(separator: "; ")))")
        let text = words("Chapter one. The letter was written by Thomas Reed and read by Anna Hall that evening.", from: 5)
        expect(OpeningSpotter.opening(in: text, before: 5, language: "en") == nil
               && OpeningSpotter.opening(in: words("She stood by the river and waited by the old mill."), before: nil, language: "en") == nil,
               "the book's own text isn't taken for an opening: nothing after the first heading, nothing without names")
        let opening = HeardOpening(title: "Myrskylyhty", authors: ["Aarni Vuorela"], narrators: ["Pertti Vainio"])
        var metadata = Metadata(title: "Myrskylyhty (CD)", author: "")
        metadata.fill(from: opening)
        expect(metadata.title == "Myrskylyhty (CD)" && metadata.author == "Aarni Vuorela" && metadata.narratedBy == "Pertti Vainio"
               && opening.filling(metadata) == nil, "details heard fill only what is empty")
        let whole = OpeningSpotter.opening(in: words("This is the unabridged recording of The Long Way Home, written by Anna Hall. Narrated by Tom Reed."),
                                           before: nil, language: "en")
        let short = OpeningSpotter.opening(in: words("An abridged production. Read by Tom Reed."), before: nil, language: "en")
        let alone = OpeningSpotter.opening(in: words("Random House Audio. This recording is unabridged."), before: nil, language: "en")
        var edited = Metadata(title: "A", author: "B", narratedBy: "C")
        edited.fill(from: whole ?? HeardOpening())
        var chosen = Metadata(edition: .abridged)
        chosen.fill(from: HeardOpening(edition: .unabridged))
        expect(whole?.edition == .unabridged && short?.edition == .abridged && alone?.edition == .unabridged && alone?.title == nil
               && english?.edition == nil && edited.edition == .unabridged && chosen.edition == .abridged,
               "“unabridged” or “abridged” said at the start gives the edition, also said alone, and an edition already chosen is kept")
        // A chapter's own title, said between the heading and a long pause.
        func timed(_ parts: [(String, Double)]) -> [HeardWord] {
            var at = 0.2
            return parts.map { text, pauseAfter in
                let word = HeardWord(text, start: at, end: at + 0.3)
                at += 0.3 + pauseAfter
                return word
            }
        }
        func firstHeading(_ words: [HeardWord]) -> HeardChapter? {
            var spotter = LiveChapterSpotter(language: "en_US")
            spotter.begin(at: 0)
            spotter.add(words)
            spotter.end()
            return spotter.candidates.first
        }
        let running = [("The", 0.0), ("rain", 0.0), ("came", 0.0), ("down", 0.0), ("hard", 0.0), ("on", 0.0), ("us.", 0.4), ("The", 0.0), ("road", 0.0), ("was", 0.0), ("long.", 0.3), ("We", 0.0), ("walked", 0.0), ("on", 0.0), ("together.", 0.3)]
        let titledChapter = firstHeading(timed([("Chapter", 0.0), ("one.", 0.5), ("Mustering.", 2.1)] + running))
        let twoSentences = firstHeading(timed([("Chapter", 0.0), ("3.", 0.4), ("Beside", 0.0), ("a", 0.0), ("sleeping", 0.0), ("well.", 0.7), ("Or", 0.0), ("possibly", 0.0), ("cheese.", 2.5)] + running))
        let untitled = firstHeading(timed([("Chapter", 0.0), ("one.", 1.6), ("Mark", 0.0), ("left", 0.0), ("the", 0.0), ("house", 0.0), ("early.", 0.4)] + running))
        var some = [HeardChapter](), most = [HeardChapter]()
        for n in 1...10 {
            var chapter = HeardChapter(title: "Chapter \(n)", start: Double(n) * 600, heard: "", number: n)
            chapter.spokenTitle = n <= 2 ? "He was dead" : nil
            some.append(chapter)
            chapter.spokenTitle = n <= 7 ? "Title \(n)" : nil
            most.append(chapter)
        }
        let named = ChapterSpotter.marks(most, bookLength: 9000, spokenTitles: ChapterSpotter.hasSpokenTitles(most)).map(\.title)
        expect(titledChapter?.spokenTitle == "Mustering" && twoSentences?.spokenTitle == "Beside a sleeping well. Or possibly cheese"
               && untitled != nil && untitled?.spokenTitle == nil,
               "a chapter's title is the words between its heading and a long pause; a chapter that goes straight into its text has none (got \(titledChapter?.spokenTitle ?? "nil"), \(twoSentences?.spokenTitle ?? "nil"), \(untitled?.spokenTitle ?? "nil"))")
        expect(!ChapterSpotter.hasSpokenTitles(some) && ChapterSpotter.hasSpokenTitles(most) && named.contains("Chapter 1: Title 1") && named.contains("Chapter 9"),
               "chapters are named with their titles only in a book where most have one (got \(named.prefix(2)))")
        // A real book without chapter titles: the reader pauses after the first sentence of most chapters.
        let openings = ["Jos kerran piti valita niin talo ja verstas myytäisiin yhdessä mutta ovea ei suljettu", nil, nil, nil,
                        "Tuuli riepotti pihan koivuja ja Korhosen olisi pitänyt jo lähteä kotiin kahville",
                        "Kevään ensimmäinen lämmin päivä houkutteli Oskarin ulos ennen aamiaista",
                        "Kesän aikana Eetu oli oppinut uimaan selkää", nil,
                        "Onko tämä suurempi huusi Eetu nostettuaan verkosta toisen ahvenen rannan kivellä",
                        "Sinä keväänä jäät lähtivät jo huhtikuun alussa", "Aika on kaikkein kallein yhteinen omaisuus",
                        "Kun Liisa kertoi Pekalle että he muuttaisivat koko talveksi kaupunkiin Pekalle tuli heti ikävä",
                        "Matias ei ollut kertonut Liisalle matkasta etukäteen",
                        "Korhosen kahvilakko oli kestänyt kolme päivää ja hän istui taas tutulla penkillä"]
        let sentences = openings.enumerated().map { n, said in
            var chapter = HeardChapter(title: "Luku \(n + 1)", start: Double(n) * 600, heard: "", number: n + 1)
            chapter.spokenTitle = said
            return chapter
        }
        expect(!ChapterSpotter.hasSpokenTitles(sentences),
               "chapters aren't named with their first sentences: a book has titles only when most chapters have a short one")
        // Misheard names put right from names known (NameMatcher).
        let known = ["Stephen King", "Niklas Kroon", "Owen Garrity", "Colin Avery", "Marian T. Holloway", "Anna Hall", "Aarni Vuorela"]
        let king = NameMatcher.closest(to: "Steeven Kink", among: known, atLeast: NameMatcher.sameTitle), kroon = NameMatcher.closest(to: "Nicholas Prune", among: known, atLeast: NameMatcher.sameTitle)
        let garrity = NameMatcher.closest(to: "Owen Gary", among: ["Marian T. Holloway", "Owen Garrity"], atLeast: NameMatcher.sameTitle)
        expect(king == "Stephen King" && kroon == "Niklas Kroon" && garrity == "Owen Garrity",
               "a misheard name is the known name closest in sound (got \(king ?? "nil"), \(kroon ?? "nil"), \(garrity ?? "nil"))")
        expect(NameMatcher.closest(to: "Colin Avery", among: known, atLeast: NameMatcher.sameTitle) == nil && NameMatcher.closest(to: "Maria Lopez", among: known, atLeast: NameMatcher.sameTitle) == nil
               && NameMatcher.closest(to: "Marian Holloway", among: known, atLeast: NameMatcher.sameTitle) == "Marian T. Holloway"
               && NameMatcher.closest(to: "Ann Hall", among: ["Anna Hall", "Anne Hall"], atLeast: NameMatcher.sameTitle) == nil,
               "a name written right or unlike any isn't changed, an initial left out is put back, and two as close give none")
        var spelled = HeardOpening(title: "Point of Launch", authors: ["Nicholas Prune"], narrators: ["Colin Avery"])
        spelled.spell(authors: ["Niklas Kroon"], narrators: ["Colin Avery"], from: "Open Library")
        var back = spelled
        back.spellAsHeard()
        var names = KnownNames()
        let fresh = names.remember(authors: ["Niklas Kroon", "niklas kroon", "Anonymous"], narrators: ["Colin Avery"])
        expect(spelled.authors == ["Niklas Kroon"] && spelled.heardAuthors ?? [] == ["Nicholas Prune"] && spelled.heardNarrators == nil
               && spelled.spellingFrom == "Open Library" && back.authors == ["Nicholas Prune"] && back.spellingFrom == nil
               && fresh && names.authors == ["Niklas Kroon"] && !names.remember(authors: ["Niklas Kroon"]),
               "a spelling put in keeps the name as heard beside it and can be taken back; names are remembered once, full names only")
        let samples = ["sv": "Boken. Skriven av Anna Berg. Uppläst av Karl Lind.", "no": "Boken. Skrevet av Anna Berg. Lest av Karl Lind.",
                       "da": "Bogen. Skrevet af Anna Berg. Læst af Karl Lind.", "de": "Das Buch. Geschrieben von Anna Berg. Gelesen von Karl Lind.",
                       "nl": "Het Boek. Geschreven door Anna Berg. Voorgelezen door Karl Lind.", "fr": "Le Livre. Écrit par Anna Berg. Lu par Karl Lind.",
                       "es": "El Libro. Escrito por Anna Berg. Narrado por Karl Lind.", "it": "Il Libro. Scritto da Anna Berg. Letto da Karl Lind."]
        let missed = OpeningSpotter.knownLanguages.filter { $0 != "en" && $0 != "fi" }.filter { language in
            let found = OpeningSpotter.opening(in: words(samples[language] ?? ""), before: nil, language: language)
            return found?.authors ?? [] != ["Anna Berg"] || found?.narrators ?? [] != ["Karl Lind"]
        }
        expect(missed.isEmpty, "every language in the table finds an opening in its own words (missed: \(missed.joined(separator: ", ")))")
    }

    static func run() -> Int32 {
        checkPlatform()
        checkRules()
        // Called from the app's start, on the main thread.
        checkLibraryDocument()
        checkEarlierLibrary()
        checkPreparation()
        checkAddingAgain()
        checkSourceCleanup()
        checkWindowMinimum()
        checkEmptyBookWindow()
        checkSheetFitsWindow()
        checkFolderRenaming()
        checkRipJournal()
        checkPictureSize()
        checkStagingFolderMove()
        checkLibraryBrowsing()
        checkLibraryCheckup()
        checkHomeServer()
        checkPlayerSeek()
        checkEarlierNames()
        checkHelp()
        waitForWork {
            await checkQueuedAdds()
            await checkTwoDrives()
            checkEarlierRipText()
            await checkPauses()
            await checkLoudness()
            await checkMissedSpeech()
            await checkWhisperModels()
            await checkMovedWhileHeard()
            checkWrittenSearch()
            checkOneTintedCreate()
            checkReachAndPlace()
            checkOneMeaningEach()
            checkReadable()
            await checkEarlierRipSet()
            checkDetailCompleteness()
        checkFinishWording()
            checkCoverThumbnails()
            checkRemoveChoices()
            checkEmptyLibrary()
            checkCataloguesLabel()
            checkCardClick()
            checkFetchOnCover()
            checkNarrowWindow()
            checkCardBadges()
            checkListeningPlan()
            checkSettingsStore()
            await checkEarlierRips()
            await checkPlugins()
            await checkLent()
            await checkReview()
            do { try await checkEngine() } catch { expect(false, "engine: \(error.localizedDescription)") }
        }
        print(failures == 0 ? "All checks passed." : "\(failures) check(s) failed.")
        return failures == 0 ? 0 : 1
    }

    private static func catalogueResult(_ id: String, _ source: String, _ title: String, _ author: String, reader: String? = nil) -> BookResult {
        BookResult(id: id, source: source, title: title, author: author, narrator: reader, genres: [], description: "",
                   copyright: "", coverURL: URL(string: "https://example.com/\(id).jpg"))
    }

    /// Preparing added books and reviewing them once:
    /// the record on the book, the opening heard alone, a match from tags.
    @MainActor private static func checkPreparation() {
        let result = catalogueResult
        // A library saved before: the match on the opening is the book's.
        var opening = HeardOpening(title: "Anorak Kings", authors: ["Rhys Penrose"])
        opening.suggested = result("ab1", "Apple Books", "Anorak Kings", "Rhys Penrose", nil)
        opening.lookedUp = true
        var first = file("1.m4a", 60)
        first.heard = HeardInFile(language: "en_US", headings: [], opening: opening)
        var book = Book(metadata: Metadata(), chapters: [Chapter(name: "Track 1", files: [first])])
        expect(book.prepared.suggested?.id == "ab1" && book.prepared.lookedUp == true, "a match kept with the opening is still the book's")
        book.preparation = BookPreparation()
        expect(book.prepared.suggested == nil, "the book's own record outranks the opening's")

        // Only the opening heard: the file still wants analysing.
        var only = HeardInFile(language: "en_US", headings: [])
        only.titles = true
        only.version = HeardInFile.currentVersion
        only.openingOnly = true
        first.heard = only
        let chapters = [Chapter(name: "Track 1", files: [first])]
        expect(!only.isCurrent && ChapterSpotter.heardInBook(chapters) == nil && ChapterSpotter.heardBefore(chapters, language: "en_US").unheard == [0],
               "a file whose opening alone was heard isn't analysed yet")
        only.opening = opening
        first.heard = only
        expect(ChapterSpotter.opening(inBook: [Chapter(name: "Track 1", files: [first])])?.title == "Anorak Kings",
               "the opening heard alone is the book's opening")

        // Tags are written, not misheard: stricter than a title heard.
        let emma = [result("e1", "AudioSilo", "Emma", "Jane Austen", nil), result("e2", "AudioSilo", "Emma", "Margaret Ellery", nil)]
        expect(BookSuggestion.bestForTags(title: "Emma", author: "Jane Austen", among: emma)?.id == "e1", "a tagged title and author find their book")
        expect(BookSuggestion.bestForTags(title: "Emma", author: "", among: emma) == nil, "a tagged title two different books carry finds neither")
        expect(BookSuggestion.bestForTags(title: "Emma", author: "", among: [emma[0]])?.id == "e1", "a tagged title only one book carries finds it")
        expect(BookSuggestion.bestForTags(title: "Emma Watson", author: "", among: [emma[0]]) == nil, "without an author the title must be the same")

        // Nothing to offer, no review.
        var done = Book(metadata: Metadata(title: "T", author: "A"), chapters: chapters)
        done.coverArtName = "c.jpg"
        expect(!done.reviewOffers(headings: 0) && done.reviewOffers(headings: 3), "a complete book with nothing found has nothing to review")
        done.coverArtName = nil
        expect(done.reviewOffers(headings: 0), "a book lacking its cover is reviewed even when nothing was found")
        let marks = [SourceChapter(title: "One", start: 0, duration: 60), SourceChapter(title: "Two", start: 60, duration: 45)]
        expect(CatalogueChapterList(source: "AudioSilo", recording: "", marks: marks).seconds == 105
               && CatalogueChapterList(source: "AudioSilo", recording: "", marks: [SourceChapter(title: "One", start: 0, duration: 0)]).seconds == nil,
               "a chapter list's length is where its last chapter ends, when its chapters have lengths")

        let fm = FileManager.default
        let library = Library(root: fm.temporaryDirectory.appendingPathComponent("prepare-\(UUID().uuidString)", isDirectory: true))
        defer { try? fm.removeItem(at: library.root) }
        let doc = LibraryDocument(library: library)
        // A tagged book with no opening gets a suggestion.
        doc.add(books: [Book(metadata: Metadata(title: "Emma", author: "Jane Austen"),
                             chapters: [Chapter(name: "Track 1", files: [file("e.m4a", 60)])])])
        let tagged = doc.data.books[0].id
        var match = result("e1", "AudioSilo", "Emma", "Jane Austen", nil)
        match.year = 1815
        doc.keepLookup(match, answered: true, inBook: tagged)
        expect(doc.suggestedBook(for: doc.data.books[0])?.id == "e1" && doc.data.books[0].preparation?.lookedUp == true,
               "a book with no opening heard carries the match found for its tags")
        doc.edit { $0.books[0].metadata.comments = "x" }
        doc.undo()
        expect(doc.suggestedBook(for: doc.data.books[0])?.id == "e1", "Undo of another edit doesn't lose the match")
        doc.setSuggestedBookAside(inBook: tagged)
        expect(doc.suggestedBook(for: doc.data.books[0]) == nil && doc.data.books[0].preparation?.notThisBook == true,
               "Not This Book is kept on the book")
        var other = result("e9", "AudioSilo", "Emma", "Jane Austen", nil)
        other.year = 1816
        doc.keepLookup(other, answered: true, inBook: tagged)
        expect(doc.suggestedBook(for: doc.data.books[0])?.id == "e9", "another match found for the book is offered afresh")

        // The language question is asked once, for the books whose sound told nothing.
        let a = Book(metadata: Metadata(), chapters: chapters), b = Book(metadata: Metadata(), chapters: chapters)
        var c = Book(metadata: Metadata(), chapters: chapters)
        c.metadata.language = "fi"
        expect(LibraryDocument.needsLanguage([a, b, c, Book()], guessed: [a.id: "en"]) == [b.id],
               "only books with audio, no language of their own and none told from their sound are asked about")

        // Ready to review needs both passes.
        doc.add(books: [Book(metadata: Metadata(), chapters: [Chapter(name: "Track 1", files: [file("p.m4a", 60)])])])
        let id = doc.data.books.last!.id, fileID = doc.data.books.last!.chapters[0].files[0].id
        var heardOpening = HeardInFile(language: "en_US", headings: [], opening: HeardOpening(title: "Quiet Engines", authors: ["Tomas Reyes"]))
        heardOpening.openingOnly = true
        doc.keepHeard(heardOpening, likeFile: fileID)
        doc.chapterHearing.joinAutomatic(id)
        expect(doc.chapterHearing.probably(doc.data.books.last!) == "Probably “Quiet Engines” by Tomas Reyes",
               "a book being prepared says what was heard at its start")
        doc.keepLookup(result("q1", "AudioSilo", "Quiet Engines (Unabridged)", "Reyes, Tomas, Tomas Reyes", nil), answered: true, inBook: id)
        expect(doc.chapterState(of: doc.data.books.last!) != .toReview && !doc.booksToReview.contains(id),
               "a book looked up but not analysed for chapters isn't ready to review")
        expect(doc.chapterHearing.probably(doc.data.books.last!) == "Probably “Quiet Engines” by Tomas Reyes",
               "a book being prepared says what it was recognised as, written as a book's title and author")
        var whole = HeardInFile(language: "en_US", headings: [HeardChapter(title: "Chapter 1", start: 0, heard: "chapter one", number: 1)])
        whole.titles = true
        whole.version = HeardInFile.currentVersion
        doc.keepHeard(whole, likeFile: fileID)
        doc.chapterHearing.showFound([id])
        doc.namesBeingChecked.insert(id)
        let whileLooking = doc.booksToReview.contains(id) || doc.chapterState(of: doc.data.books.last!) == .toReview
        doc.settleReview(ofBook: id)
        let unsettled = doc.data.books.last!.preparation?.awaitsReview
        doc.namesBeingChecked.remove(id)
        doc.settleReview(ofBook: id)
        expect(!whileLooking && unsettled == nil, "a book still being looked up isn't ready to review yet")
        expect(doc.booksToReview.contains(id) && doc.data.books.last!.metadata.title.isEmpty && doc.data.books.last!.preparation?.awaitsReview == true
               && !doc.chapterHearing.automatic.contains(id),
               "analysed and looked up, the book is ready to review, and nothing was filled in")
        // Nothing to offer, no review.
        var complete = Book(metadata: Metadata(title: "Done", author: "A. Writer"), chapters: [Chapter(name: "Track 1", files: [file("d.m4a", 60)])])
        complete.coverArtName = "c.jpg"
        var silent = HeardInFile(language: "en_US", headings: [])
        silent.titles = true
        silent.version = HeardInFile.currentVersion
        complete.chapters[0].files[0].heard = silent
        doc.add(books: [complete])
        doc.chapterHearing.joinAutomatic(complete.id)
        doc.chapterHearing.showFound([complete.id])
        doc.settleReview(ofBook: complete.id)
        expect(!doc.chapterHearing.toReview.contains(complete.id) && doc.data.books.last!.preparation?.awaitsReview != true,
               "a prepared book with nothing found and nothing missing never enters the review")
        doc.chapterHearing.turnDown(id)
        doc.edit { $0.books[0].metadata.comments = "y" }
        expect(!doc.chapterHearing.toReview.contains(id), "a book whose review was turned down doesn't come back")
        doc.undo()
    }

    /// The Review sheet's rules: what its chapter menu offers, and Use and Next as one Undo step.
    @MainActor private static func checkReview() async {
        typealias C = ReviewChapterChoice
        func choices(_ h: Int, _ l: Int?, _ c: Int, _ e: CatalogueChapters.Existing, _ warn: Bool = false) -> [C] {
            ReviewChapters.choices(headings: h, listCount: l, chapterCount: c, existing: e, concerns: warn)
        }
        expect(choices(14, 14, 2, .perFile) == [.analysedWithNames, .analysed, .catalogue, .keep], "review: counts agree, so the catalogue's names on the chapters found come first")
        expect(choices(14, 20, 2, .perFile) == [.analysed, .catalogue, .keep], "review: counts differ, so the chapters found, then the catalogue's own")
        expect(choices(0, 12, 12, .perFile) == [.namesOnOwn, .catalogue, .keep], "review: nothing heard and as many files as names, so the names go on the files")
        expect(choices(0, nil, 18, .tracks) == [.keep], "review: nothing found, so the chapters stay")
        expect(choices(14, 14, 14, .real) == [.namesOnOwn, .keep, .analysedWithNames, .analysed, .catalogue], "review: a book with chapters of its own keeps them unless told otherwise")
        expect(choices(14, 14, 2, .perFile, true).first == .keep, "review: headings with a warning are never what Return uses")
        let same = ReviewChapters.lengthNote(bookSeconds: 8400, recordingSeconds: 8412)
        expect(same.text == "same length" && same.same
               && ReviewChapters.lengthNote(bookSeconds: 8400, recordingSeconds: 8592).text == "3 min 12 s longer"
               && ReviewChapters.lengthNote(bookSeconds: 8400, recordingSeconds: 8352).text == "48 s shorter"
               && ReviewChapters.lengthNote(bookSeconds: 8400, recordingSeconds: 12_060).text == "1 h 1 min longer",
               "review: lengths within 15 seconds are the same")
        expect(C.namesOnOwn.title(source: "AudioSilo", headings: 0, listCount: 12) == "AudioSilo's names on your chapters"
               && C.analysed.title(source: nil, headings: 14, listCount: 0) == "The 14 chapters found by analysing"
               && C.keep.title(source: nil, headings: 0, listCount: 0) == "Keep the chapters as they are", "review: the chapter menu says what each choice does")

        let fm = FileManager.default
        let library = Library(root: fm.temporaryDirectory.appendingPathComponent("review-\(UUID().uuidString)", isDirectory: true))
        defer { try? fm.removeItem(at: library.root) }
        let doc = LibraryDocument(library: library)
        var whole = HeardInFile(language: "en_US", headings: [HeardChapter(title: "Chapter 1", start: 0, heard: "chapter one", number: 1)])
        whole.titles = true
        whole.version = HeardInFile.currentVersion
        var only = file("p.m4a", 60)
        only.heard = whole
        doc.add(books: [Book(metadata: Metadata(), chapters: [Chapter(name: "Track 1", files: [only])])])
        let id = doc.data.books[0].id
        var picked = catalogueResult("q1", "AudioSilo", "Quiet Engines", "Tomas Reyes", reader: "Mia Lund")
        picked.year = 2021
        picked.coverURL = nil
        doc.keepLookup(picked, answered: true, inBook: id)
        doc.keepPreparation(ofBook: id) { $0.awaitsReview = true }
        doc.chapterHearing.showFound([id])
        // Use and Next keeps a typed title; one Undo takes a review back.
        let before = doc.data.books[0]
        let used = await doc.useReview(ReviewUse(title: "Quiet Engines (My Copy)", author: "Tomas Reyes", match: picked, chapters: .analysed), inBook: id)
        let after = doc.data.books[0]
        expect(used && after.metadata.title == "Quiet Engines (My Copy)" && after.metadata.author == "Tomas Reyes" && after.metadata.year == 2021
               && after.metadata.narratedBy == "Mia Lund" && after.chapters.map(\.name) == ["Chapter 1"] && after.chapterSource == ChapterState.listeningSource
               && !doc.booksToReview.contains(id) && after.preparation?.awaitsReview == nil,
               "review: Use and Next gives the book the typed title, what the match adds and the chosen chapters, and it leaves the review")
        expect(after.metadata.detailSources?[BookField.author.rawValue]?.source == "AudioSilo" && after.metadata.detailSources?[BookField.title.rawValue] == nil,
               "review: a detail is noted as the catalogue's only when it is the catalogue's")
        doc.undo()
        expect(doc.data.books[0].metadata == before.metadata && doc.data.books[0].chapters == before.chapters, "review: one Undo takes a review back")
        doc.edit { $0.books[0].metadata.title = "Typed Before" }
        _ = await doc.useReview(ReviewUse(title: "Typed Before", author: "", match: picked, chapters: .keep), inBook: id)
        expect(doc.data.books[0].metadata.title == "Typed Before" && doc.data.books[0].metadata.author == "Tomas Reyes"
               && doc.data.books[0].chapters.map(\.name) == ["Track 1"],
               "review: an Author field left empty takes the match's, and Keep leaves the chapters as they are")
        let count = doc.data.books.count
        expect(await doc.useReview(ReviewUse(title: "X", author: "Y", match: nil, chapters: .keep), inBook: UUID()) == false && doc.data.books.count == count,
               "review: a book that is gone is passed over")
        // The library behind the sheet shows the book the sheet is on.
        doc.keepPreparation(ofBook: id) { $0.awaitsReview = true }
        doc.chapterHearing.showFound([id])
        doc.selectedBooks = []
        doc.openReview(at: id)
        expect(doc.selectedBooks == [id], "review: the book being reviewed is the one selected in the library behind the sheet")
        doc.requestedSheet = nil
        doc.review = nil

        var typed = Book(metadata: Metadata(title: "My Title"), chapters: doc.data.books[0].chapters)
        typed.preparation = BookPreparation()
        typed.preparation?.suggested = catalogueResult("q1", "AudioSilo", "Quiet Engines (Unabridged)", "Reyes, Tomas, Tomas Reyes")
        let fields = doc.reviewFields(for: typed)
        typed.preparation = nil
        let bare = doc.reviewFields(for: typed)
        expect(fields.title == "My Title" && fields.author == "Tomas Reyes" && bare.title == "My Title" && bare.author.isEmpty,
               "review: the fields start with what the book has, an empty one with the match's, and stay empty with nothing found")
        doc.undo()
        doc.undo()
        doc.keepHeadingsSetAside(false, inBook: id)
        doc.chapterHearing.showFound([id])
        doc.openReview(at: id)
        expect(doc.requestedSheet == .review && doc.review?.current == id && doc.review?.books == doc.booksToReview && !doc.booksToReview.isEmpty,
               "review: it opens at the book asked for")
        // A book from an earlier library: details heard at its start, never in the review walk.
        var earlier = Book(metadata: Metadata(), chapters: doc.data.books[0].chapters)
        earlier.chapters[0].files[0].heard = HeardInFile(language: "en_US", headings: [],
                                                         opening: HeardOpening(title: "Quiet Engines", authors: ["Tomas Reyes"], narrators: [], said: "Quiet Engines by Tomas Reyes."))
        earlier.headingsSetAside = true
        expect(doc.hasReview(earlier) && doc.nextStep(of: earlier) == .reviewChapters && doc.reviewLine(of: earlier) == "Ready to review: details",
               "a book with details heard before the review walk is reviewed too (got \(String(describing: doc.nextStep(of: earlier))), \(doc.reviewLine(of: earlier)))")
        let unnamed = Book(metadata: Metadata(), chapters: doc.data.books[0].chapters)
        expect(unnamed.nextStep(chapterState: .toReview) == .reviewChapters, "a book ready to review is reviewed first: the review fills in its details")
        expect(unnamed.nextStep(chapterState: .listening, preparing: true) == nil, "a book being prepared has no next step yet")
        expect(unnamed.nextStep(chapterState: .listening) == .details, "a book analysed because it was asked still says what it lacks")
        expect(BookStep.reviewChapters.title == "Review…" && ChapterState.toReview.text == "Ready to review", "the step is called Review")
        expect(doc.books(in: .toReview).map(\.id) == doc.booksToReview, "the sidebar's To Review lists the books that wait")
        if let waiting = doc.data.books.first(where: { $0.id == id }) {
            let before = doc.reviewFields(for: waiting)
            doc.keepTyped(title: "Typed Here", author: "Someone", searched: before, inBook: id)
            let kept = doc.reviewFields(for: waiting)
            var chosen = waiting
            chosen.metadata.title = "Chosen in Fetch Metadata"
            let after = doc.reviewFields(for: chosen)
            expect(kept.title == "Typed Here" && kept.author == "Someone" && after.title == "Chosen in Fetch Metadata",
                   "review: what was typed is kept through Other Matches, unless a title was chosen there")
        } else {
            expect(false, "review: what was typed is kept through Other Matches, unless a title was chosen there")
        }
        // Chosen in Fetch Metadata on the way: the match the review showed before isn't what Use fills in.
        let matchBefore = doc.data.books.first { $0.id == id }?.preparation
        doc.openReview(at: id)
        doc.keepPreparation(ofBook: id) { $0.suggested = self.catalogueResult("q9", "AudioSilo", "Another Book", "Someone Else"); $0.notThisBook = nil }
        doc.keepTyped(title: "Typed", author: "Someone", searched: ("", ""), inBook: id)
        doc.edit { d in if let i = d.bookIndex(of: id) { d.books[i].metadata.title = "Chosen Elsewhere" } }
        doc.reviewReturn = id
        doc.requestedSheet = nil
        doc.sheetDismissed()
        expect(doc.requestedSheet == .review && doc.data.books.first { $0.id == id }?.preparation?.notThisBook == true,
               "review: a book chosen in Fetch Metadata puts the earlier match away")
        doc.undo()
        doc.keepPreparation(ofBook: id) { found in if let matchBefore { found = matchBefore } }
        doc.dontUseChapters(inBook: id)
        expect(doc.data.books.first { $0.id == id }?.preparation?.chapterListSetAside == true && !doc.chapterHearing.toReview.contains(id),
               "review: Don't Use puts the chapters found and the catalogue's list away")
        doc.keepPreparation(ofBook: id) { found in if let matchBefore { found = matchBefore } else { found.chapterListSetAside = nil } }
        doc.keepHeadingsSetAside(false, inBook: id)
        // Catalogues that couldn't be reached say so, and the match stays as it was.
        doc.keepPreparation(ofBook: id) { $0.suggested = self.catalogueResult("q7", "AudioSilo", "Kept Match", "Someone") ; $0.notThisBook = nil }
        let unreachable = doc.keepSearch((nil, false), inBook: id)
        let keptMatch = doc.data.books.first { $0.id == id }?.preparation?.suggested?.id
        let nothing = doc.keepSearch((nil, true), inBook: id)
        expect(unreachable == .unreachable && keptMatch == "q7" && nothing == .nothing
               && doc.data.books.first { $0.id == id }?.preparation?.suggested == nil,
               "review: catalogues that can't be reached leave the match and say so; an answer of nothing clears it")
        doc.keepPreparation(ofBook: id) { found in if let matchBefore { found = matchBefore } }
        expect(ReviewChapters.heardNote(found: 3, analysed: true, putAway: false) == "3 chapters found by analysing"
               && ReviewChapters.heardNote(found: 0, analysed: true, putAway: true) == "the chapters found were put away"
               && ReviewChapters.heardNote(found: 0, analysed: true, putAway: false) == "no chapter headings heard"
               && ReviewChapters.heardNote(found: 0, analysed: false, putAway: false) == "not analysed for chapters yet",
               "review: the chapters line says whether headings were found, put away, not heard or not looked for")
        // A Use that finishes after its review was closed and another opened doesn't move the new one on.
        doc.openReview(at: id)
        doc.advanceReview(from: UUID(), filled: true)
        expect(doc.review?.current == id && doc.review?.filled == 0, "review: a late answer for another book doesn't move the walk on")
        doc.advanceReview(from: id, filled: false)
        expect(doc.review == nil && doc.requestedSheet == nil, "review: after the last book the review closes")
        // Stopping the last book still being prepared tells of those that are ready.
        let (first, second, third) = (UUID(), UUID(), UUID())
        doc.chapterHearing.joinAutomatic(first)
        doc.chapterHearing.joinAutomatic(second)
        _ = doc.chapterHearing.settled(first, ready: true)
        doc.status = nil
        doc.chapterHearing.stop(second)
        doc.chapterHearing.joinAutomatic(third)
        expect(doc.status?.text.hasSuffix("ready to review") == true && doc.chapterHearing.settled(third, ready: false) == 0,
               "preparing: stopping the last book tells of those ready, and the count starts afresh (got \(doc.status?.text ?? "nothing"))")
        // A book deleted while it waited isn't counted or opened.
        let ghost = UUID()
        doc.chapterHearing.showFound([ghost])
        expect(!doc.booksToReview.contains(ghost), "review: a book removed while it waited is no longer counted")
        doc.chapterHearing.setAside(ghost)
        // The catalogues' answer to a search by tags settles the book, as an answer to what was heard does.
        doc.chapterHearing.showFound([id])
        doc.chapterHearing.joinAutomatic(id)
        doc.keepTagLookup((nil, true), inBook: id)
        expect(!doc.chapterHearing.automatic.contains(id), "preparing: the answer to a search by tags settles the book")
        // Once reviewed, a book isn't offered for review again by what it was offered before.
        doc.chapterHearing.showFound([id])
        _ = await doc.useReview(ReviewUse(title: "", author: "", match: nil, chapters: .keep), inBook: id)
        var done = earlier
        done.preparation = BookPreparation()
        done.preparation?.reviewed = true
        expect(doc.data.books.first { $0.id == id }?.preparation?.reviewed == true && !doc.hasReview(done) && doc.nextStep(of: done) != .reviewChapters,
               "review: a book reviewed once isn't offered for review again")
        doc.undo()
        doc.requestedSheet = nil
        doc.review = nil
    }

    /// The library window can't be made narrower than its columns need with the book details
    /// open (the sidebar reaches over the list, so the list needs room for it as well as its own).
    /// A window narrower than that aborted AppKit's layout (NSGenericException) while resizing,
    /// opening the details, or starting with a narrow saved frame.
    @MainActor private static func checkWindowMinimum() {
        let fm = FileManager.default
        let library = Library(root: fm.temporaryDirectory.appendingPathComponent("window-\(UUID().uuidString)", isDirectory: true))
        defer { try? fm.removeItem(at: library.root) }
        let doc = LibraryDocument(library: library)
        doc.showBookPanel = true
        // A window as the app's: its least size comes from the view. It keeps its own width here
        // (no preferred size), so a too-small least width shows as a number, not a crash.
        let host = NSHostingController(rootView: LibraryWindow(doc: doc))
        host.sizingOptions = [.minSize]
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 680),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = host
        window.setContentSize(NSSize(width: 1080, height: 680))
        // The outer split view holds the sidebar and, under it, the list beside the details.
        func splitViews(in view: NSView) -> [NSSplitView] {
            ((view as? NSSplitView).map { [$0] } ?? []) + view.subviews.flatMap(splitViews)
        }
        // A split view also holds each column at a width it prefers, not one it requires: at first a
        // placeholder, later (sooner on a busy Mac) the column's width in the window, and then the
        // columns seem to need the whole window. They are measured with those preferences let go.
        func needed() -> CGFloat {
            splitViews(in: host.view).map { split in
                let preferred = split.constraints.filter { $0.firstAttribute == .width && $0.priority < .required }
                let priorities = preferred.map(\.priority)
                preferred.forEach { $0.priority = .fittingSizeCompression - 1 }
                defer { zip(preferred, priorities).forEach { $0.priority = $1 } }
                return split.fittingSize.width
            }.max() ?? .infinity
        }
        // The columns pass their least widths on after a layout, later on a busy Mac: lay out until
        // neither width has changed for five turns, ten seconds at most.
        var widths = (least: window.contentMinSize.width, needed: needed()), steady = 0
        let giveUp = Date(timeIntervalSinceNow: 10)
        while steady < 5, Date() < giveUp {
            window.layoutIfNeeded()
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
            let now = (least: window.contentMinSize.width, needed: needed())
            steady = now == widths ? steady + 1 : 0
            widths = now
        }
        expect(widths.least >= widths.needed, "the library window is never narrower than its columns with the book details open "
               + "(least width \(Int(widths.least)), columns need \(Int(widths.needed)))")
        window.close()
    }

    /// A book opened before it has chapters, as one whose first disc is still ripping: the
    /// window needn't grow. Its "Drag Your Audiobook Here" text was measured as if a few points
    /// wide, a word or less a line, and the window grew thousands of points tall to fit it.
    @MainActor private static func checkEmptyBookWindow() {
        let fm = FileManager.default
        let library = Library(root: fm.temporaryDirectory.appendingPathComponent("emptybook-\(UUID().uuidString)", isDirectory: true))
        defer { try? fm.removeItem(at: library.root) }
        let doc = LibraryDocument(library: library)
        var book = Book(audiobookOptions: doc.data.audiobookOptions)
        book.metadata.title = "Still Ripping"
        doc.edit { $0.books.append(book) }
        doc.openBook(book.id)
        let host = NSHostingController(rootView: LibraryWindow(doc: doc))
        host.sizingOptions = [.minSize]
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 680),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = host
        window.setContentSize(NSSize(width: 1080, height: 680))
        var least = window.contentMinSize.height, steady = 0
        let giveUp = Date(timeIntervalSinceNow: 10)
        while steady < 5, Date() < giveUp {
            window.layoutIfNeeded()
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
            steady = window.contentMinSize.height == least ? steady + 1 : 0
            least = window.contentMinSize.height
        }
        expect(least <= 680, "a book opened before its first chapter doesn't make the window taller (least height \(Int(least)))")
        window.close()
    }

    /// A sheet taller than the window it hangs from is cut to the window's height, its middle
    /// scrolling, and a short sheet keeps its own height. The Import CD sheet with Tracks &
    /// Quality open hung below a 680-point window, its Import button out of reach.
    @MainActor private static func checkSheetFitsWindow() {
        func shown(middle: CGFloat) -> (sheet: CGFloat, room: CGFloat) {
            let parent = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 400),
                                  styleMask: [.titled, .resizable], backing: .buffered, defer: false)
            parent.isReleasedWhenClosed = false
            let host = NSHostingController(rootView: VStack(spacing: 12) {
                Text("A Sheet")
                ScrollView { Color.clear.frame(width: 300, height: middle) }
                Button("Done") {}
            }
            .padding(20)
            .fitsInSheetWindow())
            host.sizingOptions = [.preferredContentSize]
            let sheet = NSWindow(contentViewController: host)
            sheet.isReleasedWhenClosed = false
            parent.beginSheet(sheet)
            var height = sheet.frame.height, steady = 0
            let giveUp = Date(timeIntervalSinceNow: 10)
            while steady < 5, Date() < giveUp {
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
                steady = sheet.frame.height == height ? steady + 1 : 0
                height = sheet.frame.height
            }
            let room = parent.contentLayoutRect.height
            parent.endSheet(sheet)
            parent.close()
            return (height, room)
        }
        let tall = shown(middle: 900), short = shown(middle: 100)
        expect(tall.sheet <= tall.room + 1 && tall.sheet > 300,
               "a sheet taller than its window is the window's height, its middle scrolling (sheet \(Int(tall.sheet)), window \(Int(tall.room)))")
        expect(short.sheet > 150 && short.sheet < 260, "a short sheet keeps its own height (sheet \(Int(short.sheet)))")
    }

    /// The player bar's scrubber can be dragged before anything is loaded: nothing moves.
    /// What was kept under the app's names from before it was called SonusLibri moves to
    /// today's: settings to the new ID (keeping what is already set there), and the
    /// Audiobookshelf token to the new keychain entry. Throwaway names, never the real ones.
    /// Help reads the user guide: the Mac's parts only, every place it opens at is there, and its
    /// links lead somewhere.
    @MainActor private static func checkHelp() {
        let sample = HelpGuide([(file: "a.md", text: """
        # Page A

        Opening words.

        ## Both

        On the Mac, a click opens it. On the web page it doesn't. The web page has a button. It is kept here
        (on the web page, on the server (in a file)), and to start: on the Mac, drop it in.

        On the web page the marks are shown.

        - On the web page, Escape folds it.
        - Space folds it, see [Mac only](#mac-only-mac), [web only](#web-only-web-page) and [setup](../setup.md).
        - **Throw Away** (Mac) or **Discard** (web page) drops it.
        - Right-click the cover (web page): **Paste**.

        | Mac | Web page |
        |---|---|
        | ![a](images/a.png) | ![b](images/b.png) |

        | Setting | Mac | Web page |
        |---|---|---|
        | **Level** | On at first | Off at first |
        | **Tools** (web page) | x | y |
        | **Folder** (Mac) | Desktop | |

        ## Web only (web page)

        Gone.

        ### Inside it

        Gone too.

        ## Mac only (Mac)

        ### Keys

        Kept.
        """)])
        let sections = sample.sections
        expect(sections.map(\.title) == ["Page A", "Both", "Mac only"],
               "help: the web page's sections are left out, the Mac's lose their marker (got \(sections.map(\.title)))")
        expect(sample.section("a.md#both")?.blocks.first == .paragraph("A click opens it. It is kept here, and to start: drop it in."),
               "help: \"On the Mac,\" is not said on the Mac (got \(String(describing: sample.section("a.md#both")?.blocks.first)))")
        let both = sample.section("a.md#both")?.blocks ?? []
        expect(both.count == 3, "help: the web page's paragraph and the pictures are left out (got \(both.count) blocks)")
        expect(both.contains(.list(["Space folds it, see [Mac only](help:a.md#mac-only-mac), web only and setup.", "**Throw Away** drops it."], numbered: false)),
               "help: guide links are followed in help, links elsewhere keep their words (got \(both))")
        expect(both.contains(.options([HelpGuide.Option(name: "**Level**", about: ["On at first"]),
                                       HelpGuide.Option(name: "**Folder**", about: ["Desktop"])])),
               "help: a table keeps the Mac's column and rows (got \(both))")
        expect(sample.section("a.md#keys")?.id == "a.md#mac-only-mac", "help: a link into a section opens the section")
        expect(sample.search("keys").first?.section.id == "a.md#mac-only-mac" && sample.search("gone").isEmpty,
               "help: search finds the Mac's sections only")

        guard let guide = HelpGuide.bundled else { expect(false, "help: the guide is in the app (Resources/Guide)"); return }
        let topics = [HelpTopic.library, HelpTopic.book, HelpTopic.queue, HelpTopic.shortcuts, HelpTopic.troubleshooting]
            + [WindowSheet.moreInfo, .findInfo, .fetchChapters, .audiobookOptions, .rename, .importCD, .chooseCover, .review, .pauses, .checkup].map(HelpTopic.sheet)
        for topic in topics { expect(guide.section(topic) != nil, "help: the guide has \(topic)") }
        for tab in ["General", "Output", "Services", "Notifications", "Metadata", "CDs", "AI Models"] {
            expect(guide.section(page: "settings.md", titled: tab) != nil, "help: the guide has the Settings tab \(tab)")
        }
        for section in guide.sections {
            let words = section.text
            expect(!words.contains("(web page)") && !words.contains("![") && !section.title.hasSuffix("(Mac)"),
                   "help: \(section.id) has only the Mac's parts")
        }
        let links = guide.sections.flatMap { section in
            section.blocks.flatMap { block -> [String] in
                let text: String
                switch block {
                case .paragraph(let t): text = t
                case .list(let items, _): text = items.joined(separator: " ")
                case .options(let rows): text = rows.map { $0.name + " " + $0.about.joined(separator: " ") }.joined(separator: " ")
                default: text = ""
                }
                return text.matches(of: #/\]\(help:([^)\s]+)\)/#).map { String($0.1) }
            }
        }
        let dead = Set(links.filter { guide.section($0) == nil })
        expect(dead.isEmpty, "help: every link in help leads to a section it has (dead: \(dead.sorted()))")
    }

    private static func checkEarlierNames() {
        let old = "local.sonuslibri.selftest.earlier", new = "local.sonuslibri.selftest.current"
        let defaults = UserDefaults.standard
        defaults.setPersistentDomain(["libraryGrouping": "series", "shared": "earlier"], forName: old)
        defaults.setPersistentDomain(["shared": "current"], forName: new)
        defer { defaults.removePersistentDomain(forName: old); defaults.removePersistentDomain(forName: new) }
        expect(EarlierNames.moveSettings(from: old, to: new) == 1, "one earlier setting moves to the new ID")
        let moved = defaults.persistentDomain(forName: new) ?? [:]
        expect(moved["libraryGrouping"] as? String == "series" && moved["shared"] as? String == "current",
               "earlier settings move across without replacing ones already set")
        expect((defaults.persistentDomain(forName: old) ?? [:]).isEmpty, "the earlier settings are removed once moved")
        expect(EarlierNames.moveSettings(from: old, to: new) == 0, "moving again finds nothing")

        let oldService = "SonusLibri self-test: earlier", newService = "SonusLibri self-test: current"
        defer { HomeServerToken.save("", service: oldService); HomeServerToken.save("", service: newService) }
        HomeServerToken.save("token-123", service: oldService)
        expect(HomeServerToken.read(service: newService, earlierService: oldService) == "token-123",
               "a token kept under the earlier keychain entry is found")
        expect(HomeServerToken.read(service: newService, earlierService: nil) == "token-123"
                   && HomeServerToken.read(service: oldService, earlierService: nil) == nil,
               "and moved to the new entry")
        expect(Platform.secrets.secretWithoutAsking(for: newService) == "token-123", "a token this build saved is read without a question")

        // One saved by another program (as by the build before an update) is there, but reading
        // it would put the keychain's question on the screen.
        func security(_ command: String, _ rest: [String] = []) {
            let tool = Process()
            tool.executableURL = URL(fileURLWithPath: "/usr/bin/security")
            tool.arguments = [command, "-s", "SonusLibri self-test: foreign", "-a", "api-token"] + rest
            tool.standardOutput = FileHandle.nullDevice
            tool.standardError = FileHandle.nullDevice
            guard (try? tool.run()) != nil else { return }
            tool.waitUntilExit()
        }
        security("add-generic-password", ["-w", "token-456"])
        defer { security("delete-generic-password") }
        expect(Platform.secrets.hasSecret(for: "SonusLibri self-test: foreign")
                   && Platform.secrets.secretWithoutAsking(for: "SonusLibri self-test: foreign") == nil,
               "a token another build saved is left alone by a check nobody asked for")
    }

    private static func checkPlayerSeek() {
        let player = PreviewPlayer()
        player.seek(to: 50)
        expect(player.position == 0 && !player.isLoaded, "seeking with nothing loaded leaves the player at the start")
        player.seek(to: -10)
        expect(player.position == 0, "seeking before the start with nothing loaded does nothing")

        // The player bar's stand-in cover comes from the book, whatever the playing track is called.
        let fm = FileManager.default
        let library = Library(root: fm.temporaryDirectory.appendingPathComponent("cover-\(UUID().uuidString)", isDirectory: true))
        defer { try? fm.removeItem(at: library.root) }
        let doc = LibraryDocument(library: library)
        var book = Book(metadata: Metadata(title: "the lantern road"), chapters: [Chapter(name: "Disc 1", files: [])])
        expect(doc.cover(of: book).letter == "T" && doc.cover(of: book).image == nil, "a coverless book's player cover is its title's letter")
        book.metadata.title = ""
        expect(doc.cover(of: book).letter == nil, "an untitled book's player cover has no letter")
        expect(doc.cover(of: nil).letter == nil && doc.cover(of: nil).image == nil, "no book, no cover")
    }

    /// Plugins used only here: their ids start with "selftest." and their stored values are
    /// removed afterwards.
    private struct TestTool: BookTool {
        let id = "selftest.tool"
        let name = "Test Tool"
        let summary = "Used by the self-test."
        var version = "1.0.0"
        let author = "Self-test"
        let section = SettingsSection.general
        let menuTitle = "Test Tool"
        var settings: [PluginSetting] {
            [PluginSetting(key: "loud", title: "Loud", kind: .toggle(default: true)),
             PluginSetting(key: "mode", title: "Mode", kind: .choice(options: [("a", "A"), ("b", "B")], default: "a")),
             PluginSetting(key: "gap", title: "Gap", kind: .number(range: 0...10, step: 1, default: 2, unit: "s"))]
        }
        func apply(to book: Book) async throws -> Book { book }
    }

    private struct TestDiscs: DiscInfoProvider {
        let id: String
        let answer: [DiscMatch]
        let name = "Test Discs"
        let summary = "Used by the self-test."
        let version = "1.0.0"
        let author = "Self-test"
        let section = SettingsSection.cds
        func lookUp(_ toc: DiscTOC, trying: @escaping @Sendable (String) async -> Void) async -> DiscLookupResult {
            DiscLookupResult(matches: answer, attempts: [DiscLookup.Attempt(service: id, outcome: answer.isEmpty ? "doesn't know this disc" : "found it")])
        }
    }

    private static func storedPath(_ file: AudioFile, in doc: LibraryDocument) -> String {
        LibraryDocument.audioURL(file.storedName, in: doc.importedFolder).path
    }

    /// What waits in the staging folders earlier versions used moves to today's, once.
    private static func checkStagingFolderMove() {
        let fm = FileManager.default
        let library = Library(root: fm.temporaryDirectory.appendingPathComponent("staging-\(UUID().uuidString)", isDirectory: true))
        defer { try? fm.removeItem(at: library.root) }
        for (folder, file) in [("Imported", "Book/01.m4a"), ("Images", "cover.jpg")] {
            let url = library.staging.appendingPathComponent(folder).appendingPathComponent(file)
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            fm.createFile(atPath: url.path, contents: Data("x".utf8))
        }
        library.moveEarlierStagingFolders()
        library.moveEarlierStagingFolders()
        expect(fm.fileExists(atPath: library.stagedAudio.appendingPathComponent("Book/01.m4a").path)
               && fm.fileExists(atPath: library.stagedPictures.appendingPathComponent("cover.jpg").path)
               && !fm.fileExists(atPath: library.staging.appendingPathComponent("Imported").path)
               && !fm.fileExists(atPath: library.staging.appendingPathComponent("Images").path),
               "audio and pictures waiting in the earlier staging folders move to Audio and Pictures")
    }

    /// Pictures are kept no larger than the setting, upright, and as they came when they fit.
    private static func checkPictureSize() {
        func picture(_ w: Int, _ h: Int, _ type: UTType, alpha: Bool = false, orientation: Int = 1) -> Data {
            let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: alpha ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue)!
            ctx.setFillColor(CGColor(red: 0.8, green: 0.2, blue: 0.1, alpha: alpha ? 0.5 : 1))
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            let out = NSMutableData()
            let dest = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(dest, ctx.makeImage()!, [kCGImagePropertyOrientation: orientation] as CFDictionary)
            CGImageDestinationFinalize(dest)
            return out as Data
        }
        let big = PictureSize.prepared(picture(3000, 2000, .jpeg), longestSide: 1500)
        expect(big?.width == 1500 && big?.height == 1000 && big?.fileExtension == "jpg" && ImageSize.of(big?.data ?? Data()) == PixelSize(width: 1500, height: 1000),
               "a 3000 × 2000 picture is kept at 1500 × 1000")
        let small = picture(600, 600, .png)
        expect(PictureSize.prepared(small, longestSide: 1500)?.data == small, "a picture that fits is kept as it came")
        let scan = PictureSize.prepared(picture(1200, 800, .tiff), longestSide: 1500)
        expect(scan?.fileExtension == "jpg" && scan?.width == 1200, "a TIFF scan is kept as JPEG at its size")
        let turned = PictureSize.prepared(picture(800, 600, .jpeg, orientation: 6), longestSide: 1500)
        expect(turned?.width == 600 && turned?.height == 800, "a photo's orientation is applied")
        let clear = PictureSize.prepared(picture(2000, 2000, .png, alpha: true), longestSide: 1000)
        expect(clear?.fileExtension == "png" && clear?.width == 1000, "a transparent picture stays PNG when scaled")
        expect(PictureSize.prepared(picture(3000, 2000, .jpeg), longestSide: 0)?.width == 3000, "0 keeps pictures at their size")
        expect(PictureSize.prepared(Data("not a picture".utf8), longestSide: 1500) == nil, "a file that isn't a picture is refused")
    }

    /// A disc's rip journal keeps all it needs across a restart, and throwing it away removes
    /// its files and the book made for it.
    private static func checkRipJournal() {
        let fm = FileManager.default
        let library = Library(root: fm.temporaryDirectory.appendingPathComponent("journal-\(UUID().uuidString)", isDirectory: true))
        defer { try? fm.removeItem(at: library.root) }
        let doc = LibraryDocument(library: library)
        let toc = DiscTOC(firstTrack: 1, offsets: [150, 7650], leadout: 15150)
        var edition = BookResult(id: "finna.1", source: "Finna", title: "Myrskylyhty", author: "Aarni Vuorela", genres: [], description: "", copyright: "")
        edition.coverSize = PixelSize(width: 1400, height: 1424)
        let track = CDTrack(url: URL(fileURLWithPath: "/Volumes/Audio CD/1 Audio Track.aiff"), name: "Track 1", number: 1)
        let plan = CDImport(tracks: [track], title: "Myrskylyhty", author: "Aarni Vuorela", disc: 3, discCount: 11, toc: toc, edition: edition)
        let bookID = UUID()
        doc.edit { $0.books.append(Book(id: bookID, metadata: Metadata(title: "Myrskylyhty"))) }
        let file = library.root.appendingPathComponent("Aarni Vuorela/Myrskylyhty/CD 03/01 Track 1.m4a")
        try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        fm.createFile(atPath: file.path, contents: Data("audio".utf8))
        var journal = RipJournal(discKey: toc.key, discName: "Audio CD", plan: plan, bookID: bookID, title: "Myrskylyhty",
                                 author: "Aarni Vuorela", jobCount: 2)
        journal.done = [RipJournal.Done(job: 1, chapter: Chapter(name: "Track 1", files: [Self.file(file.path, 100)]), file: file.path)]
        doc.saveJournal(journal)
        let reopened = LibraryDocument(library: library)
        let found = reopened.pausedRip(for: toc.key)
        expect(found?.plan.edition?.coverSize?.width == 1400 && found?.done.count == 1 && found?.label == "Disc 3 of “Myrskylyhty”"
               && found?.progress == "1 of 2 tracks done",
               "a half-ripped disc's journal is found again when the library opens, with its plan and finished tracks")
        reopened.discardPausedRip(toc.key)
        expect(reopened.pausedRips.isEmpty && !fm.fileExists(atPath: file.path) && !fm.fileExists(atPath: reopened.ripFolder(for: toc.key).path)
               && !fm.fileExists(atPath: library.root.appendingPathComponent("Aarni Vuorela").path)
               && !reopened.data.books.contains { $0.id == bookID },
               "throwing a half-ripped disc away removes its files, its folders and the empty book made for it")
        doc.closeLibrary()
        reopened.closeLibrary()
    }

    /// Files added while a disc rips wait, and come in when the rip ends (RB-4).
    /// The files heard for a server, as the status display shows them: several stretches of one
    /// file are one line whose bar never goes back, and it stays over the moment between two.
    private static func checkLent() async {
        let sharing = ServerSharing.shared
        func at(_ fraction: Double?) -> Lender.Progress { .init(file: "a", name: "01.mp3", fraction: fraction) }
        sharing.begin(at(0))
        sharing.begin(at(0.5))
        sharing.advance(at(0.25))
        let one = sharing.lent == [.init(id: "a", name: "01.mp3", fraction: 0.5, users: 2)]
        sharing.end("a", lingering: .milliseconds(50))
        sharing.end("a", lingering: .milliseconds(50))
        let stays = sharing.lent.count == 1
        sharing.begin(at(0.6))
        try? await Task.sleep(for: .milliseconds(200))
        let goesOn = sharing.lent.map(\.fraction) == [0.6]
        sharing.end("a", lingering: .milliseconds(50))
        for _ in 0..<100 where !sharing.lent.isEmpty { try? await Task.sleep(for: .milliseconds(20)) }
        expect(one && stays && goesOn && sharing.lent.isEmpty, "a file heard for a server is one line until nothing more of it is heard")
    }

    private static func checkQueuedAdds() async {
        let fm = FileManager.default
        let library = Library(root: fm.temporaryDirectory.appendingPathComponent("queue-\(UUID().uuidString)", isDirectory: true))
        defer { try? fm.removeItem(at: library.root) }
        let notes = library.root.appendingPathComponent("notes.txt")
        try? fm.createDirectory(at: library.root, withIntermediateDirectories: true)
        try? Data("not audio".utf8).write(to: notes)
        let doc = LibraryDocument(library: library)
        // Two drives ripping: added files wait until both are done (#16).
        let first = Activity(.ripping, title: "Importing disc 1 from “Myrskylyhty”"), second = Activity(.ripping, title: "Importing disc 2")
        doc.rips = [first, second]
        doc.addFiles([notes])
        let counted = doc.queueCount == 3
        doc.rips = [second]
        try? await Task.sleep(for: .milliseconds(100))
        let waited = doc.queuedAdds.count == 1 && counted
        doc.rips = []
        for _ in 0..<100 where doc.status == nil { try? await Task.sleep(for: .milliseconds(20)) }
        expect(waited && doc.queuedAdds.isEmpty && doc.status?.text == "No audio files in “notes.txt”" && doc.activity == nil,
               "files added during a rip wait, then are looked through when it ends (got \(doc.status?.text ?? "nothing"))")
        let folder = library.root.appendingPathComponent("Dropped Book", isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try? tone(folder.appendingPathComponent("01 Opening.m4a"), seconds: 2, hz: 440)
        try? tone(folder.appendingPathComponent("02 Ending.m4a"), seconds: 2, hz: 660)
        doc.addFiles([folder])
        for _ in 0..<250 where doc.activity != nil { try? await Task.sleep(for: .milliseconds(20)) }
        let book = doc.data.books.first { !$0.chapters.isEmpty }
        let stored = book?.chapters.flatMap(\.files).allSatisfy { fm.fileExists(atPath: Self.storedPath($0, in: doc)) } ?? false
        expect(book?.chapters.map(\.name) == ["01 Opening", "02 Ending"] && stored,
               "a dropped folder of audio, looked through off the main thread, becomes a book (got \(book?.chapters.map(\.name) ?? []))")
        doc.closeLibrary()
    }

    /// Discs in two drives rip at the same time into one book (#16): each its own number and
    /// folder, one encoder at a time, a stopped disc leaving the other and the book alone,
    /// quitting keeping a journal for each.
    private static func checkTwoDrives() async {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("twodrives-\(UUID().uuidString)", isDirectory: true)
        let library = Library(root: root.appendingPathComponent("Library", isDirectory: true))
        defer { try? fm.removeItem(at: root) }
        // No lookups of made-up discs, and no listening to tones.
        let checks = Plugins.registry.plugins((any RipChecker).self).filter { ["accuraterip", "ctdb"].contains($0.id) }
        let wereOn = checks.map { Plugins.registry.isOn($0) }
        for check in checks { Plugins.registry.setOn(check, false) }
        let listened = AppSettings.shared.listenWhileRipping
        AppSettings.shared.listenWhileRipping = false
        defer {
            for (check, on) in zip(checks, wereOn) { Plugins.registry.setOn(check, on) }
            AppSettings.shared.listenWhileRipping = listened
        }
        func disc(_ name: String, tracks: Int) -> (AudioCD, DiscTOC) {
            let folder = root.appendingPathComponent(name, isDirectory: true)
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let list = (1...tracks).map { n -> CDTrack in
                let url = folder.appendingPathComponent("\(n) Audio Track.aiff")
                try? twoChannelTone(url, different: false)
                return CDTrack(url: url, name: "Track \(n)", number: n)
            }
            return (AudioCD(url: folder, name: name, tracks: list), DiscTOC.fromDurations(Array(repeating: 2, count: tracks)))
        }
        let (a, tocA) = disc("Audio CD", tracks: 2), (b, tocB) = disc("Audio CD 1", tracks: 3)
        let doc = LibraryDocument(library: library)
        let reader = MacDiscReader()
        func plan(_ cd: AudioCD, _ toc: DiscTOC, disc: Int, book: UUID?) -> CDImport {
            CDImport(tracks: cd.tracks, stereo: false, bookID: book, title: "Two Drives", author: "Tester", disc: disc, discCount: 8, toc: toc)
        }
        func wait(_ outcomes: () -> Bool) async {
            for _ in 0..<1500 where !outcomes() { try? await Task.sleep(for: .milliseconds(20)) }
        }

        var outA: CDImportOutcome?, outB: CDImportOutcome?
        let book = doc.importCD(a, plan(a, tocA, disc: 3, book: nil), reader: reader) { outA = $0 }
        doc.importCD(b, plan(b, tocB, disc: 4, book: book), reader: reader) { outB = $0 }
        let both = doc.rips.count == 2 && doc.busy && doc.reservedDiscs(of: book) == [3, 4] && doc.activity == nil
        let twice = doc.importCD(a, plan(a, tocA, disc: 3, book: book), reader: reader) { _ in } == nil
        await wait { outA != nil && outB != nil }
        let made = doc.data.books.filter { $0.id == book }
        let discs = made.first?.chapters.compactMap(\.disc) ?? []
        let stored = made.first?.chapters.flatMap(\.files).allSatisfy { fm.fileExists(atPath: Self.storedPath($0, in: doc)) } ?? false
        expect(both && twice && made.count == 1 && discs == [3, 3, 4, 4, 4] && stored && doc.rips.isEmpty && doc.pausedRips.isEmpty
               && EncodeTurns.shared.mostAtOnce == 1,
               "discs in two drives rip at the same time into one book, in disc order, one encoding at a time, the same disc not twice (got \(discs))")

        // Stopping one: its tracks go, the book and the other disc stay.
        var stopped: CDImportOutcome?, kept: CDImportOutcome?
        doc.importCD(a, plan(a, tocA, disc: 5, book: book), reader: reader) { stopped = $0 }
        doc.importCD(b, plan(b, tocB, disc: 6, book: book), reader: reader) { kept = $0 }
        doc.rips.first?.canceled = true
        await wait { stopped != nil && kept != nil }
        let after = doc.data.books.first { $0.id == book }?.chapters.compactMap(\.disc) ?? []
        expect(stopped.map { "\($0)" } == "\(CDImportOutcome.canceled)" && after == [3, 3, 4, 4, 4, 6, 6, 6],
               "a disc stopped in one drive leaves the book and the other drive's disc (got \(after))")

        // Quitting: each disc keeps what is done in its own journal.
        var pausedA: CDImportOutcome?, pausedB: CDImportOutcome?
        doc.importCD(a, plan(a, tocA, disc: 7, book: book), reader: reader) { pausedA = $0 }
        doc.importCD(b, plan(b, tocB, disc: 8, book: book), reader: reader) { pausedB = $0 }
        doc.quitting = true
        for rip in doc.rips { rip.canceled = true }
        await wait { pausedA != nil && pausedB != nil }
        expect(Set(doc.pausedRips.map(\.discKey)) == [tocA.key, tocB.key] && doc.waitingRips.count == 2 && !doc.busy,
               "quitting while two discs rip keeps a journal for each, to continue when they go back in")
        for journal in doc.pausedRips { doc.dropJournal(journal.discKey) }
        doc.quitting = false
        doc.closeLibrary()
    }

    /// Find Chapters from Pauses (#9): pauses in a file's levels, joined across files, and
    /// the longest a chapter's length apart taken as chapter starts; then on real audio.
    private static func checkPauses() async {
        let levels = [Float](repeating: -20, count: 100) + [Float](repeating: -70, count: 60) + [Float](repeating: -20, count: 100)
            + [Float](repeating: -70, count: 20) + [Float](repeating: -20, count: 100)
        let found = PauseFinder.pauses(levels: levels, offset: 10)
        func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.001 }
        expect(found.count == 2 && near(found[0].start, 15) && near(found[0].duration, 3) && near(found[1].start, 23) && near(found[1].duration, 1),
               "pauses are the stretches well under the reader's voice, on the book's timeline")
        let joined = PauseFinder.joined([Pause(start: 99.6, duration: 0.4), Pause(start: 100, duration: 0.6), Pause(start: 200, duration: 0.3)])
        expect(joined.count == 1 && near(joined[0].start, 99.6) && near(joined[0].duration, 1.0),
               "a pause ending one file and one starting the next are one pause; short ones go")
        let pauses = [Pause(start: 100, duration: 3), Pause(start: 130, duration: 4), Pause(start: 400, duration: 2.5), Pause(start: 700, duration: 1.5)]
        let starts = PauseFinder.chapterStarts(pauses, bookLength: 1000, shortestPause: 2, shortestChapter: 60)
        let marks = PauseFinder.marks(starts, bookLength: 1000)
        expect(starts.map(\.start) == [130, 400] && marks.map(\.title) == ["Chapter 1", "Chapter 2", "Chapter 3"]
               && marks.map(\.start) == [0, 133.5, 402] && near(marks[2].duration, 598),
               "chapters start at the longest pauses a chapter's length apart, just before the reader speaks again")

        // The longest pauses of two real books: the chapters' cluster stands apart; a book
        // without one starts at 2 s.
        func spread(_ lengths: [Double]) -> [Pause] { lengths.enumerated().map { Pause(start: Double($0.offset) * 600, duration: $0.element) } }
        let clustered = spread([4.6, 4.5, 4.4, 4.4, 4.3, 4.2, 4.2, 3.6, 3.5, 3.4, 3.3, 3.3] + stride(from: 3.2, through: 2.0, by: -0.1).flatMap { [$0, $0, $0] })
        let smooth = spread([3.6, 3.5, 3.4, 3.3, 3.2, 3.1, 3.0, 2.9, 2.8, 2.7, 2.6, 2.5, 2.4, 2.3, 2.2, 2.1])
        expect(PauseFinder.suggestedShortestPause(clustered, bookLength: 13 * 3600) == 3.9
               && PauseFinder.suggestedShortestPause(smooth, bookLength: 10 * 3600) == 2,
               "the shortest pause starts midway across the drop below the chapters' pauses, else at 2 s")

        // Real audio: a tone, 3 s of silence, a tone, 1.2 s of silence, a tone.
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("pauses-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        func tone(_ seconds: Double) -> [UInt32] {
            (0..<Int(seconds * 44_100)).map { i in
                let v = UInt32(UInt16(bitPattern: Int16(9_000 * sin(Double(i) * 2 * .pi * 220 / 44_100))))
                return v | v << 16
            }
        }
        func silence(_ seconds: Double) -> [UInt32] { [UInt32](repeating: 0, count: Int(seconds * 44_100)) }
        try? cdWAV(tone(4) + silence(3) + tone(4) + silence(1.2) + tone(4)).write(to: url)
        let measured = (try? await AudioLevels.levels(of: url, cancel: nil)) ?? []
        let heard = PauseFinder.pauses(levels: measured, offset: 0)
        expect(heard.count == 2 && abs(heard[0].start - 4) <= 0.06 && abs(heard[0].duration - 3) <= 0.11
               && abs(heard[1].start - 11) <= 0.06 && abs(heard[1].duration - 1.2) <= 0.11,
               "a file's pauses are found where its sound stops (got \(heard.map { String(format: "%.2f+%.2f", $0.start, $0.duration) }))")
    }

    /// Searching the library and listing it by series or reader (#13).
    private static func checkLibraryBrowsing() {
        func book(_ title: String, author: String, reader: String = "", series: String = "", number: String = "", of total: String = "",
                  about: String = "") -> Book {
            var m = Metadata(title: title, author: author, narratedBy: reader, description: about)
            m.series = series
            m.seriesPosition = number
            m.seriesTotal = total
            return Book(metadata: m)
        }
        let books = [book("Point of Launch", author: "Niklas Kroon", reader: "Colin Avery", series: "Outriders", number: "2"),
                     book("Oath of Service", author: "Niklas Kroon", reader: "Colin Avery", series: "Outriders", number: "1"),
                     book("Shores of Ash", author: "Niklas Kroon", reader: "Colin Avery", series: "outriders", number: "5", of: "7"),
                     book("Loose Ends", author: "Grant Ashby", reader: "Neil Bramwell", series: "Sam Kestrel", number: "19.5"),
                     book("The Crossing", author: "Grant Ashby", reader: "Roy Castell", series: "Sam Kestrel", number: "16",
                          about: "Sam Kestrel goes undercover in Nebraska."),
                     book("Myrskylyhty", author: "Aarni Vuorela", about: "Äitienpäivä Oulussa"),
                     book("Untitled", author: "")]
        let found = { (text: String) in books.filter { LibraryBrowsing.matches($0, search: text) }.map(\.metadata.title) }
        expect(found("kroon launch") == ["Point of Launch"] && found("nebraska") == ["The Crossing"]
               && found("aitienpaiva") == ["Myrskylyhty"] && found("roy castell") == ["The Crossing"] && found("  ").count == books.count,
               "the search finds every word in a book's title, author, reader, series or description, ignoring case and accents")

        let series = LibraryBrowsing.groups(books, by: .series)
        expect(series.map(\.title) == ["Outriders", "Sam Kestrel", LibraryBrowsing.noSeries]
               && series[0].books.map(\.metadata.seriesPosition) == ["1", "2", "5"]
               && series[0].note == "books 3, 4, 6, 7 missing" && series[2].note == nil,
               "the Series list puts each series' books in order and says which are missing (got \(series.map { $0.note ?? "-" }))")
        expect(LibraryBrowsing.missingNote([books[1], books[0]]) == nil
               && LibraryBrowsing.missingNumbers([books[3]]) == [] && LibraryBrowsing.missingNumbers([books[4]]).count == 15
               && LibraryBrowsing.missingNote([book("A", author: "", series: "S", number: "1"), book("C", author: "", series: "S", number: "4")])
                   == "books 2 and 3 missing",
               "a half-numbered novella misses nothing, and two missing books read 'books 2 and 3'")
        let odd = ["1e400", "-inf", "nan", "1e20", "9223372036854775808"].map { book("X", author: "", series: "S", number: $0) }
        expect(LibraryBrowsing.missingNumbers(odd) == [] && LibraryBrowsing.groups(odd, by: .series)[0].books.count == odd.count,
               "series numbers too large or not numbers are left out, not counted")
        let readers = LibraryBrowsing.groups(books, by: .readers)
        let authors = LibraryBrowsing.groups(books, by: .authors)
        expect(readers.map(\.title) == ["Colin Avery", "Neil Bramwell", "Roy Castell", LibraryBrowsing.unknownReader]
               && authors.map(\.title) == ["Grant Ashby", "Niklas Kroon", "Aarni Vuorela", Book.unknownAuthor]
               && authors[0].books.map(\.metadata.title) == ["The Crossing", "Loose Ends"],
               "the Readers and Authors lists are A–Z by surname with the unknown last, each by series and place in it")
        expect(["Oskari Vehmas", "Ursula K. Le Guin", "Pieter van Dalsum", "Vehmas, Oskari", "Grant Ashby & Dale Ashby", "Madonna", "Martin L. K. Pryor"]
                   .map(LibraryBrowsing.filedName)
               == ["Vehmas Oskari", "Guin Ursula K. Le", "van Dalsum Pieter", "Vehmas Oskari", "Ashby Grant", "Madonna", "Pryor Martin L. K."],
               "people are filed by surname: the first of several, a lower-case particle kept with it, 'Surname, Name' as it is")
    }

    /// Check Library (#14) on a library made here: what it finds, and shrinking a picture.
    private static func checkHomeServer() {
        var m = Metadata(title: "Ironwake Rising", author: "Martin L. K. Pryor", narratedBy: "Harrison Vail", seriesName: "The Far Reach", seriesNumber: "1", language: "fi")
        m.edition = .abridged
        expect(HomeServerTarget.subfolder(for: m, server: .audiobookshelf) == "Martin L. K. Pryor/The Far Reach/Book 1 - Ironwake Rising"
               && HomeServerTarget.subfolder(for: m, server: .jellyfin) == "Martin L. K. Pryor/Ironwake Rising"
               && AudiobookFiles.safeFileName("..") == "Untitled" && AudiobookFiles.safeFileName("...") == "Untitled",
               "Copy to Home Server lays books out as each server reads them, and no title names a folder above")
        let shelf = HomeServerTarget.shelfMetadata(m)
        expect(shelf.series == ["The Far Reach #1"] && shelf.language == "Finnish" && shelf.abridged && shelf.description == nil && shelf.genres.isEmpty,
               "Audiobookshelf's metadata.json carries the series, language by English name and edition, and leaves out empty details")
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("home-server-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        let part = root.appendingPathComponent("Ironwake Rising.m4b")
        try? Data("audio".utf8).write(to: part)
        let dest = root.appendingPathComponent("Shelf").appendingPathComponent(HomeServerTarget.subfolder(for: m, server: .audiobookshelf), isDirectory: true)
        let copied = (try? HomeServerTarget.copy([part], cover: Data("jpeg".utf8), metadata: HomeServerTarget.metadataJSON(m), into: dest)) != nil
        let names = (try? fm.contentsOfDirectory(atPath: dest.path).sorted()) ?? []
        expect(copied && names == ["Ironwake Rising.m4b", "cover.jpg", "metadata.json"] && fm.fileExists(atPath: part.path),
               "Copy to Home Server copies the audiobook, its cover and metadata.json into the server's folder (got \(names))")
        let shelfTarget = HomeServerTarget(.audiobookshelf), plexTarget = HomeServerTarget(.plex)
        expect(!shelfTarget.onByDefault && shelfTarget.formats == [.m4b, .m4a]
                   && shelfTarget.settings.map(\.key) == ["method", "address", "token", "library", "folder"]
                   && plexTarget.settings.map(\.key) == ["address", "token", "folder"] && plexTarget.method == .folder,
               "each home server starts off, takes both formats, and asks only for what it uses (Audiobookshelf also how books get there)")
        expect(HomeServerToken.service(.audiobookshelf) == HomeServerToken.service && HomeServerToken.service(.jellyfin) == "SonusLibri: Jellyfin",
               "Audiobookshelf's token stays where it was kept; the others have keychain entries of their own")
    }

    private static func checkLibraryCheckup() {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("checkup-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let library = Library(root: root)
        let folder = library.root.appendingPathComponent("Ada Marsh/The Lantern Road", isDirectory: true)
        let ripLeft = library.staging.appendingPathComponent("Ripping/ABC123", isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try? fm.createDirectory(at: library.stagedAudio, withIntermediateDirectories: true)
        try? fm.createDirectory(at: ripLeft, withIntermediateDirectories: true)
        func put(_ url: URL, _ data: Data = Data("audio".utf8)) { fm.createFile(atPath: url.path, contents: data) }
        let ctx = CGContext(data: nil, width: 3000, height: 2000, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 3000, height: 2000))
        let png = NSMutableData()
        let dest = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
        let cover = folder.appendingPathComponent("cover.png")
        put(cover, png as Data)
        put(folder.appendingPathComponent("one.m4a"))
        put(folder.appendingPathComponent("stray.mp3"))
        put(folder.appendingPathComponent(Library.bookFile))
        put(library.stagedAudio.appendingPathComponent("orphan.m4a"))
        put(ripLeft.appendingPathComponent("Track 01.wav"))

        func file(_ path: String, disc: Int? = nil, key: String? = nil) -> AudioFile {
            var f = AudioFile(name: (path as NSString).lastPathComponent, storedName: path, duration: 60, formatID: AudioFormat.aac,
                              formatDescriptionCount: 1, bitRate: 64_000, channels: 2, sampleRate: 44_100, disc: disc)
            f.discKey = key
            return f
        }
        let meta = Metadata(title: "The Lantern Road", author: "Ada Marsh")
        let lantern = Book(metadata: meta, coverArtName: cover.path,
                           chapters: [Chapter(name: "1", files: [file(folder.appendingPathComponent("one.m4a").path)]),
                                      Chapter(name: "2", files: [file(folder.appendingPathComponent("two.m4a").path)])],
                           folderName: folder.path, lastCreated: Date(), createdFiles: ["/nonexistent/The Lantern Road.m4b"])
        let again = Book(metadata: meta, chapters: [Chapter(name: "1", files: [file("cd1.m4a", disc: 1, key: "KEY")])], discCount: 3)
        let other = Book(metadata: Metadata(title: "Winter Harbour", author: "Ada Marsh"),
                         chapters: [Chapter(name: "1", files: [file("cd1b.m4a", disc: 2, key: "KEY")])])
        put(library.stagedAudio.appendingPathComponent("cd1.m4a"))
        put(library.stagedAudio.appendingPathComponent("cd1b.m4a"))
        let books = [lantern, again, other]
        let request = InventoryRequest.make(books: books, library: library, rips: [],
                                            ripsFolder: library.staging.appendingPathComponent("Ripping", isDirectory: true))
        final class Seen: @unchecked Sendable { nonisolated(unsafe) var steps: [Int] = []; nonisolated(unsafe) var of: Set<Int> = []; nonisolated init() {} }
        let seen = Seen()
        let inventory = request.read { done, of in
            seen.steps.append(done)
            seen.of.insert(of)
        }
        expect(request.steps > 0 && seen.steps == Array(1...request.steps) && seen.of == [request.steps],
               "check-up: reading says how far it is, a folder at a time, up to the last")
        let found = LibraryCheckup.findings(books, inventory: inventory, pictureLimit: 1500,
                                            audioPath: { LibraryDocument.audioURL($0, in: library.stagedAudio).path },
                                            picturePath: { $0.hasPrefix("/") ? $0 : library.stagedPictures.appendingPathComponent($0).path })
        func of(_ kind: CheckupKind) -> [CheckupFinding] { found.filter { $0.kind == kind } }
        expect(of(.missingFiles).map(\.detail) == ["1 audio file missing"] && of(.missingFiles)[0].paths.first?.hasSuffix("two.m4a") == true,
               "Check Library finds an audio file a book lists that isn't there")
        expect(of(.missingDiscs).map(\.detail) == ["1 of 3 discs in · still to go: \(CDRip.discList([2, 3]))"],
               "and a CD set with discs still to import")
        expect(of(.duplicates).count == 2 && of(.duplicates).contains { $0.title == "One CD imported 2 times" && $0.books.count == 2 }
               && of(.duplicates).contains { $0.books == [lantern.id, again.id] || $0.books == [again.id, lantern.id] },
               "and two books of one title and author, and one CD in two books")
        expect(of(.outOfDate).map(\.detail) == ["Its audiobook files were moved or removed"], "and an audiobook whose files were moved")
        expect(of(.largePictures).map(\.detail) == ["1 picture, the largest 3000 pixels on its longest side"], "and a cover larger than Settings allows")
        let left = of(.leftovers)
        expect(left.count == 2 && left.flatMap(\.paths).contains { $0.hasSuffix("stray.mp3") } && left.flatMap(\.paths).contains { $0.hasSuffix("orphan.m4a") }
               && !left.flatMap(\.paths).contains { $0.hasSuffix("one.m4a") || $0.hasSuffix(Library.bookFile) || $0.hasSuffix("cd1.m4a") }
               && left.contains { $0.paths == [ripLeft.path + "/"] },
               "and files no book uses, and a rip's folder with no journal, but not the books' own files")
        expect(LibraryCheckup.unused(["/a/kept.m4a", "/a/.DS_Store", "/a/x.m4a"], used: ["/a/kept.m4a"]) == ["/a/x.m4a"],
               "files kept for a half-ripped disc aren't left over")
        let outside = fm.temporaryDirectory.appendingPathComponent("outside-\(UUID().uuidString).png")
        put(outside, png as Data)
        defer { try? fm.removeItem(at: outside) }
        let away = fm.temporaryDirectory.appendingPathComponent("away-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: away.appendingPathComponent("deep"), withIntermediateDirectories: true)
        put(away.appendingPathComponent(outside.lastPathComponent), png as Data)
        let link = root.appendingPathComponent("link-\(UUID().uuidString)")
        try? fm.createSymbolicLink(at: link, withDestinationURL: away.appendingPathComponent("deep"))
        let leafLink = root.appendingPathComponent("leaf-\(UUID().uuidString).png")
        try? fm.createSymbolicLink(at: leafLink, withDestinationURL: outside)
        defer { try? fm.removeItem(at: away); try? fm.removeItem(at: link); try? fm.removeItem(at: leafLink) }
        let refused = PictureShrinker.shrink([outside.path, root.path + "/Ada Marsh/../../" + outside.lastPathComponent,
                                              link.path + "/../" + outside.lastPathComponent, leafLink.path],
                                             longestSide: 1500, in: library)
        expect(refused.done == 0 && refused.failed.count == 4
               && (try? Data(contentsOf: away.appendingPathComponent(outside.lastPathComponent))) == png as Data && (try? Data(contentsOf: outside)) == png as Data
               && library.holds(cover.path) && !library.holds(outside.path),
               "Shrink leaves pictures outside the library alone, however a book's list names them")
        let shrunk = PictureShrinker.shrink([cover.path], longestSide: 1500, in: library)
        let jpg = folder.appendingPathComponent("cover.jpg")
        expect(shrunk.done == 1 && shrunk.renamed.first?.1 == jpg.path && !fm.fileExists(atPath: cover.path)
               && ImageSize.of((try? Data(contentsOf: jpg)) ?? Data()) == PixelSize(width: 1500, height: 1000),
               "Shrink scales a 3000 × 2000 cover to 1500 × 1000, as a JPEG when it has no transparency")
    }

    /// Levelling (#11): the BS.1770 meter, the gains a book's discs and files get, and the
    /// writer raising a real file by its gain.
    private static func checkLoudness() async {
        func sine(rate: Double, channels: Int, seconds: Double, amplitude: Double) -> [Float] {
            (0..<Int(rate * seconds)).flatMap { i in
                [Float](repeating: Float(amplitude * sin(Double(i) * 2 * .pi * 1000 / rate)), count: channels)
            }
        }
        func measured(_ samples: [Float], rate: Double, channels: Int) -> Loudness {
            var meter = LoudnessMeter(sampleRate: rate, channels: channels)
            meter.add(samples)
            return meter.result
        }
        // EBU Tech 3341: a 1 kHz sine at −20 dBFS in both channels reads −20 LUFS.
        let stereo48 = measured(sine(rate: 48_000, channels: 2, seconds: 5, amplitude: 0.1), rate: 48_000, channels: 2)
        let stereo44 = measured(sine(rate: 44_100, channels: 2, seconds: 5, amplitude: 0.1), rate: 44_100, channels: 2)
        let mono = measured(sine(rate: 22_050, channels: 1, seconds: 5, amplitude: 0.1), rate: 22_050, channels: 1)
        expect(abs(stereo48.lufs + 20) < 0.1 && abs(stereo44.lufs + 20) < 0.1 && abs(stereo48.peak + 20) < 0.05
               && abs(stereo48.seconds - 5) < 0.001,
               "a 1 kHz sine at −20 dBFS reads −20 LUFS at any sample rate (got \(stereo48.lufs), \(stereo44.lufs))")
        expect(abs(mono.lufs + 20) < 0.1, "a mono file counts as the same sound in both speakers (got \(mono.lufs))")
        let gated = measured(sine(rate: 44_100, channels: 2, seconds: 5, amplitude: 0.1) + sine(rate: 44_100, channels: 2, seconds: 5, amplitude: 0.001),
                             rate: 44_100, channels: 2)
        let silent = measured([Float](repeating: 0, count: 44_100 * 2), rate: 44_100, channels: 2)
        expect(abs(gated.lufs + 20) < 0.2 && silent.lufs == Loudness.silence && silent.levellingGain == 0,
               "quiet stretches far under the rest don't count, and silence gets no gain (got \(gated.lufs))")

        let together = Loudness.combined([Loudness(lufs: -20, peak: -6, seconds: 60), Loudness(lufs: -10, peak: -2, seconds: 60)])
        expect(together.map { abs($0.lufs + 12.6) < 0.05 && $0.peak == -2 && $0.seconds == 120 } == true,
               "files together are their energies averaged by length, with the loudest peak")
        expect(Loudness(lufs: -25, peak: -10, seconds: 1).levellingGain == 7 && Loudness(lufs: -25, peak: -3, seconds: 1).levellingGain == 2
               && Loudness(lufs: -45, peak: -40, seconds: 1).levellingGain == Loudness.mostGain
               && Loudness(lufs: -12, peak: -1, seconds: 1).levellingGain == -6,
               "the gain reaches −18 LUFS, keeps the loudest sample under −1 dB, and raises at most 20 dB")

        // A book of two discs and a file: each disc gets one gain, pieces of a file share theirs.
        func file(_ stored: String, disc: Int?, lufs: Double?, clip: Double? = nil) -> AudioFile {
            var f = AudioFile(name: stored, storedName: stored, duration: 60, formatID: AudioFormat.aac, formatDescriptionCount: 1,
                              bitRate: 64_000, channels: 2, sampleRate: 44_100, clipStart: clip, disc: disc)
            f.loudness = lufs.map { Loudness(lufs: $0, peak: -12, seconds: 60) }
            return f
        }
        var book = Book(chapters: [Chapter(name: "1", files: [file("d1t1", disc: 1, lufs: -20), file("d1t2", disc: 1, lufs: -20)]),
                                   Chapter(name: "2", files: [file("d2t1", disc: 2, lufs: -24)]),
                                   Chapter(name: "3", files: [file("long", disc: nil, lufs: -16)]),
                                   Chapter(name: "4", files: [file("long", disc: nil, lufs: -16, clip: 60)])],
                        audiobookOptions: AudiobookOptions())
        var gains = book.levellingGains
        let ids = book.chapters.flatMap(\.files).map(\.id)
        expect(gains[ids[0]] == 2 && gains[ids[1]] == 2 && gains[ids[2]] == 6 && gains[ids[3]] == -2 && gains[ids[4]] == -2
               && book.loudness(ofDisc: 2)?.lufs == -24 && book.unmeasuredFiles.isEmpty,
               "each disc is brought to −18 LUFS as a whole, and both pieces of one file get its gain")
        book.chapters[1].files.append(file("d2t2", disc: 2, lufs: nil))
        gains = book.levellingGains
        expect(gains[ids[2]] == nil && book.loudness(ofDisc: 2) == nil && book.unmeasuredFiles.map(\.storedName) == ["d2t2"],
               "a disc with a track not measured yet gets no gain until it is")

        // Levelling encodes again, changes the created book's key only when on, and follows
        // Settings for a new book.
        var options = AudiobookOptions()
        options.audio.passthrough = true
        let aac = [file("a", disc: nil, lufs: -20)]
        options.levelVolume = false
        let keyOff = Book.createdKey(of: Book(chapters: [Chapter(name: "a", files: aac)], audiobookOptions: options), parts: []).audio
        let passesOff = options.passesThrough(aac)
        options.levelVolume = true
        let keyOn = Book.createdKey(of: Book(chapters: [Chapter(name: "a", files: aac)], audiobookOptions: options), parts: []).audio
        expect(passesOff && !options.passesThrough(aac) && options.audio.passesThrough(aac) && keyOff != keyOn
               && AudiobookOptions.remembered(from: try? JSONEncoder().encode(options)).levelVolume == nil,
               "a levelled book is encoded again even when its files could be kept, and a new book follows Settings")

        // Real audio: a quiet tone written with its gain comes out 12 dB louder.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("loudness-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let quiet = dir.appendingPathComponent("quiet.wav"), louder = dir.appendingPathComponent("louder.m4a")
        let frames = (0..<(44_100 * 6)).map { i -> UInt32 in
            let v = UInt32(UInt16(bitPattern: Int16(1_600 * sin(Double(i) * 2 * .pi * 1000 / 44_100))))
            return v | v << 16
        }
        do {
            try cdWAV(frames).write(to: quiet)
            let before = try await LoudnessMeasure.loudness(of: quiet, sampleRate: 44_100, channels: 2, cancel: nil)
            var settings = AudioSettings()
            settings.channels = 2
            settings.sampleRate = 44_100
            settings.dataRate = 128_000
            try await AudioWriter(segments: [WriterSegment(url: quiet, start: 0, duration: 6, gain: 12)], settings: settings,
                                  passthrough: false).write(to: louder)
            let after = try await LoudnessMeasure.loudness(of: louder, sampleRate: 44_100, channels: 2, cancel: nil)
            expect(abs(before.lufs + 26.2) < 0.2 && abs(after.lufs - before.lufs - 12) < 0.3,
                   "a file is measured as it plays, and written 12 dB louder with a 12 dB gain (got \(before.lufs) → \(after.lufs))")
        } catch {
            expect(false, "levelling a real file: \(error.localizedDescription)")
        }
    }

    /// A 44.1 kHz 16-bit stereo WAV of these frames.
    private static func cdWAV(_ frames: [UInt32]) -> Data {
        var wav = Data("RIFF".utf8) + Data([UInt8](littleEndian: 36 + frames.count * 4, count: 4)) + Data("WAVEfmt ".utf8)
        wav += Data([UInt8](littleEndian: 16, count: 4) + [UInt8](littleEndian: 1, count: 2) + [UInt8](littleEndian: 2, count: 2))
        wav += Data([UInt8](littleEndian: 44_100, count: 4) + [UInt8](littleEndian: 176_400, count: 4) + [UInt8](littleEndian: 4, count: 2))
        wav += Data([UInt8](littleEndian: 16, count: 2)) + Data("data".utf8) + Data([UInt8](littleEndian: frames.count * 4, count: 4))
        return wav + frames.withUnsafeBytes { Data($0) }
    }

    /// An EAC-style "TOC of the extracted CD" table for a disc.
    private static func logTable(_ toc: DiscTOC) -> String {
        let starts = toc.offsets + [toc.dataTrack].compactMap { $0 }
        var rows = ["TOC of the extracted CD", "", "     Track |   Start  |  Length  | Start sector | End sector ",
                    "    ---------------------------------------------------------"]
        for (i, start) in starts.enumerated() {
            let next = i + 1 == toc.offsets.count ? toc.leadout : i + 1 < starts.count ? starts[i + 1] : (toc.discLeadout ?? toc.leadout)
            rows.append("       \(toc.firstTrack + i)  |  0:00.00 |  0:00.00 |    \(start - 150)    |    \(next - 151)   ")
        }
        return rows.joined(separator: "\n")
    }

    /// Earlier rips' cue sheets and logs (#18), read as EAC and XLD write them.
    private static func checkEarlierRipText() {
        let realDisc = DiscTOC(firstTrack: 1, offsets: [150, 22012, 42861, 67174, 88925, 110421, 131876, 151326, 171062, 185846,
                                                        204940, 221919, 236843, 253170, 273221, 293311, 311552, 327633], leadout: 344694)
        var eac = ["Exact Audio Copy V1.6 from 23. October 2020", "", "EAC extraction logfile from 12. March 2009, 21:04", "",
                   "Aarni Vuorela / Myrskylyhty CD1", "", logTable(realDisc), ""]
        for t in 1...18 {
            eac += ["Track \(t < 10 ? " " : "")\(t)", "", "     Filename C:\\Rips\\Myrskylyhty CD1\\\(t).wav", ""]
            eac += t == 2
                ? ["     Suspicious position 0:02:20", "     Test CRC 11111111", "     Copy CRC 22222222",
                   "     Cannot be verified as accurate (confidence 3)  [12345678], AccurateRip returned [87654321]  (AR v2)", "     Copy finished"]
                : ["     Test CRC 1C2B3A4D", "     Copy CRC 1C2B3A4D", "     Accurately ripped (confidence 5)  [ABCDEF12]  (AR v2)", "     Copy OK"]
            eac.append("")
        }
        eac += ["There were errors", "", "End of status report"]
        // EAC writes its logs in UTF-16 with a byte order mark.
        let utf16 = Data([0xFF, 0xFE]) + eac.joined(separator: "\r\n").data(using: .utf16LittleEndian)!
        let log = RipText.decode(utf16).flatMap(RipLog.parse)
        expect(log?.tool == "EAC" && log?.toc == realDisc && log?.toc?.cddbID == "1711f112" && log?.accurate.count == 17
               && log?.accurate[1] == 5 && log?.notAccurate == [2] && log?.errorTracks == [2] && log?.hadErrors == true
               && log?.summary == "EAC log: 17 of 18 tracks accurately ripped, read errors on track 2"
               && log?.problems(includeAccuracy: false).count == 1 && log?.problems(includeAccuracy: true).count == 2,
               "an EAC log gives the disc's table (its CDDB ID as AccurateRip has it), the accurate tracks and the read errors (got \(log?.summary ?? "nothing"))")

        let ladyhawke = DiscTOC(firstTrack: 1, offsets: [150, 15687, 31841, 51016, 66616, 81352, 99559, 116070, 133243, 149997, 161710, 177832],
                                leadout: 195856, dataTrack: 207256, discLeadout: 210535)
        var xld = ["X Lossless Decoder version 20230627 (156.2)", "", "XLD extraction logfile from 2024-01-01 12:00:00 +0200", "",
                   logTable(ladyhawke), "", "AccurateRip Summary (DiscID: 0019c8f7-00d94a5d-a40a490c)"]
        xld += (1...12).map { String(format: "    Track %02d : OK (A2 v1+v2, confidence 5+3/12)", $0) }
        xld += ["        ->All tracks accurately ripped.", "", "All Tracks", "    Statistics", "        Read error                           : 0",
                "", "Track 01", "    Statistics", "        Read error                           : 0", "        Damaged sectors                      : 0",
                "", "No errors occurred", "", "End of status report"]
        let x = RipLog.parse(xld.joined(separator: "\n"))
        expect(x?.tool == "XLD" && x?.toc == ladyhawke && x?.accurate.count == 12 && x?.errorTracks.isEmpty == true && x?.noErrors == true
               && x?.summary == "XLD log: all 12 tracks accurately ripped (5 rips agree), no errors",
               "an XLD log gives an enhanced CD's table with its data track, and its AccurateRip summary (got \(x?.summary ?? "nothing"))")

        // Gaps kept with the track after them in the file before ("gaps prepended").
        let prepended = """
            PERFORMER "Tester"
            TITLE "Kirja CD1"
            FILE "a.wav" WAVE
              TRACK 01 AUDIO
                TITLE "Alku"
                INDEX 01 00:00:00
              TRACK 02 AUDIO
                INDEX 00 00:01:00
            FILE "b.wav" WAVE
                INDEX 01 00:00:00
              TRACK 03 AUDIO
                INDEX 00 00:01:50
            FILE "c.wav" WAVE
                INDEX 01 00:00:00
            """
        let cue = CueSheet.parse(prepended)
        expect(cue?.title == "Kirja CD1" && cue?.performer == "Tester" && cue?.files.map(\.name) == ["a.wav", "b.wav", "c.wav"]
               && cue?.files.map { $0.tracks.map(\.number) } == [[1], [2], [3]] && cue?.audioTracks.first?.title == "Alku"
               && cue?.toc(fileLengths: [150, 200, 100]) == DiscTOC(firstTrack: 1, offsets: [150, 300, 500], leadout: 600),
               "a cue sheet with each gap in the file before its track gives each track its own file and the disc's table")
        let oneFile = CueSheet.parse("""
            TITLE "Kirja CD2"
            REM DISCNUMBER 2
            REM TOTALDISCS 11
            FILE "Kirja CD2.flac" WAVE
              TRACK 01 AUDIO
                TITLE "Luku 1"
                INDEX 01 00:00:00
              TRACK 02 AUDIO
                INDEX 00 00:01:00
                INDEX 01 00:01:30
              TRACK 03 AUDIO
                INDEX 01 00:03:00
            """)
        let marks = oneFile?.marks(inFile: 0) ?? []
        expect(oneFile?.discNumber == 2 && oneFile?.discCount == 11 && marks.map(\.title) == ["Luku 1", "Track 2", "Track 3"]
               && marks.map(\.start) == [0, 1.4, 3.0] && oneFile?.toc(fileLengths: [300]) == DiscTOC(firstTrack: 1, offsets: [150, 255, 375], leadout: 450),
               "a disc ripped as one file is marked at its tracks' INDEX 01 by its cue sheet")
        let numbers = AddedDisc.numbers(for: ["a", "b", "c"], discs: ["a": AddedDisc(number: nil, length: 1), "b": AddedDisc(number: 3, length: 1),
                                                                     "c": AddedDisc(number: nil, length: 1)], taken: [1])
        expect(numbers == ["a": 2, "b": 3, "c": 4], "unnumbered earlier rips take the discs not taken in the book, in order")

        // Files from anywhere: times, numbers and tables no disc has are left out, not trusted.
        let wild = CueSheet.parse("""
            REM DISCNUMBER 0
            REM TOTALDISCS 1000000
            FILE "x.wav" WAVE
              TRACK 500 AUDIO
                INDEX 01 00:00:00
              TRACK 01 AUDIO
                INDEX 01 99999999999999999:00:00
              TRACK 02 AUDIO
                INDEX 01 00:02:00
              TRACK 03 AUDIO
                INDEX 01 00:01:00
            """)
        let outOfOrder = RipLog.parse(["EAC", "TOC of the extracted CD", "",
                                       "        1  |  0:00.00 |  0:00.00 |     5000    |    9999   ",
                                       "        2  |  0:00.00 |  0:00.00 |        0    |    4999   ", "", "No errors occurred"].joined(separator: "\n"))
        expect(wild?.discNumber == nil && wild?.discCount == nil && wild?.audioTracks.map(\.number) == [1, 2, 3]
               && wild?.audioTracks.first?.start == 0 && wild?.toc(fileLengths: [300]) == nil
               && outOfOrder?.toc == nil && outOfOrder?.noErrors == true,
               "cue sheets and logs with times, numbers or tables no disc has don't make a disc of them")
    }

    /// Folders of an earlier rip added (#18): a disc ripped as a file a track with a cue sheet
    /// and an EAC log, and one ripped as one file with a cue sheet, come in as discs 1 and 2 of
    /// one book, with their tables' keys, lengths and the log's verdict; a one-file disc's
    /// tracks are cut out exactly for the rip checks.
    private static func checkEarlierRips() async {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("earlier-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let checks = Plugins.registry.plugins((any RipChecker).self).filter { ["accuraterip", "ctdb"].contains($0.id) }
        let wereOn = checks.map { Plugins.registry.isOn($0) }
        for check in checks { Plugins.registry.setOn(check, false) }
        defer { for (check, on) in zip(checks, wereOn) { Plugins.registry.setOn(check, on) } }

        let book = root.appendingPathComponent("Rips/Kirja", isDirectory: true)
        let cd1 = book.appendingPathComponent("CD1", isDirectory: true), cd2 = book.appendingPathComponent("CD2", isDirectory: true)
        try? fm.createDirectory(at: cd1, withIntermediateDirectories: true)
        try? fm.createDirectory(at: cd2, withIntermediateDirectories: true)
        let sectors = [150, 225, 150]
        var at = 0
        for (i, n) in sectors.enumerated() {
            try? cdWAV((0..<(n * 588)).map { UInt32(truncatingIfNeeded: (at + $0) &* 2_654_435_761) }).write(to: cd1.appendingPathComponent("0\(i + 1) Osa.wav"))
            at += n * 588
        }
        let toc1 = DiscTOC(firstTrack: 1, offsets: [150, 300, 525], leadout: 675)
        try? """
            PERFORMER "Tester"
            TITLE "Kirja CD1"
            FILE "01 Osa.wav" WAVE
              TRACK 01 AUDIO
                INDEX 01 00:00:00
            FILE "02 Osa.wav" WAVE
              TRACK 02 AUDIO
                INDEX 01 00:00:00
            FILE "03 Osa.wav" WAVE
              TRACK 03 AUDIO
                INDEX 01 00:00:00
            """.write(to: cd1.appendingPathComponent("Kirja CD1.cue"), atomically: true, encoding: .utf8)
        try? (["Exact Audio Copy V1.6", "", logTable(toc1), ""] + (1...3).flatMap { ["Track  \($0)", "     Accurately ripped (confidence 4)", ""] }
              + ["No errors occurred", "", "End of status report"]).joined(separator: "\n")
            .write(to: cd1.appendingPathComponent("Kirja CD1.log"), atomically: true, encoding: .utf8)
        let whole = (0..<(300 * 588)).map { UInt32(truncatingIfNeeded: $0 &* 40_503) }
        let oneFile = cd2.appendingPathComponent("Kirja CD2.wav")
        try? cdWAV(whole).write(to: oneFile)
        try? """
            TITLE "Kirja CD2"
            REM DISCNUMBER 2
            REM TOTALDISCS 11
            FILE "Kirja CD2.flac" WAVE
              TRACK 01 AUDIO
                INDEX 01 00:00:00
              TRACK 02 AUDIO
                TITLE "Toinen"
                INDEX 01 00:01:45
            """.write(to: cd2.appendingPathComponent("Kirja CD2.cue"), atomically: true, encoding: .utf8)

        let rips = EarlierRip.find(among: [cd1, cd2].flatMap { AudioProbe.expand([$0]) })
        expect(rips.count == 2 && rips[0].files.count == 3 && rips[0].log?.toc == toc1 && rips[0].discNumber == 1
               && rips[1].isOneFile && rips[1].discNumber == 2 && rips[1].toc(fileSeconds: [4]) == DiscTOC(firstTrack: 1, offsets: [150, 270], leadout: 450),
               "earlier rips are found by their cue sheets (a converted file found by its name) and logs, with their disc numbers")

        // The one-file disc's tracks, cut out for the rip checks, are its samples exactly.
        let cut = root.appendingPathComponent("Cut", isDirectory: true)
        let toc2 = DiscTOC(firstTrack: 1, offsets: [150, 270], leadout: 450)
        let tracks = (try? await EarlierRipAudio.tracks(of: [oneFile], toc: toc2, skip: 0, into: cut, cancel: CancelFlag())) ?? []
        let read = tracks.map { t in (try? CDAudioFile(t.source)).flatMap { try? $0.frames(from: 0, count: $0.frameCount) } ?? [] }
        expect(tracks.map(\.number) == [1, 2] && read.count == 2 && read[0] == Array(whole[0..<(120 * 588)]) && read[1] == Array(whole[(120 * 588)...]),
               "a disc ripped as one file is cut into its tracks' exact samples for AccurateRip and the CUETools database")

        let library = Library(root: root.appendingPathComponent("Library", isDirectory: true))
        let doc = LibraryDocument(library: library)
        doc.addFiles([book])
        for _ in 0..<1500 where doc.activity != nil { try? await Task.sleep(for: .milliseconds(20)) }
        let made = doc.data.books.first { !$0.chapters.isEmpty }
        let discs = made?.chapters.compactMap(\.disc) ?? []
        let keys = Set(made?.chapters.flatMap(\.files).compactMap(\.discKey) ?? [])
        let one = made?.chapters.filter { $0.disc == 2 } ?? []
        let check1 = made?.check(ofDisc: 1), check2 = made?.check(ofDisc: 2)
        expect(doc.data.books.filter { !$0.chapters.isEmpty }.count == 1 && made?.metadata.title == "Kirja" && made?.metadata.author == "Tester"
               && discs == [1, 1, 1, 2, 2] && keys == [toc1.key, toc2.key] && made?.discCount == 11
               && made?.length(ofDisc: 1) == 7 && made?.length(ofDisc: 2) == 4
               && one.map(\.name) == ["Track 1", "Toinen"] && one.map { $0.files[0].clipStart ?? -1 } == [0, 1.6]
               && check1?.level == .good && check1?.ripLog == "EAC log: all 3 tracks accurately ripped (4 rips agree), no errors"
               && check2?.level == .good && check2?.ripLog == nil,
               "folders of an earlier rip come in as discs of one book, named by the cue sheet, with their keys, lengths and the log's verdict (got \(discs), \(check1?.ripLog ?? "no log"))")
        doc.closeLibrary()
    }

    /// Where tracks are on a disc, and the drive's read offset applied two ways: by reading the
    /// ripped tracks as one stream (the AccurateRip check) and by moving one track's frames with
    /// its neighbours' (the careful reader). Both must give the same frames.
    private static func checkDiscPositions() {
        let toc = DiscTOC(firstTrack: 1, offsets: [182, 184, 187], leadout: 189)
        expect(toc.sectors(ofTrack: 1) == 32..<34 && toc.frames(ofTrack: 1) == 0..<1176 && toc.frames(ofTrack: 2) == 1176..<2940
               && toc.seconds(ofTrack: 2) == 3.0 / 75 && toc.readableSectors == 39 && toc.streamFrames == 7 * 588 && toc.sectors(ofTrack: 4) == nil,
               "a track's place is counted in drive sectors for reading and from the first track for checking")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("disc-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        // Each frame holds its own place on the disc, so any shift shows.
        var sources: [Int: URL] = [:], tracks: [Int: [UInt32]] = [:]
        for track in 1...3 {
            let span = toc.frames(ofTrack: track)!
            let frames = span.map { UInt32($0) }
            var wav = Data("RIFF".utf8) + Data([UInt8](littleEndian: 36 + frames.count * 4, count: 4)) + Data("WAVEfmt ".utf8)
            wav += Data([UInt8](littleEndian: 16, count: 4) + [UInt8](littleEndian: 1, count: 2) + [UInt8](littleEndian: 2, count: 2))
            wav += Data([UInt8](littleEndian: 44_100, count: 4) + [UInt8](littleEndian: 176_400, count: 4) + [UInt8](littleEndian: 4, count: 2))
            wav += Data([UInt8](littleEndian: 16, count: 2)) + Data("data".utf8) + Data([UInt8](littleEndian: frames.count * 4, count: 4))
            wav += frames.withUnsafeBytes { Data($0) }
            let url = folder.appendingPathComponent("\(track).wav")
            try? wav.write(to: url)
            sources[track] = url
            tracks[track] = frames
        }
        guard let stream = try? DiscStream(toc: toc, sources: sources), let span = stream.range(of: 2) else {
            expect(false, "a disc's ripped tracks open as one stream")
            return
        }
        let same = [667, -667, 0].allSatisfy { offset in
            let viaStream = try? stream.frames(span.lowerBound + offset ..< span.upperBound + offset)
            let moved = AccurateRip.shifted(tracks[2]!, by: offset, before: tracks[1]!, after: tracks[3]!)
            return viaStream == moved
        }
        expect(same, "the careful reader's offset shift gives the same frames as reading the ripped disc at the offset")
        checkCTDB(folder: folder)
    }

    /// The CUETools database check (#15): its CRCs, the disc's name there, and finding the
    /// drive's offset and a wrong track on a made-up disc.
    private static func checkCTDB(folder: URL) {
        expect(CRC32.checksum(Data("123456789".utf8)) == 0xCBF4_3926, "CRC-32 gives the standard check value")
        var seed: UInt64 = 7
        func next() -> UInt32 { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return UInt32(truncatingIfNeeded: seed >> 33) }
        let noise = (0..<3000).map { _ in next() }
        let joined = CRC32.combine(CRC32.checksum(noise[0..<1234]), CRC32.checksum(noise[1234..<3000]), bytesOfB: (3000 - 1234) * 4)
        let slid = CRC32.sliding(noise, first: 5, count: 700, positions: 40)
        expect(joined == CRC32.checksum(noise[...]) && slid == (0..<40).map { CRC32.checksum(noise[(5 + $0)..<(705 + $0)]) },
               "CRCs of pieces join into the whole's, and a CRC slid along the samples is each window's own")

        let realDisc = DiscTOC(firstTrack: 1, offsets: [150, 22012, 42861, 67174, 88925, 110421, 131876, 151326, 171062, 185846,
                                                        204940, 221919, 236843, 253170, 273221, 293311, 311552, 327633], leadout: 344694)
        let ladyhawke = DiscTOC(firstTrack: 1, offsets: [150, 15687, 31841, 51016, 66616, 81352, 99559, 116070, 133243, 149997, 161710, 177832],
                                leadout: 195856, dataTrack: 207256, discLeadout: 210535)
        expect(CTDB.tocString(realDisc) == "0:21862:42711:67024:88775:110271:131726:151176:170912:185696:204790:221769:236693:253020:273071:293161:311402:327483:344544"
               && CTDB.tocString(ladyhawke) == "0:15537:31691:50866:66466:81202:99409:115920:133093:149847:161560:177682:-207106:210385",
               "a disc is named in the CUETools database as it names it, an enhanced CD's data track with a minus")
        let answer = #"""
            <ctdb xmlns="http://db.cuetools.net/ns/mmd-1.0#">
             <entry confidence="2" crc32="1adcc88e" hasparity="http://p.cuetools.net/1427765" id="1427765" npar="8" stride="5880" syndrome="8NNl8cVRoq/58WDm5/DY6g==" toc="0:100:200" trackcrcs="f65e3937 56d28cc5" />
             <metadata />
            </ctdb>
            """#
        let parsed = CTDB.parse(Data(answer.utf8))
        expect(parsed == [CTDB.Entry(id: 1427765, confidence: 2, crc: 0x1ADC_C88E, trackCRCs: [0xF65E_3937, 0x56D2_8CC5], toc: "0:100:200",
                                     npar: 8, syndrome: "8NNl8cVRoq/58WDm5/DY6g==", parityPath: "http://p.cuetools.net/1427765")],
               "the CUETools database's answer is read: each rip's agreement, disc CRC and track CRCs, and where its repair data is")

        // A made-up disc of three tracks, the drive reading 37 frames late, track 2 with one
        // sample wrong.
        let toc = DiscTOC(firstTrack: 1, offsets: [150, 190, 230], leadout: 270)
        let total = toc.streamFrames
        let disc = (0..<total).map { _ in next() }
        let windows = CTDB.windows(toc)
        let entry = CTDB.Entry(id: 1, confidence: 5, crc: CRC32.checksum(disc[windows[0].lowerBound..<windows[2].upperBound]),
                               trackCRCs: windows.map { CRC32.checksum(disc[$0]) }, toc: CTDB.tocString(toc))
        func stream(_ frames: [UInt32], name: String) -> DiscStream? {
            var sources: [Int: URL] = [:]
            for track in 1...3 {
                let span = toc.frames(ofTrack: track)!
                let part = Array(frames[span])
                var wav = Data("RIFF".utf8) + Data([UInt8](littleEndian: 36 + part.count * 4, count: 4)) + Data("WAVEfmt ".utf8)
                wav += Data([UInt8](littleEndian: 16, count: 4) + [UInt8](littleEndian: 1, count: 2) + [UInt8](littleEndian: 2, count: 2))
                wav += Data([UInt8](littleEndian: 44_100, count: 4) + [UInt8](littleEndian: 176_400, count: 4) + [UInt8](littleEndian: 4, count: 2))
                wav += Data([UInt8](littleEndian: 16, count: 2)) + Data("data".utf8) + Data([UInt8](littleEndian: part.count * 4, count: 4))
                wav += part.withUnsafeBytes { Data($0) }
                let url = folder.appendingPathComponent("ctdb-\(name)-\(track).wav")
                try? wav.write(to: url)
                sources[track] = url
            }
            return try? DiscStream(toc: toc, sources: sources)
        }
        // Read 37 frames late: frame i of the file is frame i - 37 of the disc.
        var late = [UInt32](repeating: 0, count: 37) + disc.dropLast(37)
        let good = stream(late, name: "good").flatMap { try? CTDB.compare($0, with: [entry], preferring: nil) }
        late[windows[1].lowerBound + 100] ^= 1
        let bad = stream(late, name: "bad").flatMap { try? CTDB.compare($0, with: [entry], preferring: nil) }
        expect(good == CTDB.Comparison(offset: 37, accurate: [1: 5, 2: 5, 3: 5], differing: [], wholeDisc: 5)
               && bad == CTDB.Comparison(offset: 37, accurate: [1: 5, 3: 5], differing: [2], wholeDisc: nil),
               "the CUETools database check finds the drive's offset by itself, and the one track read wrong (got \(String(describing: good)), \(String(describing: bad)))")
    }

    private static func checkPlugins() async {
        // Web requests: one User-Agent with the app's name and full version; a file URL (a
        // local cover) counts as answered. Offline: no service is asked.
        let local = FileManager.default.temporaryDirectory.appendingPathComponent("web-\(UUID().uuidString).json")
        try? Data(#"{"ok": true}"#.utf8).write(to: local)
        defer { try? FileManager.default.removeItem(at: local) }
        let read = try? await Web.json(from: local)
        expect(Web.userAgent.hasPrefix("SonusLibriForMac/v") && Web.userAgent == "\(DiscLookup.clientName)/\(DiscLookup.clientVersion)"
               && read?["ok"] as? Bool == true,
               "web requests name the app and its version, and a local file is read like an answer")
        let notFromTheWeb = try? await Web.picture(from: local)
        expect(notFromTheWeb == nil, "a catalogue's picture is fetched from the web only, never from a file of this Mac")
        checkDiscPositions()
        let all = Plugins.registry.all
        expect(Set(all.map(\.id)).count == all.count && all.allSatisfy { !$0.name.isEmpty && !$0.summary.isEmpty },
               "built-in plugins have their own ids, names and summaries")
        expect(all.allSatisfy(\.hasValidVersion) && !TestTool(version: "1.0").hasValidVersion,
               "every plugin has a major.minor.patch version (\(all.filter { !$0.hasValidVersion }.map(\.id)))")
        expect(all.allSatisfy(\.isAppsOwn) && !TestTool().isAppsOwn, "the built-in plugins are the app's own")
        let builtIn = Plugins.registry
        expect(!all.contains { $0.id.hasPrefix("example.") } && all.count == 15,
               "the app has its 15 own plugins and none of the examples of docs/plugins (got \(all.count))")
        expect(builtIn.enabled((any SpeechRecogniser).self).map(\.id) == ["mac-speech"] && ChapterListener.isOffered,
               "speech: the Mac's own recogniser is the one that is on, so listening is offered")
        expect(all.first { $0.id == "mac-speech" }.map { $0.settings.isEmpty && $0.section != .services } == true,
               "speech: the Mac's recogniser has nothing to set and is not listed among the services")
        expect(!PluginSwitches.shown.contains { $0 is any SpeechRecogniser } && PluginSwitches.shown.allSatisfy { $0.section != .general },
               "speech: Settings has no switch for the Mac's recogniser, and every feature's switch is in its own tab (none in General)")
        expect(PluginSwitches.shown.allSatisfy(\.onByDefault),
               "every feature is on until it is turned off (got off: \(PluginSwitches.shown.filter { !$0.onByDefault }.map(\.id)))")
        expect(builtIn.plugins((any DiscReader).self).count == 2 && builtIn.plugins((any DiscInfoProvider).self).count == 1
               && builtIn.plugins((any RipChecker).self).count == 4 && builtIn.plugins((any BookInfoProvider).self).count == 6
               && builtIn.plugins((any EditionFinder).self).map(\.id) == ["finna", "suomalainen"]
               && builtIn.plugins((any OutputTarget).self).map(\.id) == ["books-app", "audiobookshelf"]
               && builtIn.plugins((any AudioSource).self).isEmpty,
               "the built-in plugins: two CD readers (one careful), disc databases, four rip checks, six catalogues (two finding CD sets), Books, Audiobookshelf, and for now no Add Music, Send to Music, Plex or Jellyfin")
        expect(DiscDatabasesPlugin().stored.storageKey("services") == "discServices"
               && TestTool().stored.storageKey("loud") == "plugin.selftest.tool.loud",
               "plugin settings are stored as plugin.<id>.<key>, or under the key they had before")

        let tool = TestTool(), registry = PluginRegistry([tool, tool])
        let d = UserDefaults.standard
        let values = tool.stored
        let defaultsRead = values.bool("loud") && values.string("mode") == "a" && values.number("gap") == 2
        values.set(false, "loud"); values.set("b", "mode"); values.set(5, "gap")
        let setRead = !values.bool("loud") && values.string("mode") == "b" && values.number("gap") == 5
        for key in ["loud", "mode", "gap"] { d.removeObject(forKey: values.storageKey(key)) }
        expect(defaultsRead && setRead, "a plugin reads its settings' defaults, then what was set")
        let onAtFirst = registry.isOn(tool)
        registry.setOn(tool, false)
        let offLeavesIt = registry.enabled((any BookTool).self).isEmpty && registry.plugins((any BookTool).self).count == 1
        registry.setOn(tool, true)
        let onAgain = registry.enabled((any BookTool).self).count == 1
        for key in ["plugins.off", "plugins.on"] { d.set((d.stringArray(forKey: key) ?? []).filter { $0 != tool.id }, forKey: key) }
        expect(registry.all.count == 1 && onAtFirst && offLeavesIt && onAgain,
               "a plugin is listed once; switched off, features don't get it; switched on, they do")

        let toc = DiscTOC(firstTrack: 1, offsets: [150, 7650], leadout: 15150)
        let file = URL(fileURLWithPath: "/tmp/x.m4a")
        let fine = await TrackLengthCheck().check(RippedDisc(toc: toc, tracks: [.init(number: 1, source: file, file: file, duration: 100.05),
                                                                                .init(number: 2, source: file, file: file, duration: 99.98)]))
        let short = await TrackLengthCheck().check(RippedDisc(toc: toc, tracks: [.init(number: 1, source: file, file: file, duration: 100),
                                                                                 .init(number: 2, source: file, file: file, duration: 93)]))
        expect(fine.problems.isEmpty && short.problems.map(\.track) == [2] && short.problems[0].message.contains("0:07 shorter"),
               "the length check passes whole tracks and reports one 7 seconds short")

        // A rip paused and continued after the app opened again: the careful reader's findings
        // for a track read before the pause come from the note beside it (#4).
        let reading = FileManager.default.temporaryDirectory.appendingPathComponent("careful-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: reading, withIntermediateDirectories: true)
        let before = reading.appendingPathComponent("03.wav")
        try? CarefulReading.Outcome(unstable: [.init(start: 65, length: 0.2)], corrected: 1, confirmedByAccurateRip: false).save(beside: before)
        let resumed = await CarefulDiscReader().check(RippedDisc(toc: toc, tracks: [.init(number: 3, source: before)]))
        expect(resumed.problems.map(\.track) == [3] && resumed.problems[0].message.contains("1:05")
               && resumed.note?.contains("1 spot read again") == true,
               "a paused rip's report still has the unstable spots of the tracks read before the pause (got \(resumed.problems.map(\.message)))")

        // Two tracks of a disc read again carefully, after the checks doubted them as the macOS
        // reader read them: the note names those two, not "every track".
        let macOS = reading.appendingPathComponent("01.aiff")
        for (n, corrected) in [(14, 0), (15, 2)] {
            try? CarefulReading.Outcome(unstable: [], corrected: corrected, confirmedByAccurateRip: false)
                .save(beside: reading.appendingPathComponent(String(format: "%02d.wav", n)))
        }
        let again = await CarefulDiscReader().check(RippedDisc(toc: toc, tracks: [.init(number: 13, source: macOS)]
            + [14, 15].map { .init(number: $0, source: reading.appendingPathComponent(String(format: "%02d.wav", $0))) }))
        try? FileManager.default.removeItem(at: reading)
        expect(again.problems.isEmpty && again.note == "Careful reading of tracks 14 and 15: both read the same twice, 2 spots read again until right",
               "the careful reader's note names the tracks it read again, when it read only some (got \(again.note ?? "none"))")

        let match = DiscMatch(service: "second", album: "Book", artist: "Writer", tracks: ["One"])
        let found = await DiscLookup.lookup(toc, providers: [TestDiscs(id: "first", answer: []), TestDiscs(id: "second", answer: [match]),
                                                             TestDiscs(id: "third", answer: [match])])
        expect(found.matches.count == 1 && found.attempts.map(\.service) == ["first", "second"],
               "disc information plugins are asked in order until one knows the disc")

        // A disc's traffic light, from what the rip checks found.
        let good = DiscCheck.from(skipped: [], problems: [], trackCount: 12)
        let doubtful = DiscCheck.from(skipped: [], problems: [RipProblem(track: 3, message: "doesn't match")], trackCount: 12)
        let manyDoubts = DiscCheck.from(skipped: [], problems: (1...5).map { RipProblem(track: $0, message: "doesn't match") }, trackCount: 12)
        let cutShort = DiscCheck.from(skipped: [], problems: short.problems, trackCount: 2)
        let unreadable = DiscCheck.from(skipped: ["Track 4: unreadable"], problems: [], trackCount: 12)
        expect(good.level == .good && good.notes.isEmpty && doubtful.level == .minor && manyDoubts.level == .severe
               && cutShort.level == .severe && unreadable.level == .severe && unreadable.notes == ["Track 4: unreadable"],
               "a disc is green with nothing found, yellow for a doubtful track, red for a track cut short or unreadable or doubts on over a third")
    }

    /// Core names formats and tags without Apple's frameworks and hashes disc IDs itself; each
    /// must agree with what the Mac's frameworks use.
    private static func checkPlatform() {
        let hex = { (d: Data) in d.map { String(format: "%02x", $0) }.joined() }
        expect(hex(SHA1.hash(Data("abc".utf8))) == "a9993e364706816aba3e25717850c26c9cd0d89d"
               && hex(SHA1.hash(Data())) == "da39a3ee5e6b4b0d3255bfef95601890afd80709"
               && hex(SHA1.hash(Data(String(repeating: "a", count: 1000).utf8))) == "291e9a6c66994949b57ba5e650361e98fc36b1ba",
               "Core's SHA-1 gives the standard answers")
        let example = DiscTOC(firstTrack: 1, offsets: [150, 15363, 32314, 46592, 63414, 80489], leadout: 95462)
        expect(example.musicBrainzID == "49HHV7Eb8UKF3aQiNmu1GR8vKTY-", "MusicBrainz disc ID of their documented example disc")
        expect([AudioFormat.aac, AudioFormat.heAAC, AudioFormat.heAACv2, AudioFormat.mp3, AudioFormat.appleLossless,
                AudioFormat.linearPCM, AudioFormat.flac, AudioFormat.opus]
               == [kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2, kAudioFormatMPEGLayer3,
                   kAudioFormatAppleLossless, kAudioFormatLinearPCM, kAudioFormatFLAC, kAudioFormatOpus],
               "Core's format codes are CoreAudio's")
        let atoms: [(String, AVMetadataKey)] = [
            (TagAtom.songName, .iTunesMetadataKeySongName), (TagAtom.album, .iTunesMetadataKeyAlbum),
            (TagAtom.artist, .iTunesMetadataKeyArtist), (TagAtom.albumArtist, .iTunesMetadataKeyAlbumArtist),
            (TagAtom.composer, .iTunesMetadataKeyComposer), (TagAtom.genre, .iTunesMetadataKeyUserGenre),
            (TagAtom.releaseDate, .iTunesMetadataKeyReleaseDate), (TagAtom.copyright, .iTunesMetadataKeyCopyright),
            (TagAtom.encodedBy, .iTunesMetadataKeyEncodedBy), (TagAtom.encodingTool, .iTunesMetadataKeyEncodingTool),
            (TagAtom.description, .iTunesMetadataKeyDescription), (TagAtom.lyrics, .iTunesMetadataKeyLyrics),
            (TagAtom.comment, .iTunesMetadataKeyUserComment), (TagAtom.grouping, .iTunesMetadataKeyGrouping),
            (TagAtom.coverArt, .iTunesMetadataKeyCoverArt), (TagAtom.trackNumber, .iTunesMetadataKeyTrackNumber),
            (TagAtom.discNumber, .iTunesMetadataKeyDiscNumber)]
        expect(atoms.allSatisfy { $0.0 == $0.1.rawValue }, "Core's tag names are AVFoundation's iTunes keys")
    }

    /// What becomes of a made book's sources (Settings → General): kept, or the book taken
    /// out of the library. Trashing added files isn't run here, so the self-test leaves the
    /// person's Trash alone; which files those are is checked in CoreTests.
    @MainActor private static func checkSourceCleanup() {
        let fm = FileManager.default
        let settings = AppSettings.shared
        let earlier = settings.sourceCleanup
        defer { settings.sourceCleanup = earlier }
        let library = Library(root: fm.temporaryDirectory.appendingPathComponent("cleanup-\(UUID().uuidString)", isDirectory: true))
        defer { try? fm.removeItem(at: library.root) }
        try? fm.createDirectory(at: library.root, withIntermediateDirectories: true)
        let doc = LibraryDocument(library: library)
        var made = Book(metadata: Metadata(), chapters: [Chapter(name: "One", files: [file("1.m4a", 60)])])
        made.metadata.title = "Made Book"
        made.lastCreated = Date()
        made.createdAs = made.createdKey
        var waiting = made
        waiting.id = UUID()
        waiting.metadata.title = "Not Made Yet"
        waiting.lastCreated = nil
        waiting.createdAs = nil
        doc.add(books: [made, waiting])
        let ids = doc.data.books.map(\.id)

        settings.sourceCleanup = .keep
        doc.cleanUpSources(of: ids)
        expect(doc.data.books.count == 2, "with Keep Them, made books stay in the library")

        // A made book whose audiobook can't be found keeps its audio: there would be nothing left of it.
        settings.sourceCleanup = .removeFromLibrary
        doc.cleanUpSources(of: ids)
        expect(doc.data.books.count == 2 && doc.data.books[0].chapters.map(\.name) == ["One"],
               "clearing: a made book whose audiobook isn't where it was made keeps its audio")

        // Cleared, a made book stays in the library as the audiobook it was made into.
        let madeID = ids[0]
        let inLibrary = library.root.appendingPathComponent("Author/Made Book/1.m4a").path
        doc.edit { d in d.books[0].chapters[0].files[0].storedName = inLibrary }
        var whole = file("Made Book.m4b", 60)
        whole.storedName = "/Volumes/Out/Made Book.m4b"
        let marks = [Chapter(name: "Opening", files: [whole])]
        doc.keepAsAudiobooks([madeID: marks])
        let kept = doc.data.books[0]
        expect(doc.data.books.count == 2 && kept.id == madeID && kept.chapters.map(\.name) == ["Opening"]
               && kept.chapters[0].files[0].storedName == "/Volumes/Out/Made Book.m4b",
               "clearing: the made book stays, and plays the audiobook where it is")
        expect(kept.createdState == .upToDate && OriginalFiles.isAlreadyM4B(kept) && doc.nextStep(of: kept) != .create,
               "clearing: it still counts as made and up to date, and isn't asked to be made again (state \(kept.createdState))")
        expect(doc.clearedAudio[madeID] == [inLibrary], "clearing: the audio it was made from, in the library, is noted for the Trash at quit")
        expect(doc.books(in: .audiobooks).map(\.id) == [madeID] && LibraryFilter.audiobooks.title == "Audiobooks",
               "clearing: the sidebar's Audiobooks lists the books that are made")
        doc.undo()
        expect(doc.data.books[0].chapters[0].files[0].storedName == inLibrary && doc.audioToTrashAtQuit.isEmpty,
               "clearing: Undo gives the book its audio back, and that audio is no longer for the Trash")

        // Audiobooks made earlier are listed again from their files, read where they are.
        var part = file("Old Book.m4b", 120)
        part.storedName = "/Volumes/Out/Old Book.m4b"
        part.originalPath = part.storedName
        let before = doc.data.books.count
        let listed = doc.listAudiobooks([AddedFile(chapters: [Chapter(name: "Start", files: [part])],
                                                   tags: BookTags(album: "Old Book", artist: "Some Writer"))], made: [part.storedName: Date(timeIntervalSince1970: 1000)])
        let old = doc.data.books.first { listed.contains($0.id) }
        expect(listed.count == 1 && doc.data.books.count == before + 1 && old?.metadata.title == "Old Book" && old?.metadata.author == "Some Writer",
               "made audiobooks: a file becomes a book with the details its tags give")
        // Books added back before their reader and description were read get them from their files.
        let filledIn = doc.fillDetails(fromOwnAudiobooks: [listed[0]: BookTags(album: "Other", artist: "Some Writer", albumArtist: "Rae Reader", description: "A ship wakes.")])
        let mended = doc.data.books.first { listed.contains($0.id) }
        expect(filledIn == 1 && mended?.metadata.narratedBy == "Rae Reader" && mended?.metadata.description == "A ship wakes." && mended?.metadata.title == "Old Book"
               && mended?.createdState == .upToDate,
               "made audiobooks: a book missing its reader and description gets them from its file, and still counts as up to date")
        // Moving a made book's pictures and files into its folder is not a change to the book.
        var placed = Book(metadata: Metadata(title: "Placed", author: "Ann Author"), chapters: [Chapter(name: "Start", files: [part])])
        placed.coverArtName = "1234.jpg"
        placed.lastCreated = Date()
        placed.createdAs = placed.createdKey
        var inFolder = placed
        inFolder.coverArtName = "/Library/Ann Author/Placed/cover.jpg"
        inFolder.chapters[0].files[0].storedName = "/Library/Ann Author/Placed/Old Book.m4b"
        expect(inFolder.createdState != .upToDate && inFolder.keepingCreatedState(of: placed).createdState == .upToDate,
               "created state: a cover and files moved into the book's folder leave an up-to-date book up to date")
        var recovered = placed
        recovered.coverArtName = "5678.jpg"
        var recoveredInFolder = recovered
        recoveredInFolder.coverArtName = "1234.jpg"
        var retitled = placed
        retitled.metadata.title = "Placed Again"
        var retitledInFolder = retitled
        retitledInFolder.chapters[0].files[0].storedName = "/Library/Ann Author/Placed Again/Old Book.m4b"
        expect(recovered.createdState == .detailsChanged && recoveredInFolder.keepingCreatedState(of: recovered).createdState == .detailsChanged
               && retitledInFolder.keepingCreatedState(of: retitled).createdState == .detailsChanged,
               "created state: a book whose cover or title changed still counts as changed after its files are placed, by its details and not its audio")
        // Books counted as changed only because their cover was moved are up to date again
        // when they hold what their file holds.
        if let i = doc.data.books.firstIndex(where: { listed.contains($0.id) }) {
            doc.data.books[i].createdAs?.details = "moved"
            let asFile = doc.data.books[i].metadata, names = doc.data.books[i].chapters.map(\.name)
            var edited = asFile
            edited.title = "Another Title"
            expect(doc.data.books[i].createdState == .detailsChanged && doc.restampUnchanged([listed[0]: (edited, names)]) == 0
                   && doc.restampUnchanged([listed[0]: (asFile, names + ["More"])]) == 0 && doc.data.books[i].createdState == .detailsChanged,
                   "made audiobooks: a book that differs from its file, in details or chapters, stays changed")
            expect(doc.restampUnchanged([listed[0]: (asFile, names)]) == 1 && doc.data.books[i].createdState == .upToDate,
                   "made audiobooks: a book that holds what its file holds is up to date again")
        }
        expect(old.map { $0.createdState == .upToDate } == true && old?.createdFiles == [part.storedName] && old?.lastCreated == Date(timeIntervalSince1970: 1000)
               && old?.chapters.first?.files.first?.storedName == part.storedName,
               "made audiobooks: it counts as made when the file was written, and reads the file where it is")
        expect(old.map { doc.books(in: .audiobooks).map(\.id).contains($0.id) && doc.nextStep(of: $0) != .create } == true,
               "made audiobooks: it is listed under Audiobooks and isn't asked to be made")
        doc.selectedBooks = Set(listed)
        expect(old?.readsItsAudiobook == true && doc.booksToCreate.isEmpty && doc.creatable(listed).isEmpty && !doc.data.books[1].readsItsAudiobook,
               "made audiobooks: a book that is its own audiobook isn't offered to be made from itself")
        expect(doc.knownAudiobookPaths.contains(part.storedName) && !doc.knownAudiobookPaths.contains("/Volumes/Out/Other.m4b"),
               "made audiobooks: a file a book already has isn't listed twice")

        // The question after making says where the added files are in a line, not folder by folder.
        let paths = (1...37).flatMap { n in ["a.mp3", "b.mp3"].map { "/Volumes/Storage/Rips/To Sort/100\(n)-book/\($0)" } }
            + ["/Users/me/Downloads/Audiobooks/Sample Book/1.mp3"]
        expect(OriginalFiles.placesSummary(of: paths, home: "/Users/me") == "75 files in 38 folders, in /Volumes/Storage/Rips/To Sort and ~/Downloads/Audiobooks",
               "clearing: added files are summed up by where their folders are (got \(OriginalFiles.placesSummary(of: paths, home: "/Users/me")))")
        expect(OriginalFiles.placesSummary(of: ["/a/b/one.mp3"], home: "/Users/me") == "1 file in /a/b"
               && OriginalFiles.placesSummary(of: ["/a/b/1.mp3", "/a/b/2.mp3"], home: "/Users/me") == "2 files in /a/b",
               "clearing: one folder is named itself")
        let many = ["/a/x/1/f.mp3", "/b/x/1/f.mp3", "/c/x/1/f.mp3", "/d/x/1/f.mp3"]
        expect(OriginalFiles.placesSummary(of: many, home: "/Users/me") == "4 files in 4 folders, in /a/x, /b/x and 2 other places",
               "clearing: more than two places are counted, not listed")
        expect(SourceCleanup.removeFromLibrary.title == "Clear the Working Audio" && SourceCleanup.removeAndTrashOriginals.title == "Clear It and Trash the Added Files Too",
               "clearing: the setting says what happens now: the audio goes, the book stays")
    }

    private static func file(_ name: String, _ seconds: Double) -> AudioFile {
        AudioFile(name: name, storedName: name, duration: seconds, formatID: kAudioFormatMPEG4AAC,
                  formatDescriptionCount: 1, bitRate: 64_000, channels: 1, sampleRate: 32_000)
    }

    private static func checkRules() {
        var audio = AudioSettings()
        audio.applyPreset(.stereo)
        expect(audio.encoder == .aac && audio.dataRate == 96_000 && audio.channels == 2 && audio.sampleRate == 44_100,
               "Stereo is AAC 96 Kbps at 44.1 kHz")
        audio.applyPreset(.mono)
        expect(audio.encoder == .aac && audio.dataRate == 64_000 && audio.channels == 1 && audio.sampleRate == 44_100,
               "Mono is AAC 64 Kbps at 44.1 kHz")
        audio.applyPreset(.monoSmall)
        expect(audio.encoder == .heAAC && audio.dataRate == 32_000 && audio.channels == 1, "Mono, Smaller Files is HE-AAC 32 Kbps")
        audio.applyPreset(.source)
        expect(audio.preset == .source && audio.encoder == .heAAC && audio.dataRate == 32_000, "Same as Source keeps the numbers it had")

        let defaults = AudiobookOptions()
        expect(defaults.audio.passthrough && defaults.format == .m4b && defaults.audio.encoder == .aac
               && defaults.audio.preset == .source && defaults.partStyle == .betweenFiles && defaults.partCount == nil,
               "new books keep the source quality, M4B, Break Between Files, and let their length choose how many parts")
        let mp3s = [AudioFile(name: "a", storedName: "a", duration: 60, formatID: kAudioFormatMPEGLayer3,
                              formatDescriptionCount: 1, bitRate: 127_400, channels: 2, sampleRate: 44_100),
                    AudioFile(name: "b", storedName: "b", duration: 60, formatID: kAudioFormatMPEGLayer3,
                              formatDescriptionCount: 1, bitRate: 96_000, channels: 1, sampleRate: 22_050)]
        let lowRate = [AudioFile(name: "c", storedName: "c", duration: 60, formatID: kAudioFormatMPEGLayer3,
                                 formatDescriptionCount: 1, bitRate: 128_000, channels: 1, sampleRate: 22_050)]
        let fitted = defaults.audio.resolved(for: lowRate)
        expect(fitted.dataRate == 64_000 && fitted.sampleRate == 22_050 && fitted.channels == 1,
               "a bit rate the encoder can't make at that sample rate moves to the nearest it can (got \(fitted.numbersSummary))")
        var he = AudioSettings()
        he.encoder = .heAAC; he.dataRate = 32_000; he.channels = 1; he.sampleRate = 11_025; he.preset = .custom
        expect(he.fittedToEncoder().sampleRate == 16_000 || he.fittedToEncoder().sampleRate == 22_050,
               "HE-AAC below 16 kHz moves up to a sample rate it can encode")
        let same = defaults.audio.resolved(for: mp3s)
        expect(same.dataRate == 128_000 && same.channels == 2 && same.sampleRate == 44_100,
               "Same as Source re-encodes MP3s at their own quality (got \(same.numbersSummary))")
        let earlier = #"{"audio":{"preset":10,"encoder":0,"dataRate":64000,"channels":1,"sampleRate":32000,"passthrough":true},"#
            + #""format":0,"partStyle":5,"partLength":12,"evenParts":false}"#
        let read = try? JSONDecoder().decode(AudiobookOptions.self, from: Data(earlier.utf8))
        expect(read?.format == .m4b && read?.partStyle == .betweenChapters && read?.audio.encoder == .aac
               && read?.audio.preset == .custom && read?.audio.sampleRate == 32_000,
               "options saved as numbers by earlier versions are read (music, for now, as an audiobook); a quality made differently now shows as Custom")
        let earlierSource = try? JSONDecoder().decode(AudioSettings.self, from: Data(#"{"preset":40,"encoder":10}"#.utf8))
        expect(earlierSource?.preset == .source && earlierSource?.encoder == .heAAC, "an earlier Same as Source is read as it")
        let saved = (try? JSONEncoder().encode(AudiobookOptions(partStyle: .perChapter))).map { String(decoding: $0, as: UTF8.self) } ?? ""
        expect(saved.contains(#""partStyle":"per-chapter""#) && saved.contains(#""format":"m4b""#) && saved.contains(#""preset":"source""#),
               "choices are kept by name")
        var highOptions = AudiobookOptions()
        highOptions.audio.applyPreset(.stereo)
        highOptions.audio.passthrough = false
        expect(highOptions.maximumPartLength(for: []) == 13.5 && highOptions.maximumPartSeconds(for: []) == 13.5 * 3600,
               "parts at 44.1 kHz are at most 13.5 hours of samples (Int32.max, in quarter hours), so a 13:00:07 book stays one file")
        var normal = AudiobookOptions()
        normal.audio = AudioSettings(preset: .custom, sampleRate: 32_000, passthrough: false)
        expect(normal.maximumPartLength(for: []) == 18.5, "at 32 kHz parts can be 18.5 hours")
        var highRate = AudiobookOptions()
        highRate.audio.sampleRate = 96_000
        expect(highRate.maximumPartLength(for: []) == 6.0, "part length limit at 96 kHz is 6 hours")
        var passSource = AudioFile(name: "hi", storedName: "hi", duration: 60, formatID: kAudioFormatMPEG4AAC,
                                   formatDescriptionCount: 1, bitRate: 128_000, channels: 2, sampleRate: 96_000)
        expect(defaults.maximumPartLength(for: [Chapter(name: "Hi", files: [passSource])]) == 6.0,
               "pass-through uses the source files' sample rate")
        var bigSource = passSource
        bigSource.sampleRate = 11_025
        bigSource.bitRate = 400_000
        expect(defaults.maximumPartLength(for: [Chapter(name: "Big", files: [bigSource])]) == 21.5,
               "parts stay under 4 GB: at 400 Kbps that is 21.5 hours, before the sample limit")
        // Choosing a quality makes the book in it: AAC files that could be kept as they are only
        // are when they already are that quality (or with Same as Source).
        let ripped = [AudioFile(name: "r", storedName: "r", duration: 60, formatID: kAudioFormatMPEG4AAC,
                                formatDescriptionCount: 1, bitRate: 63_400, channels: 1, sampleRate: 44_100)]
        var keep = AudioSettings()
        keep.applyPreset(.source)
        let keptBySource = keep.passesThrough(ripped)
        keep.applyPreset(.mono)
        let keptByMono = keep.passesThrough(ripped)
        keep.applyPreset(.stereo)
        let keptByStereo = keep.passesThrough(ripped)
        expect(keptBySource && keptByMono && !keptByStereo,
               "files are kept as they are only when they are already the chosen quality")
        var longer = AudiobookOptions()
        longer.audio.applyPreset(.monoLong)
        let rippedBook = [Chapter(name: "R", files: ripped)]
        expect(longer.audio.passthrough && longer.maximumPartLength(for: rippedBook) == 18.5
               && defaults.maximumPartLength(for: rippedBook) == 13.5,
               "choosing a 32 kHz quality for 44.1 kHz files makes parts up to 18.5 hours long, even with Keep files as they are on")
        expect(longer.estimatedBytes(for: rippedBook) == Int64(60 * 48_000 / 8) && defaults.estimatedBytes(for: rippedBook) == Int64(60 * 63_400 / 8),
               "the size follows the chosen bit rate")
        passSource.formatID = kAudioFormatMPEGLayer3
        expect(highOptions.maximumPartLength(for: [Chapter(name: "Hi", files: [passSource])]) == 13.5,
               "re-encoded MP3 uses the chosen sample rate")
        expect(QualityPreset.mono.menuTitle == "Mono · 64 Kbps · 44.1 kHz" && QualityPreset.monoLong.menuTitle == "Mono, Long Books · 48 Kbps · 32 kHz"
               && QualityPreset.source.menuTitle == "Same as Source",
               "quality menus show each choice's bit rate and sample rate")
        expect(AudiobookOptions.maximumPartSeconds(sampleRate: 32_000, bitRate: 48_000) > AudiobookOptions.maximumPartSeconds(sampleRate: 44_100, bitRate: 96_000),
               "a 32 kHz mono book can have longer parts than a 44.1 kHz stereo one")
        // How many parts a book is made into: by its length unless chosen on the Parts slider,
        // never fewer than the longest part players take allows.
        let hour = 3600.0
        func lengths(_ p: [PartPlan]) -> [Int] { p.map { Int($0.duration.rounded()) } }
        expect([14, 14.5, 25, 25.5, 35, 50, 51, 62.5, 63].map { AudiobookOptions.automaticPartCount(seconds: $0 * hour) }
               == [1, 2, 2, 3, 3, 4, 5, 5, 6],
               "the length chooses the parts: up to 14 hours one, 25 two, 35 three, 50 four, then one more for each 12.5 hours")
        expect(AudiobookOptions.fewestParts(seconds: 14 * hour, longest: 13.5 * hour) == 2
               && AudiobookOptions.fewestParts(seconds: 13.5 * hour, longest: 13.5 * hour) == 1
               && AudiobookOptions.fewestParts(seconds: 0, longest: 13.5 * hour) == 1,
               "the fewest parts are as many as the longest part allows")
        let most = [3.5, 5.9, 6, 13, 16, 30, 100].map { AudiobookOptions.mostParts(seconds: $0 * hour, longest: 18.5 * hour) }
        expect(most == [1, 1, 2, 4, 5, 10, 33],
               "the slider grows with the book, parts of three hours or more: a 13 hour book goes up to 4 (got \(most))")
        expect(AudiobookOptions.mostParts(seconds: 6 * hour, longest: 2 * hour) == 3,
               "the slider always reaches the fewest parts the book needs")
        var chosenOne = AudiobookOptions()
        chosenOne.partCount = 1
        var chosenFifty = AudiobookOptions()
        chosenFifty.partCount = 50
        expect(chosenOne.partsToMake(seconds: 14 * hour, longest: 13.5 * hour) == 2
               && chosenFifty.partsToMake(seconds: 16 * hour, longest: 18.5 * hour) == 5
               && chosenOne.partsToMake(seconds: 16 * hour, longest: 18.5 * hour) == 1,
               "a chosen count is kept within what the slider offers")
        let rememberedData = try? JSONEncoder().encode(chosenFifty)
        expect(AudiobookOptions.remembered(from: rememberedData).partCount == nil
               && AudiobookOptions.remembered(from: nil).partCount == nil,
               "a new book doesn't take the last book's number of parts")
        // A 16-hour CD set at 32 kHz: two parts of 8 hours, cut between tracks.
        let set16 = (1...16).map { Chapter(name: "Track \($0)", files: [file("t\($0)", 3600)]) }
        let halves = PartPlanner.plan(chapters: set16, options: AudiobookOptions())
        expect(halves.map { Int($0.duration / 3600) } == [8, 8] && halves[0].segments.allSatisfy { $0.start == 0 },
               "a 16-hour book becomes two equal parts at track ends (got \(halves.map { $0.duration / 3600 }) h)")
        let set14 = Array(set16.prefix(14))
        expect(PartPlanner.plan(chapters: set14, options: AudiobookOptions()).count == 1, "a 14-hour book at 32 kHz stays one file")
        expect(lengths(PartPlanner.plan(chapters: set14, options: highOptions)) == [25_200, 25_200],
               "a 14-hour book at 44.1 kHz needs two parts, since a part can be at most 13.5 hours")
        var fourParts = AudiobookOptions()
        fourParts.partCount = 4
        expect(lengths(PartPlanner.plan(chapters: set16, options: fourParts)) == [14_400, 14_400, 14_400, 14_400],
               "four parts chosen on the slider make four files of 4 hours")

        // A 21 hour book of three chapters (6, 5 and 10 hours), in units of 10 minutes.
        let u = 600.0
        let chapters = [
            Chapter(name: "A", files: [file("a1", 18 * u), file("a2", 18 * u)]),
            Chapter(name: "B", files: [file("b1", 30 * u)]),
            Chapter(name: "C", files: [file("c1", 40 * u), file("c2", 20 * u)]),
        ]
        func parts(_ style: PartStyle, _ list: [Chapter] = chapters, count: Int = 4) -> [PartPlan] {
            var o = AudiobookOptions()
            o.partStyle = style
            o.partCount = count
            return PartPlanner.plan(chapters: list, options: o)
        }
        func units(_ p: [PartPlan]) -> [Int] { p.map { Int(($0.duration / u).rounded()) } }
        let betweenFiles = parts(.betweenFiles)
        expect(units(betweenFiles) == [36, 30, 40, 20],
               "Break Between Files makes the parts asked for as even as file ends allow (got \(units(betweenFiles)))")
        expect(betweenFiles.flatMap(\.chapters).allSatisfy { ["A", "B", "C"].contains($0.title) }
               && betweenFiles[3].chapters.map(\.title) == ["C"], "chapter names stay as they are in later parts")
        let betweenChapters = parts(.betweenChapters, count: 3)
        expect(units(betweenChapters) == [36, 30, 60],
               "Break Between Chapters cuts only at chapter ends (got \(units(betweenChapters)))")
        let threeFiles = [Chapter(name: "1", files: (1...3).map { file("f\($0)", 4 * hour) })]
        expect(lengths(parts(.betweenFiles, threeFiles)) == [14_400, 14_400, 14_400],
               "asking for more parts than there are places to cut makes as many as there are")
        expect(units(parts(.betweenChapters, count: 4)) == [36, 30, 30, 30],
               "a chapter half again as long as an even part is cut inside")
        let ten = [Chapter(name: "1", files: (1...10).map { file("t\($0)", 3600) })]
        var two = AudiobookOptions()
        two.partCount = 2
        expect(lengths(PartPlanner.plan(chapters: ten, options: two)) == [18_000, 18_000],
               "ten 1 hour files in two parts become two 5 hour parts")
        let thirteen = [Chapter(name: "1", files: (1...13).map { file("h\($0)", 3600) })]
        let thirteenParts = lengths(PartPlanner.plan(chapters: thirteen, options: two))
        expect(thirteenParts.sorted() == [21_600, 25_200],
               "a 13 hour book in two parts becomes parts of 6 and 7 hours, cut between files (got \(thirteenParts))")
        let oneFile = [Chapter(name: "1", files: [file("big", 13 * 3600)])]
        expect(lengths(PartPlanner.plan(chapters: oneFile, options: two)) == [23_400, 23_400],
               "one 13 hour file in two parts is cut in the middle into two 6.5 hour parts")
        let equal = parts(.equalLength, count: 3)
        expect(units(equal) == [42, 42, 42], "Equal Length splits evenly (got \(units(equal)))")
        let perChapter = parts(.perChapter)
        expect(units(perChapter) == [36, 30, 60], "Per Chapter makes one part per chapter")
        let long = [Chapter(name: "Long", files: [file("l1", 40 * 3600)])]
        let pieces = parts(.perChapter, long)
        expect(lengths(pieces) == [48_000, 48_000, 48_000], "Per Chapter cuts a chapter longer than the 18 h cap at 32 kHz into equal pieces")
        let longBook = Book(metadata: Metadata(title: "Book"), chapters: long)
        expect(pieces.map { AudiobookFiles.partName(plan: $0, count: pieces.count, book: longBook, style: .perChapter, names: .chapterName) }
               == ["Long, Part 1", "Long, Part 2", "Long, Part 3"], "pieces of a long chapter are named Chapter, Part N")
        let named = Book(metadata: Metadata(title: "Book"), chapters: chapters)
        expect(perChapter.map { AudiobookFiles.partName(plan: $0, count: 3, book: named, style: .perChapter, names: .chapterName) }
               == ["A", "B", "C"], "Per Chapter parts take their chapter's name")
        expect(AudiobookFiles.partName(plan: betweenFiles[1], count: 4, book: named, style: .betweenFiles, names: .chapterName)
               == "Book, Part 2", "other parts are named Title, Part N")
        expect(AudiobookFiles.partName(plan: betweenFiles[0], count: 1, book: named, style: .betweenFiles, names: .chapterName)
               == "Book", "a single part is named after the title")
        expect(AudiobookFiles.fileName(plan: betweenFiles[1], count: 4, book: named, style: .betweenFiles, names: .chapterName, pattern: "<author> - <title>")
               == "Unknown Author - Book, Part 2"
               && AudiobookFiles.fileName(plan: perChapter[0], count: 3, book: named, style: .perChapter, names: .chapterName, pattern: "<author> - <title>") == "A",
               "a file is named by the file name pattern (its title inside stays Title, Part N), or by its chapter when Settings says so")
        expect(AudiobookFiles.releaseDate(year: 2024, month: 3, day: 7) == "2024-03-07T12:00:00Z", "the release date tag is ISO 8601")
        let wordy = String(repeating: "Word ", count: 80)
        expect(AudiobookFiles.shortDescription(wordy).count <= 255 && AudiobookFiles.shortDescription(wordy).hasSuffix("Word…")
               && AudiobookFiles.shortDescription("Short.") == "Short.", "the short description is cut at a word under 255 characters")
        expect(AudiobookFiles.trackNumber(2, of: 3) == Data([0, 0, 0, 2, 0, 3, 0, 0]), "track number atom")
        expect(AudiobookFiles.mediaKind(.m4b) == 2 && AudiobookFiles.mediaKind(.m4a) == 0, "media kind 2 for M4B, 0 for M4A")
        expect(Metadata().genre == "Audiobooks", "default genre")

        checkBookDetails()

        var rename = RenameOptions()
        rename.padNumbers = true
        rename.digits = 2
        expect(ChapterRenamer.name(format: "{title} - {number} of {count}: {name}", number: 3, count: 12, name: "Intro",
                                   title: "My Book", options: rename) == "My Book - 03 of 12: Intro",
               "chapter rename pattern")
        expect(ChapterRenamer.name(format: "{number}. {name} {other}", number: 1, count: 2, name: "{count}", title: "",
                                   options: RenameOptions()) == "1. {count} {other}",
               "placeholders in a chapter's own name, and unknown ones, stay as they are")
        expect(ChapterRenamer.withoutSubtitle("Chapter 2: It was a cold morning") == "Chapter 2"
               && ChapterRenamer.withoutSubtitle("Luku 3: Talvi tuli: aikaisin") == "Luku 3"
               && ChapterRenamer.withoutSubtitle("第3章：雪") == "第3章"
               && ChapterRenamer.withoutSubtitle("Prologue") == "Prologue"
               && ChapterRenamer.withoutSubtitle("10:30 Train") == "10:30 Train"
               && ChapterRenamer.withoutSubtitle(": Untitled") == ": Untitled",
               "subtitles come off chapter names at the colon, keeping the heading")
        var dated = Metadata()
        dated.year = 1987
        let year = (dated.year, dated.date != nil)
        dated.year = nil
        dated.genre = "Spoken Word, Fantasy, audiobooks, Blues"
        expect(year == (1987, true) && dated.date == nil && dated.realGenres == ["Fantasy"]
               && BookTags.usefulGenres("(12)Speech; Science Fiction/Other") == ["Science Fiction"],
               "a book's year sets and clears its date; placeholder genres (\"Spoken Word\", ID3's \"Blues\") give way to real ones")
        func suggested(_ list: Int, _ have: Int, _ existing: CatalogueChapters.Existing) -> CatalogueChapters {
            CatalogueChapters.suggested(listCount: list, chapterCount: have, existing: existing)
        }
        expect(suggested(24, 24, .real) == .rename && suggested(31, 24, .real) == .keep && suggested(0, 24, .real) == .keep
               && suggested(12, 12, .perFile) == .rename && suggested(30, 12, .perFile) == .split
               && suggested(14, 14, .tracks) == .split && suggested(30, 14, .tracks) == .split,
               "a catalogue's chapter list renames found chapters when the counts match, else keeps them; CD tracks are cut at its times")
        let oldRename = try? JSONDecoder().decode(RenameOptions.self, from: Data(#"{"format":"%bt - %c# of %cc: %cn","startNumber":1,"padNumbers":false,"digits":1}"#.utf8))
        expect(oldRename?.format == "{title} - {number} of {count}: {name}", "patterns saved with earlier codes become placeholders")
    }

    /// A title said before its author is misread in Finnish ("Talviyö Henrik Lindqvist …" as
    /// "Lindqvist" by Talviyö Henrik): the book's own title and author are searched with next.
    private static func checkWrittenSearch() {
        let written = BookSuggestion.writtenSearch(title: " Majakanvartijan Talvi ", author: "Henrik Lindqvist", heardTitle: "Lindqvist", heardAuthors: ["Talviyö Henrik"])
        let same = BookSuggestion.writtenSearch(title: "Nappi-Noora", author: "Veli Kaartinen", heardTitle: "nappi noora", heardAuthors: ["Veli Kaartinen"])
        let untitled = BookSuggestion.writtenSearch(title: "", author: "Henrik Lindqvist", heardTitle: "Lindqvist", heardAuthors: [])
        expect(written?.title == "Majakanvartijan Talvi" && written?.author == "Henrik Lindqvist" && same == nil && untitled == nil,
               "lookup: a book whose heard opening finds nothing is searched for by its own title and author, when they differ from what was heard")
    }

    private static func checkCardBadges() {
        expect(BookChecks.badge(done: true, waiting: false) == "checkmark.circle.fill" && BookChecks.badge(done: false, waiting: true) == "circle.fill"
               && BookChecks.badge(done: false, waiting: false) == nil,
               "cards: a part that is done carries a tick and one waiting for a yes a dot, not colour alone")
    }

    private static func checkNarrowWindow() {
        expect(LibraryView.windowMinimum(panelOpen: true) <= 1160 && LibraryView.windowMinimum(panelOpen: false) <= 860
               && LibraryView.isCompact(windowWidth: 1400, panelOpen: true) && !LibraryView.isCompact(windowWidth: 1500, panelOpen: true)
               && !LibraryView.isCompact(windowWidth: 1200, panelOpen: false),
               "window: it narrows to 1160 pt with the panel open, its toolbar compact below the width everything fits in")
    }

    private static func checkFetchOnCover() {
        var named = Metadata(), unnamed = Metadata()
        named.title = "The Lantern Road"; named.author = "Ada Marsh"
        unnamed.title = "The Lantern Road"
        expect(!BookCard.coverOffersFetch(named, preparing: false, hasReview: false) && BookCard.coverOffersFetch(unnamed, preparing: false, hasReview: false)
               && !BookCard.coverOffersFetch(unnamed, preparing: true, hasReview: false) && !BookCard.coverOffersFetch(unnamed, preparing: false, hasReview: true),
               "cards: Fetch Metadata lies on the cover only of a book without a title or author that nothing is being found or waiting for")
    }

    private static func checkCardClick() {
        let a = UUID(), b = UUID()
        expect(LibraryGrid.unfolded(afterSelecting: a, was: nil) == nil && LibraryGrid.unfolded(afterSelecting: b, was: a) == b
               && LibraryGrid.unfolded(afterSelecting: a, was: a) == a,
               "cards: a click selects and doesn't unfold the chapters; chapters already showing follow the selection")
    }

    private static func checkCataloguesLabel() {
        expect(FindBookInfoSheet.cataloguesLabel(on: 5, of: 5) == "All Catalogues" && FindBookInfoSheet.cataloguesLabel(on: 2, of: 5) == "2 of 5 Catalogues"
               && FindBookInfoSheet.cataloguesLabel(on: 0, of: 5) == "No Catalogue",
               "fetch metadata: the catalogues searched are one menu that says how many are on")
        expect(FindBookInfoSheet.leftOutNote(["Open Library"]) == "Open Library has this book too, with nothing yours is missing; tick it to use it anyway."
               && FindBookInfoSheet.leftOutNote(["Open Library", "Finna"]).hasPrefix("Open Library and Finna have this book too"),
               "fetch metadata: the same book in catalogues with nothing the book lacks is left unticked, and the sheet says why")
    }

    private static func checkEmptyLibrary() {
        expect(!LibraryDocument.panelShown(wanted: true, books: 2, queue: true),
               "panel: the Queue is about what runs, not about a book, so the book panel isn't beside it")
        expect(!LibraryDocument.panelShown(wanted: true, books: 0, queue: false) && LibraryDocument.panelShown(wanted: true, books: 2, queue: false)
               && !LibraryDocument.panelShown(wanted: false, books: 2, queue: false),
               "empty library: the book panel stays away until there is a book to show")
        expect(LibraryView.emptyStartsWithCD(discInDrive: true) && !LibraryView.emptyStartsWithCD(discInDrive: false),
               "empty library: the tinted way to start is Import CD with a disc in the drive, else Choose Files")
        expect(!LibraryView.showsPlayer(hasTarget: false, loaded: false) && LibraryView.showsPlayer(hasTarget: true, loaded: false)
               && LibraryView.showsPlayer(hasTarget: false, loaded: true),
               "player: its bar shows once something is selected or playing")
    }

    private static func checkOneTintedCreate() {
        // What was just done gives way to the library's own line after a while.
        let said = Date()
        let plain = StatusNote(text: "Sent 37 audiobooks to Plex", date: said)
        let withFiles = StatusNote(text: "Created “A Book”", files: [URL(fileURLWithPath: "/tmp/a.m4b")], date: said)
        expect(plain.isShown(at: said.addingTimeInterval(19)) && !plain.isShown(at: said.addingTimeInterval(21)),
               "status display: what was just done is shown for twenty seconds")
        expect(withFiles.isShown(at: said.addingTimeInterval(110)) && !withFiles.isShown(at: said.addingTimeInterval(130)),
               "status display: a note whose files can be shown in the Finder stays two minutes")
        // The toolbar's Send button: what it says it will do, and why it can't.
        expect(LibraryDocument.sendTitle(server: "Plex", made: 1) == "Send to Plex"
               && LibraryDocument.sendTitle(server: "Plex", made: 3) == "Send 3 Audiobooks to Plex"
               && LibraryDocument.sendTitle(server: "Plex", made: 0) == "Send to Plex",
               "send button: names the server, and counts the audiobooks when there are several")
        expect(LibraryDocument.sendHelp(servers: ["Plex"], made: 1, selected: 1, busy: false) == "Send the selected audiobook to Plex"
               && LibraryDocument.sendHelp(servers: ["Plex"], made: 3, selected: 3, busy: false) == "Send the 3 selected audiobooks to Plex"
               && LibraryDocument.sendHelp(servers: ["Plex", "Audiobookshelf"], made: 1, selected: 1, busy: false) == "Send the selected audiobook to a server",
               "send button: its tooltip says what goes where")
        expect(LibraryDocument.sendHelp(servers: ["Plex"], made: 2, selected: 3, busy: false)
               == "Send 2 of the 3 selected books to Plex: the other has no audiobook yet"
               && LibraryDocument.sendHelp(servers: ["Plex"], made: 1, selected: 3, busy: false)
               == "Send 1 of the 3 selected books to Plex: the others have no audiobook yet",
               "send button: says when only some of the selected books can go")
        expect(LibraryDocument.sendHelp(servers: ["Plex"], made: 0, selected: 0, busy: false) == "Select a book to send its audiobook to Plex"
               && LibraryDocument.sendHelp(servers: ["Plex"], made: 0, selected: 1, busy: false) == "This book has no audiobook yet: create it, then send it to Plex"
               && LibraryDocument.sendHelp(servers: ["Plex"], made: 0, selected: 2, busy: false) == "These books have no audiobook yet: create them, then send them to Plex"
               && LibraryDocument.sendHelp(servers: ["Plex"], made: 2, selected: 2, busy: true) == "Sending waits until the work under way is done",
               "send button: says why it can't send")
        expect(!LibraryDocument.toolbarTintsCreate(isNext: true, books: 1, panelShown: true)
               && LibraryDocument.toolbarTintsCreate(isNext: true, books: 1, panelShown: false)
               && LibraryDocument.toolbarTintsCreate(isNext: true, books: 3, panelShown: true)
               && !LibraryDocument.toolbarTintsCreate(isNext: false, books: 3, panelShown: false),
               "next step: Create Audiobook is tinted in one place, under the book's panel when that shows the one book, else in the toolbar")
    }

    @MainActor private static func checkReachAndPlace() {
        expect(ClickTarget.minimum >= 20,
               "click targets: links and small buttons are at least 20 pt each way, the Mac's minimum")
        expect(BookDetailsPanel.nextStepEdge == .top,
               "next step: pinned at the top of the book's panel, not at the window's bottom edge")
        let ids = LibraryToolbar.allCases.map(\.rawValue)
        expect(Set(ids).count == ids.count && LibraryToolbar.allCases.contains(.create),
               "toolbar: each item has an id of its own, so the toolbar can be customized")
    }

    @MainActor private static func checkOneMeaningEach() {
        expect(ChapterState.toReview.symbol != ChapterState.notFound(tracks: 3, fromCD: true).symbol
               && ChapterState.toReview.tint != ChapterState.notFound(tracks: 3, fromCD: true).tint,
               "checklist: waiting for a review and something missing don't share a mark or a colour")
        expect(FindBookInfoSheet.listWidth(chosen: false) > FindBookInfoSheet.listWidth(chosen: true),
               "fetch metadata: the list of books has the room until one is chosen")
        expect(!QueuePane.tintsControls(empty: true, paused: false) && QueuePane.tintsControls(empty: false, paused: false)
               && QueuePane.tintsControls(empty: true, paused: true),
               "queue: Run isn't lit green while nothing runs or waits")
        expect(Font.detail == .subheadline, "text: lines people read to decide are 11 pt, a step above the Mac's 10 pt minimum")
    }

    /// Covers in the library's cards and rows are drawn from small copies made in memory, so
    /// a library of 1500-pixel covers doesn't hold each one whole. The files stay as they are.
    /// Remove asks what happens to the files: a book's audio in the library goes to the Trash
    /// unless it is kept, and an audiobook stays on disk unless it is sent along.
    @MainActor private static func checkRemoveChoices() {
        let fm = FileManager.default
        let library = Library(root: fm.temporaryDirectory.appendingPathComponent("remove-\(UUID().uuidString)", isDirectory: true))
        let out = fm.temporaryDirectory.appendingPathComponent("remove-out-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: library.root); try? fm.removeItem(at: out) }
        try? fm.createDirectory(at: library.root, withIntermediateDirectories: true)
        try? fm.createDirectory(at: out, withIntermediateDirectories: true)
        let audiobook = out.appendingPathComponent("Made.m4b")
        fm.createFile(atPath: audiobook.path, contents: Data([1]))
        let doc = LibraryDocument(library: library)
        var working = Book(metadata: Metadata(), chapters: [Chapter(name: "One", files: [file("1.m4a", 60)])])
        working.metadata.title = "Working"
        working.chapters[0].files[0].storedName = library.root.appendingPathComponent("A/Working/1.m4a").path
        var whole = file("Made.m4b", 60)
        whole.storedName = audiobook.path
        var made = Book(metadata: Metadata(), chapters: [Chapter(name: "All", files: [whole])])
        made.metadata.title = "Made"
        made.lastCreated = Date()
        made.createdFiles = [audiobook.path]
        doc.add(books: [working, made])
        let ids = doc.data.books.map(\.id)

        let choices = doc.removeChoices(for: Set(ids))
        expect(choices.working == 1 && choices.audiobooks == 1, "remove: counts the books with audio in the library and those with an audiobook on disk (got \(choices))")
        expect(LibraryDocument.removeQuestion(titles: ["Made"]) == "Remove “Made” from the library?"
               && LibraryDocument.removeQuestion(titles: ["a", "b", "c"]) == "Remove 3 books from the library?",
               "remove: the question names one book, counts several")
        expect(LibraryDocument.trashAudioChoice(working: 1, of: 1) == "Move its audio in the library to the Trash"
               && LibraryDocument.trashAudioChoice(working: 3, of: 3) == "Move their audio in the library to the Trash"
               && LibraryDocument.trashAudioChoice(working: 2, of: 5) == "Move the audio of 2 books to the Trash",
               "remove: the first choice says whose audio goes")
        expect(LibraryDocument.trashAudiobooksChoice(audiobooks: 1, of: 1, alone: true) == "Move the audiobook to the Trash"
               && LibraryDocument.trashAudiobooksChoice(audiobooks: 2, of: 5, alone: false) == "Also move 2 audiobooks to the Trash",
               "remove: the second choice counts the audiobooks")

        // As asked for: audio in the library goes by default, an audiobook stays by default.
        doc.removeBooks(Set(ids))
        expect(!doc.data.books.contains { ids.contains($0.id) } && doc.audioKeptOnRemove.isEmpty && doc.audiobooksToTrashAtQuit.isEmpty,
               "remove: by default nothing is kept back and no audiobook is trashed")
        doc.undo()
        doc.removeBooks(Set(ids), keepingAudio: true, trashingAudiobooks: true)
        expect(doc.audioKeptOnRemove == [ids[0]] && doc.audiobooksToTrashAtQuit == [audiobook.path],
               "remove: audio can be kept on disk, and an audiobook sent to the Trash")
        // Sent to a server and asked to go: the book leaves with its files, as Remove would take it.
        doc.undo()
        let stays = doc.removeSent(sent: [ids[1]], of: ids, removing: false)
        expect(stays == ids && doc.data.books.filter { ids.contains($0.id) }.count == 2, "after sending: books stay unless the setting says to remove them")
        let left = doc.removeSent(sent: [ids[1]], of: ids, removing: true)
        expect(left == [ids[0]] && !doc.data.books.contains { $0.id == ids[1] } && doc.audiobooksToTrashAtQuit == [audiobook.path],
               "after sending: a sent book is removed with its audiobook, and the others are left for the usual clearing")
        expect(LibraryDocument.sentNote(.remove).contains("Trash") && LibraryDocument.sentNote(.keep) != LibraryDocument.sentNote(.remove)
               && AfterSending.remove.title == "Remove the Book and Its Files",
               "after sending: Settings says what each choice does")
        doc.undo()
        expect(doc.data.books.filter { ids.contains($0.id) }.count == 2 && doc.audiobooksToTrashAtQuit.isEmpty, "remove: Undo brings the books back, and their audiobooks stay")
        doc.removeBooks(Set(ids), keepingAudio: false, trashingAudiobooks: true)
        doc.closeLibrary()
        expect(!fm.fileExists(atPath: audiobook.path), "remove: at quit the audiobook is moved to the Trash when that was chosen")
    }

    @MainActor private static func checkCoverThumbnails() {
        let fm = FileManager.default
        let library = Library(root: fm.temporaryDirectory.appendingPathComponent("thumbs-\(UUID().uuidString)", isDirectory: true))
        defer { try? fm.removeItem(at: library.root) }
        let doc = LibraryDocument(library: library)
        func picture(_ name: String, side: Int) -> URL {
            let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            let url = doc.imageURL(name)
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let out = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(out, context.makeImage()!, nil)
            CGImageDestinationFinalize(out)
            return url
        }
        func pixels(_ image: NSImage?) -> Int { image?.representations.map(\.pixelsWide).max() ?? 0 }
        let big = picture("big.jpg", side: 1500), small = picture("small.jpg", side: 200)
        let before = (try? Data(contentsOf: big)) ?? Data()
        expect((440...512).contains(BookCover.pixels(scale: 2)) && (220...260).contains(BookCover.pixels(scale: 1)),
               "covers: the small copy is just enough for the widest card, on a Retina display and on a plain one")
        expect(pixels(doc.thumbnail(named: "big.jpg", scale: 1)) == BookCover.pixels(scale: 1)
               && pixels(doc.thumbnail(named: "big.jpg", scale: 2)) == BookCover.pixels(scale: 2),
               "covers: the copy is made for the display's sharpness, and again when a sharper display is used")
        expect(pixels(doc.thumbnail(named: "big.jpg")) == BookCover.pixels, "covers: a 1500-pixel cover is drawn in a card from a copy of \(BookCover.pixels) pixels (got \(pixels(doc.thumbnail(named: "big.jpg"))))")
        expect(pixels(doc.thumbnail(named: "small.jpg")) == 200, "covers: a small cover isn't made larger")
        expect(doc.thumbnail(named: "big.jpg") === doc.thumbnail(named: "big.jpg"), "covers: the small copy is made once and kept")
        expect(doc.thumbnail(named: "gone.jpg") == nil && doc.thumbnail(named: nil) == nil, "covers: no picture, no copy")
        var book = Book(metadata: Metadata(title: "Quiet Engines"), chapters: [])
        book.coverArtName = "big.jpg"
        expect(pixels(doc.cover(of: book).image) == BookCover.pixels && pixels(doc.image(named: "big.jpg")) == 1500,
               "covers: cards and rows get the small copy; the book panel still shows the cover whole")
        expect((try? Data(contentsOf: big)) == before && fm.fileExists(atPath: small.path), "covers: the files themselves are untouched")
    }

    /// Text that used to be cut short or said three ways: a card's length line, and what a
    /// book that changed after it was made is called on its card, its row and its panel.
    @MainActor private static func checkFinishWording() {
        expect(BookCard.lengthLines(["12 CDs", "136 chapters"], length: "22:26:14")
               == ["12 CDs · 136 chapters · 22:26:14", "136 chapters · 22:26:14", "22:26:14"],
               "card: the length line has shorter forms to fall back on, and each ends in the length")
        expect(BookCard.lengthLines(["9 chapters"], length: "2:48:00") == ["9 chapters · 2:48:00", "2:48:00"]
               && BookCard.lengthLines([], length: "2:48:00") == ["2:48:00"],
               "card: no form of the length line is offered twice")
        let forms = ["12 CDs · 136 chapters · 22:26:14", "136 chapters · 22:26:14", "22:26:14"]
        expect(BookCard.fitting(forms, room: 400) == forms[0] && BookCard.fitting(forms, room: 135) == forms[1]
               && BookCard.fitting(forms, room: 60) == forms[2] && BookCard.fitting(forms, room: 5) == forms[2],
               "card: the longest form that fits is shown, and the length when none does (got \(BookCard.fitting(forms, room: 135)))")
        expect(HeldStill<EmptyView>.follows(mouseDown: true) && !HeldStill<EmptyView>.follows(mouseDown: false),
               "grid: it follows an edge being dragged, and waits for a sliding panel to stop")
        expect(CreatedState.detailsChanged.changedLine(kind: "M4B", ownFile: false) == "Details changed since the M4B was made"
               && CreatedState.audioChanged.changedLine(kind: "M4B", ownFile: false) == "Audio changed since the M4B was made"
               && CreatedState.detailsChanged.changedLine(kind: "M4B", ownFile: true) == "Details changed since it was marked complete",
               "changed: a book that changed after it was made is told what changed and since when")
        expect(BookCard.popOut(hovered: true, reduceMotion: false) > 1.05 && BookCard.popOut(hovered: true, reduceMotion: false) <= 1.1
               && BookCard.popOut(hovered: false, reduceMotion: false) == 1 && BookCard.popOut(hovered: true, reduceMotion: true) == 1,
               "card: the one under the pointer grows a little, unless motion is reduced")
        expect(CreatedState.upToDate.changedLine(kind: "M4B", ownFile: false) == nil && CreatedState.notCreated.changedLine(kind: "M4B", ownFile: false) == nil,
               "changed: a book that is up to date, or was never made, has no such line")
    }

    /// How complete a book's details are, apart from what it needs to be made: its reader,
    /// genres, year and description. Grey and half-filled when some are missing, never orange.
    @MainActor private static func checkDetailCompleteness() {
        var m = Metadata(title: "Quiet Engines", author: "Tomas Reyes")
        expect(m.incompleteDetails == [.narrator, .genres, .year, .description] && m.detailsLine == "No reader, genres, year or description",
               "details: a book with only its title and author lacks its reader, genres, year and description")
        m.narratedBy = "Mia Lund"
        m.genres = ["Science Fiction"]
        expect(m.incompleteDetails == [.year, .description] && m.detailsLine == "No year or description", "details: what is still missing is named, in the panel's order")
        m.year = 2021
        expect(m.detailsLine == "No description", "details: one thing missing is named alone")
        m.description = "A ship wakes."
        expect(m.incompleteDetails.isEmpty && m.detailsLine == "Reader, genres, year and description", "details: all four there, and the line says what it covers")
        var bare = Metadata()
        bare.narratedBy = "  "
        expect(bare.incompleteDetails.contains(.narrator) && !bare.incompleteDetails.contains(.title) && !bare.incompleteDetails.contains(.series)
               && !bare.incompleteDetails.contains(.language),
               "details: blanks don't count, and the title, series and language aren't part of it")

        expect(BookDetailsPanel.detailsMark(missing: []) == "checkmark.circle.fill" && BookDetailsPanel.detailsMark(missing: [.year]) == "circle.lefthalf.filled"
               && BookDetailsPanel.stateSaid(symbol: "circle.lefthalf.filled") == "Some missing",
               "details: the checklist line is half-filled while some are missing, and VoiceOver says so")
        expect(BookDetailsPanel.fetchOnDetailsLine(namesMissing: false, detailsMissing: true)
               && !BookDetailsPanel.fetchOnDetailsLine(namesMissing: true, detailsMissing: true)
               && !BookDetailsPanel.fetchOnDetailsLine(namesMissing: false, detailsMissing: false),
               "details: the checklist has one Fetch Metadata link, on the line that needs it")
        expect(BookChecks.badge(done: true, waiting: false, partial: true) == "circle.lefthalf.filled"
               && BookChecks.badge(done: true, waiting: false, partial: false) == "checkmark.circle.fill"
               && BookChecks.badge(done: false, waiting: false, partial: true) == nil,
               "details: a card's first button has a half mark when the book is named but its details aren't complete")
        expect(BookChecks.detailsSaid(named: [], missing: [.narrator, .year]) == "Title and author. No reader or year"
               && BookChecks.detailsSaid(named: [], missing: []) == "Title and author, reader, genres, year and description"
               && BookChecks.detailsSaid(named: [.author], missing: [.year]) == "Missing: No author",
               "details: the card's first button says what is there and what isn't")

        expect(LibraryFilter.missingBasics.title == "Missing Basics" && LibraryFilter.incompleteDetails.title == "Missing Details"
               && LibraryFilter.incompleteDetails.symbol == "circle.lefthalf.filled", "details: the sidebar tells the two lists apart")
        let fm = FileManager.default
        let library = Library(root: fm.temporaryDirectory.appendingPathComponent("details-\(UUID().uuidString)", isDirectory: true))
        defer { try? fm.removeItem(at: library.root) }
        let doc = LibraryDocument(library: library)
        var whole = Book(metadata: m, chapters: [Chapter(name: "1", files: [file("w.m4a", 60)])])
        whole.coverArtName = "w.jpg"
        let part = Book(metadata: Metadata(title: "Winter Harbour", author: "Ada Marsh"), chapters: [Chapter(name: "1", files: [file("p.m4a", 60)])])
        doc.add(books: [whole, part])
        expect(doc.books(in: .incompleteDetails).map(\.metadata.title) == ["Winter Harbour"]
               && doc.books(in: .missingBasics).map(\.metadata.title) == ["Winter Harbour"],
               "details: Missing Details lists the books still lacking a detail; a book with no cover is still under Missing Basics")
        // ⌘A takes every book the list shows: the sidebar's choice, narrowed by the search.
        doc.selectedBooks = []
        doc.selectShown(in: .all)
        expect(doc.selectedBooks == Set(doc.data.books.map(\.id)) && doc.selectedBooks.count == 2, "select all: every book shown is selected")
        doc.selectShown(in: .incompleteDetails)
        expect(doc.selectedBooks == [doc.data.books[1].id], "select all: only the books of the sidebar's list")
        doc.librarySearch = "quiet"
        doc.selectShown(in: .all)
        expect(doc.selectedBooks == [doc.data.books[0].id], "select all: only the books the search leaves")
        doc.librarySearch = ""
        doc.selectShown(in: .all)
        expect(doc.canDeselectBooks, "deselect: offered while books are selected")
        doc.deselectBooks()
        expect(doc.selectedBooks.isEmpty && !doc.canDeselectBooks, "deselect: no book is selected afterwards, and there is nothing more to deselect")
        doc.selectedBooks = [doc.data.books[0].id]
        doc.librarySearch = "nothing like this"
        doc.selectShown(in: .all)
        expect(doc.selectedBooks == [doc.data.books[0].id], "select all: with no book shown, the selection stays")
        doc.librarySearch = ""
        expect(LibraryRowText.detailsLine(issues: [], missing: [.year]) == "No year" && LibraryRowText.detailsLine(issues: [.cover], missing: [.year]) == nil
               && LibraryRowText.detailsLine(issues: [], missing: []) == nil,
               "details: a list row names missing details only when nothing more pressing is said there")
    }

    /// An earlier rip's CD set (#18): the one set that fits the discs added completes the
    /// book's match, and its review gives the book the set's number of discs.
    @MainActor private static func checkEarlierRipSet() async {
        func set(_ id: String, discs: Int?) -> BookResult {
            var r = catalogueResult(id, "Finna", "Myrskylyhty", "Aarni Vuorela", reader: "Aarni Vuorela")
            r.discCount = discs
            r.isbn = "978000000000" + id.suffix(1)
            r.coverURL = nil
            return r
        }
        let eleven = set("s1", discs: 11), mp3 = set("s2", discs: 1), online = set("s3", discs: nil)
        expect(BookSuggestion.cdSet(among: [eleven, online], discs: 3, known: nil)?.id == "s1", "earlier rip: the only CD set with room for the discs added is the book's")
        expect(BookSuggestion.cdSet(among: [eleven, mp3, online], discs: 1, known: nil) == nil, "earlier rip: two sets that fit, so none is taken")
        expect(BookSuggestion.cdSet(among: [eleven, mp3], discs: 1, known: 11)?.id == "s1", "earlier rip: the rip's own count of discs picks the set")
        expect(BookSuggestion.cdSet(among: [mp3], discs: 3, known: nil) == nil, "earlier rip: a set with fewer discs than were added isn't the book's")
        expect(BookSuggestion.cdSet(among: [eleven], discs: 0, known: nil) == nil, "earlier rip: a book with no discs has no CD set")

        var match = catalogueResult("q9", "AudioSilo", "Myrskylyhty", "Aarni Vuorela", reader: "")
        match.narrator = nil
        match.coverURL = nil
        var withCover = eleven
        withCover.coverURL = URL(string: "https://example.invalid/myrskylyhty.jpg")
        let completed = match.completed(byCDSet: withCover)
        expect(completed.id == "q9" && completed.discCount == 11 && completed.narrator == "Aarni Vuorela" && completed.isbn == eleven.isbn
               && completed.coverURL == withCover.coverURL && completed.source(of: .cover) == "Finna" && completed.source(of: .narrator) == "Finna",
               "earlier rip: the set adds its discs, reader, ISBN and cover to the catalogue's book, and says whose they are")
        var own = match
        own.narrator = "Mia Lund"
        own.coverURL = URL(string: "https://example.invalid/own.jpg")
        let kept = own.completed(byCDSet: withCover)
        expect(kept.narrator == "Mia Lund" && kept.coverURL == own.coverURL && kept.borrowed[.cover] == nil, "earlier rip: what the catalogue's book has stays its own")

        var one = file("d1.flac", 60), two = file("d2.flac", 60)
        one.disc = 1
        two.disc = 2
        let ripped = Book(metadata: Metadata(), chapters: [Chapter(name: "Track 1", files: [one]), Chapter(name: "Track 2", files: [two])])
        var counted = ripped
        counted.discCount = 2
        let loose = Book(metadata: Metadata(), chapters: [Chapter(name: "Track 1", files: [file("a.m4a", 60)])])
        expect(ripped.discCountToFill(from: completed) == 11 && counted.discCountToFill(from: completed) == nil
               && loose.discCountToFill(from: completed) == nil && ripped.discCountToFill(from: mp3) == nil,
               "earlier rip: the set's number of discs goes to a book of discs that has none, when its discs fit")

        let fm = FileManager.default
        let library = Library(root: fm.temporaryDirectory.appendingPathComponent("ripset-\(UUID().uuidString)", isDirectory: true))
        defer { try? fm.removeItem(at: library.root) }
        let doc = LibraryDocument(library: library)
        doc.add(books: [ripped])
        let id = doc.data.books[0].id
        var noCover = completed
        noCover.coverURL = nil
        doc.keepLookup(noCover, answered: true, inBook: id)
        let used = await doc.useReview(ReviewUse(title: "Myrskylyhty", author: "Aarni Vuorela", match: noCover, chapters: .keep), inBook: id)
        let after = doc.data.books[0]
        expect(used && after.discCount == 11 && after.awaitsMoreDiscs && after.metadata.narratedBy == "Aarni Vuorela",
               "earlier rip: its review gives the book the set's number of discs, so it waits for the rest")
        doc.undo()
        expect(doc.data.books[0].discCount == nil, "earlier rip: one Undo takes the number of discs back too")
        expect(ReviewSheet.fillName(discs: 11) == "11 discs in the set", "earlier rip: the review says how many discs it will set")
    }

    @MainActor private static func checkReadable() {
        // Small text needs 4.5:1 against its background, in light and in dark.
        let white = TextColour.RGB(1, 1, 1), dark = TextColour.RGB(0.118, 0.118, 0.118)
        let colours: [(String, TextColour.Pair)] = [("warning", TextColour.warning), ("done", TextColour.done), ("problem", TextColour.problem)]
        expect(colours.allSatisfy { TextColour.contrast($0.1.light, white) >= 4.5 && TextColour.contrast($0.1.dark, dark) >= 4.5 },
               "contrast: orange, green and red text is at least 4.5:1 on the window, light and dark")
        expect(TextColour.contrast(TextColour.secondary(on: white, ink: 0), white) >= 4.5
               && TextColour.contrast(TextColour.secondary(on: dark, ink: 1), dark) >= 4.5,
               "contrast: grey second lines are at least 4.5:1 on the window, light and dark")
        expect(abs(TextColour.contrast(TextColour.RGB(0, 0, 0), white) - 21) < 0.01, "contrast: black on white is 21:1")
        expect(BookDetailsPanel.stateSaid(symbol: "checkmark.circle.fill") == "Done"
               && BookDetailsPanel.stateSaid(symbol: "exclamationmark.circle.fill") == "Needs attention"
               && BookDetailsPanel.stateSaid(symbol: ChapterState.toReview.symbol) == "Waiting for you"
               && BookDetailsPanel.stateSaid(symbol: "circle") == "Not done",
               "VoiceOver: each checklist line says its state, which only its mark showed")
        expect(PausesSheet.tickName(number: 3, start: "20:10") == "Chapter 3 at 20:10",
               "VoiceOver: a tick box in Find Chapters from Pauses says which chapter it keeps")
        expect(LibraryWindowTitle.subtitle(for: URL(fileURLWithPath: "/Users/someone/Music/SonusLibri")) == "SonusLibri",
               "VoiceOver: the window is announced with the library folder's name, not its whole path")
    }

    @MainActor private static func checkMovedWhileHeard() async {
        let staged = URL(fileURLWithPath: "/staging/one.m4a"), filed = URL(fileURLWithPath: "/library/Author/Book/one.m4a")
        var place = staged, asked: [URL] = []
        let told = await LibraryDocument.whereItIsNow({ place }) { url -> String? in
            asked.append(url)
            place = filed
            return url == filed ? "fi" : nil
        }
        var times = 0
        let none = await LibraryDocument.whereItIsNow({ staged }) { _ -> String? in times += 1; return nil }
        expect(told == "fi" && asked == [staged, filed] && none == nil && times == 1,
               "language: a file moved into its book's folder while it was listened to is listened to again there (asked \(asked.map(\.lastPathComponent)), \(times) time(s) for one that stayed)")
    }

    private static func checkBookDetails() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("SonusLibriPlaylist-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir.appendingPathComponent("disc 1"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let m3u = dir.appendingPathComponent("book.m3u")
        try? "#EXTM3U\n#EXTINF:10,One\ndisc 1/01.mp3\n\n/abs/02.mp3\nhttp://example.com/x.mp3\n".write(to: m3u, atomically: true, encoding: .utf8)
        let entries = AudioProbe.playlistEntries(m3u)
        expect(entries.map(\.lastPathComponent) == ["01.mp3", "02.mp3"] && entries[0].path.hasSuffix("disc 1/01.mp3"),
               "M3U playlists list their files in order, relative to the playlist")
        let pls = dir.appendingPathComponent("book.pls")
        try? "[playlist]\nFile1=a.mp3\nTitle1=A\nFile2=b.mp3\nNumberOfEntries=2\n".write(to: pls, atomically: true, encoding: .utf8)
        expect(AudioProbe.playlistEntries(pls).map(\.lastPathComponent) == ["a.mp3", "b.mp3"], "PLS playlists list their files")
        // Telling a book's language from its sound.
        let englishTried = ChapterListener.Language(locale: Locale(identifier: "en_US"), name: "English", installed: true)
        let finnishTried = ChapterListener.Language(locale: Locale(identifier: "fi_FI"), name: "Finnish", installed: true)
        let commas = TryListen.heardWords(Substring(Array(repeating: ",", count: 30).joined(separator: " ") + " the lord mayor and his son have some mansion houses in town"))
        let spoken = TryListen.heardWords("the lord mayor and his son have some mansion houses in the old town by the river where they keep christmas")
        expect(!ChapterListener.fit(commas, to: englishTried).counts && ChapterListener.fit(spoken, to: englishTried).counts,
               "language: commas the recogniser gives for speech it can't follow aren't words")
        let sure = ChapterListener.LanguageFit(sure: 0.9, score: 40, counts: true), surer = ChapterListener.LanguageFit(sure: 1, score: 49, counts: true)
        expect(ChapterListener.told(by: [(englishTried, sure), (finnishTried, surer)])?.id == finnishTried.id
               && ChapterListener.told(by: [(englishTried, sure), (finnishTried, nil)]) == nil
               && ChapterListener.told(by: [(englishTried, ChapterListener.LanguageFit(sure: 0, score: 0, counts: false)), (finnishTried, surer)])?.id == finnishTried.id,
               "language: a stretch one language couldn't be heard in doesn't tell the language; another stretch is tried")
        expect(ChapterListener.guessStarts(duration: 3000) == [60, 1200, 2100] && ChapterListener.guessStarts(duration: 50) == [25],
               "language: three stretches of a file are tried, one of a short file (got \(ChapterListener.guessStarts(duration: 3000)), \(ChapterListener.guessStarts(duration: 50)))")
        expect(Format.either(["English"]) == "English" && Format.either(["English", "Finnish"]) == "English or Finnish"
               && Format.either(["English", "Finnish", "Swedish"]) == "English, Finnish or Swedish",
               "language: the question names the languages tried as a choice")
        // A folder as audiobook shops deliver it: its tracks and a playlist of the same tracks.
        let shop = dir.appendingPathComponent("shop")
        try? FileManager.default.createDirectory(at: shop, withIntermediateDirectories: true)
        for name in ["01.mp3", "02.mp3"] { FileManager.default.createFile(atPath: shop.appendingPathComponent(name).path, contents: Data()) }
        try? "#EXTM3U\n01.mp3\n02.mp3\n".write(to: shop.appendingPathComponent("book.m3u"), atomically: true, encoding: .utf8)
        let scanned = AudioProbe.scan([shop]).audio.map(\.lastPathComponent)
        let both = AudioProbe.scan([shop.appendingPathComponent("book.m3u"), shop.appendingPathComponent("01.mp3")]).audio.map(\.lastPathComponent)
        expect(scanned == ["01.mp3", "02.mp3"] && both == ["01.mp3", "02.mp3"],
               "a folder's playlist doesn't add its tracks a second time (got \(scanned), \(both))")

        expect(BookTags.usefulGenres("(101)Speech") == [] && BookTags.usefulGenres("Fantasy; Audiobook") == ["Fantasy"],
               "generic genre tags are left out")
        var m = Metadata()
        m.genres = ["Fantasy", "fantasy", " Mystery "]
        expect(m.genre == "Fantasy, Mystery" && m.genres == ["Fantasy", "Mystery"], "genres are kept as separate tags")
        var filled = Metadata()
        filled.author = "Typed Author"
        filled.fillEmpty(from: BookTags(album: "Book Title", artist: "Tag Author", albumArtist: nil,
                                                                 composer: "Reader", genres: ["Fantasy"], year: 2020))
        expect(filled.title == "Book Title" && filled.author == "Typed Author" && filled.narratedBy == "Reader"
               && filled.genres == ["Fantasy"] && filled.date != nil, "file tags fill only empty details")
        // An audiobook made here carries its reader as the album artist (the setting's default),
        // and its description and copyright: all three are read back when it is added again.
        var reread = Metadata()
        reread.fillEmpty(from: BookTags(album: "Made Book", artist: "Ann Author", albumArtist: "Rae Reader",
                                        description: "A ship wakes.", copyright: "℗ 2019 Press"))
        expect(reread.author == "Ann Author" && reread.narratedBy == "Rae Reader" && reread.description == "A ship wakes." && reread.copyright == "℗ 2019 Press",
               "file tags: the reader in the album artist, the description and the copyright are read (got \(reread.narratedBy), \(reread.description))")
        var same = Metadata()
        same.fillEmpty(from: BookTags(album: "T", artist: "Ann Author", albumArtist: "Ann Author"))
        var alone = Metadata()
        alone.fillEmpty(from: BookTags(album: "T", albumArtist: "Ann Author"))
        expect(same.narratedBy.isEmpty && alone.author == "Ann Author" && alone.narratedBy.isEmpty,
               "file tags: an album artist who is the author, or the only name there is, isn't taken for the reader")
        var typed = Metadata()
        typed.description = "Mine"
        typed.fillEmpty(from: BookTags(album: "T", description: "Theirs"))
        expect(typed.description == "Mine", "file tags: a description already there is kept")
        var book = Metadata()
        book.author = "Jane Doe"; book.title = "A/B: Story"
        if AppSettings.folders() == NamePattern.standardFolders {
            expect(AudiobookCreator.bookSubfolder(book, format: .m4b, location: .path) == (AppSettings.organizeInFolders ? "Jane Doe/A-B- Story" : ""),
                   "books go in an Author/Title folder")
        }
        expect(AudiobookCreator.bookSubfolder(book, format: .m4a, location: .musicMedia) == "", "the Music app folder gets no subfolders")
        expect(BookLookup.plainText("<p>Hello &amp; <b>bye</b></p>") == "Hello & bye", "catalogue descriptions become plain text")
        checkChapterSplitting()
        checkChapterSpotting()
        checkOpenings()
        checkBookSuggestion()
        checkCreatedKeys()

        var found = LibraryData(metadata: Metadata())
        found.metadata.title = "Project Book"
        found.metadata.author = "Typed Later"
        found.metadata.genres = ["Fantasy", "Mystery"]
        found.metadata.detailSources = ["Title": FoundDetail(source: "AudioSilo", value: "Project Book"),
                                        "Author": FoundDetail(source: "Apple Books", value: "Catalogue Author"),
                                        "Genres": FoundDetail(source: "AudioSilo and Open Library", value: "Fantasy, Mystery")]
        let groups = found.foundDetails
        expect(groups.count == 2 && groups[0].source == "AudioSilo" && groups[0].fields == [.title]
               && groups[1].source == "AudioSilo and Open Library" && groups[1].fields == [.genres],
               "each found detail names its catalogue; a detail edited afterwards drops its source")
        expect(FindBookInfoSheet.sourceNames(["AudioSilo", "Open Library", "AudioSilo"]) == "AudioSilo and Open Library",
               "details merged from several catalogues name each once")
        checkBooks()
        checkDiscs()
        checkLanguages()
        checkCDRips()
        checkRippingASet()
        checkFinna()
        checkAudible()
        checkLibrary()
        let parsed = ["The Tidewright Cycle, Book 3", "Dune #1", "Clockland 2.5", "Emberfall - Book 1/7", "Just a Group", "Saga, Book 3 of 6"].map(BookTags.parseSeries)
        expect(parsed.map(\.name) == ["The Tidewright Cycle", "Dune", "Clockland", "Emberfall", "Just a Group", "Saga"]
               && parsed.map(\.part) == ["3", "1", "2.5", "1", nil, "3"]
               && parsed.map(\.total) == [nil, nil, nil, "7", nil, "6"],
               "series name and number are read from groupings like \"Series, Book 3\" (got \(parsed))")
        let fromSearch = BookLookup.seriesInfo(["id": "s", "name": "The Tidewright Cycle", "position": "1"])
        let fromWork = BookLookup.seriesInfo([["name": "Dune", "position": 2]])
        expect(fromSearch.0 == "The Tidewright Cycle" && fromSearch.1 == "1" && fromWork.0 == "Dune" && fromWork.1 == "2"
               && BookLookup.seriesInfo([]).0 == nil, "AudioSilo series names and numbers are read")
        let seriesPage: [String: Any] = ["works": [["position": "1"], ["position": "2"], ["position": "2.5"], ["position": "3"]]]
        expect(BookLookup.seriesCount(seriesPage) == "3" && BookLookup.seriesID(["id": "s9", "name": "X"]) == "s9",
               "a series' book count leaves out in-between stories like 2.5")
        expect(BookTags.splitNumber("3/6") == ("3", "6") && BookTags.splitNumber("3 of 6") == ("3", "6") && BookTags.splitNumber("4") == ("4", nil),
               "book numbers like 3/6 give the number and the count")
        var saga = Metadata()
        saga.author = "Jane Doe"; saga.title = "A/B: Story"; saga.series = "Saga"; saga.seriesPosition = "2"
        expect(saga.seriesLine == "Saga, Book 2", "the series shows as Series, Book N")
        var counted = saga
        counted.seriesTotal = "6"
        expect(counted.seriesLine == "Saga, Book 2 of 6", "with the count it shows as Series, Book N of M")
        if AppSettings.organizeInFolders && AppSettings.folders() == NamePattern.standardFolders {
            expect(AudiobookCreator.bookSubfolder(saga, format: .m4b, location: .path) == "Jane Doe/Saga/Book 2 - A-B- Story",
                   "books in a series go in Author/Series/Book N - Title")
        }
        expect(NamePattern.folders("<narrator>/[<genre>/]<title>", for: { var m = saga; m.narratedBy = "Lars"; m.genre = ""; return m }()) == "Lars/A-B- Story"
               && NamePattern.fileName("<author> - <title>", for: saga, part: 2) == "Jane Doe - A-B- Story, Part 2"
               && NamePattern.problem(in: "<writer>", forFiles: false) != nil && NamePattern.problem(in: "<author>/<title>", forFiles: true) != nil,
               "folders and files are named by the tags chosen in Settings")
        var tagged = Metadata()
        tagged.fillEmpty(from: BookTags(album: "T", series: "Saga", seriesPart: "4", seriesTotal: "9"))
        expect(tagged.series == "Saga" && tagged.seriesPosition == "4" && tagged.seriesTotal == "9", "series tags in the files fill an empty series")
        // Audible is off until switched on; the defaults are those of the catalogues on from the start.
        let usual = Plugins.catalogues.filter { $0.id != "audible" }
        expect(Plugins.registry.plugins((any BookInfoProvider).self).filter { $0.offers.contains(.chapters) }.map(\.name) == ["AudioSilo", "Audible"]
               && BookLookup.preferred(.cover, among: usual).map(\.rawValue) == ["Apple Books", "Suomalainen Kirjakauppa", "AudioSilo"]
               && BookLookup.preferred(.narrator, among: usual).map(\.rawValue) == ["AudioSilo", "Finna"]
               && BookLookup.preferred(.title, among: usual).isEmpty,
               "each detail lists only catalogues that have it, with built-in defaults when none is chosen")
        func result(_ id: String, _ source: String, _ title: String, _ author: String) -> BookResult {
            BookResult(id: id, source: source, title: title, author: author, genres: [], description: "", copyright: "")
        }
        let hits = [result("s1", "AudioSilo", "Operation Last Light", "Jonah Strand"),
                    result("s2", "AudioSilo", "Operation Last Light", "Jonah Strand"),
                    result("a1", "Apple Books", "Operation Last Light (Unabridged)", "Jonah Strand"),
                    result("o0", "Open Library", "Operation Last Light Guide", "Someone Else"),
                    result("o1", "Open Library", "Operation Last Light: A Novel", "Strand, Jonah & Others"),
                    result("x1", "Apple Books", "Last Light", "Jonah Strand")]
        expect(FindBookInfoSheet.sameBook(as: hits[0], in: hits).map(\.id) == ["s1", "a1", "o1"],
               "clicking a book also picks the same book from each other catalogue")
    }

    /// Find Chapters by Listening, on made-up transcripts: words of 0.3 s, 0.05 s apart, and a
    /// pause of a second at each "|".
    /// Sibling folders that are one book's discs, told apart from folders that are books.
    private static func checkDiscSets(file: (String) -> AudioFile) {
        func piece(_ name: String, _ minutes: Double, album: String? = nil, artist: String? = nil) -> BookGrouping.Piece {
            BookGrouping.Piece(name: name, seconds: minutes * 60, album: album, artist: artist)
        }
        let untitled = (2...21).map { piece("Untitled - 21-03-06 (\($0))", 70, album: "Untitled - 21-03-06 (\($0))", artist: "Unknown") }
        expect(BookGrouping.sets(untitled) == [Array(0..<20)], "CD-length folders with no names of their own are one book's discs")
        let mixed = [piece("Unknown Album (21-03-2006 10-12-33)", 66, album: "Unknown Album (21/03/2006 10:12:33)", artist: "Unknown Artist"),
                     piece("Unknown Album (21-03-2006 11-48-02)", 72, album: "Unknown Album (21/03/2006 11:48:02)", artist: "Unknown Artist"),
                     piece("Untitled - 21-03-06 (2)", 70, album: "Untitled - 21-03-06 (2)", artist: "Unknown"),
                     piece("Untitled - 21-03-06 (3)", 74, album: "Untitled - 21-03-06 (3)", artist: "Unknown")]
        expect(BookGrouping.sets(mixed) == [[0, 1, 2, 3]], "unnamed discs ripped in two sessions are still one book")
        let cdSet = (1...3).map { piece("Myrskylyhty CD\($0)", 75, album: "Myrskylyhty: romaani CD \($0)", artist: "Aarni Vuorela") }
        expect(BookGrouping.sets(cdSet) == [[0, 1, 2]] && BookGrouping.setName(cdSet, parent: "/m/Aarni Vuorela") == "Myrskylyhty"
               && BookGrouping.setTags(BookTags(album: "Myrskylyhty: romaani CD 1")).album == "Myrskylyhty: romaani",
               "discs named and tagged with a disc number are one book, named without it")
        expect(BookGrouping.sets([piece("Starfall 1", 480), piece("Starfall 2", 540)]) == [[0], [1]],
               "whole books whose names differ only by a number stay apart")
        expect(BookGrouping.sets([piece("[Kerr and Vance 03] - The Search for Avalon", 900, album: "The Search for Avalon"),
                                  piece("[Kerr and Vance 04] - The Crown Of Meridian", 950, album: "The Crown of Meridian")]) == [[0], [1]],
               "books of a series stay apart")
        expect(BookGrouping.sets([piece("Book A CD1", 70), piece("Book A CD2", 70), piece("Book B CD1", 70), piece("Book B CD2", 70)]) == [[0, 1], [2, 3]],
               "two books' discs in one folder make two books")
        expect(BookGrouping.sets([piece("Untitled (1)", 70, artist: "Aarni Vuorela"), piece("Untitled (2)", 70, artist: "Aarni Vuorela"),
                                  piece("Untitled (3)", 70, artist: "Sanni Ollila"), piece("Untitled (4)", 70, artist: "Sanni Ollila")]) == [[0, 1], [2, 3]],
               "unnamed discs by different authors make different books")
        expect(BookGrouping.sets([piece("Abbey Road", 47, album: "Abbey Road"), piece("Let It Be", 35, album: "Let It Be")]) == [[0], [1]],
               "CD-length albums with names of their own stay apart")
        expect(BookGrouping.sets([piece("MP3 CD 1", 600), piece("MP3 CD 2", 590)]) == [[0, 1]],
               "long discs (MP3 CDs) named with a disc number are one book")

        func added(_ name: String, _ source: String, _ album: String?) -> AddedFile {
            AddedFile(source: source, chapters: [Chapter(name: name, files: [file(name)])], tags: BookTags(album: album, artist: "Unknown"))
        }
        let ripped = BookGrouping.group([added("t1", "/m/Aarni Vuorela/Myrskylyhty CD2", "Myrskylyhty: romaani CD 2"),
                                         added("s1", "/m/Aarni Vuorela/Myrskylyhty CD1", "Myrskylyhty: romaani CD 1"),
                                         added("u1", "/m/Unknown/Untitled - 21-03-06 (2)", "Untitled - 21-03-06 (2)"),
                                         added("u2", "/m/Unknown/Untitled - 21-03-06 (3)", "Untitled - 21-03-06 (3)")])
        expect(ripped.map(\.name) == ["Myrskylyhty", "Unknown"] && ripped.map { $0.chapters.map(\.name) } == [["s1", "t1"], ["u1", "u2"]]
               && ripped[0].tags.album == "Myrskylyhty: romaani" && ripped[1].tags.album == nil && ripped[1].tags.artist == nil,
               "added disc folders become one book each set, discs in order (got \(ripped.map { $0.chapters.map(\.name) }))")
        let sessions = BookGrouping.group([added("a", "/m/Myrskylyhty/Unknown/Untitled - 21-03-06 (2)", "Untitled - 21-03-06 (2)"),
                                           added("b", "/m/Myrskylyhty/Unknown/Untitled - 21-03-06 (3)", "Untitled - 21-03-06 (3)"),
                                           added("c", "/m/Myrskylyhty/Unknown Artist/Unknown Album (21-03-2006 10-12-33)", "Unknown Album (21/03/2006 10:12:33)"),
                                           added("d", "/m/Myrskylyhty/Unknown Artist/Unknown Album (21-03-2006 11-48-02)", "Unknown Album (21/03/2006 11:48:02)")])
        expect(sessions.map(\.name) == ["Myrskylyhty"] && sessions.first?.chapters.map(\.name) == ["a", "b", "c", "d"],
               "a book's discs ripped in two sessions, each in its own folder, are one book (got \(sessions.map(\.name)))")
        let neighbours = BookGrouping.group([added("t1", "/m/Books/Aarni Vuorela/Myrskylyhty CD1", "Myrskylyhty: romaani CD 1"),
                                             added("t2", "/m/Books/Aarni Vuorela/Myrskylyhty CD2", "Myrskylyhty: romaani CD 2"),
                                             added("u1", "/m/Books/Unknown/Untitled - 21-03-06 (2)", "Untitled - 21-03-06 (2)"),
                                             added("u2", "/m/Books/Unknown/Untitled - 21-03-06 (3)", "Untitled - 21-03-06 (3)")])
        expect(neighbours.map(\.name) == ["Myrskylyhty", "Unknown"], "a named book's discs don't take in another folder's unnamed discs (got \(neighbours.map(\.name)))")

        let root = URL(fileURLWithPath: "/lib", isDirectory: true)
        func loose(_ path: String, album: String?) -> LooseBook {
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            var book = Book()
            book.chapters = [Chapter(name: folder.lastPathComponent, files: [file(folder.lastPathComponent)])]
            book.folderName = path
            return LooseBook(folder: folder, book: book, cover: nil, tags: BookTags(album: album, artist: "Unknown Artist"))
        }
        let adopted = LibraryDocument.joiningDiscSets([loose("/lib/Aarni Vuorela/Myrskylyhty/Untitled (2)", album: "Untitled (2)"),
                                                       loose("/lib/Aarni Vuorela/Myrskylyhty/Untitled (3)", album: "Untitled (3)"),
                                                       loose("/lib/Rory McAllister/Crown", album: "The Crown of Meridian")], root: root)
        expect(adopted.count == 2 && adopted[0].book.folderName == "/lib/Aarni Vuorela/Myrskylyhty" && adopted[0].book.metadata.title == "Myrskylyhty"
               && adopted[0].book.metadata.author == "Aarni Vuorela" && adopted[0].book.chapters.flatMap { $0.files.compactMap(\.disc) } == [1, 2],
               "disc folders found in the library become one book in the folder holding them")
        let twoSessions = LibraryDocument.joiningDiscSets([loose("/lib/Myrskylyhty/Unknown/Untitled (2)", album: "Untitled (2)"),
                                                           loose("/lib/Myrskylyhty/Unknown/Untitled (3)", album: "Untitled (3)"),
                                                           loose("/lib/Myrskylyhty/Unknown Artist/Unknown Album (1)", album: "Unknown Album (1)"),
                                                           loose("/lib/Myrskylyhty/Unknown Artist/Unknown Album (2)", album: "Unknown Album (2)")], root: root)
        expect(twoSessions.count == 1 && twoSessions[0].book.folderName == "/lib/Myrskylyhty" && twoSessions[0].book.metadata.title == "Myrskylyhty"
               && twoSessions[0].book.chapters.flatMap { $0.files.compactMap(\.disc) } == [1, 2, 3, 4],
               "disc folders of two rip sessions in the library become one book, discs numbered on")
        let named = LibraryDocument.joiningDiscSets([loose("/lib/Aarni Vuorela/Myrskylyhty CD1", album: "Myrskylyhty: romaani CD 1"),
                                                     loose("/lib/Aarni Vuorela/Myrskylyhty CD2", album: "Myrskylyhty: romaani CD 2")], root: root)
        expect(named.count == 1 && named[0].book.folderName == "/lib/Aarni Vuorela/Myrskylyhty CD1" && named[0].book.metadata.title == "Myrskylyhty: romaani",
               "named discs in an author's folder become one book kept in its first disc's folder, leaving the author's folder free")

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("abm-copies-\(UUID().uuidString)", isDirectory: true)
        let other = dir.appendingPathComponent("other", isDirectory: true)
        try? FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = Data(repeating: 1, count: 3000), b = Data(repeating: 2, count: 3000)
        let names = ["01 Track 1.mp3": a, "01 Track 1 2.mp3": a, "02 Track 2.mp3": b]
        for (name, data) in names { try? data.write(to: dir.appendingPathComponent(name)) }
        try? a.write(to: other.appendingPathComponent("01 Track 1.mp3"))
        let urls = ["01 Track 1 2.mp3", "01 Track 1.mp3", "02 Track 2.mp3"].map { dir.appendingPathComponent($0) } + [other.appendingPathComponent("01 Track 1.mp3")]
        let kept = BookGrouping.withoutCopies(urls)
        expect(kept.copies == 1 && kept.kept.map(\.lastPathComponent) == ["01 Track 1.mp3", "02 Track 2.mp3", "01 Track 1.mp3"],
               "an identical copy of a file in the same folder is left out, the same file in another folder isn't")
    }

    private static func checkListeningPlan() {
        func spans(_ stretches: [ListeningPlan.Stretch]) -> [[Double]] { stretches.map { [$0.start, $0.end] } }
        // Two long pauses close together, a short one, a long one, and one that ends the file.
        let pauses = [Pause(start: 100, duration: 2.5), Pause(start: 105, duration: 2.2), Pause(start: 300, duration: 1.2),
                      Pause(start: 500, duration: 3), Pause(start: 597, duration: 3)]
        let plan = ListeningPlan.stretches(pauses: pauses, length: 600)
        expect(spans(plan) == [[0, 30], [101.5, 127.2], [502, 523]],
               "listening: the file's start and a while after each long pause are heard (got \(spans(plan)))")
        expect(spans(ListeningPlan.stretches(pauses: [], length: 600, start: 120)) == [[0, 120]]
               && spans(ListeningPlan.stretches(pauses: [], length: 20)) == [[0, 20]],
               "listening: with no long pauses only the file's start is heard, all of a short file")
        // A pause every 24 seconds: nearly everything would be heard, so all of it is, in one go.
        let often = stride(from: 20.0, to: 600, by: 24).map { Pause(start: $0, duration: 2) }
        let whole = ListeningPlan.stretches(pauses: often, length: 600)
        expect(spans(whole) == [[0, 600]] && ListeningPlan.isWhole(whole, length: 600) && !ListeningPlan.isWhole(plan, length: 600),
               "listening: a reader who pauses all the time is heard whole (got \(spans(whole)))")
        // A pause that runs into the file's start joins it.
        // The book's first file: its first five minutes are heard whole, whatever its pauses.
        let first = ListeningPlan.stretches(pauses: [Pause(start: 400, duration: 2.5)], length: 1800, start: ListeningPlan.bookStart)
        expect(spans(first) == [[0, 300], [401.5, 422.5]], "listening: the start of a book's first file is heard for five minutes (got \(spans(first)))")
        let early = ListeningPlan.stretches(pauses: [Pause(start: 28, duration: 2.5)], length: 600)
        expect(spans(early) == [[0, 50.5]], "listening: a pause at the end of the file's start is heard with it (got \(spans(early)))")
    }

    /// Settings → AI Models: a downloaded Whisper model is listened with while it is on this Mac,
    /// and says what it hears. The app got this far, so whisper.cpp's framework was found and loaded.
    private static func checkWhisperModels() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("models-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let settings = MemorySettingsStore(["speechModelsFolder": folder.path])
        expect(MacWhisper.chosen(in: settings) == nil, "AI Models: with no Whisper model chosen, Apple's speech recognition is used")
        settings.set("ggml-base.bin", forKey: MacWhisper.choiceKey)
        expect(MacWhisper.chosen(in: settings) == nil, "AI Models: a chosen model that isn't on this Mac falls back to Apple's")
        FileManager.default.createFile(atPath: folder.appendingPathComponent("ggml-base.bin").path, contents: Data())
        let base = MacWhisper.chosen(in: settings)
        expect(base?.name == "Whisper Base" && base?.model.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL,
               "AI Models: the chosen model in its folder is listened with (got \(base?.name ?? "none"))")
        expect(await base?.languages().count == 100, "AI Models: a multilingual model hears Whisper's 100 languages")
        let english = MacWhisper(model: folder.appendingPathComponent("ggml-base.en.bin"))
        expect(await english.languages().map(\.locale.identifier) == ["en"], "AI Models: an English model hears English only")
        do {
            try await english.prepare(locale: Locale(identifier: "en"), name: "English", progress: { _ in })
            expect(false, "AI Models: a model that is gone can't be listened with")
        } catch {
            expect(error.localizedDescription.contains("Settings → AI Models"), "AI Models: a model that is gone says where to get it again (got \(error.localizedDescription))")
        }
    }

    /// A recogniser that behaves as the Mac's dictation recogniser does on Finnish: a word every
    /// half second is said, but a stretch over 40 seconds gives only what comes after its first
    /// minute, and one over 20 seconds fails.
    private static func checkMissedSpeech() async {
        func said(from start: Double, to end: Double) -> [HeardWord] {
            stride(from: (start * 2).rounded(.up) / 2, to: end, by: 0.5).map { HeardWord("sana", start: $0, end: $0 + 0.3) }
        }
        var asked = 0
        let dictation: MissedSpeech.Hear = { start, seconds in
            asked += 1
            if seconds > 40 { return said(from: start + 60, to: start + seconds) }
            return seconds > 20 ? nil : said(from: start, to: start + seconds)
        }
        // The whole file gave words to 34 s and from 96 s on.
        var heardTo = 0.0
        let filled = (try? await MissedSpeech.filled(said(from: 0, to: 34) + said(from: 96, to: 120), after: &heardTo, hear: dictation)) ?? []
        expect(filled == said(from: 0, to: 120) && heardTo == 119.8,
               "listening: a minute the recogniser passed over is heard again, its words in order (\(filled.count) of 240 words)")
        asked = 0
        let quiet = await MissedSpeech.hearAgain(from: 100, seconds: 62) { _, _ in asked += 1; return [] }
        expect(quiet.isEmpty && asked == 15, "listening: a minute of music is heard again in pieces down to 15 seconds and gives nothing (asked \(asked) times)")
        asked = 0
        let broken = await MissedSpeech.hearAgain(from: 0, seconds: 62) { _, _ in asked += 1; return nil }
        expect(broken.isEmpty && asked == 31, "listening: a stretch that always fails is given up (asked \(asked) times)")
        // Heard again, a long stretch gives a few words and nothing after: the rest is heard too.
        let part = await MissedSpeech.hearAgain(from: 0, seconds: 30) { start, seconds in
            said(from: start, to: start + (seconds > 20 ? 5 : seconds))
        }
        expect(part == said(from: 0, to: 30), "listening: what is left of a stretch heard in part is heard (\(part.count) of 60 words)")
    }

    private static func checkChapterSpotting() {
        func heard(_ script: String, from start: Double = 0) -> HeardStretch {
            var words: [HeardWord] = []
            var at = start
            for token in script.split(separator: " ") {
                if token == "|" { at += 1; continue }
                if token == "||" { at += 2; continue }
                words.append(HeardWord(String(token), start: at, end: at + 0.3))
                at += 0.35
            }
            return HeardStretch(start: start, words: words)
        }
        func titles(_ script: String, _ language: String = "en_US") -> [String] {
            ChapterSpotter.find(in: [heard(script)], language: language).map(\.title)
        }
        expect(titles("Chapter one | The long road. | It was a cold morning. | Chapter 21 | Morning came slowly.") == ["Chapter 1", "Chapter 21"],
               "listening: chapter headings said after a pause are found, spelled out or in digits")
        expect(titles("It was cold. | As we saw in chapter 3 the road was long. We read chapter four. Then we slept. | Back in chapter 2, the map lied.").isEmpty,
               "listening: a chapter mentioned in the middle of a sentence isn't a heading")
        expect(titles("Luku kaksi | Aamu tuli hitaasti ja kylmä tuuli puhalsi. | Kolmas luku | Ilta saapui.", "fi_FI") == ["Luku 2", "3. luku"],
               "listening: Finnish “Luku kaksi” and “Kolmas luku”")
        // Many Finnish readers say only the number at a chapter start ("Yksi."), with a long
        // pause before it.
        let bare = titles("Osa yksi | Sota. || Yksi || Aamu tuli hitaasti ja kylmä tuuli puhalsi pitkin peltoja koko yön. Kukaan ei nukkunut. "
                          + "|| Kaksi || Ilta saapui ja kaikki olivat väsyneitä mutta iloisia siitä. | Hän sanoi | kolme | ja lähti pois kotiin.", "fi_FI")
        expect(bare == ["Osa 1, Luku 1", "Luku 2"],
               "listening: a number said alone after a long pause starts the next chapter (got \(bare))")
        let order = titles("Luku yksi | Aamu tuli. || Seitsemän || Hän odotti pitkään ja katsoi ulos ikkunasta joka päivä. || 1918 || Sota alkoi.", "fi_FI")
        expect(order == ["Luku 1"], "listening: a number alone out of order, or a year, isn't a chapter (got \(order))")
        let long = titles("Kolmastoista luku | Ilta saapui hitaasti. || Kahdeskymmenes ensimmäinen luku | Aamu. || Twenty-first chapter | Rain.", "fi_FI")
        expect(long == ["13. luku", "21. luku", "21. chapter"], "listening: ordinals past twelve (got \(long))")
        // The Finnish recogniser writes a number from twenty on digit by digit ("Luku 2 0").
        let digits = titles("Luku 1 9 | Aamu tuli hitaasti. || Luku 2 0 | Ilta saapui ja kaikki olivat väsyneitä. || Luku 2 1 | Sade alkoi. "
                            + "|| 2 2 || Tuuli yltyi yöllä. || Luku 2 3 | 4 päivää oli kulunut siitä. || 2 8 0 000 || markkaa oli paljon rahaa.", "fi_FI")
        expect(digits == ["Luku 19", "Luku 20", "Luku 21", "Luku 22", "Luku 23"], "listening: a number heard digit by digit (got \(digits))")
        // A part's number said just before the heading, with the pause before the number.
        let numberFirst = titles("Kiitos kaikille ystäville. || yksi luku yksi | Aamu tuli hitaasti ja kylmä tuuli puhalsi. "
                                 + "Hän luki sivulla kaksi luku kolme oli jo alkanut eikä hän ymmärtänyt sitä lainkaan.", "fi_FI")
        expect(numberFirst == ["Luku 1"], "listening: a number said just before a heading doesn't hide it (got \(numberFirst))")
        // The chapter's own title starts with a number word, or with a letter that is a Roman numeral.
        let titleNumber = titles("Toinen luku | ensimmäinen kolmesta vieraasta saapui illalla myöhään. || Kolmas osa | X merkitsee paikkaa kartalla.", "fi_FI")
        expect(titleNumber == ["2. luku", "3. osa"], "listening: a title that begins with a number doesn't hide “Toinen luku” (got \(titleNumber))")
        // The recogniser writes “Kolmas osa” as one word (“kolmasosa”, a third), and “4. osa” and
        // its title as one (“osamaksu”): headings only when they are the next part.
        let fused = titles("Ensimmäinen osa | Alku. Aamu tuli hitaasti. || Toinen osa | Ilta. Hän nukkui. || Kolmasosa | Yö oli pitkä ja kylmä. "
                           + "|| 4 osamaksu || Sade alkoi. Hän söi | neljäsosa | kakusta. || 9 osamaksu || oli maksamatta.", "fi_FI")
        expect(fused == ["1. osa", "2. osa", "3. osa", "4. osa"], "listening: a part heading heard as one word, taken in order (got \(fused))")
        // A part's title, then the chapter's number after a short pause.
        let partThenNumber = titles("Luku 24 | Aamu tuli hitaasti. || Viides osa | Velka | 2 5 | Syksyllä hän lähti pois kotoa. Hän osti | 2 6 | omenaa torilta.", "fi_FI")
        expect(partThenNumber == ["Luku 24", "5. osa, Luku 25"], "listening: the chapter number said after a part's title (got \(partThenNumber))")
        // Words with the pause before each, from a stretch's start or after a minute of narration.
        func timed(_ said: [(String, Double)], after narration: Bool = false) -> [String] {
            var words: [HeardWord] = []
            var at = 0.0
            if narration {
                for _ in 0..<170 { words.append(HeardWord("ja", start: at, end: at + 0.3)); at += 0.35 }
                at -= 0.05
            }
            for (text, pause) in said {
                at += pause
                words.append(HeardWord(text, start: at, end: at + 0.3))
                at += 0.3
            }
            return ChapterSpotter.find(in: [HeardStretch(start: 0, words: words)], language: "fi_FI").map(\.title)
        }
        // At a file's start readers leave shorter pauses around the heading: a jingle's last word
        // then "osa yksi", or a date then the chapter's number.
        let jingle: [(String, Double)] = [("Tunnus", 0), ("osa", 0.42), ("yksi", 0), ("Matka", 0.54), ("alkoi", 3.5), ("aamulla", 0), ("varhain", 0),
                                          ("ja", 0), ("kesti", 0), ("iltaan", 0), ("asti", 0), ("koko", 0), ("päivän", 0), ("ajan", 0), ("niin", 0)]
        let dated: [(String, Double)] = [("Torstai", 0.15), ("2", 0.3), ("3.", 0), ("10.", 0), ("yksi", 0.66), ("Mies", 2.5), ("puhdisti", 0), ("pöydän", 0),
                                         ("ja", 0), ("lähti", 0), ("ulos", 0), ("talosta", 0), ("heti", 0), ("kun", 0), ("ehti", 0), ("sinne", 0)]
        expect(timed(jingle) == ["Osa 1"] && timed(dated) == ["Luku 1"] && timed(jingle, after: true).isEmpty && timed(dated, after: true).isEmpty,
               "listening: at a file's start a heading needs a shorter pause (got \(timed(jingle)), \(timed(dated)), \(timed(jingle, after: true)), \(timed(dated, after: true)))")
        expect(titles("Päivä yksi | sunnuntai. Aamu tuli hitaasti ja kylmä tuuli puhalsi.", "fi_FI") == ["Päivä 1"], "listening: “Päivä yksi” is a heading")
        // A part heading and its first chapter's, said with half a second between them.
        let partChapter: [(String, Double)] = [("ensimmäinen", 1.11), ("osa", 0.45), ("ensimmäinen", 0.48), ("luku", 0.39), ("Aamu", 1.89), ("tuli", 0),
                                               ("hitaasti", 0), ("ja", 0), ("kylmä", 0), ("tuuli", 0), ("puhalsi", 0), ("pitkin", 0), ("peltoja", 0),
                                               ("koko", 0), ("yön", 0), ("ajan", 0)]
        expect(timed(partChapter, after: true) == ["1. osa, 1. luku"],
               "listening: a chapter heading said right after its part's is found (got \(timed(partChapter, after: true)))")
        // Numbers said alone, checked against each other: a count that doesn't begin at one, one
        // that begins again in each part or file, and a stray number among them.
        func kept(_ numbers: [Int?]) -> [String] {
            ChapterSpotter.tidied(numbers.enumerated().map { i, n in
                n.map { HeardChapter(kind: .number, title: "Luku \($0)", start: Double(i) * 600, heard: "", number: $0) }
                    ?? HeardChapter(kind: .part, title: "Osa", start: Double(i) * 600, heard: "")
            }, language: "fi_FI").map(\.title)
        }
        expect(kept([5, 7, 8, 9]) == ["Luku 5", "Luku 7", "Luku 8", "Luku 9"], "listening: numbers that run on needn't begin at one (got \(kept([5, 7, 8, 9])))")
        expect(kept([1, 2, 3, 1, 2, 2, 3, 1, 1, 2]).count == 10 && kept([1, 2, 3, 1, 1, 2]).count == 5 && kept([1, 2, 40, 3, 4]).count == 4 && kept([7]).isEmpty,
               "listening: numbering that begins again is followed, a stray number isn't (got \(kept([1, 2, 3, 1, 2, 2, 3, 1, 1, 2])), \(kept([1, 2, 40, 3, 4])))")
        expect(kept([nil, 2, 3, nil, 2, 3]).count == 6, "listening: after a part heading the numbers may begin again at two (got \(kept([nil, 2, 3, nil, 2, 3])))")
        // A book of titled sections, each counting its chapters from one with no "Osa" said
        // (heard: yksi…neljä, yksi kaksi, yksi…viisi, a section whose "yksi" wasn't heard, and one of a single chapter):
        // each count is a part. One count that begins again, or parts that are said, stay as they are.
        let counted = kept([1, 2, 3, 4, 1, 2, 1, 2, 3, 4, 5, 2, 3, 1, 1, 2])
        expect(counted == ["Osa 1, Luku 1", "Luku 2", "Luku 3", "Luku 4", "Osa 2, Luku 1", "Luku 2", "Osa 3, Luku 1", "Luku 2", "Luku 3", "Luku 4",
                           "Luku 5", "Osa 4, Luku 2", "Luku 3", "Osa 5, Luku 1", "Osa 6, Luku 1", "Luku 2"]
               && kept([1, 2, 3, 1, 2]) == ["Luku 1", "Luku 2", "Luku 3", "Luku 1", "Luku 2"]
               && kept([nil, 1, 2, nil, 1, 2, nil, 1, 2]).filter { $0.hasPrefix("Osa ") }.isEmpty,
               "listening: chapters counted from one again and again are told apart by part (got \(counted))")
        // The section's title is said first, at the file's start, then the number: the chapter
        // starts with the file, not after the title. Later in a file it starts in the pause before.
        let titled: [(String, Double)] = [("Kaksi", 0), ("sanaa", 0), ("otsikkona", 0), ("yksi", 2.0), ("Aamu", 1.3), ("tuli", 0), ("hitaasti", 0), ("ja", 0),
                                          ("kylmä", 0), ("tuuli", 0), ("puhalsi", 0), ("pitkin", 0), ("peltoja", 0), ("koko", 0), ("yön", 0)]
        func starts(_ said: [(String, Double)], from start: Double) -> [Double] {
            var words: [HeardWord] = []
            var at = start
            for (text, pause) in said {
                at += pause
                words.append(HeardWord(text, start: at, end: at + 0.3))
                at += 0.3
            }
            return ChapterSpotter.find(in: [HeardStretch(start: 600, words: words)], language: "fi_FI").map(\.start)
        }
        expect(starts(titled, from: 600) == [600] && starts(titled, from: 660).map { $0.rounded() } == [662],
               "listening: a heading said after a title at a file's start begins where the file does (got \(starts(titled, from: 600)), \(starts(titled, from: 660)))")
        // A book that says "Luku" before its numbers: the times and lists in its text (heard
        // after "Luku 1": "3 5 0"; after "Luku 16": "Yksi… kaksi… kolme…") aren't chapters.
        func worded(_ said: [(Int, Bool)]) -> [String] {
            ChapterSpotter.tidied(said.enumerated().map { i, heading in
                HeardChapter(kind: heading.1 ? .chapter : .number, title: "Luku \(heading.0)", start: Double(i) * 600, heard: "", number: heading.0)
            }, language: "fi_FI").map(\.title)
        }
        let stray = worded([(1, true), (3, false), (2, true), (3, true), (4, true), (1, false), (2, false), (3, false), (5, true), (12, false), (6, true)])
        expect(stray == (1...6).map { "Luku \($0)" } && worded([(1, true), (2, true), (3, false), (4, true), (5, true)]) == (1...5).map { "Luku \($0)" },
               "listening: where chapters are said with “Luku”, a number alone is one only in a gap in the count (got \(stray))")
        // Headings left out and renamed before they are used.
        var one = HeardChapter(title: "Luku 1", start: 0, heard: "", number: 1)
        one.spokenTitle = "Aamu"
        let two = HeardChapter(title: "Luku 2", start: 600, heard: "", number: 2), three = HeardChapter(title: "Luku 3", start: 1200, heard: "", number: 3)
        var edits = HeadingEdits()
        edits.skipped = [two.id]
        edits.names = [one.id: "Alku", three.id: "  "]
        let edited = ChapterSpotter.marks(edits.applied(to: [one, two, three]), bookLength: 1800, spokenTitles: true)
        expect(edited.map(\.title) == ["Alku", "Luku 3"] && edited.map(\.start) == [0, 1200] && HeadingEdits().applied(to: [one, two]) == [one, two],
               "chapters found: headings left out and renamed are used as changed (got \(edited.map(\.title)))")
        // A book analysed earlier still has its headings waiting when the library opens; not
        // once they are used, turned down, or while a file isn't analysed.
        func heardFile(_ name: String, _ headings: [HeardChapter]?) -> AudioFile {
            var file = AudioFile(name: name, storedName: name, duration: 600, formatID: kAudioFormatMPEGLayer3,
                                 formatDescriptionCount: 1, bitRate: 64_000, channels: 2, sampleRate: 44_100)
            file.heard = headings.map { HeardInFile(language: "fi_FI", headings: $0) }
            return file
        }
        var waiting = Book(chapters: [Chapter(name: "a", files: [heardFile("a", [one])]), Chapter(name: "b", files: [heardFile("b", [two])])])
        var turnedDown = waiting
        turnedDown.headingsSetAside = true
        var partly = waiting
        partly.chapters[1].files[0].heard = nil
        var silent = waiting
        for c in silent.chapters.indices { silent.chapters[c].files[0].heard?.headings = [] }
        let reread = try? JSONDecoder().decode(Book.self, from: JSONEncoder().encode(turnedDown))
        expect(waiting.hasHeadingsWaiting && !turnedDown.hasHeadingsWaiting && !partly.hasHeadingsWaiting && !silent.hasHeadingsWaiting
               && reread?.headingsSetAside == true,
               "chapters found: headings heard earlier wait until they are used or turned down")
        waiting.chapters = Chapter.rechapter(waiting.chapters, marks: [SourceChapter(title: "x", start: 0, duration: 0), SourceChapter(title: "y", start: 300, duration: 0)])
        expect(!waiting.hasHeadingsWaiting, "chapters found: a book cut into chapters has none waiting")
        // What is worth a look before headings are used: a count that starts at two, numbers passed over.
        func gaps(_ numbers: [Int]) -> [String] {
            ChapterSpotter.gaps(in: numbers.enumerated().map { i, n in HeardChapter(title: "Luku \(n)", start: Double(i) * 600, heard: "", number: n) })
        }
        expect(gaps([1, 2, 3, 1, 2, 3, 4]).isEmpty && gaps([2, 3, 4]).count == 1 && gaps([1, 2, 4, 5, 9]).first?.hasPrefix("Numbers 3, 6 to 8 weren't heard") == true
               && gaps([81, 82, 84]).first?.hasPrefix("Number 83 wasn't heard") == true,
               "chapters found: a count that starts at two or passes numbers over is pointed out (got \(gaps([2, 3, 4])), \(gaps([1, 2, 4, 5, 9])))")
        // In a book that counts with numbers alone, "4 0" and a first word beginning "päivä…"
        // were read as "40. päivä": it is the next number.
        var day = HeardChapter(kind: .chapter, title: "40. paiva", start: 1200, heard: "", number: 40)
        day.inOrderOnly = true
        let alone = ChapterSpotter.tidied([HeardChapter(kind: .number, title: "Luku 38", start: 0, heard: "", number: 38),
                                           HeardChapter(kind: .number, title: "Luku 39", start: 600, heard: "", number: 39), day,
                                           HeardChapter(kind: .number, title: "Luku 41", start: 1800, heard: "", number: 41)], language: "fi_FI").map(\.title)
        expect(alone == ["Luku 38", "Luku 39", "Luku 40", "Luku 41"], "listening: a number run together with the word after it stays a number (got \(alone))")
        // From a hundred on Finnish dictation writes the number in pieces ("Luku 10 8", "Luku 1
        // 15"), tens with their ones as a word ("Luku 8 0 kolme"), and once cut the word short ("Lu 100").
        let hundreds = titles("Luku 8 2 | Aamu tuli hitaasti. || Luku 8 0 kolme | Ilta saapui myöhään. || Luku 9 9 | Sade alkoi. || Lu 100 | Tuuli yltyi yöllä. "
                              + "|| Luku 10 1 | Lumi suli pois. || Luku 10 8 | Kevät tuli aikaisin. || Luku 1 10 | Kesä meni nopeasti. || Luku 1 15 | Syksy saapui. "
                              + "|| Lu 300 | markkaa oli paljon rahaa siihen aikaan.", "fi_FI")
        expect(hundreds == ["Luku 82", "Luku 83", "Luku 99", "Luku 100", "Luku 101", "Luku 108", "Luku 110", "Luku 115"]
               && titles("Luku 10 | 8 päivää oli kulunut siitä. || Luku 1 | 15 vuotta aiemmin kaikki oli toisin.", "fi_FI") == ["Luku 10", "Luku 1"],
               "listening: chapter numbers from a hundred on, heard in pieces (got \(hundreds))")
        // After the reader's name "yksi" with a second's pause before it and a long one after
        // starts chapter one; a number with only a short pause after it is part of the text.
        func credits(pauseAfter: Double) -> [(String, Double)] {
            [("Kirjan", 0), ("nimi", 0), ("kustantaja", 0.7), ("Kustantamo", 0), ("2", 1.1), ("000", 0), ("lukija", 1.1), ("Maija", 0.4), ("Meikäläinen", 0),
             ("ja", 1.2), ("muut", 0), ("yksi", 1.38), ("Aamu", pauseAfter), ("tuli", 0), ("hitaasti", 0), ("ja", 0), ("kylmä", 0), ("tuuli", 0),
             ("puhalsi", 0), ("pitkin", 0), ("peltoja", 0), ("koko", 0), ("yön", 0), ("ajan", 0)]
        }
        expect(timed(credits(pauseAfter: 4.08)) == ["Luku 1"] && timed(credits(pauseAfter: 0.6)).isEmpty,
               "listening: a number between a lesser pause and a long one is a heading (got \(timed(credits(pauseAfter: 4.08))), \(timed(credits(pauseAfter: 0.6))))")
        expect(titles("Rozdział dwudziesty pierwszy | Padał deszcz.", "pl_PL") == ["Rozdział 21"]
               && titles("Третья глава | Шёл дождь.", "ru_RU") == ["3. глава"],
               "listening: ordinals are read in the book's language")
        expect(titles("Kapitel drei | Es war kalt.", "de_DE") == ["Kapitel 3"] && titles("Chapter IV | The storm.") == ["Chapter 4"],
               "listening: German spelled-out numbers and Roman numerals")
        expect(titles("Part two | Chapter seven | The city was quiet.") == ["Part 2, Chapter 7"],
               "listening: a part heading followed by a chapter heading becomes one")
        expect(titles("Prologue | Long before the war, the town was quiet. | Nobody read the prologue that winter.") == ["Prologue"],
               "listening: Prologue on its own is a heading, in a sentence it isn't")
        expect(titles("Chapter 5 | It was late and the wind blew hard. | Chapter five | More.") == ["Chapter 5"],
               "listening: the same heading heard twice close together counts once")
        expect(titles("第3章 | 他走了。", "zh_CN") == ["第3章"] && titles("第 十二 章 | 他走了。", "zh_CN") == ["第12章"],
               "listening: Chinese 第3章 and 第十二章")
        // As the recogniser heard a real "Chapter eight": a comma after it, and the pause timed
        // as part of the next word.
        let comma = HeardStretch(start: 0, words: [HeardWord("trusted.", start: 338.52, end: 338.9), HeardWord("Chapter", start: 340.68, end: 341.1),
                                                   HeardWord("8,", start: 341.22, end: 341.7), HeardWord("The", start: 341.7, end: 343.14),
                                                   HeardWord("road", start: 343.14, end: 343.32), HeardWord("wound", start: 343.32, end: 343.62)])
        let drawn = HeardStretch(start: 0, words: comma.words.map { HeardWord($0.text == "8," ? "8" : $0.text, start: $0.start, end: $0.end) })
        expect(ChapterSpotter.find(in: [comma], language: "en_US").map(\.title) == ["Chapter 8"]
               && ChapterSpotter.find(in: [drawn], language: "en_US").map(\.title) == ["Chapter 8"],
               "listening: a heading followed by a comma, or by a word holding the pause, is found")
        // Words given one at a time, as the recogniser hears them: headings show up before the
        // end, and keep their ids.
        var live = LiveChapterSpotter(language: "en_US")
        live.begin(at: 0)
        var soFar: [HeardChapter] = []
        for word in heard("Prologue | Long ago the town was quiet and nobody came. | Chapter one | It was cold and the wind blew over the hills all night long. | Chapter two | Snow fell.").words {
            live.add([word])
            soFar = live.found
        }
        live.end()
        expect(soFar.map(\.title) == ["Prologue", "Chapter 1"] && live.found.map(\.title) == ["Prologue", "Chapter 1", "Chapter 2"]
               && Array(live.found.prefix(2).map(\.id)) == soFar.map(\.id),
               "listening: headings are found while words come in, and keep their ids")
        let late = ChapterSpotter.find(in: [heard("It was a long night and the wind blew hard over the hills. | Chapter 1 | Morning.", from: 300)], language: "en_US")
        let marks = ChapterSpotter.marks(late, bookLength: 3600)
        expect(marks.map(\.title) == ["Opening", "Chapter 1"] && marks.first?.start == 0 && abs((marks.last?.start ?? 0) - 305) < 0.1,
               "listening: talk before the first heading becomes an Opening chapter")
        let early = ChapterSpotter.marks([HeardChapter(title: "Chapter 1", start: 20, heard: "")], bookLength: 3600)
        expect(early.map(\.title) == ["Chapter 1"] && early.first?.start == 0 && early.first?.duration == 3600,
               "listening: a first heading near the start begins the book")
        let files = ChapterSpotter.find(in: [heard("Chapter one | Rain.", from: 0), heard("Chapter two | Snow.", from: 1800)], language: "en_US")
        expect(files.map(\.start) == [0, 1800], "listening: a heading at the start of a file starts its chapter there")
        checkHeardWhileRipping()
    }

    /// Headings heard in each track as its disc was ripped, kept with the file and put together
    /// for the whole book when Find Chapters opens.
    private static func checkHeardWhileRipping() {
        func track(_ name: String, _ seconds: Double, heard: [HeardChapter]?, language: String = "fi_FI") -> AudioFile {
            var file = AudioFile(name: name, storedName: name, duration: seconds, formatID: kAudioFormatMPEG4AAC,
                                 formatDescriptionCount: 1, bitRate: 64_000, channels: 2, sampleRate: 44_100)
            file.heard = heard.map { HeardInFile(language: language, headings: $0) }
            return file
        }
        // Disc 1 says "Luku yksi" and, after a pause, "Kaksi."; disc 2 begins with "Kolme." half a
        // minute in; disc 3 wasn't heard yet; disc 4 was heard in Swedish.
        let book = [
            Chapter(name: "CD1", files: [track("1", 3600, heard: [HeardChapter(title: "Luku 1", start: 0, heard: "Luku yksi", number: 1),
                                                                    HeardChapter(kind: .number, title: "Luku 2", start: 1800, heard: "Kaksi", number: 2)])]),
            Chapter(name: "CD2", files: [track("2", 3600, heard: [HeardChapter(kind: .number, title: "Luku 3", start: 30, heard: "Kolme", number: 3),
                                                                    HeardChapter(kind: .number, title: "Luku 7", start: 900, heard: "Seitsemän", number: 7)])]),
            Chapter(name: "CD3", files: [track("3", 3600, heard: nil)]),
            Chapter(name: "CD4", files: [track("4", 3600, heard: [], language: "sv_SE")]),
        ]
        let before = ChapterSpotter.heardBefore(book, language: "fi_FI")
        expect(before.known.map(\.start) == [0, 1800, 3630, 4500] && before.unheard == [2, 3],
               "ripping: headings heard in each disc are placed in the book; files not heard in its language are left to hear (got \(before.known.map(\.start)), \(before.unheard))")
        let tidied = ChapterSpotter.tidied(before.known, language: "fi_FI")
        expect(tidied.map(\.title) == ["Luku 1", "Luku 2", "Luku 3"] && tidied.allSatisfy { $0.kind == .chapter },
               "ripping: numbers said alone run on from one disc to the next, out-of-order ones stay out (got \(tidied.map(\.title)))")
        // Chapter marks cut disc 2 at "Kolme": each piece gets the headings in its own stretch.
        let cut = Chapter.rechapter(book, marks: [SourceChapter(title: "Luku 1", start: 0, duration: 0),
                                                          SourceChapter(title: "Luku 3", start: 3630, duration: 0)])
        expect(ChapterSpotter.heardBefore(cut, language: "fi_FI").known.map(\.start) == [0, 1800, 3630, 4500],
               "ripping: headings heard in a file still sit in the right place after the file is cut at a chapter")
        let saved = try? JSONDecoder().decode(AudioFile.self, from: JSONEncoder().encode(book[0].files[0]))
        expect(saved?.heard == book[0].files[0].heard && saved?.heard?.headings.last?.kind == .number,
               "ripping: what was heard is kept in book.json")
        // What is kept is the headings an analysis took, not the words: a file analysed by an
        // earlier finder (no version in its book.json) is analysed again.
        var earlier = HeardInFile(language: "fi_FI", headings: [])
        earlier.titles = true
        var current = earlier
        current.version = HeardInFile.currentVersion
        let reread = try? JSONDecoder().decode(HeardInFile.self, from: JSONEncoder().encode(current))
        expect(!earlier.isCurrent && current.isCurrent && reread?.isCurrent == true,
               "ripping: a file analysed by an earlier version of the finder is analysed again")
        // A whole book for Review: every file heard, in the language most were heard in.
        let english = [Chapter(name: "1", files: [track("a", 600, heard: [HeardChapter(title: "Chapter 1", start: 0, heard: "Chapter one", number: 1)], language: "en_US")]),
                       Chapter(name: "2", files: [track("b", 600, heard: [HeardChapter(title: "Chapter 2", start: 0, heard: "Chapter two", number: 2)], language: "en_US")]),
                       Chapter(name: "3", files: [track("c", 600, heard: [], language: "fi_FI")])]
        expect(ChapterSpotter.heardInBook(english) == nil, "chapters found: a book with a file not heard in its language isn't ready")
        var ready = english
        ready[2].files[0].heard = HeardInFile(language: "en_US", headings: [])
        let found = ChapterSpotter.heardInBook(ready)
        expect(found?.language == "en_US" && found?.headings.map(\.start) == [0, 600],
               "chapters found: a book whose every file is heard gives its headings in book time (got \(found?.headings.map(\.start) ?? []))")
        expect(ChapterSpotter.heardInBook([Chapter(name: "x", files: [track("x", 60, heard: nil)])]) == nil,
               "chapters found: a book never heard has nothing to show")
    }

    private static func checkChapterSplitting() {
        func file(_ name: String, _ seconds: Double) -> AudioFile {
            AudioFile(name: name, storedName: name, duration: seconds, formatID: kAudioFormatMPEGLayer3,
                      formatDescriptionCount: 1, bitRate: 64_000, channels: 1, sampleRate: 44_100)
        }
        let one = file("1.mp3", 100), two = file("2.mp3", 200)
        let book = [Chapter(name: "1", files: [one], artName: "a.jpg"), Chapter(name: "2", files: [two])]
        let marks = [SourceChapter(title: "Opening", start: 0, duration: 99), SourceChapter(title: "Chapter 1", start: 99, duration: 151),
                     SourceChapter(title: "Chapter 2", start: 250, duration: 50), SourceChapter(title: "Extra", start: 900, duration: 5)]
        let cut = Chapter.rechapter(book, marks: marks)
        expect(cut.map(\.name) == ["Opening", "Chapter 1", "Chapter 2"], "catalogue chapters rename the book (got \(cut.map(\.name)))")
        expect(cut.count == 3 && cut[0].files == [one] && cut[0].artName == "a.jpg"
               && cut[1].files.map(\.startInFile) == [0] && cut[1].files.map(\.duration) == [150]
               && cut[2].files.map(\.startInFile) == [150] && cut[2].files.map(\.duration) == [50],
               "catalogue chapter times split files where a chapter starts inside one, snapping to nearby file ends")
        expect(abs(cut.reduce(0) { $0 + $1.duration } - 300) < 0.001, "re-chaptering keeps every second of the book")
        // Parts shorter than three hours aren't offered, so this book is nine hours long.
        let hours = Chapter.rechapter([Chapter(name: "1", files: [file("1.mp3", 10_800)]), Chapter(name: "2", files: [file("2.mp3", 21_600)])],
                                              marks: [SourceChapter(title: "Opening", start: 0, duration: 10_800),
                                                      SourceChapter(title: "Chapter 1", start: 10_800, duration: 5400),
                                                      SourceChapter(title: "Chapter 2", start: 16_200, duration: 16_200)])
        var options = AudiobookOptions()
        options.partStyle = .betweenChapters
        options.partCount = 2
        let plans = PartPlanner.plan(chapters: hours, options: options)
        expect(plans.count == 2 && plans[1].segments.contains { $0.start == 5400 } && plans[1].chapters.last?.title == "Chapter 2",
               "parts read a split chapter from its own place in the file (got \(plans.map { $0.segments.map(\.start) }))")
        // Eight ripped 1 hour tracks; the reader starts each chapter half a minute into a track.
        let tracks = (1...8).map { Chapter(name: "Track \($0)", files: [file("t\($0).mp3", 3600)]) }
        var twoAtFiles = AudiobookOptions()
        twoAtFiles.partCount = 2
        let often = Chapter.rechapter(tracks, marks: [0, 7230, 14_430, 21_630].map { SourceChapter(title: "C\($0)", start: $0, duration: 0) })
        let nearChapter = PartPlanner.plan(chapters: often, options: twoAtFiles)
        expect(nearChapter.map(\.start) == [0, 14_430] && nearChapter[1].chapters.first?.start == 0,
               "a part cut at a track end moves to the chapter starting half a minute later (got \(nearChapter.map(\.start)))")
        let sparse = Chapter.rechapter(tracks, marks: [0, 10_830].map { SourceChapter(title: "C\($0)", start: $0, duration: 0) })
        expect(PartPlanner.plan(chapters: sparse, options: twoAtFiles).map(\.start) == [0, 14_400],
               "with no chapter start near the cut, parts stay cut at the track end")
        var twoEqual = twoAtFiles
        twoEqual.partStyle = .equalLength
        expect(PartPlanner.plan(chapters: often, options: twoEqual).map(\.start) == [0, 14_400], "Equal Parts stay equal")
        expect(PartPlanner.onChapterStarts([14_400], chapterEnds: [14_430, 28_800], total: 28_800, longest: 14_420) == [14_400],
               "a cut doesn't move to a chapter when a part would get too long")
        let marks2 = file("book.m4b", 300).chapters(splitAt: [SourceChapter(title: "Intro", start: 4, duration: 96),
                                                                                  SourceChapter(title: "Ch 1", start: 100, duration: 200)])
        expect(marks2.map(\.name) == ["Intro", "Ch 1"] && marks2.map { $0.files[0].startInFile } == [0, 100] && marks2.map(\.duration) == [100, 200],
               "a file's own chapter marks become chapters, the first from the file's start")

        let json: [String: Any] = ["chapters": [["title": "Chapter 1", "start_ms": 0, "length_ms": 2966117],
                                                ["title": "", "start_ms": 2966117, "length_ms": 1000]]]
        let list = BookLookup.chapterList(json)
        expect(list.map(\.title) == ["Chapter 1", "Chapter 2"] && abs(list[1].start - 2966.117) < 0.0001,
               "AudioSilo chapter lists become chapter times in seconds")
        expect(BookLookup.genreNames(["hard-science-fiction", "religion-spirituality"]) == ["Hard Science Fiction", "Religion Spirituality"],
               "catalogue genre ids become readable genres")
        let recs = [CatalogRecording(id: "a", narrators: [], minutes: 600, year: nil, publisher: "", chapterCount: 10),
                    CatalogRecording(id: "b", narrators: [], minutes: 970, year: nil, publisher: "", chapterCount: 33),
                    CatalogRecording(id: "c", narrators: [], minutes: 965, year: nil, publisher: "", chapterCount: 0)]
        expect(BookLookup.bestRecording(recs, bookSeconds: 966 * 60)?.id == "b",
               "the recording nearest the book's length with a chapter list is picked")
    }

    /// Writes a short AAC tone file to read from.
    static func tone(_ url: URL, seconds: Double, hz: Double) throws {
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 32_000,
                                       AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64_000]
        let out = try AVAudioFile(forWriting: url, settings: settings)
        let format = out.processingFormat
        let frames = AVAudioFrameCount(seconds * format.sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
        buffer.frameLength = frames
        let samples = buffer.floatChannelData![0]
        for i in 0..<Int(frames) { samples[i] = Float(0.2 * sin(2 * .pi * hz * Double(i) / format.sampleRate)) }
        try out.write(from: buffer)
    }

    /// Two seconds of PCM in two channels: different tones in each, or the same in both.
    private static func twoChannelTone(_ url: URL, different: Bool) throws {
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 2,
                                       AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false]
        let out = try AVAudioFile(forWriting: url, settings: settings)
        let format = out.processingFormat
        let frames = AVAudioFrameCount(2 * format.sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
        buffer.frameLength = frames
        let left = buffer.floatChannelData![0], right = buffer.floatChannelData![1]
        for i in 0..<Int(frames) {
            let t = Double(i) / format.sampleRate
            left[i] = Float(0.2 * sin(2 * .pi * 440 * t))
            right[i] = different ? Float(0.2 * sin(2 * .pi * 660 * t)) : left[i]
        }
        try out.write(from: buffer)
    }

    private static func checkEngine() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("SonusLibriSelfTest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let longMarker = try MacAudioWriter.textSample("Long", start: 11 * 3600, duration: 13 * 3600,
                                                     format: MacAudioWriter.textFormatDescription())
        let markerLength = CMSampleBufferGetDuration(longMarker)
        expect(markerLength.value < Int64(Int32.max) && abs(markerLength.seconds - 13 * 3600) < 0.01,
               "a chapter of 13 hours still fits an MP4 sample length (the cause of \"The operation could not be completed\")")
        let wide = dir.appendingPathComponent("wide.caf"), narrow = dir.appendingPathComponent("narrow.caf")
        try twoChannelTone(wide, different: true)
        try twoChannelTone(narrow, different: false)
        let wideIsStereo = await AudioProbe.isTrueStereo(wide), narrowIsStereo = await AudioProbe.isTrueStereo(narrow)
        expect(wideIsStereo == true && narrowIsStereo == false,
               "a recording with different sound in each channel counts as stereo, the same sound in both as mono (got \(String(describing: wideIsStereo)), \(String(describing: narrowIsStereo)))")
        expect(MacAudioReader.counts(failed: false, reached: 10, wanted: 60) && MacAudioReader.counts(failed: true, reached: 59, wanted: 60)
               && !MacAudioReader.counts(failed: true, reached: 50, wanted: 60) && !MacAudioReader.counts(failed: true, reached: 50, wanted: .infinity),
               "a file that stops reading within 2% of its end is kept, earlier it is damaged: the same rule for Find Chapters and Create")
        let heardFrames = try await Task.detached { () -> Int in
            var frames = 0
            let floatFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: true)!
            try await MacAudioReader.read(wide, from: 0.5, seconds: 1, as: floatFormat) { frames += Int($0.frameLength) }
            return frames
        }.value
        expect(abs(heardFrames - 16_000) < 400, "a stretch of a file is read at the rate asked for (got \(heardFrames) frames for 1 s at 16 kHz)")
        // As a 30-hour file is read in 4-hour pieces, past the decoder's limit (`LongReads`).
        let piecedFrames = try await Task.detached { () -> Int in
            var frames = 0
            let floatFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: true)!
            try await MacAudioReader.read(wide, as: floatFormat, longest: 0.25) { frames += Int($0.frameLength) }
            return frames
        }.value
        expect(abs(piecedFrames - 32_000) < 400, "a file read in short pieces gives all of it, once (got \(piecedFrames) frames for 2 s at 16 kHz)")
        // A folder found in the library is read as Add Files reads it: the same sound in both
        // channels is recorded, so Same as Source makes the book in mono.
        let loose = dir.appendingPathComponent("Jane Doe/Same Twice", isDirectory: true)
        try FileManager.default.createDirectory(at: loose, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: narrow, to: loose.appendingPathComponent("01 Same.caf"))
        let adopted = await LibraryDocument.book(fromFolder: loose, root: dir, rules: AddingRules(nameFromTitleTag: false))
        let adoptedFiles = adopted?.book.chapters.flatMap(\.files) ?? []
        expect(adoptedFiles.count == 1 && adoptedFiles[0].monoContent == true && adoptedFiles[0].name == "01 Same"
               && AudioSettings(preset: .source).resolved(for: adoptedFiles).channels == 1,
               "a book adopted from the library folder notes stereo files that are mono, and Same as Source makes it in mono")
        let wideProbe = try await AudioProbe.probe(wide)
        let added = await AudioProbe.libraryChapters(of: wide, probed: wideProbe, stored: wide, storedName: "wide.caf",
                                                     originalPath: nil, rules: AddingRules())
        expect(added.count == 1 && added[0].files[0].monoContent == false && added[0].files[0].storedName == "wide.caf",
               "a file with different sound in each channel stays stereo when added")
        let ripped = dir.appendingPathComponent("ripped.m4a")
        var ripSettings = AudioSettings()
        ripSettings.channels = 2
        ripSettings.sampleRate = 44_100
        let ripWriter = AudioWriter(segments: [WriterSegment(url: wide, start: 0, duration: 2)],
                                    metadata: CDRip.tags(track: "Track 1", number: 1, of: 9, title: "Long Book", author: "Jane Doe",
                                                         disc: 3, discs: 30, language: "fi"),
                                    settings: ripSettings, passthrough: false, lossless: true)
        try await ripWriter.write(to: ripped)
        let rip = try await AudioProbe.probe(ripped)
        var discNumber = Data()
        for item in try await AVURLAsset(url: ripped).load(.metadata) where item.identifier == .iTunesMetadataDiscNumber {
            discNumber = (try? await item.load(.dataValue)) ?? Data()
        }
        expect(rip.formatID == kAudioFormatAppleLossless && rip.channels == 2 && abs(rip.duration - 2) < 0.1
               && rip.tags.album == "Long Book" && rip.tags.artist == "Jane Doe" && rip.tags.language == "fi"
               && discNumber.suffix(4) == Data([0, 3, 0, 30]),
               "a CD ripped as Apple Lossless is a 2-channel lossless file tagged with the book, author, language and disc 3 of 30")
        let stopped = CancelFlag()
        stopped.set()
        var stoppedWriting = false
        do {
            try await Task.detached {
                try await AudioWriter(segments: [WriterSegment(url: wide, start: 0, duration: 2)], settings: ripSettings,
                                      passthrough: false, cancel: stopped).write(to: dir.appendingPathComponent("stopped.m4a"))
            }.value
        } catch WriterError.canceled { stoppedWriting = true }
        expect(stoppedWriting, "a writer on another thread stops when its cancel flag is set (Stop in the status display)")
        let first = dir.appendingPathComponent("one.m4a"), second = dir.appendingPathComponent("two.m4a")
        try tone(first, seconds: 3, hz: 440)
        try tone(second, seconds: 2, hz: 660)
        let segments = [WriterSegment(url: first, start: 0, duration: 3), WriterSegment(url: second, start: 0, duration: 2)]
        let chapters = [WriterChapter(title: "Opening", start: 0, duration: 3, image: nil),
                        WriterChapter(title: "Second", start: 3, duration: 2, image: nil)]
        var meta = Metadata()
        meta.title = "Self Test"
        meta.genres = ["Fantasy", "Mystery"]
        meta.edition = .unabridged
        meta.series = "Test Saga"
        meta.seriesPosition = "2"
        meta.seriesTotal = "5"
        meta.language = "fi"
        meta.author = "Ann Author"
        meta.narratedBy = "Rae Reader"
        meta.description = "A ship wakes. " + String(repeating: "It is a long way home. ", count: 20) + "The end."
        meta.copyright = "℗ 2019 Press"
        let tagItems = AudiobookFiles.metadataItems(metadata: meta, partTitle: "Self Test", part: 1, of: 1,
                                             coverJPEG: nil, format: .m4b, authorSlot: .artist, narratorSlot: .albumArtist)

        for passthrough in [false, true] {
            var audio = AudioSettings()
            audio.applyPreset(.mono)
            let out = dir.appendingPathComponent(passthrough ? "pass.m4a" : "encoded.m4a")
            let bookWriter = AudioWriter(segments: segments, chapters: chapters, metadata: tagItems,
                                         settings: audio, passthrough: passthrough, language: meta.language)
            try await bookWriter.write(to: out)
            let asset = AVURLAsset(url: out)
            let seconds = try await asset.load(.duration).seconds
            let locales = try await asset.load(.availableChapterLocales)
            let groups = try await asset.loadChapterMetadataGroups(withTitleLocale: locales.first ?? .current,
                                                                    containingItemsWithCommonKeys: [])
            let name = passthrough ? "pass-through" : "re-encoded"
            expect(abs(seconds - 5) < 0.3, "\(name) audiobook is 5 s long (got \(String(format: "%.2f", seconds)))")
            expect(groups.count == 2, "\(name) audiobook has 2 chapters (got \(groups.count))")
            let tags = try await asset.loadMetadata(for: .iTunesMetadata)
            expect(tags.contains { $0.identifier == .iTunesMetadataSongName }, "\(name) audiobook keeps its title tag")
            var genre = "", edition = "", languageName = ""
            for item in try await asset.load(.metadata) {
                if item.identifier == .iTunesMetadataUserGenre { genre = (try? await item.load(.stringValue)) ?? "" }
                if item.identifier?.rawValue == "itlk/com.apple.iTunes.ABRIDGED" { edition = (try? await item.load(.stringValue)) ?? "" }
                if item.identifier?.rawValue == "itlk/com.apple.iTunes.LANGUAGE" { languageName = (try? await item.load(.stringValue)) ?? "" }
            }
            expect(genre == "Fantasy, Mystery" && edition == "Unabridged",
                   "\(name) audiobook has its genres and edition tags (got \"\(genre)\", \"\(edition)\")")
            let reread = try await AudioProbe.probe(out)
            let trackLanguage = try await asset.loadTracks(withMediaType: .audio).first?.load(.languageCode)
            expect(languageName == "Finnish" && trackLanguage == "fin" && reread.tags.language == "fi",
                   "\(name) audiobook carries its language as a tag and on its audio track, and reads it back (got \(languageName), \(trackLanguage ?? "-"), \(reread.tags.language ?? "-"))")
            expect(reread.tags.series == "Test Saga" && reread.tags.seriesPart == "2" && reread.tags.seriesTotal == "5",
                   "\(name) audiobook carries its series, number and count, and reads them back (got \(reread.tags.series ?? "-"), \(reread.tags.seriesPart ?? "-") of \(reread.tags.seriesTotal ?? "-"))")
            var back = Metadata()
            back.fillEmpty(from: reread.tags)
            expect(back.author == "Ann Author" && back.narratedBy == "Rae Reader" && back.description == meta.description && back.copyright == "℗ 2019 Press",
                   "\(name) audiobook's author, reader, description and copyright are read back whole (got \(back.author), \(back.narratedBy), \(back.description.count) of \(meta.description.count) characters, \(back.copyright))")
            let marks = await MacAudioProbe.chapterMarks(asset, length: seconds)
            expect(marks.map(\.title) == ["Opening", "Second"] && abs((marks.last?.start ?? 0) - 3) < 0.05,
                   "\(name) audiobook's chapter marks are read back when it is added as a source")
            if !passthrough {
                var tooHigh = AudioSettings()
                tooHigh.preset = .custom; tooHigh.passthrough = false
                tooHigh.dataRate = 128_000; tooHigh.channels = 1; tooHigh.sampleRate = 22_050
                let fittedOut = dir.appendingPathComponent("fitted.m4a")
                do {
                    try await AudioWriter(segments: segments, chapters: [], metadata: [], settings: tooHigh, passthrough: false).write(to: fittedOut)
                    expect(true, "building at 128 Kbps mono 22 kHz no longer fails with Cannot Encode Media")
                } catch {
                    expect(false, "building at 128 Kbps mono 22 kHz no longer fails with Cannot Encode Media (got \(error.localizedDescription))")
                }
                // A chapter cut out of the middle of a file: the writer must start inside the file.
                let probed = try await AudioProbe.probe(out)
                let file = AudioFile(name: "book", storedName: out.lastPathComponent, duration: probed.duration,
                                     formatID: probed.formatID, formatDescriptionCount: 1, bitRate: probed.bitRate,
                                     channels: probed.channels, sampleRate: probed.sampleRate)
                let split = file.chapters(splitAt: probed.chapters)
                let plans = PartPlanner.plan(chapters: split, options: AudiobookOptions())
                let second = dir.appendingPathComponent("second.m4a")
                try await AudioWriter(segments: plans[0].segments.suffix(1).map { WriterSegment(url: out, start: $0.start, duration: $0.duration) },
                                      chapters: [], metadata: [], settings: audio, passthrough: false).write(to: second)
                let length = try await AVURLAsset(url: second).load(.duration).seconds
                expect(split.map(\.name) == ["Opening", "Second"] && abs(length - 2) < 0.3,
                       "a file with chapter marks becomes one chapter per mark, each playing its own stretch (got \(String(format: "%.2f", length)) s)")
            }
        }

        // Update Details: the created file's audio copied as it is, under new details.
        let encoded = dir.appendingPathComponent("encoded.m4a")
        let before = try await AudioProbe.probe(encoded)
        var renamed = meta
        renamed.title = "Renamed"
        let updated = dir.appendingPathComponent("updated.m4a")
        let plan = PartPlan(index: 0, segments: [], chapters: [PartChapter(chapterIndex: 0, title: "First", start: 0, duration: 3),
                                                               PartChapter(chapterIndex: 1, title: "Last", start: 3, duration: 2)])
        let updateWriter = AudiobookCreator.partWriter(plan, name: "Renamed", of: 1, book: Book(metadata: renamed), imported: dir,
                                                       coverJPEG: nil, chapterImages: [:], passthrough: false, authorSlot: .albumArtist,
                                                       narratorSlot: .composer, fromCreated: (encoded, before.duration))
        let started = Date()
        try await updateWriter.write(to: updated)
        let after = try await AudioProbe.probe(updated)
        let afterMarks = await MacAudioProbe.chapterMarks(AVURLAsset(url: updated), length: after.duration)
        expect(updateWriter.passthrough && after.formatID == before.formatID && abs(after.duration - before.duration) < 0.05
               && after.tags.album == "Renamed" && afterMarks.map(\.title) == ["First", "Last"],
               "Update Details copies a created file's audio as it is, with the new title and chapter names (in \(String(format: "%.2f", Date().timeIntervalSince(started))) s)")

        // Update Original Files: an added .m4b rewritten where it is, its audio copied as it is,
        // with the book's details and chapter marks, or its details alone keeping its own marks.
        let originals = dir.appendingPathComponent("Originals", isDirectory: true)
        try FileManager.default.createDirectory(at: originals, withIntermediateDirectories: true)
        let original = originals.appendingPathComponent("Added Book.m4b")
        try FileManager.default.copyItem(at: encoded, to: original)
        var opening = AudioFile(name: "Added Book", storedName: "Added Book.m4b", duration: 3, formatID: before.formatID,
                                formatDescriptionCount: 1, bitRate: before.bitRate, channels: before.channels,
                                sampleRate: before.sampleRate, originalPath: original.path)
        var closing = opening
        closing.id = UUID()
        closing.clipStart = 3
        closing.duration = 2
        opening.clipStart = nil
        var retitled = meta
        retitled.title = "Retitled"
        var addedBook = Book(metadata: retitled, chapters: [Chapter(name: "Prologue", files: [opening]), Chapter(name: "Epilogue", files: [closing])])
        let originalsPlan = OriginalFiles.plan(addedBook) { FileManager.default.fileExists(atPath: $0) }
        expect(originalsPlan.canUpdate && originalsPlan.files.map(\.path) == [original.path],
               "a book added from an AAC .m4b can have its original file updated (\(originalsPlan.problem ?? "ok"))")
        let removeOld: @Sendable (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }
        if let target = originalsPlan.files.first {
            let withChapters = AudiobookCreator.originalWriter(target, length: before.duration, keeping: nil, number: 0, of: 1, book: addedBook,
                                                               coverJPEG: nil, chapterImages: [:], authorSlot: .albumArtist, narratorSlot: .composer)
            try await AudiobookCreator.overwrite(original, with: withChapters, discard: removeOld)
            let rewritten = try await AudioProbe.probe(original)
            let rewrittenMarks = await MacAudioProbe.chapterMarks(AVURLAsset(url: original), length: rewritten.duration)
            let leftovers = try FileManager.default.contentsOfDirectory(atPath: originals.path)
            expect(rewritten.formatID == before.formatID && abs(rewritten.duration - before.duration) < 0.05
                   && rewritten.tags.album == "Retitled" && rewrittenMarks.map(\.title) == ["Prologue", "Epilogue"]
                   && abs((rewrittenMarks.last?.start ?? 0) - 3) < 0.05 && leftovers == ["Added Book.m4b"],
                   "Update Original Files rewrites the added .m4b under its own name, audio as it is, with the book's title and chapters (got \(rewrittenMarks.map(\.title)), \(leftovers))")
            addedBook.metadata.title = "Details Only"
            addedBook.chapters[0].name = "Not Written"
            let detailsOnly = AudiobookCreator.originalWriter(OriginalFiles.plan(addedBook) { _ in true }.files[0], length: rewritten.duration,
                                                              keeping: rewritten.chapters, number: 0, of: 1, book: addedBook, coverJPEG: nil,
                                                              chapterImages: [:], authorSlot: .albumArtist, narratorSlot: .composer)
            try await AudiobookCreator.overwrite(original, with: detailsOnly, discard: removeOld)
            let kept = try await AudioProbe.probe(original)
            let keptMarks = await MacAudioProbe.chapterMarks(AVURLAsset(url: original), length: kept.duration)
            expect(kept.tags.album == "Details Only" && keptMarks.map(\.title) == ["Prologue", "Epilogue"],
                   "Update Original Files with details only keeps the file's own chapter marks (got \(keptMarks.map(\.title)))")
        }
    }
}
