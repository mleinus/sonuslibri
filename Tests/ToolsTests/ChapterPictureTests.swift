import Foundation
import Testing
import AudiobookCore
import PlatformTools

@Suite struct ChapterPictures {
    let engine = FFmpegAudioEngine()

    init() { if !Platform.isInstalled { Platform.install(audio: FFmpegAudioEngine()) } }

    static func picture(_ colour: String) async throws -> Data {
        let url = MadeAudio.folder.appendingPathComponent("chapter-\(colour)-\(UUID().uuidString).jpg")
        try await MadeAudio.make(["-f", "lavfi", "-i", "color=c=\(colour):s=320x240", "-frames:v", "1", "-update", "1", url.path])
        return try Data(contentsOf: url)
    }

    static func ffprobe(_ arguments: [String]) async throws -> [String] {
        let result = try await ToolRunner.run(try Tools.require("ffprobe", settings: MemorySettings()), ["-v", "error"] + arguments)
        return String(decoding: result.output, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init)
    }

    /// The tracks the audio track names as its chapters (`tref/chap`).
    static func chapterTracks(_ url: URL) throws -> [UInt32] {
        let moov = try #require(try MP4Box.parse(try Data(contentsOf: url)).first { $0.type == "moov" })
        for track in moov.children ?? [] where track.type == "trak" {
            guard let handler = track.child("mdia")?.child("hdlr")?.payload, handler.count >= 12,
                  String(decoding: handler[(handler.startIndex + 8)..<(handler.startIndex + 12)], as: UTF8.self) == "soun",
                  let named = track.child("tref")?.payload, named.count >= 8 else { continue }
            // One box inside: its size, "chap", then the tracks' numbers.
            #expect(String(decoding: named[(named.startIndex + 4)..<(named.startIndex + 8)], as: UTF8.self) == "chap")
            return stride(from: named.startIndex + 8, to: named.endIndex, by: 4).map { at in
                named[at..<(at + 4)].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            }
        }
        return []
    }

    @Test func picturesAppearAsASecondChapterTrack() async throws {
        let red = try await Self.picture("red"), blue = try await Self.picture("blue")
        let cover = try Data(contentsOf: try await MadeAudio.file("cover.jpg"))
        let chapters = [
            WriterChapter(title: "Yksi", start: 0, duration: 1.25, image: red),
            WriterChapter(title: "Kaksi", start: 1.25, duration: 1.5),
            WriterChapter(title: "Kolme", start: 2.75, duration: 1.25, image: blue)
        ]
        let place = try WritingWithFFmpeg.place()
        try await engine.write(AudioWriter(segments: [try await WritingWithFFmpeg.whole("tone-b.wav")], chapters: chapters,
                                           metadata: [BookTag(.atom(TagAtom.coverArt), .jpeg(cover)), BookTag(.atom(TagAtom.songName), .text("Kuvakirja"))],
                                           settings: WritingWithFFmpeg.settings(), passthrough: false, language: "fi"), to: place.book)
        // A picture for every chapter at the chapter's time; one without its own shows the last.
        let streams = try await Self.ffprobe(["-select_streams", "v", "-show_entries", "stream=codec_name,width,height,nb_frames", "-of", "csv=p=0", place.book.path])
        #expect(streams.contains("mjpeg,320,240,3"), "got \(streams)")
        let times = try await Self.ffprobe(["-select_streams", "v:0", "-show_entries", "packet=pts_time", "-of", "csv=p=0", place.book.path])
        // (FFmpeg shows a chapter track's first picture once more, as a still.)
        #expect(Set(times.compactMap { Double($0.trimmingCharacters(in: [","])) }).sorted() == [0, 1.25, 2.75], "got \(times)")
        let frames = try await ToolRunner.run(try MadeAudio.ffmpeg(), ["-v", "error", "-i", place.book.path, "-map", "0:v:0", "-c", "copy", "-f", "image2pipe", "-"])
        #expect(frames.output.suffix(red.count * 2 + blue.count) == red + red + blue, "the pictures' own bytes, in order")
        #expect(try Self.chapterTracks(place.book).count == 2, "the names and the pictures are both the audio's chapters")
        // The rest of the book is as it was without pictures.
        let made = try await engine.probe(place.book)
        #expect(made.chapters.map(\.title) == ["Yksi", "Kaksi", "Kolme"] && made.chapters.map(\.start) == [0, 1.25, 2.75])
        #expect(made.artwork == cover && made.title == "Kuvakirja" && abs(made.duration - 4) < 0.03 && made.tags.language == "fi")
        #expect(WritingWithFFmpeg.left(in: place.folder) == [place.book.lastPathComponent])
    }

    @Test func aBookWithoutPicturesGetsNoTrack() async throws {
        let place = try WritingWithFFmpeg.place()
        try await engine.write(AudioWriter(segments: [try await WritingWithFFmpeg.whole("tone-a.wav")],
                                           chapters: [WriterChapter(title: "Yksi", start: 0, duration: 2)],
                                           settings: WritingWithFFmpeg.settings(), passthrough: false), to: place.book)
        #expect(try await Self.ffprobe(["-select_streams", "v", "-show_entries", "stream=codec_name", "-of", "csv=p=0", place.book.path]).isEmpty)
        #expect(try Self.chapterTracks(place.book).count == 1)
    }

    @Test func audioStaysUntouched() async throws {
        let source = try await EditingMPEG4Files.source()
        let plain = EditingMPEG4Files.target(), pictured = EditingMPEG4Files.target()
        let red = try await Self.picture("red")
        try MP4Editor.finish(source, to: plain, tags: [], language: nil)
        try MP4Editor.finish(source, to: pictured, tags: [], language: nil, pictures: [(start: 0, duration: 1.5, jpeg: red), (start: 1.5, duration: 1.5, jpeg: red)])
        #expect(try await EditingMPEG4Files.samples(pictured) == (try await EditingMPEG4Files.samples(plain)))
        #expect(try Self.chapterTracks(pictured).count == 2)
        // Something that isn't a picture is left out rather than written as one.
        let odd = EditingMPEG4Files.target()
        try MP4Editor.finish(source, to: odd, tags: [], language: nil, pictures: [(start: 0, duration: 3, jpeg: Data("not a picture".utf8))])
        #expect(try Self.chapterTracks(odd).count == 1)
    }
}
