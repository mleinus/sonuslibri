import Foundation
import Testing
import AudiobookCore
import CDPlugins
import CataloguePlugins
import FinnishPlugins
import ServerPlugins
import ExamplePlugins

// Checks of the portable code (Core and the portable plugins), run with `swift test` on the
// Mac and on Linux (`make test-linux`). The app's `--self-test` covers the Mac side: real
// audio, real discs, the window.

/// A stand-in audio engine, so Core runs without a platform's: it answers what AAC encoders
/// usually allow and reads or writes nothing.
struct StandInEngine: AudioEngine {
    func probe(_ url: URL) async throws -> ProbedAudio { throw MessageError(message: "no audio here") }
    func duration(of url: URL) async throws -> Double { throw MessageError(message: "no audio here") }
    func write(_ job: AudioWriter, to url: URL) async throws { throw MessageError(message: "no audio here") }
    func encodableBitRates(format: UInt32, sampleRate: Double, channels: Int) -> [Int] {
        channels == 1 ? [16_000, 24_000, 32_000, 48_000, 64_000] : [64_000, 96_000, 128_000, 192_000, 256_000, 320_000]
    }
    func isTrueStereo(_ url: URL, seconds: Double) async -> Bool? { nil }
    func readsAudio(extension ext: String) -> Bool { false }
}

private func file(_ name: String, _ seconds: Double, rate: Double = 32_000) -> AudioFile {
    AudioFile(name: name, storedName: name, duration: seconds, formatID: AudioFormat.aac,
              formatDescriptionCount: 1, bitRate: 64_000, channels: 1, sampleRate: rate)
}

@Suite struct PlatformLayer {
    init() { if !Platform.isInstalled { Platform.install(audio: StandInEngine()) } }

    /// Why a service couldn't be reached, in words: Foundation's own differ by system, and on
    /// Linux are only "The operation could not be completed. (NSURLErrorDomain error -1001.)".
    @Test func whyAServiceCouldNotBeReachedIsSaidInWords() {
        #expect(Web.why(URLError(.timedOut)) == "it didn't answer in time")
        #expect(Web.why(NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotFindHost)) == "its address wasn't found")
        #expect(Web.why(URLError(.notConnectedToInternet)) == "this computer isn't connected to the internet")
        #expect(Web.why(URLError(.cannotConnectToHost)) == "it refused the connection")
        #expect(Web.why(MessageError(message: "Something else.")) == "Something else.")
    }

    /// A disc whose every track one database confirmed isn't told to a second one.
    @Test func aSecondOpinionIsNotAskedOnceADiscIsConfirmed() async {
        struct Check: RipChecker {
            let id: String
            var name: String { id }
            let summary = "", version = "1.0.0", author = "Tests"
            let section = SettingsSection.cds
            var confirms = false, second = false
            var secondOpinion: Bool { second }
            func check(_ disc: RippedDisc) async -> RipReport { RipReport(note: id, confirmed: confirms) }
        }
        let disc = RippedDisc(toc: nil, tracks: [])
        var sure = RipChecking()
        let first = await sure.ask(Check(id: "first", confirms: true), about: disc)
        let second = await sure.ask(Check(id: "second", second: true), about: disc)
        let third = await sure.ask(Check(id: "third"), about: disc)
        #expect(first?.note == "first" && second == nil && third?.note == "third")
        var unsure = RipChecking()
        _ = await unsure.ask(Check(id: "first"), about: disc)
        #expect(await unsure.ask(Check(id: "second", second: true), about: disc)?.note == "second")
        #expect(CTDBCheck().secondOpinion && !AccurateRipCheck().secondOpinion && !TrackLengthCheck().secondOpinion)
    }

    @Test func accurateRipConfirmsADiscOnlyWhenEveryTrackMatches() {
        let all = AccurateRipCheck.report(accurate: [1: 3, 2: 1], differing: [], tracks: 2)
        #expect(all.confirmed && all.problems.isEmpty && all.note == "AccurateRip: all 2 tracks accurate (one other rip agrees)", "\(all.note ?? "")")
        let one = AccurateRipCheck.report(accurate: [1: 3], differing: [2], tracks: 2)
        #expect(!one.confirmed && one.problems.map(\.track) == [2] && one.note == "AccurateRip: 1 of 2 tracks accurate")
        #expect(!AccurateRipCheck.report(accurate: [1: 3], differing: [], tracks: 2).confirmed, "a track that couldn't be compared isn't confirmed")
        #expect(AccurateRipCheck.report(accurate: [:], differing: [], tracks: 2).note == "AccurateRip: no track could be checked")
    }

    /// A track read carefully that still disagrees with other people's rips isn't sent to the
    /// careful reader again: only a clean disc can help it.
    @Test func aDoubtAfterCarefulReadingAsksOnlyForACleanDisc() {
        let plain = AccurateRipCheck.report(accurate: [1: 3], differing: [2], tracks: 2)
        #expect(plain.problems.first?.message.hasSuffix("Clean the disc and import it again, or read it with the careful reader.") == true)
        let careful = AccurateRipCheck.report(accurate: [1: 3], differing: [2], tracks: 2, carefully: [2])
        #expect(careful.problems.first?.message == "Track 2 doesn't match AccurateRip, where other rips of this disc agree on it: "
                + "it may have read errors, though it was read carefully. Clean the disc and import it again.")
    }

    /// A database that can't be reached is a short note, not an alarm: the rip is as good as it was.
    @Test func anUnreachableDatabaseIsAShortNote() {
        #expect(CTDBCheck.note(for: CTDB.LookupError.unreachable("it didn't answer in time")) == "CTDB: not checked (it didn't answer in time)")
        #expect(CTDBCheck.note(for: CTDB.LookupError.notInDatabase) == "CTDB: the disc isn't in the CUETools database")
        #expect(AccurateRipCheck.note(for: AccurateRip.LookupError.unreachable("it answered 500")) == "AccurateRip: not checked (it answered 500)")
    }

    @Test func sha1GivesTheStandardAnswers() {
        let hex = { (d: Data) in d.map { String(format: "%02x", $0) }.joined() }
        #expect(hex(SHA1.hash(Data("abc".utf8))) == "a9993e364706816aba3e25717850c26c9cd0d89d")
        #expect(hex(SHA1.hash(Data())) == "da39a3ee5e6b4b0d3255bfef95601890afd80709")
        #expect(hex(SHA1.hash(Data(String(repeating: "a", count: 1000).utf8))) == "291e9a6c66994949b57ba5e650361e98fc36b1ba")
    }

    @Test func discIDsOfMusicBrainzsExampleDisc() {
        let toc = DiscTOC(firstTrack: 1, offsets: [150, 15363, 32314, 46592, 63414, 80489], leadout: 95462)
        #expect(toc.musicBrainzID == "49HHV7Eb8UKF3aQiNmu1GR8vKTY-")
        #expect(toc.cddbID == "3404f606")
    }

    @Test func encodedWithNamesTheSystemItRanOn() {
        let text = Metadata.defaultEncodedWith
        #if os(macOS)
        #expect(text.hasPrefix("SonusLibri ") && text.contains(", macOS "))
        #elseif os(Linux)
        #expect(text.hasPrefix("SonusLibri ") && text.contains(", Linux ") && !text.contains("macOS"))
        #endif
    }

    @Test func settingsAreFittedToTheEncoder() {
        let audio = AudioSettings(preset: .custom, dataRate: 100_000, sampleRate: 32_000)
        // Whichever engine this test process has (the stand-in here, or another suite's): the
        // rate becomes the nearest one it offers. Asked as the settings ask, which remember the
        // first answer: another suite may put its own engine in at any moment.
        let offered = AudioSettings.encodableRates(audio.encoder.formatID, sampleRate: 32_000, channels: audio.channels)
        let fitted = audio.fittedToEncoder().dataRate
        #expect(!offered.isEmpty && fitted == offered.min { abs($0 - 100_000) < abs($1 - 100_000) })
    }

    @Test func choicesSavedAsNumbersByEarlierVersionsAreRead() throws {
        let earlier = #"{"audio":{"preset":10,"encoder":0,"dataRate":64000,"channels":1,"sampleRate":32000,"passthrough":true},"#
            + #""format":0,"partStyle":20,"partLength":12,"evenParts":true}"#
        let options = try JSONDecoder().decode(AudiobookOptions.self, from: Data(earlier.utf8))
        // Music (.m4a) is made as an audiobook for now, but kept as it was saved.
        #expect(options.format == .m4b && options.partStyle == .perChapter && options.audio.preset == .custom)
        let saved = String(decoding: try JSONEncoder().encode(options), as: UTF8.self)
        #expect(saved.contains(#""partStyle":"per-chapter""#) && saved.contains(#""encoder":"aac""#) && saved.contains(#""format":"m4a""#))
        let rename = try JSONDecoder().decode(RenameOptions.self, from: Data(#"{"format":"Chapter %c# of %cc"}"#.utf8))
        #expect(rename.format == "Chapter {number} of {count}")
    }

    @Test func chapterNamesComeFromPlaceholders() {
        var options = RenameOptions()
        options.padNumbers = true
        #expect(ChapterRenamer.name(format: "{title}: {number}/{count} {name}", number: 7, count: 12, name: "{name}",
                                    title: "Myrskylyhty", options: options) == "Myrskylyhty: 07/12 {name}")
    }

    @Test func catalogueChaptersKeepFoundChapters() {
        #expect(CatalogueChapters.suggested(listCount: 24, chapterCount: 24, existing: .real) == .rename)
        #expect(CatalogueChapters.suggested(listCount: 31, chapterCount: 24, existing: .real) == .keep)
        #expect(CatalogueChapters.suggested(listCount: 0, chapterCount: 24, existing: .real) == .keep)
        #expect(CatalogueChapters.suggested(listCount: 12, chapterCount: 12, existing: .perFile) == .rename)
        #expect(CatalogueChapters.suggested(listCount: 30, chapterCount: 12, existing: .perFile) == .split)
        #expect(CatalogueChapters.suggested(listCount: 14, chapterCount: 14, existing: .tracks) == .split)
    }

    @Test func subtitlesComeOffAtTheColon() {
        #expect(ChapterRenamer.withoutSubtitle("Chapter 2: It was a cold morning") == "Chapter 2")
        #expect(ChapterRenamer.withoutSubtitle("Luku 3: Talvi tuli: aikaisin") == "Luku 3")
        #expect(ChapterRenamer.withoutSubtitle("第3章：雪") == "第3章")
        #expect(ChapterRenamer.withoutSubtitle("Prologue") == "Prologue")
        #expect(ChapterRenamer.withoutSubtitle("10:30 Train") == "10:30 Train")
        #expect(ChapterRenamer.withoutSubtitle(": Untitled") == ": Untitled")
    }
}

@Suite struct Parts {
    init() { if !Platform.isInstalled { Platform.install(audio: StandInEngine()) } }

    @Test func partsStayUnderTheSampleLimit() {
        var stereo = AudiobookOptions()
        stereo.audio.applyPreset(.stereo)
        stereo.audio.passthrough = false
        #expect(stereo.maximumPartLength(for: []) == 13.5)
        var lower = AudiobookOptions()
        lower.audio = AudioSettings(preset: .custom, sampleRate: 32_000, passthrough: false)
        #expect(lower.maximumPartLength(for: []) == 18.5)
        #expect(AudiobookOptions().partCount == nil)
    }

    @Test func theBooksLengthChoosesHowManyParts() {
        let counts = [14, 14.5, 25, 25.5, 35, 50, 51].map { AudiobookOptions.automaticPartCount(seconds: $0 * 3600) }
        #expect(counts == [1, 2, 2, 3, 3, 4, 5])
        var one = AudiobookOptions()
        one.partCount = 1
        #expect(one.partsToMake(seconds: 14 * 3600, longest: 13.5 * 3600) == 2)
        #expect(AudiobookOptions.remembered(from: try? JSONEncoder().encode(one)).partCount == nil)
    }

    @Test func aLongBookIsSplitIntoEqualPartsAtTrackEnds() {
        let set16 = (1...16).map { Chapter(name: "Track \($0)", files: [file("t\($0)", 3600)]) }
        let halves = PartPlanner.plan(chapters: set16, options: AudiobookOptions())
        #expect(halves.map { Int($0.duration / 3600) } == [8, 8])
        #expect(halves[0].segments.allSatisfy { $0.start == 0 })
        #expect(PartPlanner.plan(chapters: Array(set16.prefix(14)), options: AudiobookOptions()).count == 1)
    }

    @Test func partsAreEvenAndKeepFilesWhole() {
        var two = AudiobookOptions()
        two.partCount = 2
        let thirteen = [Chapter(name: "1", files: (1...13).map { file("h\($0)", 3600) })]
        #expect(PartPlanner.plan(chapters: thirteen, options: two).map { Int($0.duration) }.sorted() == [21_600, 25_200])
        let oneFile = [Chapter(name: "1", files: [file("big", 13 * 3600)])]
        #expect(PartPlanner.plan(chapters: oneFile, options: two).map { Int($0.duration.rounded()) } == [23_400, 23_400])
        two.partStyle = .equalLength
        #expect(PartPlanner.plan(chapters: thirteen, options: two).map { Int($0.duration.rounded()) } == [23_400, 23_400])
    }

    @Test func spaceNeededCountsTheLargestPartTwice() {
        let mb: Int64 = 1_000_000
        let twoParts = [PartPlan(index: 0, segments: [PartSegment(file: file("a", 7200), start: 0, duration: 7200)], chapters: []),
                        PartPlan(index: 1, segments: [PartSegment(file: file("b", 3600), start: 0, duration: 3600)], chapters: [])]
        let a = SpaceNeeded.book(totalBytes: 600 * mb, parts: twoParts)
        #expect(a.total == 600 * mb && a.largestPart == 400 * mb)
        let b = SpaceNeeded.book(totalBytes: 300 * mb, parts: [twoParts[1]])
        #expect(SpaceNeeded.onDisk([a, b]) == 900 * mb + 400 * mb + SpaceNeeded.spare)
    }

