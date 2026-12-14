import Foundation
import AudiobookCore

/// Reading audio files with `ffprobe`: format, tags, cover, chapter marks. It fills the same
/// fields from the same tags as the Mac's probe (`MacAudioProbe`), so a file added on either
/// system becomes the same book.
package enum FFmpegProbe {
    private struct Report: Decodable {
        struct Format: Decodable {
            var duration: String?
            var bit_rate: String?
            var tags: [String: String]?
        }
        struct Stream: Decodable {
            struct Disposition: Decodable { var attached_pic: Int?; var timed_thumbnails: Int? }
            var index: Int
            var codec_type: String?
            var codec_name: String?
            var profile: String?
            var channels: Int?
            var sample_rate: String?
            var bit_rate: String?
            var disposition: Disposition?
            var tags: [String: String]?
        }
        struct Chapter: Decodable {
            var start_time: String?
            var end_time: String?
            var tags: [String: String]?
        }
        var format: Format?
        var streams: [Stream]?
        var chapters: [Chapter]?
    }

    package static func probe(_ url: URL) async throws -> ProbedAudio {
        let name = url.lastPathComponent
        let result = try await ToolRunner.run(try Tools.require("ffprobe"),
            ["-v", "error", "-print_format", "json", "-show_format", "-show_streams", "-show_chapters"] + Tools.localOnly + [url.path])
        guard result.status == 0, let report = try? JSONDecoder().decode(Report.self, from: result.output), let format = report.format else {
            throw WriterError.cannotRead(unreadable(name, result))
        }
        let streams = report.streams ?? []
        guard let audio = streams.first(where: { $0.codec_type == "audio" }) else { throw AudioProbeError.noAudio(name) }
        let length = format.duration.flatMap(Double.init) ?? 0

        // Tag names differ in case between containers ("TITLE" in FLAC, "title" in MPEG-4).
        var all: [String: String] = [:]
        for (key, value) in format.tags ?? [:] {
            let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { all[key.lowercased()] = text }
        }
        func text(_ keys: String...) -> String? { keys.lazy.compactMap { all[$0] }.first }

        var tags = BookTags()
        tags.album = text("album")
        tags.artist = text("artist")
        tags.albumArtist = text("album_artist")
        tags.composer = text("composer")
        // The long description first ("ldes", which FFmpeg calls synopsis); "©des" is the
        // short one as the Mac app writes it.
        tags.description = text("synopsis", "description", "\u{00A9}des")
        tags.copyright = text("copyright")
        // Series: movement name and number, free-form SERIES / SERIES-PART, then a grouping
        // like "Series, Book 3".
        let movement = text("movement_name", "\u{00A9}mvn", "mvnm")
        let movementNumber = text("movement_number", "\u{00A9}mvi", "mvin")
        let movementCount = text("movement_count", "\u{00A9}mvc")
        if let series = movement ?? all["series"] {
            tags.series = series
            let number = BookTags.splitNumber(movementNumber ?? all["series-part"] ?? "")
            tags.seriesPart = number.part
            tags.seriesTotal = movementCount ?? all["series-total"] ?? number.total
        } else if let group = text("grouping") {
            let parsed = BookTags.parseSeries(group)
            if parsed.part != nil { tags.series = parsed.name; tags.seriesPart = parsed.part; tags.seriesTotal = parsed.total }
        }
        if let genre = text("genre") { tags.genres = BookTags.usefulGenres(genre) }
        if let year = BookLookup.year(in: text("date", "year", "tyer", "tdrc", "creation_time")) { tags.year = year }
        let trackLanguage = audio.tags?.first { $0.key.lowercased() == "language" }?.value
        tags.language = BookLanguage.code(from: all["language"]) ?? BookLanguage.code(from: trackLanguage == "und" ? nil : trackLanguage)

        var marks: [SourceChapter] = []
        for (i, chapter) in (report.chapters ?? []).enumerated() {
            guard let start = chapter.start_time.flatMap(Double.init), start.isFinite, start < length else { continue }
            let end = chapter.end_time.flatMap(Double.init).map { min($0, length) } ?? length
            let title = chapter.tags?.first { $0.key.lowercased() == "title" }?.value.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let from = max(0, start)
            marks.append(SourceChapter(title: title.isEmpty ? "Chapter \(i + 1)" : title, start: from, duration: (end > from ? end : length) - from))
        }

        var artwork: Data?
        // The cover, not a track of chapter pictures (whose first picture FFmpeg also shows as one).
        if let picture = streams.first(where: { $0.disposition?.attached_pic == 1 && $0.disposition?.timed_thumbnails != 1 }) {
            let copied = try await ToolRunner.run(try Tools.require("ffmpeg"),
                ["-v", "error"] + Tools.localOnly + ["-i", url.path, "-map", "0:\(picture.index)", "-c", "copy", "-f", "image2pipe", "-"])
            if copied.status == 0, !copied.output.isEmpty { artwork = copied.output }
        }

        return ProbedAudio(title: all["title"], duration: length, formatID: formatID(audio.codec_name ?? "", profile: audio.profile ?? ""),
                           formatDescriptionCount: 1,
                           bitRate: (audio.bit_rate ?? format.bit_rate).flatMap(Double.init) ?? 0,
                           channels: audio.channels ?? 0, sampleRate: audio.sample_rate.flatMap(Double.init) ?? 0,
                           artwork: artwork, tags: tags, chapters: marks.filter { $0.duration > PartPlanner.slack })
    }

    package static func duration(of url: URL) async throws -> Double {
        let result = try await ToolRunner.run(try Tools.require("ffprobe"),
            ["-v", "error", "-show_entries", "format=duration", "-of", "default=noprint_wrappers=1:nokey=1"] + Tools.localOnly + [url.path])
        let text = String(decoding: result.output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard result.status == 0, let seconds = Double(text), seconds.isFinite else {
            throw WriterError.cannotRead(unreadable(url.lastPathComponent, result))
        }
        return seconds
    }

    /// File name endings FFmpeg reads as audio, beyond Core's own list.
    private static let extensions: Set<String> = [
        "mp3", "m4a", "m4b", "mp4", "aac", "wav", "aif", "aiff", "aifc", "caf", "flac", "ogg", "oga", "opus", "wma", "wv",
        "ape", "mka", "mpc", "ac3", "eac3", "dts", "amr", "au", "mp2", "tta", "dsf", "dff", "webm", "3gp", "spx"
    ]

    package static func readsAudio(extension ext: String) -> Bool { extensions.contains(ext.lowercased()) }

    private static func unreadable(_ name: String, _ result: ToolResult) -> String {
        let why = result.errorTail.split(separator: "\n").last.map(String.init) ?? ""
        return "“\(name)” can't be read" + (why.isEmpty ? "." : ": \(why)")
    }

    /// FFmpeg's codec name as the four-character format id the rest of the program uses.
    static func formatID(_ codec: String, profile: String) -> UInt32 {
        switch codec {
        case "aac":
            if profile.contains("HE-AACv2") { return AudioFormat.heAACv2 }
            if profile.contains("HE-AAC") { return AudioFormat.heAAC }
            return AudioFormat.aac
        case "mp3": return AudioFormat.mp3
        case "alac": return AudioFormat.appleLossless
        case "flac": return AudioFormat.flac
        case "opus": return AudioFormat.opus
        default:
            if codec.hasPrefix("pcm_") { return AudioFormat.linearPCM }
            // Anything else keeps its own name as its id ("vorb", "wmav"), so two files of
            // the same kind still compare equal.
            return Array(codec.utf8.prefix(4)).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        }
    }
}
