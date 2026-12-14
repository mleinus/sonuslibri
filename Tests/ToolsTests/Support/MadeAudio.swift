import Foundation
import AudiobookCore
import PlatformTools

/// Small audio files made with FFmpeg once per test run, to read back and build books from.
enum MadeAudio {
    static let folder: URL = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("made-audio-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static func ffmpeg() throws -> URL { try Tools.require("ffmpeg", settings: MemorySettings()) }

    /// Runs FFmpeg and fails with its own words when it does.
    static func make(_ arguments: [String]) async throws {
        let result = try await ToolRunner.run(try ffmpeg(), ["-hide_banner", "-loglevel", "error", "-y"] + arguments)
        if result.status != 0 { throw ToolFailure.failed(tool: "ffmpeg", status: result.status, message: result.errorTail) }
    }

    static func sine(_ hz: Int, seconds: Double, rate: Int = 44_100) -> [String] {
        ["-f", "lavfi", "-i", "sine=frequency=\(hz):duration=\(seconds):sample_rate=\(rate)"]
    }

    private static let made = Made()

    /// The file of this name, made the first time it is asked for.
    static func file(_ name: String) async throws -> URL {
        try await made.file(name)
    }

    private actor Made {
        var tasks: [String: Task<URL, any Error>] = [:]

        func file(_ name: String) async throws -> URL {
            if let task = tasks[name] { return try await task.value }
            let task = Task { try await MadeAudio.build(name) }
            tasks[name] = task
            return try await task.value
        }
    }

    private static func build(_ name: String) async throws -> URL {
        let url = folder.appendingPathComponent(name)
        switch name {
        case "tagged.mp3":
            try await make(sine(440, seconds: 3) + ["-ac", "2", "-c:a", "libmp3lame", "-b:a", "96k", "-id3v2_version", "3",
                "-metadata", "title=Ensimmäinen luku", "-metadata", "album=Tähtien äänet", "-metadata", "artist=Kirjailija Ääkkönen",
                "-metadata", "album_artist=Lukija Öhman", "-metadata", "composer=Säveltäjä", "-metadata", "genre=Audiobook; Fantasy",
                "-metadata", "date=2019", "-metadata", "copyright=© 2019 Kustantaja", "-metadata", "language=fin",
                "-metadata", "SERIES=Tähtisarja", "-metadata", "SERIES-PART=2/5", url.path])
        case "cover.jpg":
            try await make(["-f", "lavfi", "-i", "color=c=0x336699:s=600x600", "-frames:v", "1", "-update", "1", url.path])
        case "book.m4b":
            let cover = try await file("cover.jpg")
            let meta = folder.appendingPathComponent("book-chapters.txt")
            try """
                ;FFMETADATA1
                [CHAPTER]
                TIMEBASE=1/1000
                START=0
                END=4000
                title=Ensimmäinen luku
                [CHAPTER]
                TIMEBASE=1/1000
                START=4000
                END=9500
                title=Toinen luku
                [CHAPTER]
                TIMEBASE=1/1000
                START=9500
                END=12000
                title=
                """.write(to: meta, atomically: true, encoding: .utf8)
            try await make(sine(330, seconds: 12) + ["-i", meta.path, "-i", cover.path, "-map", "0:a", "-map", "2:v", "-map_chapters", "1",
                "-ac", "1", "-ar", "22050", "-c:a", "aac", "-b:a", "48k", "-c:v", "mjpeg", "-disposition:v:0", "attached_pic",
                "-metadata", "title=Tähtien äänet", "-metadata", "album=Tähtien äänet", "-metadata", "artist=Kirjailija Ääkkönen",
                "-metadata", "album_artist=Lukija Öhman", "-metadata", "composer=Lukija Öhman", "-metadata", "genre=Fantasy",
                "-metadata", "date=2021-03-04", "-metadata", "copyright=© 2021 Kustantaja", "-metadata", "description=Lyhyt kuvaus",
                "-metadata", "synopsis=Pitkä kuvaus, jossa on = ja ; merkkejä", "-metadata", "grouping=Tähtisarja, Book 3",
                "-metadata:s:a:0", "language=fin", "-f", "mp4", url.path])
        case "lossless.m4a":
            try await make(sine(500, seconds: 2) + ["-ac", "2", "-c:a", "alac", url.path])
        case "lossless.flac":
            try await make(sine(500, seconds: 2) + ["-ac", "2", "-c:a", "flac", url.path])
        case "plain.wav":
            try await make(sine(500, seconds: 2.5) + ["-ac", "2", "-c:a", "pcm_s16le", url.path])
        case "cut-short.m4a":
            // An MPEG-4 file whose index (at its end) never arrived.
            let whole = try await file("lossless.m4a")
            let data = try Data(contentsOf: whole)
            try data.prefix(data.count / 2).write(to: url)
        case "tone-a.wav", "tone-b.wav", "tone-c.wav":
            // Mono tones of 2, 4 and 1.5 seconds, each at its own pitch.
            let (hz, seconds) = ["tone-a.wav": (300, 2.0), "tone-b.wav": (600, 4.0), "tone-c.wav": (900, 1.5)][name]!
            try await make(sine(hz, seconds: seconds) + ["-ac", "1", "-c:a", "pcm_s16le", url.path])
        case "a.m4a", "b.m4a", "c.m4a":
            // Five seconds of AAC each, alike in format, to join without encoding again.
            let hz = ["a.m4a": 300, "b.m4a": 600, "c.m4a": 900][name]!
            try await make(sine(hz, seconds: 5) + ["-ac", "1", "-c:a", "aac", "-b:a", "64k", url.path])
        case "ten-minutes.flac":
            try await make(["-f", "lavfi", "-i", "anullsrc=r=22050:cl=mono", "-t", "600", "-c:a", "flac", url.path])
        case "hour.flac":
            // Sixty-one minutes and forty seconds of silence, small on disk.
            try await make(["-f", "lavfi", "-i", "anullsrc=r=22050:cl=mono", "-t", "3700", "-c:a", "flac", url.path])
        case "notes.txt":
            try Data("These are not the sounds you are looking for.\n".utf8).write(to: url)
        default:
            throw ToolFailure.missing(name)
        }
        return url
    }
}