    @Test func partTagsCarryTheBooksDetails() {
        var meta = Metadata()
        meta.title = "Myrskylyhty"
        meta.author = "Aarni Vuorela"
        meta.language = "fi"
        let tags = AudiobookFiles.metadataItems(metadata: meta, partTitle: "Myrskylyhty, Part 1", part: 1, of: 2,
                                         coverJPEG: nil, format: .m4b, authorSlot: .albumArtist, narratorSlot: .composer)
        let keys = tags.map { tag -> String in
            switch tag.key { case .atom(let a): return a; case .freeform(let f): return f }
        }
        #expect(keys.first == TagAtom.songName && keys.last == TagAtom.mediaKind)
        #expect(tags.contains(Tag(.atom(TagAtom.albumArtist), .text("Aarni Vuorela"))))
        #expect(tags.contains(Tag(.freeform("LANGUAGE"), .text("Finnish"))))
        #expect(tags.contains(Tag(.atom(TagAtom.trackNumber), .bytes(Data([0, 0, 0, 1, 0, 2, 0, 0])))))
        #expect(AudiobookFiles.releaseDate(year: 2008, month: 1, day: 5) == "2008-01-05T12:00:00Z")
    }
}

@Suite(.serialized) struct Plugins {
    private struct TestDiscs: DiscInfoProvider {
        let id: String
        let answer: [DiscMatch]
        let name = "Test Discs"
        let summary = "Used by the tests."
        let version = "1.0.0"
        let author = "Self-test"
        let section = SettingsSection.cds
        func lookUp(_ toc: DiscTOC, trying: @escaping @Sendable (String) async -> Void) async -> DiscLookupResult {
            DiscLookupResult(matches: answer, attempts: [DiscLookup.Attempt(service: id, outcome: answer.isEmpty ? "no" : "yes")])
        }
    }

    @Test func discInformationIsAskedInOrderUntilOneKnows() async {
        let toc = DiscTOC(firstTrack: 1, offsets: [150], leadout: 7650)
        let match = DiscMatch(service: "second", album: "Book", artist: "Writer", tracks: ["One"])
        let found = await DiscLookup.lookup(toc, providers: [TestDiscs(id: "first", answer: []), TestDiscs(id: "second", answer: [match]),
                                                             TestDiscs(id: "third", answer: [match])])
        #expect(found.matches.count == 1)
        #expect(found.attempts.map(\.service) == ["first", "second"])
    }

    @Test func theLengthCheckReportsAShortTrack() async {
        let toc = DiscTOC(firstTrack: 1, offsets: [150, 7650], leadout: 15150)
        let url = URL(fileURLWithPath: "/tmp/x.m4a")
        #expect(await TrackLengthCheck().check(RippedDisc(toc: toc, tracks: [.init(number: 1, source: url, file: url, duration: 100.05)])).problems.isEmpty)
        let short = await TrackLengthCheck().check(RippedDisc(toc: toc, tracks: [.init(number: 2, source: url, file: url, duration: 93)]))
        #expect(short.problems.map(\.track) == [2])
    }

    @Test func aPluginSwitchedOffIsLeftOut() {
        let tool = NumberChaptersTool()
        let registry = PluginRegistry([tool, FinnishPlugins.FinnaPlugin()])
        registry.setOn(tool, true)
        #expect(registry.enabled((any BookTool).self).count == 1)
        registry.setOn(tool, false)
        #expect(registry.enabled((any BookTool).self).isEmpty)
        #expect(registry.enabled((any EditionFinder).self).map(\.id) == ["finna"])
        let d = UserDefaults.standard
        for key in ["plugins.off", "plugins.on"] { d.set((d.stringArray(forKey: key) ?? []).filter { $0 != tool.id }, forKey: key) }
    }

    @Test func pluginSettingsReadDefaultsThenWhatWasSet() async throws {
        let tool = NumberChaptersTool()
        let book = Book(chapters: ["a", "b", "c"].map { Chapter(name: $0, files: []) })
        #expect(try await tool.apply(to: book).chapters.map(\.name) == ["Chapter 1", "Chapter 2", "Chapter 3"])
        tool.stored.set(true, "pad"); tool.stored.set(9, "start"); tool.stored.set("Luku", "word")
        defer { for key in ["pad", "start", "word"] { UserDefaults.standard.removeObject(forKey: tool.stored.storageKey(key)) } }
        #expect(try await tool.apply(to: book).chapters.map(\.name) == ["Luku 09", "Luku 10", "Luku 11"])
        #expect(DiscDatabasesPlugin().stored.storageKey("services") == "discServices")
    }

    @Test func aJSONCatalogueFindsBooksByWords() async throws {
        let list = FileManager.default.temporaryDirectory.appendingPathComponent("books-\(UUID().uuidString).json")
        try Data(#"[{"title": "Tuntematon sotilas", "author": "Väinö Linna", "year": 1954}, {"title": "Myrskylyhty", "author": "Aarni Vuorela"}]"#.utf8)
            .write(to: list)
        let mine = JSONFileCatalogue()
        mine.stored.set(list.path, "file")
        defer {
            UserDefaults.standard.removeObject(forKey: mine.stored.storageKey("file"))
            try? FileManager.default.removeItem(at: list)
        }
        let hits = try await mine.search("linna sotilas")
        #expect(hits.map(\.title) == ["Tuntematon sotilas"] && hits.first?.year == 1954)
    }

    @Test func aChapterListFileWritesTimesWithMilliseconds() {
        #expect(ChapterListFile.time(3723.45) == "01:02:03.450")
    }
}

@Suite struct AccurateRipChecks {
    /// A real audiobook's CD 1: its AccurateRip file, checked against the database.
    let realDisc = DiscTOC(firstTrack: 1, offsets: [150, 22012, 42861, 67174, 88925, 110421, 131876, 151326, 171062, 185846,
                                                    204940, 221919, 236843, 253170, 273221, 293311, 311552, 327633], leadout: 344694)

    @Test func discIDsOfARealDisc() {
        let ids = AccurateRip.ids(realDisc)
        #expect(String(format: "%08x-%08x-%08x", ids.id1, ids.id2, ids.cddb) == "00346e36-02b094a9-1711f112")
        #expect(AccurateRip.url(realDisc)?.absoluteString
                == "http://www.accuraterip.com/accuraterip/6/3/e/dBAR-018-00346e36-02b094a9-1711f112.bin")
    }

    /// Ladyhawke, Ladyhawke (2008): an enhanced CD, 12 audio tracks and a data session. The IDs
    /// whipper's tests give for it (CDDB checked against freedb, AccurateRip against EAC's).
    let ladyhawke = DiscTOC(firstTrack: 1, offsets: [150, 15687, 31841, 51016, 66616, 81352, 99559, 116070,
                                                     133243, 149997, 161710, 177832],
                            leadout: 195856, dataTrack: 207256, discLeadout: 210535)

    @Test func discIDsOfAnEnhancedCD() {
        #expect(ladyhawke.cddbID == "c60af50d")
        #expect(ladyhawke.musicBrainzID == "KnpGsLhvH.lPrNc1PBL21lb9Bg4-")
        #expect(ladyhawke.tocQuery == "1+12+195856+150+15687+31841+51016+66616+81352+99559+116070+133243+149997+161710+177832")
        #expect(AccurateRip.url(ladyhawke)?.absoluteString
                == "http://www.accuraterip.com/accuraterip/a/5/d/dBAR-012-0013bd5a-00b8d489-c60af50d.bin")
    }

    @Test func checksumsWeighEachFrameByItsPlace() {
        let frames: [UInt32] = [3, 0xFFFF_FFFF, 7]
        // v1: 1·3 + 2·0xFFFFFFFF + 3·7 (32-bit); v2 adds the high halves (2·0xFFFFFFFF = 0x1_FFFFFFFE).
        let (v1, v2) = AccurateRip.checksums(frames, isFirst: false, isLast: false)
        #expect(v1 == 3 &+ 0xFFFF_FFFE &+ 21 && v2 == v1 &+ 1)
        let long = [UInt32](repeating: 1, count: 3 * AccurateRip.skippedFrames)
        let first = AccurateRip.checksums(long, isFirst: true, isLast: false).v1
        #expect(first == UInt32((AccurateRip.skippedFrames...long.count).reduce(0, +)))
    }

    /// A last track shorter than the five sectors left out of its end has nothing to weigh.
    @Test func aLastTrackOfAFewSectorsHasNoChecksum() {
        let short = [UInt32](repeating: 1, count: AccurateRip.skippedFrames - 1)
        let (v1, v2) = AccurateRip.checksums(short, isFirst: false, isLast: true)
        #expect(v1 == 0 && v2 == 0)
    }

    /// A catalogue's answer says where a picture is; only an address on the web is fetched.
    @Test func aPictureIsFetchedFromTheWebOnly() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("picture-\(UUID().uuidString).png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        await #expect(throws: MessageError.self) { try await Web.picture(from: file) }
        let found = await CoverSearch.fetch([CoverCandidate(imageURL: file, source: "Test")])
        #expect(found.isEmpty)
    }

    @Test func offsetsFollowOneFromAnother() {
        var seed: UInt32 = 12345
        let frames = (0..<5000).map { _ in seed = seed &* 1_664_525 &+ 1_013_904_223; return seed }
        let n = 4000, offsets = -300...300
        let fast = AccurateRip.v1AtOffsets(frames, trackFrames: n, offsets: offsets)
        for offset in [-300, -1, 0, 1, 77, 300] {
            let start = offset - offsets.lowerBound
            let direct = AccurateRip.checksums(Array(frames[start..<start + n]), isFirst: false, isLast: false).v1
            #expect(fast[offset] == direct)
        }
    }

    @Test func theDatabaseAnswerIsRead() {
        var data = Data([2, 1, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0])
        data += [5, 0x51, 0x74, 0x28, 0x89, 0, 0, 0, 0] + [1, 1, 0, 0, 0, 2, 0, 0, 0]
        let entries = AccurateRip.parse(data, trackCount: 2)
        #expect(entries?.count == 1 && entries?[0].tracks[0].checksum == 0x8928_7451 && entries?[0].tracks[0].confidence == 5)
        #expect(AccurateRip.parse(data, trackCount: 3) == nil)
    }

    @Test func driveOffsetsAreFoundInAccurateRipsList() {
        let row = { (name: String, offset: String) in
            "<tr>\n<td><font face=\"Arial\" size=\"2\">\(name)</font></td>\n<td align=\"center\"><font face=\"Arial\" size=\"2\">\(offset)</font></td>\n</tr>\n"
        }
        let html = "<table>" + row("LG Electronics - BD-RE EF56GH78", "+667") + row("PLEXTOR - DVDR PX-716A", "+30")
            + row("LITE-ON - DVD A DH16A1P", "[Purged]") + row("YHO - 634LQ3WTE", "0")
        #expect(AccurateRipCheck.offset(of: "HL-DT-ST BD-RE EF56GH78", inList: html) == 667)
        #expect(AccurateRipCheck.offset(of: "PLEXTOR DVDR   PX-716A", inList: html) == 30)
        #expect(AccurateRipCheck.offset(of: "LITE-ON DVD A DH16A1P", inList: html) == nil)
        #expect(AccurateRipCheck.offset(of: "YHO 634LQ3WTE", inList: html) == 0)
    }

    @Test func tracksAsReadAreOpenedFromAIFFAndWAV() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cdaudio-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let frames: [UInt32] = [0x0201_0403, 0x0605_0807, 0x0A09_0C0B]
        // WAV: little-endian frames.
        var wav = Data("RIFF".utf8) + le32(36 + 12) + Data("WAVEfmt ".utf8) + le32(16)
        wav += le16(1) + le16(2) + le32(44_100) + le32(176_400) + le16(4) + le16(16) + Data("data".utf8) + le32(12)
        wav += frames.withUnsafeBytes { Data($0) }
        // AIFF: big-endian samples (each 16-bit sample's bytes swapped).
        let swapped = frames.map { ($0 & 0x00FF_00FF) << 8 | ($0 >> 8) & 0x00FF_00FF }
        var aiff = Data("FORM".utf8) + be32(4 + 26 + 8 + 12) + Data("AIFFCOMM".utf8) + be32(18)
        aiff += be16(2) + be32(3) + be16(16) + Data([0x40, 0x0E, 0xAC, 0x44, 0, 0, 0, 0, 0, 0])
        aiff += Data("SSND".utf8) + be32(8 + 12) + be32(0) + be32(0) + swapped.withUnsafeBytes { Data($0) }
        for (name, bytes) in [("t.wav", wav), ("t.aiff", aiff)] {
            let url = folder.appendingPathComponent(name)
            try bytes.write(to: url)
            let file = try CDAudioFile(url)
            let read = try file.frames(from: 1, count: 5)
            #expect(file.frameCount == 3 && read == Array(frames[1...]))
        }
    }

    private func le32(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(v).littleEndian) { Data($0) } }
    private func le16(_ v: Int) -> Data { withUnsafeBytes(of: UInt16(v).littleEndian) { Data($0) } }
    private func be32(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(v).bigEndian) { Data($0) } }
    private func be16(_ v: Int) -> Data { withUnsafeBytes(of: UInt16(v).bigEndian) { Data($0) } }
}

/// What is said of a disc whose checks found something: the tracks with the same finding
/// together, each database's verdict for each track, and what to do.
@Suite struct DiscReports {
    let book = UUID()

