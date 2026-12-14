import Foundation
import Testing
import AudiobookCore
import PlatformTools

/// Core's tag, apart from the testing library's type of the same name.
typealias BookTag = AudiobookCore.Tag

@Suite struct EditingMPEG4Files {
    /// A short AAC file as FFmpeg writes it (its index after the sound), with two tags of
    /// FFmpeg's own and two chapters.
    static func source() async throws -> URL {
        let meta = MadeAudio.folder.appendingPathComponent("mp4-\(UUID().uuidString).txt")
        try ";FFMETADATA1\n[CHAPTER]\nTIMEBASE=1/1000\nSTART=0\nEND=1500\ntitle=One\n[CHAPTER]\nTIMEBASE=1/1000\nSTART=1500\nEND=3000\ntitle=Two\n"
            .write(to: meta, atomically: true, encoding: .utf8)
        let url = MadeAudio.folder.appendingPathComponent("mp4-\(UUID().uuidString).m4a")
        try await MadeAudio.make(MadeAudio.sine(440, seconds: 3) + ["-i", meta.path, "-map", "0:a", "-map_chapters", "1", "-c:a", "aac", "-b:a", "64k",
                                 "-metadata", "title=FFmpeg's title", "-metadata", "comment=FFmpeg's comment", "-f", "mp4", url.path])
        return url
    }

    static func target() -> URL { MadeAudio.folder.appendingPathComponent("mp4-out-\(UUID().uuidString).m4b") }

    static func samples(_ url: URL) async throws -> Data {
        var all = Data()
        try await FFmpegSound().readCDAudio(url) { all.append($0) }
        return all
    }