    /// Two tracks that neither database agrees with, read carefully already: three lines.
    @Test func twoTracksNeitherDatabaseAgreesWith() {
        let problems = [14, 15].flatMap { track in
            ["AccurateRip", "CUETools"].map { service in
                var problem = RipProblem(track: track, message: "Track \(track) doesn't match \(service)")
                problem.service = service
                return problem
            }
        }
        let others = Set(1...16).subtracting([14, 15])
        let check = DiscCheck.from(skipped: [], problems: problems, trackCount: 16,
                                   services: [("AccurateRip", others), ("CUETools", others)], carefully: [14, 15])
        #expect(check.level == .minor)
        #expect(check.tracks?.map(\.track) == [14, 15])
        #expect(check.tracks?.first?.services == [ServiceVerdict(service: "AccurateRip", verdict: .differs),
                                                  ServiceVerdict(service: "CUETools", verdict: .differs)])
        let report = DiscReport(book: book, disc: 1, check: check, skipped: false)
        #expect(report.title == "Disc 1 may have read errors")
        #expect(report.intro == "These tracks don't match other people's rips of the disc:")
        #expect(report.text == """
            Tracks 14 and 15 don't match AccurateRip or CUETools.
            They were already read carefully. Clean the disc and import it again.
            """)
    }

    /// A track cut short, one only one database disagrees with, and one the other database
    /// has no rips of.
    @Test func eachDatabaseSaysItsOwn() {
        var nine = RipProblem(track: 9, message: "Track 9 doesn't match AccurateRip")
        nine.service = "AccurateRip"
        var eleven = RipProblem(track: 11, message: "Track 11 doesn't match CUETools")
        eleven.service = "CUETools"
        let short = RipProblem(track: 3, message: "Track 3 is 0:02 shorter than on the disc", severe: true,
                               short: "0:02 shorter than on the disc")
        let check = DiscCheck.from(skipped: [], problems: [nine, eleven, short], trackCount: 12,
                                   services: [("AccurateRip", [1, 2, 4]), ("CUETools", [9])])
        #expect(check.level == .severe)
        let verdicts = Dictionary(uniqueKeysWithValues: (check.tracks ?? []).map { ($0.track, $0.services.map(\.verdict)) })
        #expect(verdicts[3] == [.unknown, .unknown] && verdicts[9] == [.differs, .matches] && verdicts[11] == [.unknown, .differs])
        let report = DiscReport(book: book, disc: 2, check: check, skipped: false)
        #expect(report.title == "Disc 2 wasn't read completely")
        #expect(report.lines == ["Track 3: 0:02 shorter than on the disc.", "Track 9 doesn't match AccurateRip.",
                                 "Track 11 doesn't match CUETools."])
        #expect(report.advice == "Clean the disc and import it again.")
    }

    /// Tracks that couldn't be read at all are said together, with where they may be.
    @Test func tracksThatCouldntBeRead() {
        let check = DiscCheck.from(skipped: ["Track 4: read error", "Track 5: read error"], problems: [], trackCount: 8, unread: [4, 5])
        #expect(check.tracks?.map(\.found) == [["couldn't be read"], ["couldn't be read"]])
        let report = DiscReport(book: book, disc: 3, check: check, skipped: true)
        #expect(report.title == "Some tracks of disc 3 couldn't be imported")
        #expect(report.lines == ["Tracks 4 and 5 couldn't be read."])
        #expect(report.advice.hasPrefix("They may be on a dirty, scratched or partly unreadable part of the disc."))
    }
}

@Suite struct CTDBRepairs {
    /// A made-up disc of `rows` rows (and the first row and the last row and a half CTDB
    /// leaves out), from a fixed seed.
    private func disc(rows: Int, seed: UInt64 = 7) -> [UInt32] {
        var x = seed
        return (0..<(CTDB.margin * (rows + 2) + 1234)).map { _ in
            x = x &* 6364136223846793005 &+ 1442695040888963407
            return UInt32(truncatingIfNeeded: x >> 32)
        }
    }

    private func syndromes(_ frames: [UInt32]) throws -> CTDBRepair.Syndromes {
        try #require(try CTDBRepair.syndromes(frameCount: frames.count) { Array(frames[$0]) })
    }

    @Test func syndromesAreTheColumnsEvaluatedAtEachRoot() throws {
        let frames = disc(rows: 5)
        let rows = CTDBRepair.rows(frames: frames.count)
        let found = try syndromes(frames)
        #expect(rows == 5 && found.npar == 16 && found.columns == CTDBRepair.stride)
        // Column c's words, first row first, evaluated as a polynomial at α^i by Horner's rule.
        for column in [0, 1, 777, CTDBRepair.stride - 1] {
            for i in [0, 1, 9, 15] {
                var value: UInt16 = 0
                for row in 0..<rows {
                    let word = CTDBRepair.stride * (row + 1) + column
                    let frame = frames[word >> 1]
                    value = GF16.mulExp(value, i) ^ UInt16(truncatingIfNeeded: word & 1 == 0 ? frame : frame >> 16)
                }
                #expect(found[column, i] == value)
            }
        }
    }

    @Test func wrongWordsAreFoundAndPutRight() throws {
        let good = disc(rows: 40)
        let rows = CTDBRepair.rows(frames: good.count)
        var bad = good
        // A burst of 6 rows in the middle (every column has 6 wrong words) and a few loose ones.
        let burst = (CTDB.margin * 20)..<(CTDB.margin * 26)
        for f in burst { bad[f] ^= 0x0101_8001 }
        for f in [CTDB.margin + 3, CTDB.margin * 30 + 17] { bad[f] ^= 0xFFFF_0000 }
        let ours = try syndromes(bad), theirs = try syndromes(good)
        let fixes = try #require(CTDBRepair.fixes(ours: ours, theirs: theirs, rows: rows))
        var mended = bad
        for fix in fixes { mended[fix.frame] ^= fix.frameXOR }
        #expect(mended == good && fixes.count == burst.count * 2 + 2)
        #expect(CTDBRepair.fixes(ours: theirs, theirs: theirs, rows: rows) == [])
    }

    @Test func theLookupSaysWhereTheRepairDataIs() throws {
        let xml = Data("""
            <ctdb><entry confidence="2" crc32="1adcc88e" hasparity="http://p.cuetools.net/1427765" id="1427765" npar="8" stride="5880" \
            syndrome="8NNl8cVRoq/58WDm5/DY6g==" toc="0:100:200" trackcrcs="0000000a 0000000b"/>
            <entry confidence="1" crc32="0000ffff" hasparity="/parity/9" id="9" npar="16" stride="1234" toc="0:100:200" trackcrcs="a b"/></ctdb>
            """.utf8)
        let entries = CTDB.parse(xml)
        #expect(entries.count == 2 && entries[0].npar == 8 && entries[0].parityPath == "http://p.cuetools.net/1427765"
                && entries[0].syndrome == "8NNl8cVRoq/58WDm5/DY6g==")
        // Another stride's parity is of no use here.
        #expect(entries[1].npar == nil && entries[1].parityPath == nil)
        #expect(CTDB.parityURL("/parity/9")?.absoluteString == "http://db.cuetools.net/parity/9")
        for elsewhere in ["file:///etc/passwd", "http://localhost/p", "http://cuetools.net.example.com/p",
                          "http://evilcuetools.net/p", "http://p.cuetools.net:8080/p", "http://me@p.cuetools.net/p", "ftp://p.cuetools.net/p"] {
            #expect(CTDB.parityURL(elsewhere) == nil, "\(elsewhere)")
        }
        #expect(CTDB.parityURL("http://p.cuetools.net/1427765") != nil)
        let data = try #require(Data(base64Encoded: entries[0].syndrome ?? ""))
        let first = try #require(CTDBRepair.syndromes(from: data, npar: 8, columns: 1))
        #expect(first.values.prefix(2) == [0xd3f0, 0xf165])
    }

    @Test func repairedTracksAreWrittenAsWAV() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("repaired-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let frames: [UInt32] = [0, 1, 0xFFFF_0000, 0x8000_7FFF, 12345678]
        try CDAudioFile.writeWAV(frames, to: url)
        let read = try CDAudioFile(url)
        let back = try read.frames(from: 0, count: 10)
        #expect(read.frameCount == frames.count && !read.bigEndian && back == frames)
    }

    @Test func tooManyWrongWordsInAColumnAreLeftAlone() throws {
        let good = disc(rows: 40)
        var bad = good
        for f in (CTDB.margin * 10)..<(CTDB.margin * 19) { bad[f] ^= 1 }
        // Nine rows: more than 16 syndromes can find.
        let theirs = try syndromes(good), ours = try syndromes(bad)
        #expect(CTDBRepair.fixes(ours: ours, theirs: theirs, rows: CTDBRepair.rows(frames: good.count)) == nil)
        // The database's own layout reads back.
        var bytes = Data()
        for i in 0..<theirs.npar { for c in 0..<theirs.columns { let v = theirs[c, i]; bytes += [UInt8(v & 0xFF), UInt8(v >> 8)] } }
        #expect(CTDBRepair.syndromes(from: bytes, npar: 16) == theirs && CTDBRepair.syndromes(from: bytes, npar: 8) == theirs.first(8))
    }
}

@Suite struct CarefulReadingChecks {
    /// A pretend drive: every sector holds its own number, except that sectors 30–39 read wrong
    /// the first time, and sectors 80–89 read differently every time.
    final class FlakyDrive: SectorReader, @unchecked Sendable {
        private let lock = NSLock()
        private var reads: [Int: Int] = [:]

        func read(sector: Int, count: Int) throws -> Data {
            lock.lock(); defer { lock.unlock() }
            var data = Data()
            for s in sector ..< sector + count {
                reads[s, default: 0] += 1
                var value = UInt8(truncatingIfNeeded: s)
                if (30..<40).contains(s), reads[s]! == 1 { value = 0xEE }
                if (80..<90).contains(s) { value = UInt8(truncatingIfNeeded: reads[s]! &* 37) }
                data += Data(repeating: value, count: CarefulReading.sectorBytes)
            }
            return data
        }
    }

    @Test func piecesThatDifferAreReadAgainUntilTwoAgree() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("careful-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let careful = CarefulReading(device: FlakyDrive(), discSectors: 4000, rereads: 4)
        let outcome = try await careful.readTrack(0..<104, to: url, cancel: nil, progress: { _ in }, confirm: { _ in false })
        // Sectors 26–51 (the piece with 30–39) settle; the piece with 80–89 (78–103) never does.
        #expect(outcome.corrected == 1)
        #expect(outcome.unstable == [CarefulReading.UnstableSpot(start: 78.0 / 75, length: 26.0 / 75)])
        let file = try CDAudioFile(url)
        #expect(file.frameCount == 104 * 588)
        let piece = try file.frames(from: 35 * 588, count: 1)
        #expect(piece == [0x2323_2323])   // sector 35's own number, not the wrong 0xEE
    }

    @Test func aConfirmedTrackIsReadOnce() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("careful-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let careful = CarefulReading(device: FlakyDrive(), discSectors: 4000, rereads: 4)
        let outcome = try await careful.readTrack(0..<20, to: url, cancel: nil, progress: { _ in }, confirm: { _ in true })
        #expect(outcome.confirmedByAccurateRip && outcome.unstable.isEmpty && outcome.corrected == 0)
    }
}

@Suite struct Covers {
    @Test func aResultIsTheBookByTitleAndAuthor() {
        let query = CoverQuery(title: "Operation Last Light", author: "Jonah Strand")
        func result(_ title: String, _ author: String) -> BookResult {
            BookResult(id: title, source: "Test", title: title, author: author, genres: [], description: "", copyright: "")
        }
        #expect(query.fits(result("Operation Last Light (Unabridged)", "Jonah Strand")))
        #expect(query.fits(result("operation last light", "Strand, Jonah")))
        #expect(!query.fits(result("Operation Last Light Guide", "Someone Else")))
        #expect(!query.fits(result("The Lunarian", "Jonah Strand")))
        #expect(!query.fits(result("Operation Last Light", "Kingsley Amis")))
        #expect(CoverQuery(title: "x", author: "y", isbns: ["951-0-12345-5", "9789510123454"]).isbns == ["9789510123454"])
    }

    @Test func sizesAreReadFromThePictureHeader() {
        var png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13]) + Data("IHDR".utf8)
        png += Data([0, 0, 0x05, 0x78, 0, 0, 0x05, 0x90])   // 1400 × 1424
        #expect(ImageSize.of(png) == PixelSize(width: 1400, height: 1424))
        // JPEG: SOI, an APP0 segment, then SOF0 with height 2445 and width 1600.
        var jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x04, 0x4A, 0x46])
        jpeg += Data([0xFF, 0xC0, 0x00, 0x11, 0x08, 0x09, 0x8D, 0x06, 0x40, 0x03])
        #expect(ImageSize.of(jpeg) == PixelSize(width: 1600, height: 2445))
        #expect(ImageSize.of(Data("not a picture".utf8)) == nil)
    }

    @Test func theBestCoverIsLargeAndSquare() {
        func fetched(_ source: String, _ w: Int, _ h: Int) -> CoverSearch.Fetched {
            CoverSearch.Fetched(candidate: CoverCandidate(imageURL: URL(string: "https://example.com/\(source)")!, source: source),
                                data: Data(), size: PixelSize(width: w, height: h))
        }
        let ranked = CoverSearch.ranked([fetched("small", 235, 239), fetched("print", 1600, 2445),
                                         fetched("audiobook", 1400, 1424), fetched("big", 2400, 2400)])
        #expect(ranked.map(\.candidate.source) == ["big", "audiobook", "print", "small"])
    }
}

@Suite struct Catalogues {
    @Test func finnaReadsDiscCountsAndISBNs() {
        #expect(FinnaLookup.discCount("31 CD-äänilevyä,15 CD-äänilevyä") == 31)
        #expect(FinnaLookup.discCount("16 CD-levyä (16-31)") == 31)
        #expect(FinnaLookup.minutes("11 t 13 min.") == 673)
        #expect(ISBN.normalized("951-0-12345-5") == "9789510123454")
        #expect(FinnaLookup.mainTitle("Tuntematon sotilas [Äänite]. / Osa 1 /.") == "Tuntematon sotilas")
    }

    @Test func clickingABookAlsoPicksTheSameBookFromEachOtherCatalogue() {
        func result(_ id: String, _ source: String, _ title: String, _ author: String) -> BookResult {
            BookResult(id: id, source: source, title: title, author: author, genres: [], description: "", copyright: "")
        }
        let hits = [result("s1", "AudioSilo", "Operation Last Light", "Jonah Strand"),
                    result("s2", "AudioSilo", "Operation Last Light", "Jonah Strand"),
                    result("a1", "Apple Books", "Operation Last Light (Unabridged)", "Jonah Strand"),
                    result("o0", "Open Library", "Operation Last Light Guide", "Someone Else"),
                    result("o1", "Open Library", "Operation Last Light: A Novel", "Strand, Jonah & Others"),
                    result("x1", "Apple Books", "Last Light", "Jonah Strand")]
        #expect(BookMatch.sameBook(as: hits[0], in: hits).map(\.id) == ["s1", "a1", "o1"])
        #expect(BookMatch.sameBook(as: hits[5], in: hits).map(\.id) == ["x1"], "a book alone in the results is picked alone")
    }

    @Test func onlyTheCataloguesThatFillAGapAreTickedWithTheBookClicked() {
        var silo = BookResult(id: "s1", source: "AudioSilo", title: "Operation Last Light", author: "Jonah Strand", genres: [], description: "", copyright: "",
                              recordings: [CatalogRecording(id: "r1", narrators: ["Glen Mercer"], minutes: 970, publisher: "", chapterCount: 40)])
        let apple = BookResult(id: "a1", source: "Apple Books", title: "Operation Last Light", author: "Jonah Strand", genres: ["Science Fiction"],
                               description: "A lone astronaut.", copyright: "", coverURL: URL(string: "https://example.com/cover.jpg"))
        let library = BookResult(id: "o1", source: "Open Library", title: "Operation Last Light", author: "Jonah Strand", year: 2019,
                                 genres: [], description: "", copyright: "")
        let hits = [silo, apple, library]

        var book = Metadata()
        book.title = "Operation Last Light"
        book.author = "Jonah Strand"
        book.year = 2019
        book.genres = ["Science Fiction"]
        book.description = "Dana Holt wakes up alone."
        book.language = "en"
        book.series = "None"; book.seriesPosition = "1"; book.seriesTotal = "1"
        // It has a cover and its own chapters, and lacks only its reader.
        let missing = book.lacking(hasCover: true, ownChapters: true)
        #expect(missing == [.narrator])
        let split = BookMatch.sameBook(as: apple, in: hits, lacking: missing)
        #expect(split.ticked.map(\.id) == ["a1", "s1"], "the book clicked, and AudioSilo for its reader")
        #expect(split.others.map(\.id) == ["o1"], "Open Library has nothing the book lacks")

        #expect(book.lacking(hasCover: true, ownChapters: false) == [.narrator, .chapters], "a book with only its files' chapters lacks chapters")
        #expect(BookMatch.sameBook(as: library, in: hits, lacking: []).ticked.map(\.id) == ["o1", "s1", "a1"],
                "a book that lacks nothing ticks every catalogue's, to choose among")

        silo.recordings = []
        #expect(!silo.fills([.narrator, .chapters]) && apple.fills([.cover]) && library.has(.year) && !library.has(.cover))
    }
}

@Suite struct LibraryFolder {
    @Test func oneProgramAtATimeHoldsALibrary() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("library-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = Library(root: root)
        #expect(library.acquireLock() == nil)
        #expect(library.acquireLock() == nil)   // this program again: still its own
        let lock = root.appendingPathComponent("\(Library.stateFolder)/lock.json")
        let host = LibraryLock.thisHost
        func held(by other: LibraryLock) throws -> LibraryLock? {
            try JSONEncoder().encode(other).write(to: lock)
            return library.acquireLock()
        }
        // Process 1 always runs: another program holding the library.
        #expect(try held(by: LibraryLock(pid: 1, host: host, date: Date()))?.pid == 1)
        #expect(try held(by: LibraryLock(pid: 1, host: "Other Mac", date: Date()))?.host == "Other Mac")
        // Left behind: too old, or its program is gone.
        #expect(try held(by: LibraryLock(pid: 1, host: "Other Mac", date: Date(timeIntervalSinceNow: -3600))) == nil)
        #expect(try held(by: LibraryLock(pid: 999_999, host: host, date: Date())) == nil)
        // This computer under another form of its name ("my-mac.local" for "My-Mac.localdomain").
        let other = (host.split(separator: ".").first.map(String.init) ?? host).uppercased() + ".local"
        #expect(try held(by: LibraryLock(pid: 999_999, host: other, date: Date())) == nil)
        library.releaseLock()
        #expect(!FileManager.default.fileExists(atPath: lock.path))
    }

    /// One file holding several chapters (an M4B with its own chapter marks) is moved into the
    /// book's folder once, and every chapter cut from it is told where it went: a chapter left
    /// naming the staging folder can't be played until the library is opened again.
    @Test func everyPieceOfAFileFollowsItIntoTheBooksFolder() throws {
        let fm = FileManager.default
        let library = Library(root: fm.temporaryDirectory.appendingPathComponent("library-\(UUID().uuidString)", isDirectory: true))
        defer { try? fm.removeItem(at: library.root) }
        try fm.createDirectory(at: library.stagedAudio, withIntermediateDirectories: true)
        try fm.createDirectory(at: library.stagedPictures, withIntermediateDirectories: true)
        try Data("audio".utf8).write(to: library.stagedAudio.appendingPathComponent("Book.m4b"))
        let pieces = [(0.0, 10.0), (10.0, 12.0), (22.0, 8.0)].map { start, seconds in
            var piece = file("Book.m4b", seconds)
            piece.id = UUID()
            piece.clipStart = start
            return Chapter(name: "Chapter at \(Int(start))", files: [piece])
        }
        var book = Book(metadata: Metadata(title: "Marked Book"), chapters: pieces)
        book.metadata.author = "Ann Author"
        let saved = try library.write(book, stagedAudio: library.stagedAudio, stagedImages: library.stagedPictures)
        let moved = library.root.appendingPathComponent("Ann Author/Marked Book/Book.m4b").path
        #expect(saved.chapters.map { $0.files[0].storedName } == [moved, moved, moved])
        #expect(fm.fileExists(atPath: moved))
        #expect(library.books().first?.chapters.map { $0.files[0].storedName } == [moved, moved, moved])
    }

    /// A removed book's folder is deleted for good by the server, so what it may take is
    /// checked here: nothing a book still in the library has, and nothing outside the library.
    private func removal() throws -> (root: URL, folder: URL, own: String) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("library-\(UUID().uuidString)", isDirectory: true)
        let folder = root.appendingPathComponent("Aarni Vuorela/Myrskylyhty", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let own = folder.appendingPathComponent("01.m4a")
        try Data("audio".utf8).write(to: own)
        return (root, folder, own.path)
    }

    @Test func aRemovedBooksFolderIsDeletedWithItsEmptyAuthorFolder() throws {
        let (root, folder, own) = try removal()
        defer { try? FileManager.default.removeItem(at: root) }
        Library(root: root).delete(removed: folder, files: [own], keeping: [])
        #expect(!FileManager.default.fileExists(atPath: folder.deletingLastPathComponent().path))
        #expect(FileManager.default.fileExists(atPath: root.path))
    }

    @Test func aFolderAnotherBookHasFilesInLosesOnlyTheRemovedBooksFiles() throws {
        let (root, folder, own) = try removal()
        defer { try? FileManager.default.removeItem(at: root) }
        let others = folder.appendingPathComponent("CD 02/01.m4a")
        try FileManager.default.createDirectory(at: others.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("audio".utf8).write(to: others)
        Library(root: root).delete(removed: folder, files: [own, others.path], keeping: [others.path])
        #expect(FileManager.default.fileExists(atPath: others.path))
        #expect(!FileManager.default.fileExists(atPath: own))
    }

    @Test func aFolderWithABookInsideItIsNotDeleted() throws {
        let (root, folder, own) = try removal()
        defer { try? FileManager.default.removeItem(at: root) }
        let inner = folder.appendingPathComponent("Osa 2", isDirectory: true)
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: inner.appendingPathComponent(Library.bookFile))
        try Data("audio".utf8).write(to: inner.appendingPathComponent("01.m4a"))
        Library(root: root).delete(removed: folder, files: [own], keeping: [])
        #expect(FileManager.default.fileExists(atPath: inner.appendingPathComponent("01.m4a").path))
        #expect(!FileManager.default.fileExists(atPath: own))
    }

    @Test func nothingOutsideTheLibraryIsDeleted() throws {
        let (root, folder, own) = try removal()
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        let outside = fm.temporaryDirectory.appendingPathComponent("outside-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: outside) }
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        let theirs = outside.appendingPathComponent("keep.m4a")
        try Data("audio".utf8).write(to: theirs)
        let link = root.appendingPathComponent("Aarni Vuorela/Linked", isDirectory: true)
        try fm.createSymbolicLink(at: link, withDestinationURL: outside)
        let library = Library(root: root)
        library.delete(removed: link, files: [link.appendingPathComponent("keep.m4a").path], keeping: [])
        library.delete(removed: folder, files: [own, folder.path + "/../../../" + outside.lastPathComponent + "/keep.m4a", theirs.path], keeping: [])
        library.delete(removed: folder.appendingPathComponent("../../../\(outside.lastPathComponent)"), files: [], keeping: [])
        #expect(fm.fileExists(atPath: theirs.path))
        // A folder among a removed book's files is never taken as a file.
        let (root2, folder2, _) = try removal()
        defer { try? fm.removeItem(at: root2) }
        try Data("{}".utf8).write(to: folder2.appendingPathComponent(Library.bookFile))
        Library(root: root2).delete(removed: folder2, files: [folder2.path], keeping: [])
        #expect(fm.fileExists(atPath: folder2.path))
    }

    @Test func theLibrarysOwnFilesAreNeverDeleted() throws {
        let (root, folder, own) = try removal()
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        let library = Library(root: root)
        try fm.createDirectory(at: library.staging, withIntermediateDirectories: true)
        let state = library.staging.appendingPathComponent("library.json")
        try Data("{}".utf8).write(to: state)
        let othersBook = root.appendingPathComponent("Aarni Vuorela/Ruusa/\(Library.bookFile)")
        try fm.createDirectory(at: othersBook.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: othersBook)
        // The removed book's folder has a book in it now, so its files go one by one.
        try Data("{}".utf8).write(to: folder.appendingPathComponent(Library.bookFile))
        library.delete(removed: folder, files: [own, state.path, othersBook.path], keeping: [])
        #expect(fm.fileExists(atPath: state.path) && fm.fileExists(atPath: othersBook.path))
        #expect(!fm.fileExists(atPath: own))
        // By a link inside the library, the state folder has another name.
        let link = root.appendingPathComponent("Aarni Vuorela/State", isDirectory: true)
        try fm.createSymbolicLink(at: link, withDestinationURL: library.staging)
        library.delete(removed: folder, files: [link.appendingPathComponent("library.json").path], keeping: [])
        #expect(fm.fileExists(atPath: state.path))
        // A file a book still in the library lists is kept under any of its names.
        let viaLink = root.appendingPathComponent("Aarni Vuorela/Same", isDirectory: true)
        try fm.createSymbolicLink(at: viaLink, withDestinationURL: folder)
        let listed = folder.appendingPathComponent("02.m4a")
        try Data("audio".utf8).write(to: listed)
        library.delete(removed: folder, files: [viaLink.appendingPathComponent("02.m4a").path], keeping: [listed.path])
        #expect(fm.fileExists(atPath: listed.path))
        library.delete(removed: library.staging, files: [], keeping: [])
        library.delete(removed: library.staging.appendingPathComponent("Audio"), files: [], keeping: [])
        #expect(fm.fileExists(atPath: state.path))
    }

    @Test func aRemovedBookIsKeptNotDeleted() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("library-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Aarni Vuorela/Myrskylyhty", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("audio".utf8).write(to: folder.appendingPathComponent("01.m4a"))
        Library(root: root).trash(folder: folder)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #if !canImport(Darwin)
        let removed = root.appendingPathComponent("\(Library.stateFolder)/Removed")
        let kept = try FileManager.default.contentsOfDirectory(atPath: removed.path)
        #expect(kept.count == 1 && kept[0].hasPrefix("Myrskylyhty "))
        #endif
    }
}

@Suite struct DiscNames {
    /// "Myrskylyhty CD02.", as a disc database may name the second disc: the full stop after
    /// the marker doesn't hide it.
    @Test func aDiscMarkerBeforeAFullStopIsTakenOff() {
        #expect(DiscMatch.stripDisc("Myrskylyhty CD02.") == "Myrskylyhty")
        #expect(DiscMatch.discNumber(in: "Myrskylyhty CD02.")?.number == 2)
        #expect(DiscMatch.discNumber(in: "Myrskylyhty (Levy 3 / 9).")?.count == 9)
        let named = DiscLookup.parseXMCD("210 misc 8a0b7c09\nDTITLE=Aarni Vuorela / Myrskylyhty CD02.\nTTITLE0=Raita 1", service: "GnuDB")
        #expect(named?.discNumber == 2 && named?.bookTitle == "Myrskylyhty")
        #expect(DiscMatch.stripDisc("Pulp, Disco 2000.") == "Pulp, Disco 2000.")
    }
}

@Suite struct OpeningAnnouncements {
    /// Words as the recogniser gives them, a third of a second each from `start`.
    private func words(_ text: String, from start: Double = 0) -> [HeardWord] {
        text.split(separator: " ").enumerated().map { i, word in
            HeardWord(String(word), start: start + Double(i) * 0.33, end: start + Double(i) * 0.33 + 0.3)
        }
    }

    @Test func englishTitleAuthorsAndReader() {
        // As heard at the start of a real audiobook (the second author's name misheard).
        let heard = words("Penguin Random House Audio Presents. Save the Goose Girl. The Tales of Wendmoor. by Marian T. Holloway and Owen Gary. Read for you by Colin Avery. Chapter one. In a cellar")
        let opening = OpeningSpotter.opening(in: heard, before: nil, language: "en_US")
        #expect(opening?.title == "Save the Goose Girl")
        #expect(opening?.authors == ["Marian T. Holloway", "Owen Gary"])
        #expect(opening?.narrators == ["Colin Avery"])
    }

    @Test func titleAndAuthorInOneSentenceAndTheAuthorReading() {
        let opening = OpeningSpotter.opening(in: words("This is Audible. The Long Way Home by Anna Maria de la Cruz, read by the author."), before: nil, language: "en")
        #expect(opening?.title == "The Long Way Home")
        #expect(opening?.authors == ["Anna Maria de la Cruz"])
        #expect(opening?.narrators == ["Anna Maria de la Cruz"])
    }

    @Test func finnishWithAndWithoutAWordForTheAuthor() {
        let marked = OpeningSpotter.opening(in: words("Myrskylyhty. Kirjoittanut Aarni Vuorela. Lukija Pertti Vainio."), before: nil, language: "fi_FI")
        #expect(marked?.title == "Myrskylyhty" && marked?.authors == ["Aarni Vuorela"] && marked?.narrators == ["Pertti Vainio"])
        let colon = OpeningSpotter.opening(in: words("Aarni Vuorela: Myrskylyhty. Lukijana toimii Pertti Vainio ja Leila Hovi."), before: nil, language: "fi")
        #expect(colon?.title == "Myrskylyhty" && colon?.authors == ["Aarni Vuorela"])
        #expect(colon?.narrators == ["Pertti Vainio", "Leila Hovi"])
    }

    @Test func finnishAsASmallWhisperModelHearsIt() {
        // "Kuuselan äänikirja. Aarni Vuorela: Myrskylyhty. Lukija Pertti Vainio." with the
        // compound split, "lukija" misheard and every stop heard as a comma.
        let heard = words("Kuuselan ääni kirja, Aarni Vuorela, Myrskylyhty, Lukia, Pertti Vainio. Tämä tarina on omistettu ystävälleni.")
        let opening = OpeningSpotter.opening(in: heard, before: nil, language: "fi")
        #expect(opening?.title == "Myrskylyhty" && opening?.authors == ["Aarni Vuorela"] && opening?.narrators == ["Pertti Vainio"],
                "got \(String(describing: opening))")
        // A whole word isn't joined to what follows it, a number least of all.
        let year = OpeningSpotter.opening(in: words("Kuuselan äänikirja 2 0 16 Aarni Vuorela myrskylyhty äänitys Pajula kertoja Pertti Vainio"), before: nil, language: "fi")
        #expect(year?.title == "Myrskylyhty" && year?.authors == ["Aarni Vuorela"], "got \(String(describing: year))")
        // A reader's name heard as one word still ends the title.
        let run = OpeningSpotter.opening(in: words("Kuuselan ääni kirja, Aarni Vuorela, Myrskylyhty, Lukia, Perttivainio."), before: nil, language: "fi")
        #expect(run?.title == "Myrskylyhty" && run?.authors == ["Aarni Vuorela"], "got \(String(describing: run))")
    }

    @Test func onlyWhatIsSaidBeforeTheFirstHeadingCounts() {
        // The book's own text, after the first heading, is never taken for an announcement.
        let text = words("Chapter one. The letter was written by Thomas Reed and read by Anna Hall that evening.", from: 5)
        #expect(OpeningSpotter.opening(in: text, before: 5, language: "en") == nil)
        // Running text with no names isn't one either.
        #expect(OpeningSpotter.opening(in: words("She stood by the river and waited by the old mill."), before: nil, language: "en") == nil)
        #expect(OpeningSpotter.opening(in: words("Read by Colin Avery."), before: nil, language: "xx") == nil)
    }

    @Test func onlyEmptyDetailsAreFilled() {
        let opening = HeardOpening(title: "Myrskylyhty", authors: ["Aarni Vuorela"], narrators: ["Pertti Vainio"])
        var metadata = Metadata(title: "Myrskylyhty (CD)", author: "")
        #expect(opening.filling(metadata)?.title == nil && opening.filling(metadata)?.authors == ["Aarni Vuorela"])
        metadata.fill(from: opening)
        #expect(metadata.title == "Myrskylyhty (CD)" && metadata.author == "Aarni Vuorela" && metadata.narratedBy == "Pertti Vainio")
        #expect(opening.filling(metadata) == nil)
    }

    @Test func theEditionSaidAtTheStart() {
        let whole = OpeningSpotter.opening(in: words("This is the unabridged recording of The Long Way Home, written by Anna Hall. Narrated by Tom Reed."), before: nil, language: "en")
        #expect(whole?.edition == .unabridged && whole?.authors == ["Anna Hall"])
        #expect(OpeningSpotter.opening(in: words("An abridged production. Read by Tom Reed."), before: nil, language: "en")?.edition == .abridged)
        // Said alone it still counts, but no title is guessed from the words around it.
        let alone = OpeningSpotter.opening(in: words("Random House Audio. This recording is unabridged."), before: nil, language: "en")
        #expect(alone?.edition == .unabridged && alone?.title == nil)
        var chosen = Metadata(edition: .abridged)
        chosen.fill(from: HeardOpening(edition: .unabridged))
        #expect(chosen.edition == .abridged)
    }

    @Test func everyLanguageFindsAnAnnouncementInItsOwnWords() {
        let samples = ["sv": "Boken. Skriven av Anna Berg. Uppläst av Karl Lind.", "no": "Boken. Skrevet av Anna Berg. Lest av Karl Lind.",
                       "da": "Bogen. Skrevet af Anna Berg. Læst af Karl Lind.", "de": "Das Buch. Geschrieben von Anna Berg. Gelesen von Karl Lind.",
                       "nl": "Het Boek. Geschreven door Anna Berg. Voorgelezen door Karl Lind.", "fr": "Le Livre. Écrit par Anna Berg. Lu par Karl Lind.",
                       "es": "El Libro. Escrito por Anna Berg. Narrado por Karl Lind.", "it": "Il Libro. Scritto da Anna Berg. Letto da Karl Lind."]
        for language in OpeningSpotter.knownLanguages where language != "en" && language != "fi" {
            let opening = OpeningSpotter.opening(in: words(samples[language] ?? ""), before: nil, language: language)
            #expect(opening?.authors == ["Anna Berg"] && opening?.narrators == ["Karl Lind"], "\(language)")
        }
    }
}

@Suite struct MisheardNames {
    @Test func theKnownNameClosestInSound() {
        let known = ["Stephen King", "Niklas Kroon", "Owen Garrity", "Colin Avery", "Marian T. Holloway", "Anna Hall"]
        #expect(NameMatcher.closest(to: "Steeven Kink", among: known, atLeast: NameMatcher.sameTitle) == "Stephen King")
        #expect(NameMatcher.closest(to: "Nicholas Prune", among: known, atLeast: NameMatcher.sameTitle) == "Niklas Kroon")
        #expect(NameMatcher.closest(to: "Owen Gary", among: ["Marian T. Holloway", "Owen Garrity"], atLeast: NameMatcher.sameTitle) == "Owen Garrity")
        #expect(NameMatcher.closest(to: "Marian Holloway", among: known, atLeast: NameMatcher.sameTitle) == "Marian T. Holloway")
    }

    @Test func noSuggestionWithoutAClearOne() {
        let known = ["Stephen King", "Colin Avery"]
        #expect(NameMatcher.closest(to: "Colin Avery", among: known, atLeast: NameMatcher.sameTitle) == nil)
        #expect(NameMatcher.closest(to: "Maria Lopez", among: known, atLeast: NameMatcher.sameTitle) == nil)
        #expect(NameMatcher.closest(to: "Ann Hall", among: ["Anna Hall", "Anne Hall"], atLeast: NameMatcher.sameTitle) == nil)
    }

    /// Two people's names often sound alike. One seen with another book is taken only when it is
    /// the name heard with a letter or so wrong; a catalogue's for the same book may differ more.
    @Test func anotherBooksNameIsTakenOnlyWhenNearlyTheSame() {
        let known = ["Manna Lauri", "Stephen King", "Colin Avery", "Marian T. Holloway", "Kari Vuoristo"]
        #expect(NameMatcher.misspelt("Nina Laurila", among: known) == nil)
        #expect(NameMatcher.misspelt("Steeven Kink", among: known) == nil)
        #expect(NameMatcher.misspelt("Colin Averi", among: known) == "Colin Avery")
        #expect(NameMatcher.misspelt("Kari Vuoriston", among: known) == "Kari Vuoristo")
        #expect(NameMatcher.misspelt("Marian Holloway", among: known) == "Marian T. Holloway")
        #expect(NameMatcher.misspelt("Colin Avery", among: known) == nil)
        #expect(NameMatcher.closest(to: "Steeven Kink", among: known, atLeast: NameMatcher.sameTitle) == "Stephen King")
    }

    @Test func aSpellingKeepsWhatWasHeardAndCanBeTakenBack() {
        var opening = HeardOpening(title: "Point of Launch", authors: ["Nicholas Prune"], narrators: ["Colin Avery"])
        opening.spell(authors: ["Niklas Kroon"], narrators: ["Colin Avery"], from: "Open Library")
        #expect(opening.authors == ["Niklas Kroon"] && opening.heardAuthors == ["Nicholas Prune"] && opening.heardNarrators == nil)
        opening.spellAsHeard()
        #expect(opening.authors == ["Nicholas Prune"] && opening.spellingFrom == nil)
        var names = KnownNames()
        #expect(names.remember(authors: ["Niklas Kroon", "niklas kroon", "Anonymous"]) && names.authors == ["Niklas Kroon"])
    }
}

@Suite struct BookStatus {
    @Test func blankBooksAreNotListed() {
        var spaces = Book()
        spaces.metadata.title = "   "
        #expect(spaces.isBlank && !spaces.isListed)
        spaces.metadata.title = "Myrskylyhty"
        #expect(!spaces.isBlank && spaces.isListed)
    }

    @Test func chapterStateAndNextStep() {
        var book = Book()
        #expect(book.chapterState() == .noAudio && book.chapterState().action == nil)
        book.chapters = [Chapter(name: "Track 1", files: [file("1", 60)]), Chapter(name: "Track 2", files: [file("2", 60)])]
        #expect(book.chapterState() == .perFile(count: 2) && book.chapterState().action == .find)
        book.chapters[0].files[0].disc = 1
        #expect(book.chapterState() == .notFound(tracks: 2, fromCD: true))
        #expect(book.chapterState(hearing: .waiting) == .waitingToListen && book.chapterState(hearing: .toReview).action == .review)
        book.recordSources([.chapters: ChapterState.listeningSource])
        #expect(book.chapterState() == .found(count: 2, source: ChapterState.listeningSource) && book.chapterState().action == .edit)
        #expect(book.issues(chapterState: book.chapterState()) == [.title, .author, .cover])
    }

    @Test func preparationRules() {
        func result(_ id: String, _ title: String, _ author: String) -> BookResult {
            BookResult(id: id, source: "AudioSilo", title: title, author: author, narrator: nil, genres: [], description: "",
                       copyright: "", coverURL: nil)
        }
        var opening = HeardOpening(title: "Anorak Kings", authors: ["Rhys Penrose"])
        opening.suggested = result("ab1", "Anorak Kings", "Rhys Penrose")
        opening.lookedUp = true
        var first = file("1.m4a", 60)
        first.heard = HeardInFile(language: "en_US", headings: [], opening: opening)
        var book = Book(metadata: Metadata(), chapters: [Chapter(name: "Track 1", files: [first])])
        #expect(book.prepared.suggested?.id == "ab1" && book.prepared.lookedUp == true)
        book.preparation = BookPreparation()
        #expect(book.prepared.suggested == nil)

        var only = HeardInFile(language: "en_US", headings: [])
        only.titles = true
        only.version = HeardInFile.currentVersion
        only.openingOnly = true
        only.opening = opening
        first.heard = only
        let chapters = [Chapter(name: "Track 1", files: [first])]
        #expect(!only.isCurrent)
        #expect(ChapterSpotter.heardInBook(chapters) == nil)
        #expect(ChapterSpotter.heardBefore(chapters, language: "en_US").unheard == [0])
        #expect(ChapterSpotter.opening(inBook: chapters)?.title == "Anorak Kings")

        let emma = [result("e1", "Emma", "Jane Austen"), result("e2", "Emma", "Margaret Ellery")]
        #expect(BookSuggestion.bestForTags(title: "Emma", author: "Jane Austen", among: emma)?.id == "e1")
        #expect(BookSuggestion.bestForTags(title: "Emma", author: "", among: emma) == nil)
        #expect(BookSuggestion.bestForTags(title: "Emma", author: "", among: [emma[0]])?.id == "e1")
        #expect(BookSuggestion.bestForTags(title: "Emma Watson", author: "", among: [emma[0]]) == nil)

        var done = Book(metadata: Metadata(title: "T", author: "A"), chapters: [Chapter(name: "Track 1", files: [file("2.m4a", 60)])])
        done.coverArtName = "c.jpg"
        #expect(!done.reviewOffers(headings: 0))
        #expect(done.reviewOffers(headings: 3))
        done.coverArtName = nil
        #expect(done.reviewOffers(headings: 0))
        let marks = [SourceChapter(title: "One", start: 0, duration: 60), SourceChapter(title: "Two", start: 60, duration: 45)]
        #expect(CatalogueChapterList(source: "AudioSilo", recording: "", marks: marks).seconds == 105)
    }

    @Test func reviewHeardNote() {
        #expect(ReviewChapters.heardNote(found: 3, analysed: true, putAway: false) == "3 chapters found by analysing")
        #expect(ReviewChapters.heardNote(found: 0, analysed: true, putAway: true) == "the chapters found were put away")
        #expect(ReviewChapters.heardNote(found: 0, analysed: true, putAway: false) == "no chapter headings heard")
        #expect(ReviewChapters.heardNote(found: 0, analysed: false, putAway: false) == "not analysed for chapters yet")
    }

    @Test func reviewChapterChoices() {
        func choices(_ h: Int, _ l: Int?, _ c: Int, _ e: CatalogueChapters.Existing, _ warn: Bool = false) -> [ReviewChapterChoice] {
            ReviewChapters.choices(headings: h, listCount: l, chapterCount: c, existing: e, concerns: warn)
        }
        #expect(choices(14, 14, 2, .perFile) == [.analysedWithNames, .analysed, .catalogue, .keep])
        #expect(choices(14, 20, 2, .perFile) == [.analysed, .catalogue, .keep])
        #expect(choices(0, 12, 12, .perFile) == [.namesOnOwn, .catalogue, .keep])
        #expect(choices(0, nil, 18, .tracks) == [.keep])
        #expect(choices(14, 14, 14, .real) == [.namesOnOwn, .keep, .analysedWithNames, .analysed, .catalogue])
        #expect(choices(14, 14, 2, .perFile, true).first == .keep)
        #expect(ReviewChapters.lengthNote(bookSeconds: 8400, recordingSeconds: 8412).same)
        #expect(ReviewChapters.lengthNote(bookSeconds: 8400, recordingSeconds: 8592).text == "3 min 12 s longer")
        #expect(ReviewChapters.lengthNote(bookSeconds: 8400, recordingSeconds: 8352).text == "48 s shorter")
        #expect(ReviewChapterChoice.namesOnOwn.title(source: "AudioSilo", headings: 0, listCount: 12) == "AudioSilo's names on your chapters")
    }

    @Test func nextStepFollowsTheChecklist() {
        var book = Book()
        book.chapters = [Chapter(name: "Track 1", files: [file("1", 60)]), Chapter(name: "Track 2", files: [file("2", 60)])]
        #expect(book.nextStep(chapterState: book.chapterState()) == .details)
        // Ready to review comes before what the book lacks: the review fills it in.
        #expect(book.nextStep(chapterState: book.chapterState(hearing: .toReview)) == .reviewChapters)
        #expect(book.nextStep(chapterState: book.chapterState(hearing: .now), preparing: true) == nil)
        #expect(book.nextStep(chapterState: book.chapterState(hearing: .now)) == .details)
        #expect(ChapterState.toReview.text == "Ready to review")
        book.metadata.title = "Myrskylyhty"
        #expect(book.nextStep(chapterState: book.chapterState()) == .details)
        book.metadata.author = "Juho Kettunen"
        #expect(book.nextStep(chapterState: book.chapterState()) == .cover)
        book.coverArtName = "cover.jpg"
        // Files added as they were may well be the chapters: nothing more is asked for.
        #expect(book.nextStep(chapterState: book.chapterState()) == .create)
        #expect(book.nextStep(chapterState: book.chapterState(), queued: true) == nil)
        #expect(book.nextStep(chapterState: book.chapterState(hearing: .now)) == nil)
        #expect(book.nextStep(chapterState: book.chapterState(hearing: .toReview)) == .reviewChapters)
        book.chapters[0].files[0].disc = 1
        #expect(book.nextStep(chapterState: book.chapterState()) == .findChapters)
        book.chapters = []
        #expect(book.nextStep(chapterState: book.chapterState()) == nil)
    }

    @Test func rechapterSplitsAtMarks() {
        let cut = Chapter.rechapter([Chapter(name: "Whole", files: [file("book", 120)])],
                                    marks: [SourceChapter(title: "One", start: 0, duration: 60), SourceChapter(title: "Two", start: 60, duration: 60)])
        #expect(cut.map(\.name) == ["One", "Two"] && cut[1].files[0].clipStart == 60)
    }

    @Test func emptyDetailsAreFilledFromTags() {
        var m = Metadata()
        m.author = "Typed"
        m.fillEmpty(from: BookTags(album: "Myrskylyhty", artist: "Tag Author", year: 2011))
        #expect(m.title == "Myrskylyhty" && m.author == "Typed" && m.year == 2011)
    }

    @Test func homeServerLayoutAndDetails() throws {
        var m = Metadata(title: "Ironwake Rising", author: "Martin L. K. Pryor", genre: "Science Fiction, Audiobooks",
                         narratedBy: "Harrison Vail & Ann Lee", description: "A ship.", edition: .unabridged,
                         seriesName: "The Far Reach", seriesNumber: "1", language: "en")
        m.year = 2014
        m.isbns = ["9781478900429"]
        #expect(HomeServerTarget.subfolder(for: m, server: .audiobookshelf) == "Martin L. K. Pryor/The Far Reach/Book 1 - Ironwake Rising")
        #expect(HomeServerTarget.subfolder(for: m, server: .plex) == "Martin L. K. Pryor/Ironwake Rising")
        #expect(HomeServerTarget.subfolder(for: Metadata(title: "..", author: ""), server: .jellyfin) == "Unknown Author/Untitled")
        #expect(HomeServerTarget.people("Ann Lee, Bo Ek; Cy Day and Di Fox") == ["Ann Lee", "Bo Ek", "Cy Day", "Di Fox"])
        let read = try JSONDecoder().decode(HomeServerTarget.ShelfMetadata.self, from: HomeServerTarget.metadataJSON(m))
        #expect(read == HomeServerTarget.ShelfMetadata(title: "Ironwake Rising", authors: ["Martin L. K. Pryor"], narrators: ["Harrison Vail", "Ann Lee"],
                                                       series: ["The Far Reach #1"], genres: ["Science Fiction"], publishedYear: "2014",
                                                       description: "A ship.", language: "English", isbn: "9781478900429", abridged: false))
    }

    @Test func homeServerCopyReplacesAndLeavesNoPartial() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("home-server-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let part = root.appendingPathComponent("Book.m4b")
        try Data("first".utf8).write(to: part)
        let dest = root.appendingPathComponent("Server/Author/Book", isDirectory: true)
        try HomeServerTarget.copy([part], cover: Data("jpeg".utf8), metadata: Data("{}".utf8), into: dest)
        try Data("second".utf8).write(to: part)
        try HomeServerTarget.copy([part], cover: nil, metadata: nil, into: dest)
        #expect(try String(contentsOf: dest.appendingPathComponent("Book.m4b"), encoding: .utf8) == "second")
        #expect(try fm.contentsOfDirectory(atPath: dest.path).sorted() == ["Book.m4b", "cover.jpg", "metadata.json"])
    }

    @Test func earlierHomeServerSettingsMoveToThatServer() throws {
        let name = "home-server-test-\(UUID().uuidString)"
        let system = try #require(UserDefaults(suiteName: name))
        defer { system.removePersistentDomain(forName: name) }
        let defaults = UserDefaultsStore(system)
        #expect(HomeServerTarget.moveEarlierSettings(in: defaults) == nil)
        defaults.set("plex", forKey: "plugin.home-server.server")
        defaults.set("/Volumes/Media/Audiobooks", forKey: "plugin.home-server.folder")
        defaults.set(["books-app", "home-server"], forKey: "plugins.on")
        #expect(HomeServerTarget.moveEarlierSettings(in: defaults) == .plex)
        #expect(defaults.string(forKey: "plugin.plex.folder") == "/Volumes/Media/Audiobooks")
        #expect(defaults.stringArray(forKey: "plugins.on") == ["books-app", "plex"])
        #expect(defaults.object(forKey: "plugin.home-server.server") == nil && defaults.object(forKey: "plugin.home-server.folder") == nil)
        #expect(HomeServerTarget.moveEarlierSettings(in: defaults) == nil)

        defaults.set("/Volumes/Shelf", forKey: "plugin.home-server.folder")
        defaults.set("http://nas.local:13378", forKey: "plugin.home-server.address")
        defaults.set(["home-server"], forKey: "plugins.off")
        #expect(HomeServerTarget.moveEarlierSettings(in: defaults) == .audiobookshelf)
        #expect(defaults.string(forKey: "plugin.audiobookshelf.method") == "folder"
                && defaults.string(forKey: "plugin.audiobookshelf.address") == "http://nas.local:13378")
        #expect(defaults.stringArray(forKey: "plugins.off") == [] && defaults.stringArray(forKey: "plugins.on") == ["books-app", "plex"])
        defaults.set(["home-server"], forKey: "plugins.on")
        defaults.set("audiobookshelf", forKey: "plugin.home-server.server")
        #expect(HomeServerTarget.moveEarlierSettings(in: defaults) == .audiobookshelf)
        #expect(defaults.stringArray(forKey: "plugins.on") == [], "switched on but never set up, it isn't switched on")
    }

    /// A book made again lies beside its first file as "Name 2"; on the server it takes that
    /// file's place, and a name that ends in a number of its own keeps it.
    @Test func aBookMadeAgainIsSentUnderItsOwnName() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("names-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func sent(_ files: [String], title: String) -> [String] {
            HomeServerTarget.sentNames(files.map { folder.appendingPathComponent($0) }, title: title)
        }
        #expect(sent(["Winter Harbour 2.m4b"], title: "Winter Harbour") == ["Winter Harbour.m4b"], "also when the first file is gone")
        #expect(sent(["Harbour 2.m4b"], title: "Harbour 2") == ["Harbour 2.m4b"])
        #expect(sent(["Harbour 2 3.m4b"], title: "Harbour 2") == ["Harbour 2.m4b"])
        #expect(sent(["Chapter 1.m4b", "Chapter 2.m4b"], title: "Tales") == ["Chapter 1.m4b", "Chapter 2.m4b"])
        for name in ["Chapter 1.m4b", "Chapter 2.m4b"] { try Data().write(to: folder.appendingPathComponent(name)) }
        #expect(sent(["Chapter 1 2.m4b", "Chapter 2 2.m4b"], title: "Tales") == ["Chapter 1.m4b", "Chapter 2.m4b"])
        #expect(sent(["Chapter 2.m4b", "Chapter 2 2.m4b"], title: "Tales") == ["Chapter 2.m4b", "Chapter 2 2.m4b"], "two files never become one")
    }

    @Test func homeServerAnswersAreRead() throws {
        let libraries = Data("""
            {"libraries":[{"id":"lib1","name":"Audiobooks","mediaType":"book","folders":[{"id":"fol1","fullPath":"/audiobooks"},{"id":"fol2","fullPath":"/more"}]},
                          {"id":"lib2","name":"Podcasts","mediaType":"podcast","folders":[{"id":"fol3","fullPath":"/podcasts"}]}]}
            """.utf8)
        let folders = try #require(HomeServerAPI.shelfFolders(fromLibraries: libraries))
        #expect(folders == [ShelfFolder(libraryID: "lib1", libraryName: "Audiobooks", folderID: "fol1", path: "/audiobooks"),
                            ShelfFolder(libraryID: "lib1", libraryName: "Audiobooks", folderID: "fol2", path: "/more")])
        #expect(folders[0].label == "Audiobooks (/audiobooks)")
        #expect(HomeServerAPI.shelfFolders(fromLibraries: Data("[]".utf8)) == nil)

        let sections = try #require(HomeServerAPI.plexSections(from: Data("""
            {"MediaContainer":{"Directory":[{"key":"1","type":"movie","Location":[{"path":"/data/movies"}]},
                                            {"key":"2","type":"artist","Location":[{"path":"/data/music"}]},
                                            {"key":"3","type":"artist","Location":[{"path":"/data/Audiobooks"}]}]}}
            """.utf8)))
        #expect(sections.map(\.key) == ["1", "2", "3"] && sections[2].paths == ["/data/Audiobooks"])
        #expect(HomeServerAPI.plexSectionsToScan(sections, folder: "/Volumes/audiobooks") == ["3"])
        #expect(HomeServerAPI.plexSectionsToScan(sections, folder: "/Volumes/Books") == ["2", "3"])
        #expect(HomeServerAPI.plexSectionsToScan(Array(sections.prefix(1)), folder: "/Volumes/Books") == ["1"])

        #expect(HomeServerAPI.canUpload(["type": "user", "permissions": ["upload": false]]) == false)
        #expect(HomeServerAPI.canUpload(["type": "admin", "permissions": ["upload": false]]))
        #expect(HomeServerAPI.canUpload(nil))

        // Why an upload wasn't taken, in words (Audiobookshelf 2.39).
        func refusal(_ status: Int, _ body: String, replacing: Bool = false) -> String? {
            do { try HomeServerAPI.checkUpload(Web.Answer(data: Data(body.utf8), status: status), replacing: replacing); return nil }
            catch { return error.localizedDescription }
        }
        #expect(refusal(200, "OK") == nil)
        #expect(refusal(409, #"{"code":"UPLOAD_PATH_EXISTS","error":"File already exists"}"#) == "it's already there.")
        #expect(refusal(409, #"{"code":"UPLOAD_LIBRARY_ITEM_EXISTS","libraryItemTitle":"Old Tales"}"#)?.contains("the folder of “Old Tales”") == true)
        #expect(refusal(403, #"{"code":"UPLOAD_FOLDER_NOT_WRITABLE"}"#) == "the server can't write to this library's folder.")
        #expect(refusal(403, "Forbidden", replacing: true)?.contains("Can Update and Can Delete") == true)
        #expect(refusal(403, "Forbidden") == "it didn't accept the API token.")
        #expect(refusal(500, "") == "it answered with error 500.")
        #expect(HomeServerAPI.folderName("Martin Luther King Jr.") == "Martin Luther King Jr" && HomeServerAPI.folderName("A  B. ") == "A B")
        #expect(try HomeServerAPI.baseURL("http://nas.local:13378/").absoluteString == "http://nas.local:13378")
        #expect(throws: MessageError.self) { try HomeServerAPI.baseURL("nas.local:13378") }
    }

    @Test func audiobookshelfUploadForm() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("form-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let audio = root.appendingPathComponent("Book \"1\".m4b")
        try Data("AUDIO".utf8).write(to: audio)
        let form = root.appendingPathComponent("form")
        try HomeServerAPI.writeForm(to: form, boundary: "XYZ", fields: [("library", "lib1"), ("title", "Book")],
                                    parts: [.init(fileName: audio.lastPathComponent, source: .file(audio)),
                                            .init(fileName: "cover.jpg", source: .data(Data("JPEG".utf8)))])
        let text = try String(contentsOf: form, encoding: .utf8)
        #expect(text == "--XYZ\r\nContent-Disposition: form-data; name=\"library\"\r\n\r\nlib1\r\n"
                + "--XYZ\r\nContent-Disposition: form-data; name=\"title\"\r\n\r\nBook\r\n"
                + "--XYZ\r\nContent-Disposition: form-data; name=\"0\"; filename=\"Book '1'.m4b\"\r\nContent-Type: application/octet-stream\r\n\r\nAUDIO\r\n"
                + "--XYZ\r\nContent-Disposition: form-data; name=\"1\"; filename=\"cover.jpg\"\r\nContent-Type: application/octet-stream\r\n\r\nJPEG\r\n"
                + "--XYZ--\r\n")
    }
}

@Suite struct LibraryRowTexts {
    @Test func oneQuietLineForWhatIsMissing() {
        #expect(LibraryRowText.issueLine([]) == nil)
        #expect(LibraryRowText.issueLine([.cover]) == "No cover")
        #expect(LibraryRowText.issueLine([.title, .author, .cover]) == "No title and 2 more")
    }

    @Test func theGroupedFieldIsLeftOut() {
        #expect(LibraryRowText.byline(author: "Ada Marsh", reader: "Mia Lund", series: "Harbour Lights, Book 1 of 3", groupedBy: nil)
                == "Ada Marsh · read by Mia Lund · Harbour Lights, Book 1 of 3")
        #expect(LibraryRowText.byline(author: "Ada Marsh", reader: "Mia Lund", series: "", groupedBy: .authors) == "read by Mia Lund")
        #expect(LibraryRowText.byline(author: "Ada Marsh", reader: "", series: "S", groupedBy: .series) == "Ada Marsh")
        #expect(LibraryRowText.byline(author: "", reader: "", series: "", groupedBy: .readers) == "")
    }

    @Test func placeholderLetters() {
        #expect(LibraryRowText.placeholderLetter(for: "the lantern road") == "T")
        #expect(LibraryRowText.placeholderLetter(for: "“Älä itke”") == "Ä")
        #expect(LibraryRowText.placeholderLetter(for: "1984") == nil)
        #expect(LibraryRowText.placeholderLetter(for: "") == nil)
    }

    @Test func selectionNotesFitAnyCount() {
        #expect(LibraryRowText.selectionNote(count: 2) == LibraryRowText.selectionNote(count: 3).replacingOccurrences(of: "3", with: "2"))
        #expect(!LibraryRowText.selectionNote(count: 3).contains("Both"))
    }
}

@Suite struct PlayerTimes {
    @Test func timeLeftCountsDownAndStopsAtZero() {
        #expect(Format.remaining(83, of: 300) == "-3:37")
        #expect(Format.remaining(400, of: 300) == "-0:00")
    }
}

@Suite struct CoverLetters {
    @Test func anUntitledBookGetsNoLetter() {
        var book = Book()
        #expect(book.coverLetter == nil)
        book.metadata.title = "the lantern road"
        #expect(book.coverLetter == "T")
    }
}

@Suite struct ScrubberSeeks {
    @Test func aKeyOrVoiceOverChangeSeeksAtOnce() {
        var scrub = Scrubbing()
        #expect(scrub.set(30) == 30)
        #expect(scrub.dragging == nil)
    }

    @Test func aDragSeeksOnceWhenItEnds() {
        var scrub = Scrubbing()
        #expect(scrub.editingChanged(true) == nil)
        #expect(scrub.set(30) == nil)
        #expect(scrub.set(40) == nil)
        #expect(scrub.dragging == 40)
        #expect(scrub.editingChanged(false) == 40)
        #expect(scrub.dragging == nil)
    }

    @Test func aClickWithoutMovingDoesNotSeek() {
        var scrub = Scrubbing()
        #expect(scrub.editingChanged(true) == nil)
        #expect(scrub.editingChanged(false) == nil)
    }
}

@Suite struct EarlierNames {
    private let fm = FileManager.default

    @Test func theEarlierDefaultLibraryFolderIsRenamed() throws {
        let home = fm.temporaryDirectory.appendingPathComponent("home-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: home) }
        let current = home.appendingPathComponent("Music/SonusLibri", isDirectory: true)
        let earlier = home.appendingPathComponent("Music/Audiobook Maker", isDirectory: true)
        #expect(Library.defaultRoot(home: home).path == current.path)
        try fm.createDirectory(at: earlier.appendingPathComponent("Ada Marsh/The Lantern Road"), withIntermediateDirectories: true)
        Library.moveEarlierDefaultFolder(home: home)
        #expect(fm.fileExists(atPath: current.appendingPathComponent("Ada Marsh/The Lantern Road").path))
        #expect(!fm.fileExists(atPath: earlier.path))
        // Both there: neither is touched.
        try fm.createDirectory(at: earlier, withIntermediateDirectories: true)
        Library.moveEarlierDefaultFolder(home: home)
        #expect(fm.fileExists(atPath: earlier.path) && fm.fileExists(atPath: current.path))
    }

    @Test func theEarlierStagingFolderIsRenamed() throws {
        let root = fm.temporaryDirectory.appendingPathComponent("library-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let earlier = root.appendingPathComponent(".audiobookmaker", isDirectory: true)
        try fm.createDirectory(at: earlier.appendingPathComponent("Audio"), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: earlier.appendingPathComponent("library.json"))
        try Data("audio".utf8).write(to: earlier.appendingPathComponent("Audio/01.m4a"))
        let library = Library(root: root)
        library.moveEarlierStagingFolders()
        #expect(Library.stateFolder == ".sonuslibri")
        #expect(fm.fileExists(atPath: library.staging.appendingPathComponent("library.json").path))
        #expect(fm.fileExists(atPath: library.stagedAudio.appendingPathComponent("01.m4a").path))
        #expect(!fm.fileExists(atPath: earlier.path))
    }

    @Test func aStagingFolderAnOlderCopyHoldsIsLeftAlone() throws {
        let root = fm.temporaryDirectory.appendingPathComponent("library-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let earlier = root.appendingPathComponent(".audiobookmaker", isDirectory: true)
        try fm.createDirectory(at: earlier, withIntermediateDirectories: true)
        // Process 1 always runs: an older copy with the library open on this computer.
        try JSONEncoder().encode(LibraryLock(pid: 1, host: LibraryLock.thisHost, date: Date())).write(to: earlier.appendingPathComponent("lock.json"))
        let library = Library(root: root)
        library.moveEarlierStagingFolders()
        #expect(fm.fileExists(atPath: earlier.appendingPathComponent("lock.json").path))
    }
}

@Suite struct OriginalFilesChecks {
    /// A piece of an original file as Add Files keeps it: copied into the library, with where it came from.
    private func piece(_ original: String, from start: Double?, seconds: Double, format: UInt32 = AudioFormat.aac) -> AudioFile {
        var f = AudioFile(name: (original as NSString).lastPathComponent, storedName: (original as NSString).lastPathComponent,
                          duration: seconds, formatID: format, formatDescriptionCount: 1, bitRate: 64_000, channels: 1,
                          sampleRate: 44_100, originalPath: original)
        f.clipStart = start
        return f
    }

    @Test func aBookOfM4BFilesIsAlreadyAnM4B() {
        let m4b = Book(chapters: [Chapter(name: "One", files: [piece("/in/Book.M4B", from: nil, seconds: 60)]),
                                  Chapter(name: "Two", files: [piece("/in/Book 2.m4b", from: nil, seconds: 60)])])
        let mixed = Book(chapters: [Chapter(name: "One", files: [piece("/in/Book.m4b", from: nil, seconds: 60),
                                                                 piece("/in/Extra.mp3", from: nil, seconds: 60)])])
        #expect(OriginalFiles.isAlreadyM4B(m4b))
        #expect(!OriginalFiles.isAlreadyM4B(mixed))
        #expect(!OriginalFiles.isAlreadyM4B(Book()))
    }

    @Test func clearingSourcesFindsTheAddedFilesOutsideTheLibrary() {
        let added = Book(chapters: [
            Chapter(name: "One", files: [piece("/Users/me/Downloads/Book 1.mp3", from: nil, seconds: 60)]),
            Chapter(name: "Two", files: [piece("/Users/me/Downloads/Book 1.mp3", from: 60, seconds: 60),
                                         piece("/Users/me/Downloads/Book 2.mp3", from: nil, seconds: 60)]),
        ])
        // A file found in the library (or ripped there) is the book's own folder, not an original.
        let inside = Book(chapters: [Chapter(name: "Disc", files: [piece("/Library/Ada Marsh/Book/CD 01/01.m4a", from: nil, seconds: 60)])])
        var ripped = piece("x", from: nil, seconds: 60)
        ripped.originalPath = nil
        let cd = Book(chapters: [Chapter(name: "Track", files: [ripped])])
        #expect(OriginalFiles.addedFrom([added, inside, cd], outside: "/Library")
                == ["/Users/me/Downloads/Book 1.mp3", "/Users/me/Downloads/Book 2.mp3"])
        #expect(OriginalFiles.addedFrom([inside, cd], outside: "/Library/").isEmpty)
    }

    @Test func eachOriginalGetsTheChapterMarksThatStartInIt() {
        // One .m4b cut at its own marks, then a chapter that runs from its end into a second file.
        let book = Book(chapters: [
            Chapter(name: "Opening", files: [piece("/in/Book.m4b", from: nil, seconds: 600)]),
            Chapter(name: "Storm", files: [piece("/in/Book.m4b", from: 600, seconds: 300)]),
            Chapter(name: "Harbour", files: [piece("/in/Book.m4b", from: 900, seconds: 100), piece("/in/Book 2.m4a", from: nil, seconds: 200)]),
            Chapter(name: "Home", files: [piece("/in/Book 2.m4a", from: 200, seconds: 400)]),
        ])
        let plan = OriginalFiles.plan(book) { _ in true }
        #expect(plan.canUpdate)
        #expect(plan.files.map(\.path) == ["/in/Book.m4b", "/in/Book 2.m4a"])
        #expect(plan.files[0].chapters.map(\.title) == ["Opening", "Storm", "Harbour"])
        #expect(plan.files[0].chapters.map(\.start) == [0, 600, 900])
        #expect(plan.files[0].chapters.map(\.duration).prefix(2) == [600, 300])
        #expect(plan.files[0].chapters.last?.duration == .infinity)
        // The chapter running on is named again where the second file starts.
        #expect(plan.files[1].chapters.map(\.title) == ["Harbour", "Home"])
        #expect(plan.files[1].chapters.map(\.start) == [0, 200])
        #expect(plan.files[1].chapters.map(\.chapterIndex) == [2, 3])
    }

    @Test func onlyAACInMPEG4FilesThatAreStillThereQualify() {
        let mp3 = Book(chapters: [Chapter(name: "One", files: [piece("/in/One.mp3", from: nil, seconds: 60, format: AudioFormat.mp3)])])
        #expect(OriginalFiles.plan(mp3) { _ in true }.problem?.contains("MPEG-4") == true)
        let alac = Book(chapters: [Chapter(name: "One", files: [piece("/in/One.m4a", from: nil, seconds: 60, format: AudioFormat.appleLossless)])])
        #expect(OriginalFiles.plan(alac) { _ in true }.problem?.contains("AAC") == true)
        let gone = Book(chapters: [Chapter(name: "One", files: [piece("/in/One.m4b", from: nil, seconds: 60)])])
        #expect(OriginalFiles.plan(gone) { _ in false }.problem?.contains("no longer") == true)
        let ripped = Book(chapters: [Chapter(name: "Track 1", files: [file("Track 1.m4a", 60)])])
        #expect(OriginalFiles.plan(ripped) { _ in true }.problem?.contains("no original") == true)
        #expect(!OriginalFiles.plan(Book()) { _ in true }.canUpdate)
    }

    @Test func aFileTheLibraryReadsWhereItIsIsItsOwnOriginal() {
        var inPlace = file("/Library/Jane Doe/Book/Book.m4b", 60)
        inPlace.storedName = "/Library/Jane Doe/Book/Book.m4b"
        #expect(OriginalFiles.path(of: inPlace) == "/Library/Jane Doe/Book/Book.m4b")
        #expect(OriginalFiles.plan(Book(chapters: [Chapter(name: "One", files: [inPlace])])) { _ in true }.canUpdate)
    }
}

@Suite struct ChapterComparisonChecks {
    private func list(_ items: [(String, Double)]) -> [SourceChapter] {
        items.enumerated().map { k, item in
            SourceChapter(title: item.0, start: item.1, duration: (k + 1 < items.count ? items[k + 1].1 : item.1 + 600) - item.1)
        }
    }

    @Test func chaptersPairUpByWhereTheyStart() {
        let ours = list([("Opening Credits", 0), ("Chapter 1", 30), ("Chapter 2", 900), ("Chapter 3", 1800)])
        let theirs = list([("Chapter One", 32), ("Chapter 2", 897), ("Interlude", 1300), ("Chapter 3", 1820), ("End Credits", 2400)])
        let lines = ChapterComparison.compare(ours: ours, theirs: theirs, inOrder: false)
        #expect(lines.map(\.ours) == [0, 1, 2, nil, 3, nil, nil])
        #expect(lines.map(\.theirs) == [nil, 0, 1, 2, nil, 3, 4])
        #expect(lines[1].theirs == 0 && lines[1].offset == 2 && !lines[1].sameName)
        #expect(lines[2].theirs == 1 && lines[2].offset == -3 && lines[2].sameName)
        // Only AudioSilo has the interlude; the two Chapter 3s start 20 s apart, more than the
        // tolerance, so each gets a line of its own.
        #expect(lines[3].theirs == 2 && lines[3].ours == nil)
        #expect(lines[4].ours == 3 && lines[4].theirs == nil && lines[5].theirs == 3 && lines[5].ours == nil)
        #expect(ChapterComparison.summary(lines, source: "AudioSilo", inOrder: false)
                == "2 of 5 chapters start within 15 s of yours · 1 name matches · 3 only in AudioSilo · 2 only in yours")
    }

    @Test func namesOnlyPairsInOrder() {
        let ours = list([("1", 0), ("2", 500), ("3", 900)])
        let theirs = list([("Prologue", 0), ("The Storm", 480)])
        let lines = ChapterComparison.compare(ours: ours, theirs: theirs, inOrder: true)
        #expect(lines.map(\.ours) == [0, 1, 2])
        #expect(lines.map(\.theirs) == [0, 1, nil])
        #expect(lines[1].offset == -20)
    }

    @Test func namesMatchAsAReaderReadsThem() {
        #expect(ChapterComparison.sameName("Chapter 1: The Storm", "chapter 1 – the storm"))
        #expect(ChapterComparison.sameName("Luku 1. Myrsky", "luku 1 myrsky"))
        #expect(ChapterComparison.sameName("Élan", "elan"))
        #expect(!ChapterComparison.sameName("Chapter 1", "Chapter 11"))
    }

    @Test func chaptersThatDontLineUpAreMarked() {
        let ours = [SourceChapter(title: "A", start: 0, duration: 600), SourceChapter(title: "B", start: 600, duration: 600),
                    SourceChapter(title: "C", start: 1200, duration: 600)]
        // A lines up; B starts in step but runs two minutes longer; C has no partner; their 1300
        // start has none either.
        let theirs = [SourceChapter(title: "A", start: 5, duration: 600), SourceChapter(title: "B", start: 605, duration: 695),
                      SourceChapter(title: "X", start: 1300, duration: 500)]
        let off = ChapterComparison.offTimes(ours: ours, theirs: theirs)
        #expect(off.ours == [1, 2])
        #expect(off.theirs == [1, 2])
        #expect(ChapterComparison.offTimes(ours: ours, theirs: ours) == ([], []))
    }

    @Test func theBooksChaptersAreLaidEndToEnd() {
        let a = AudioFile(name: "a", storedName: "a", duration: 90, formatID: AudioFormat.aac, formatDescriptionCount: 1,
                          bitRate: 64_000, channels: 1, sampleRate: 44_100)
        var b = a
        b.duration = 30
        let timeline = ChapterComparison.timeline([Chapter(name: "One", files: [a]), Chapter(name: "Two", files: [b, a])])
        #expect(timeline.map(\.start) == [0, 90])
        #expect(timeline.map(\.duration) == [90, 120])
    }

    @Test func aLongReadIsSplitUnderTheDecodersLimit() {
        let short = LongReads.pieces(from: 10, seconds: 3600)
        #expect(short.map(\.start) == [10] && short.map(\.seconds) == [3600])
        #expect(LongReads.pieces(from: 0, seconds: .infinity).count == 1)
        // 30 h 20 min, as one MP3 holds A River of Glass.
        let book = LongReads.pieces(from: 0, seconds: 109_198.4)
        #expect(book.count == 8)
        #expect(book.allSatisfy { $0.seconds <= LongReads.longest })
        #expect(book.map(\.start) == (0..<8).map { Double($0) * LongReads.longest })
        #expect(abs(book.map(\.seconds).reduce(0, +) - 109_198.4) < 0.001)
        // A bit under a second over goes with the last piece rather than being read alone.
        let edge = LongReads.pieces(from: 5, seconds: LongReads.longest * 2 + 0.5)
        #expect(edge.count == 2)
        #expect(edge.last?.seconds == LongReads.longest + 0.5)

        let segment = WriterSegment(url: URL(fileURLWithPath: "/book.mp3"), start: 100, duration: 30_000, gain: -2)
        let reads = segment.reads
        #expect(reads.map(\.piece.start) == [100, 14_500, 28_900])
        #expect(reads.map(\.before) == [0, 14_400, 28_800])
        #expect(reads.allSatisfy { $0.whole == 30_000 && $0.piece.gain == -2 && $0.piece.url == segment.url })
    }

    @Test func aMissedChapterIsAddedWhereItStarts() {
        // Two chapters found in one 3-hour file; the catalogue has one more starting at 1:00:00.
        var whole = file("book.m4b", 3 * 3600)
        let one = Chapter(name: "One", files: [{ var f = whole; f.duration = 1800; return f }()], artName: "one.jpg")
        whole.id = UUID()
        whole.clipStart = 1800
        whole.duration = 3 * 3600 - 1800
        let two = Chapter(name: "Two", files: [whole])
        let added = Chapter.addingBreak(to: [one, two], at: 3600, named: "Three")
        #expect(added?.map(\.name) == ["One", "Two", "Three"])
        #expect(added?[0] == one)
        #expect(added?[1].id == two.id && added?[1].duration == 1800 && added?[1].files[0].id == whole.id)
        #expect(added?[2].files.first?.clipStart == 3600 && added?[2].duration == 3 * 3600 - 3600)
        #expect(added?[2].artName == nil)
        // Where a chapter already starts, or outside the book: nothing to add.
        #expect(Chapter.addingBreak(to: [one, two], at: 1800, named: "x") == nil)
        #expect(Chapter.addingBreak(to: [one, two], at: 4 * 3600, named: "x") == nil)
        // A break a second from a file boundary moves to it, cutting no file.
        let files = Chapter(name: "Tracks", files: [file("1.mp3", 600), file("2.mp3", 600)])
        let snapped = Chapter.addingBreak(to: [files], at: 601, named: "Later")
        #expect(snapped?.map { $0.files.map(\.name) } == [["1.mp3"], ["2.mp3"]])
        #expect(snapped?[1].files[0].clipStart == nil)
    }

    @Test func aMissedChapterIsPlacedByItsNeighboursGap() {
        let ours = [SourceChapter(title: "A", start: 0, duration: 1000), SourceChapter(title: "C", start: 1000, duration: 1000)]
        let theirs = [SourceChapter(title: "A", start: 4, duration: 500), SourceChapter(title: "B", start: 504, duration: 500),
                      SourceChapter(title: "C", start: 1004, duration: 1000)]
        let lines = ChapterComparison.compare(ours: ours, theirs: theirs, inOrder: false)
        #expect(lines.map(\.theirs) == [0, 1, 2] && lines[1].ours == nil)
        // The pair before it is 4 s later in the catalogue, so B goes 4 s earlier in the book.
        #expect(ChapterComparison.startInBook(ofLine: 1, in: lines, theirs: theirs) == 500)
        #expect(ChapterComparison.startInBook(ofLine: 0, in: lines, theirs: theirs) == nil)
        // With no pair before it, the one after sets the gap.
        let first = ChapterComparison.compare(ours: [ours[1]], theirs: theirs, inOrder: false)
        #expect(ChapterComparison.startInBook(ofLine: 0, in: first, theirs: theirs) == 0)
    }

    @Test func missedChaptersAddedInAnyOrderLandInTheirPlaces() {
        // Chapters 4 and 5 missed; 5 is added first, then 4.
        let whole = file("book.m4b", 6000)
        func piece(_ a: Double, _ b: Double) -> AudioFile { var f = whole; f.id = UUID(); f.clipStart = a; f.duration = b - a; return f }
        var chapters = [Chapter(name: "1", files: [piece(0, 1000)]), Chapter(name: "2", files: [piece(1000, 2000)]),
                        Chapter(name: "3", files: [piece(2000, 5000)]), Chapter(name: "6", files: [piece(5000, 6000)])]
        let theirs = (0..<6).map { SourceChapter(title: "\($0 + 1)", start: Double($0) * 1000 + 3, duration: 1000) }
        for j in [4, 3] {
            let chapter = ChapterComparison.missing(j, ours: ChapterComparison.timeline(chapters), theirs: theirs)
            #expect(chapter?.title == theirs[j].title && chapter?.start == Double(j) * 1000)
            if let chapter, let added = Chapter.addingBreak(to: chapters, at: chapter.start, named: chapter.title) { chapters = added }
        }
        let timeline = ChapterComparison.timeline(chapters)
        #expect(timeline.map(\.title) == ["1", "2", "3", "4", "5", "6"])
        #expect(timeline.map(\.start) == [0, 1000, 2000, 3000, 4000, 5000])
        // A chapter the book has now isn't added twice.
        #expect(ChapterComparison.missing(4, ours: timeline, theirs: theirs) == nil)
    }
}

/// Looking through added folders (`AudioProbe.scan`): each folder is read once, which is what
/// keeps adding from a network share from taking minutes before the first file comes in.
@Suite struct FolderScanning {
    /// A library of two books, the second an earlier rip with its cue sheet.
    private static func library() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("abm-scan-\(UUID().uuidString)", isDirectory: true)
        let first = root.appendingPathComponent("Book 2", isDirectory: true), second = root.appendingPathComponent("Book 10", isDirectory: true)
        for folder in [first, second] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        for name in ["10.mp3", "2.mp3", "notes.txt"] { try Data([1]).write(to: first.appendingPathComponent(name)) }
        try Data([1]).write(to: second.appendingPathComponent("Kirja.flac"))
        try """
            TITLE "Kirja"
            FILE "Kirja.wav" WAVE
              TRACK 01 AUDIO
                INDEX 01 00:00:00
              TRACK 02 AUDIO
                INDEX 01 00:01:45
            """.write(to: second.appendingPathComponent("Kirja.cue"), atomically: true, encoding: .utf8)
        return root
    }

    @Test func foldersAreReadOnceInFinderOrder() throws {
        let root = try Self.library()
        defer { try? FileManager.default.removeItem(at: root) }
        var counts: [Int] = []
        let scan = AudioProbe.scan([root]) { counts.append($0); return true }
        #expect(scan.audio.map(\.lastPathComponent) == ["2.mp3", "10.mp3", "Kirja.flac"])
        #expect(!scan.stopped && counts.last == 3 && counts.count == 3)
        #expect(scan.listings.count == 3)
        #expect(AudioProbe.expand([root]) == scan.audio)
        // The folder of each audio file is in the listings under the key `EarlierRip.find` asks by.
        let folders = Set(scan.audio.map { $0.deletingLastPathComponent().standardizedFileURL.path })
        #expect(folders.allSatisfy { scan.listings[$0] != nil })
        #expect(scan.listings.values.contains { Set($0) == ["Kirja.flac", "Kirja.cue"] })
    }

    @Test func earlierRipsComeFromTheListingsWithoutReadingFoldersAgain() throws {
        let root = try Self.library()
        defer { try? FileManager.default.removeItem(at: root) }
        let scan = AudioProbe.scan([root])
        let rips = EarlierRip.find(among: scan.audio, listings: scan.listings)
        #expect(rips.count == 1 && rips[0].isOneFile && rips[0].files.map(\.lastPathComponent) == ["Kirja.flac"])
        #expect(EarlierRip.find(among: scan.audio).count == 1)
        // A listing is taken at its word: the folder isn't asked again.
        let blank = scan.listings.mapValues { $0.filter { !$0.hasSuffix(".cue") } }
        #expect(EarlierRip.find(among: scan.audio, listings: blank).isEmpty)
    }

    @Test func aScanStopsWhenAsked() throws {
        let root = try Self.library()
        defer { try? FileManager.default.removeItem(at: root) }
        let scan = AudioProbe.scan([root]) { _ in false }
        #expect(scan.stopped && scan.audio.count < 3)
    }

    @Test func openingSentencesAreNotChapterTitles() {
        func book(_ said: [String?]) -> [HeardChapter] {
            said.enumerated().map { n, title in
                var chapter = HeardChapter(title: "Luku \(n + 1)", start: Double(n) * 600, heard: "", number: n + 1)
                chapter.spokenTitle = title
                return chapter
            }
        }
        let sentence = "Tuuli riepotti pihan koivuja ja Korhosen olisi pitänyt lähteä"
        #expect(!ChapterSpotter.hasSpokenTitles(book([sentence, sentence, nil, sentence, "Aika on omaisuus"])))
        #expect(ChapterSpotter.hasSpokenTitles(book(["Mustering", "Beside a sleeping well", nil, "Home", "The road"])))
    }

    @Test func languagesTriedAreNamedAsAChoice() {
        #expect(Format.either(["English"]) == "English")
        #expect(Format.either(["English", "Finnish"]) == "English or Finnish")
        #expect(Format.either(["English", "Finnish", "Swedish"]) == "English, Finnish or Swedish")
    }

    @Test func ownTitleIsSearchedWhenTheHeardOneFindsNothing() {
        let written = BookSuggestion.writtenSearch(title: "Majakanvartijan Talvi", author: "Henrik Lindqvist",
                                                   heardTitle: "Lindqvist", heardAuthors: ["Talviyö Henrik"])
        #expect(written?.title == "Majakanvartijan Talvi" && written?.author == "Henrik Lindqvist")
        #expect(BookSuggestion.writtenSearch(title: "Nappi-Noora", author: "Veli Kaartinen",
                                             heardTitle: "nappi noora", heardAuthors: ["Veli Kaartinen"]) == nil)
        #expect(BookSuggestion.writtenSearch(title: "", author: "Henrik Lindqvist", heardTitle: "Lindqvist", heardAuthors: []) == nil)
    }
}

@Suite struct NamingByTags {
    static var saga: Metadata {
        var m = Metadata()
        m.author = "Jane Doe"; m.title = "A/B: Story"; m.series = "Saga"; m.seriesPosition = "2"; m.narratedBy = "Lasse Kuusela"; m.year = 1870
        return m
    }

    @Test func theStandardPatternsNameAsBefore() {
        var plain = Self.saga
        plain.series = ""
        #expect(NamePattern.folders(NamePattern.standardFolders, for: Self.saga) == "Jane Doe/Saga/Book 2 - A-B- Story")
        #expect(NamePattern.folders(NamePattern.standardFolders, for: plain) == "Jane Doe/A-B- Story", "the number means nothing without a series")
        var unnumbered = Self.saga
        unnumbered.seriesPosition = ""
        #expect(NamePattern.folders(NamePattern.standardFolders, for: unnumbered) == "Jane Doe/Saga/A-B- Story")
        #expect(NamePattern.folders(NamePattern.standardFolders, for: Metadata()) == "Unknown Author/Untitled")
        #expect(NamePattern.fileName(NamePattern.standardFile, for: Self.saga, part: nil) == "A-B- Story")
        #expect(NamePattern.fileName(NamePattern.standardFile, for: Self.saga, part: 3) == "A-B- Story, Part 3")
    }

    @Test func tagsBracketsAndFoldersFollowThePattern() {
        #expect(NamePattern.folders("<narrator>/<YEAR> - <title>", for: Self.saga) == "Lasse Kuusela/1870 - A-B- Story", "tags in any case")
        #expect(NamePattern.folders("<author>/[<genre>/]<title>", for: { var m = Self.saga; m.genre = ""; return m }()) == "Jane Doe/A-B- Story",
                "a bracket with an empty tag is left out, with its slash")
        #expect(NamePattern.folders("/../<author>//<title>/", for: Self.saga) == "Untitled/Jane Doe/A-B- Story",
                "empty levels are dropped and dots can't name the folder above")
        #expect(NamePattern.folders("", for: Self.saga) == "")
        #expect(NamePattern.fileName("<author> - <title>", for: Self.saga, part: 2) == "Jane Doe - A-B- Story, Part 2",
                "a book in several files is numbered even when the pattern doesn't say where")
        #expect(NamePattern.fileName("[<genre>]", for: { var m = Self.saga; m.genre = ""; return m }(), part: nil) == "A-B- Story",
                "a name that comes out empty is the title")
    }

    @Test func aPatternThatCantBeUsedIsSaidInWords() {
        #expect(NamePattern.problem(in: NamePattern.standardFolders, forFiles: false) == nil)
        #expect(NamePattern.problem(in: NamePattern.standardFile, forFiles: true) == nil)
        #expect(NamePattern.problem(in: "<writer>", forFiles: false)?.hasPrefix("<writer> isn't a tag") == true)
        #expect(NamePattern.problem(in: "<author", forFiles: false) != nil && NamePattern.problem(in: "a > b", forFiles: false) != nil)
        #expect(NamePattern.problem(in: "[<author>", forFiles: false) != nil && NamePattern.problem(in: "[[<author>]]", forFiles: false) != nil)
        #expect(NamePattern.problem(in: "<author>/<title>", forFiles: true)?.contains("Folders") == true)
        #expect(NamePattern.problem(in: "<author>/<part>", forFiles: false)?.contains("File Names") == true)
    }
}