    /// The top-level boxes of a file: their names and where each starts.
    static func boxes(_ url: URL) throws -> [(type: String, offset: Int, size: Int)] {
        let data = try Data(contentsOf: url)
        var found: [(String, Int, Int)] = []
        var at = 0
        while at + 8 <= data.count {
            var size = Int(UInt32(bigEndian: data.subdata(in: at..<(at + 4)).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }))
            if size == 1 { size = Int(UInt64(bigEndian: data.subdata(in: (at + 8)..<(at + 16)).withUnsafeBytes { $0.loadUnaligned(as: UInt64.self) })) }
            if size < 8 { break }
            found.append((String(decoding: data[(at + 4)..<(at + 8)], as: UTF8.self), at, size))
            at += size
        }
        return found
    }

    @Test func everyKindOfTagValueIsWrittenAndReadBack() async throws {
        let cover = try Data(contentsOf: try await MadeAudio.file("cover.jpg"))
        let tags: [BookTag] = [
            BookTag(.atom(TagAtom.songName), .text("Tähtien äänet")),
            BookTag(.atom(TagAtom.albumArtist), .text("Lukija Öhman")),
            BookTag(.atom(TagAtom.coverArt), .jpeg(cover)),
            BookTag(.atom(TagAtom.mediaKind), .int8(2)),
            BookTag(.atom("tmpo"), .int16(120)),
            BookTag(.atom(TagAtom.trackNumber), .bytes(Data([0, 0, 0, 2, 0, 9, 0, 0]))),
            BookTag(.atom(TagAtom.discNumber), .bytes(Data([0, 0, 0, 1, 0, 3]))),
            BookTag(.atom(TagAtom.movementName), .text("Tähtisarja")),
            BookTag(.freeform("SERIES"), .text("Tähtisarja")),
            BookTag(.freeform("SERIES-PART"), .text("2"))
        ]
        let out = Self.target()
        try MP4Editor.finish(try await Self.source(), to: out, tags: tags, language: "fi")
        let read = try MP4Editor.tags(in: out)
        #expect(read.count == tags.count)
        for (written, back) in zip(tags, read) {
            #expect(back.value == written.value, "\(written.key)")
            switch (written.key, back.key) {
            case (.atom(let a), .atom(let b)): #expect(a.replacingOccurrences(of: "@", with: "\u{00A9}") == b)
            case (.freeform(let a), .freeform(let b)): #expect(a == b)
            default: Issue.record("\(written.key) came back as \(back.key)")
            }
        }
        // FFmpeg's own reader sees them as any player would.
        let probed = try await FFmpegProbe.probe(out)
        #expect(probed.title == "Tähtien äänet" && probed.tags.albumArtist == "Lukija Öhman" && probed.artwork == cover)
        #expect(probed.tags.series == "Tähtisarja" && probed.chapters.map(\.title) == ["One", "Two"])
    }

    @Test func awkwardTextSurvives() async throws {
        let texts = ["Tähtien äänet", "He said \"no\" — 'twice'", "a=b; c#d \\ e", "First line\nSecond line\n\tindented", "日本語 🎧", ""]
        let tags = texts.enumerated().map { BookTag(.freeform("TEXT\($0.offset)"), .text($0.element)) }
            + [BookTag(.atom(TagAtom.longDescription), .text(String(repeating: "Pitkä kuvaus. ", count: 2000)))]
        let out = Self.target()
        try MP4Editor.finish(try await Self.source(), to: out, tags: tags, language: nil)
        #expect(try MP4Editor.tags(in: out).map(\.value) == tags.map(\.value))
    }

    @Test func theAudioIsUntouchedAndTheIndexComesFirst() async throws {
        let source = try await Self.source(), out = Self.target()
        try MP4Editor.finish(source, to: out, tags: [BookTag(.atom(TagAtom.songName), .text("A"))], language: "en")
        #expect(try await Self.samples(out) == (try await Self.samples(source)))
        let before = try Self.boxes(source), after = try Self.boxes(out)
        #expect(before.map(\.type).last == "moov", "FFmpeg writes the index last")
        #expect(after.map(\.type).prefix(2) == ["ftyp", "moov"], "the finished file has it first, as the Mac's files do")
        let old = try #require(before.first { $0.type == "mdat" }), new = try #require(after.first { $0.type == "mdat" })
        let a = try Data(contentsOf: source), b = try Data(contentsOf: out)
        #expect(a[old.offset..<(old.offset + old.size)] == b[new.offset..<(new.offset + new.size)])
    }

    @Test func languageIsSetOnAudioAndChapterTracks() async throws {
        let out = Self.target()
        try MP4Editor.finish(try await Self.source(), to: out, tags: [], language: "fi")
        let result = try await ToolRunner.run(try Tools.require("ffprobe", settings: MemorySettings()),
            ["-v", "error", "-show_entries", "stream=codec_type:stream_tags=language", "-of", "csv=p=0", out.path])
        let lines = String(decoding: result.output, as: UTF8.self).split(separator: "\n").map(String.init)
        #expect(lines.count == 2 && lines.allSatisfy { $0.hasSuffix(",fin") }, "got \(lines)")
        #expect(try Data(contentsOf: out).range(of: Data("elng".utf8)) != nil, "the full language tag is there too")
    }

    @Test func theBrandIsTheMacs() async throws {
        let out = Self.target()
        try MP4Editor.finish(try await Self.source(), to: out, tags: [], language: nil)
        let head = try Data(contentsOf: out).prefix(28)
        #expect(String(decoding: head[4..<12], as: UTF8.self) == "ftypM4A ")
        #expect(String(decoding: head[16..<28], as: UTF8.self) == "M4A isommp42")
    }

    @Test func aBookWithNoLanguageSaysSoOnEveryTrack() async throws {
        // FFmpeg marks the chapters' track with an old code that reads as English.
        let out = Self.target()
        try MP4Editor.finish(try await Self.source(), to: out, tags: [], language: nil)
        let result = try await ToolRunner.run(try Tools.require("ffprobe", settings: MemorySettings()),
            ["-v", "error", "-show_entries", "stream=codec_type:stream_tags=language", "-of", "csv=p=0", out.path])
        let lines = String(decoding: result.output, as: UTF8.self).split(separator: "\n").map(String.init)
        #expect(lines.count == 2 && lines.allSatisfy { $0.hasSuffix(",und") }, "got \(lines)")
        #expect(try Data(contentsOf: out).range(of: Data("elng".utf8)) == nil)
    }

    @Test func theFileSaysWhenItWasMade() async throws {
        let out = Self.target()
        try MP4Editor.finish(try await Self.source(), to: out, tags: [], language: nil, made: Date(timeIntervalSince1970: 1_800_000_000))
        let result = try await ToolRunner.run(try Tools.require("ffprobe", settings: MemorySettings()),
            ["-v", "error", "-show_entries", "format_tags=creation_time:stream_tags=creation_time", "-of", "csv=p=0", out.path])
        let lines = String(decoding: result.output, as: UTF8.self).split(separator: "\n").map(String.init)
        #expect(lines.count == 3 && lines.allSatisfy { $0.hasSuffix("2027-01-15T08:00:00.000000Z") }, "got \(lines)")
    }

    @Test func tagsFFmpegWroteAreReplacedNotKept() async throws {
        let out = Self.target()
        try MP4Editor.finish(try await Self.source(), to: out, tags: [BookTag(.atom(TagAtom.album), .text("Only This"))], language: nil)
        let read = try MP4Editor.tags(in: out)
        #expect(read == [BookTag(.atom("\u{00A9}alb"), .text("Only This"))])
        let probed = try await FFmpegProbe.probe(out)
        #expect(probed.title == nil && probed.tags.album == "Only This")
    }

    @Test func aFileThatIsNotAsFFmpegLeavesItIsRefused() async throws {
        let source = try await Self.source()
        let first = MadeAudio.folder.appendingPathComponent("mp4-fast-\(UUID().uuidString).m4a")
        try await MadeAudio.make(["-i", source.path, "-c", "copy", "-movflags", "+faststart", first.path])
        #expect(throws: WriterError.self) { try MP4Editor.finish(first, to: Self.target(), tags: [], language: nil) }
        let notes = try await MadeAudio.file("notes.txt")
        #expect(throws: WriterError.self) { try MP4Editor.finish(notes, to: Self.target(), tags: [], language: nil) }
        let out = Self.target()
        #expect(throws: WriterError.self) { try MP4Editor.finish(URL(fileURLWithPath: "/nowhere/a.m4a"), to: out, tags: [], language: nil) }
        #expect(!FileManager.default.fileExists(atPath: out.path), "nothing is left where the file would have been")
    }

    @Test func soundPastFourGigabytesKeepsItsLongSizeAndItsPlaces() throws {
        // A hand-made file: sound in a box with a 64-bit size, and an index that says where a
        // piece of it starts.
        func box(_ type: String, _ payload: Data) -> Data {
            var out = Data()
            withUnsafeBytes(of: UInt32(payload.count + 8).bigEndian) { out.append(contentsOf: $0) }
            out.append(Data(type.utf8)); out.append(payload)
            return out
        }
        func be32(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(v).bigEndian) { Data($0) } }
        let ftyp = box("ftyp", Data("isom".utf8) + be32(512) + Data("isom".utf8))
        var mdat = be32(1) + Data("mdat".utf8)
        withUnsafeBytes(of: UInt64(16 + 8).bigEndian) { mdat.append(contentsOf: $0) }
        mdat.append(Data("SOUNDS!!".utf8))
        let place = ftyp.count + 16
        let hdlr = box("hdlr", be32(0) + be32(0) + Data("soun".utf8) + Data(count: 13))
        let mdhd = box("mdhd", be32(0) + be32(0) + be32(0) + be32(44_100) + be32(0) + Data([0x55, 0xC4, 0, 0]))
        let stco = box("stco", be32(0) + be32(1) + be32(place))
        let moov = box("moov", box("trak", box("mdia", mdhd + hdlr + box("minf", box("stbl", stco)))))
        let source = MadeAudio.folder.appendingPathComponent("mp4-long-\(UUID().uuidString).m4a")
        try (ftyp + mdat + moov).write(to: source)
        let out = Self.target()
        try MP4Editor.finish(source, to: out, tags: [BookTag(.atom(TagAtom.songName), .text("Long"))], language: "fi")
        let made = try Data(contentsOf: out)
        let boxes = try Self.boxes(out)
        let sound = try #require(boxes.first { $0.type == "mdat" })
        #expect(sound.size == 24 && made[sound.offset..<(sound.offset + 4)] == be32(1), "the 64-bit size is kept")
        let at = try #require(made.range(of: Data("stco".utf8))).upperBound + 8
        let said = Int(UInt32(bigEndian: made.subdata(in: at..<(at + 4)).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }))
        #expect(said == sound.offset + 16 && made[said..<(said + 8)] == Data("SOUNDS!!".utf8), "the index points at the sound's new place")
    }
}
