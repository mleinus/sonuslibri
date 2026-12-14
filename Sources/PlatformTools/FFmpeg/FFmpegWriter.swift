import Foundation
import Synchronization
import AudiobookCore

/// Writes one MPEG-4 audio file with FFmpeg, as `MacAudioWriter` does with AVFoundation.
///
/// Encoding, the sources are decoded by FFmpeg a run of segments at a time, each cut to its
/// stretch and levelled, and fed straight into a second FFmpeg that encodes; joined as they
/// are, one FFmpeg copies the packets. Either way FFmpeg writes sound and chapter marks only,
/// and `MP4Editor` then makes the file the book's: its tags, language and layout.
struct FFmpegWriter {
    let job: AudioWriter

    /// Sample rates AAC has.
    static let aacSampleRates: Set<Int> = [8000, 11_025, 12_000, 16_000, 22_050, 24_000, 32_000, 44_100, 48_000, 64_000, 88_200, 96_000]

    /// How many segments one decoding FFmpeg takes: few enough to open at once, enough that a
    /// book of thousands of files doesn't start thousands of programs.
    static let run = 48

    func write(to url: URL) async throws {
        let ffmpeg = try Tools.require("ffmpeg")
        let files = FileManager.default
        let name = url.lastPathComponent
        // Hidden while it is made, so nothing that watches the folder takes it for a book.
        let partial = url.deletingLastPathComponent().appendingPathComponent(".\(name).partial")
        let notes = files.temporaryDirectory.appendingPathComponent("sonuslibri-writing-\(UUID().uuidString)", isDirectory: true)
        try? files.removeItem(at: url)
        defer {
            try? files.removeItem(at: partial)
            try? files.removeItem(at: notes)
        }
        do {
            try files.createDirectory(at: notes, withIntermediateDirectories: true)
            var marks: URL?
            if !job.chapters.isEmpty {
                let file = notes.appendingPathComponent("chapters.txt")
                try Self.chapterMarks(job.chapters).write(to: file, atomically: true, encoding: .utf8)
                marks = file
            }
            if job.passthrough {
                try await copy(ffmpeg, marks: marks, notes: notes, to: partial)
            } else {
                try await encode(ffmpeg, marks: marks, to: partial)
            }
            if job.cancel?.isSet == true || Task.isCancelled { throw WriterError.canceled }
            let (tags, language) = (job.metadata, job.language)
            // As on the Mac: once any chapter has a picture, every chapter shows one, its own
            // or the last one before it (the first picture until then).
            var pictures: [(start: Double, duration: Double, jpeg: Data)] = []
            if var showing = job.chapters.compactMap(\.image).first {
                for chapter in job.chapters {
                    if let own = chapter.image { showing = own }
                    pictures.append((chapter.start, chapter.duration, showing))
                }
            }
            let shown = pictures
            // Copying a whole book takes a while: on a thread of its own, not one of Swift's.
            try await Self.onOwnThread { try MP4Editor.finish(partial, to: url, tags: tags, language: language, pictures: shown) }
        } catch {
            try? files.removeItem(at: url)
            if error is WriterError { throw error }
            throw WriterError.cannotWrite("“\(name)” couldn't be written: \(error.localizedDescription)")
        }
        job.progress(1)
    }

    // MARK: Encoding

    private func encode(_ ffmpeg: URL, marks: URL?, to partial: URL) async throws {
        let encoders = await Tools.encoders(of: ffmpeg)
        // HE-AAC without its encoder is made as AAC (`MadeSound`).
        let settings = MadeSound.made(job.settings, encoders: encoders)
        let codec: [String]
        if job.lossless {
            codec = ["-c:a", "alac", "-sample_fmt", "s16p"]
        } else if settings.encoder == .heAAC, encoders.contains("libfdk_aac") {
            codec = ["-c:a", "libfdk_aac", "-profile:a", "aac_he", "-b:a", String(settings.dataRate)]
        } else if settings.encoder == .aac, encoders.contains("libfdk_aac") {
            codec = ["-c:a", "libfdk_aac", "-b:a", String(settings.dataRate)]
        } else if settings.encoder == .aac, encoders.contains("aac") {
            codec = ["-c:a", "aac", "-b:a", String(settings.dataRate)]
        } else {
            throw WriterError.cannotWrite("These audio settings (\(settings.summary), \(settings.encoder.title)) aren't supported by the encoder.")
        }
        // Exact 16-bit samples for a lossless copy, float for everything else.
        let samples = job.lossless ? "s16le" : "f32le"
        let pipe = ToolRunner.pipe()
        // Each end is used by one task only.
        let feed = pipe.fileHandleForWriting, fed = pipe.fileHandleForReading
        let arguments = ["-v", "error", "-nostdin", "-y", "-f", samples, "-ar", String(Int(settings.sampleRate)), "-ac", String(settings.channels), "-i", "pipe:0"]
            + Self.marksInput(marks, at: 1) + codec + Self.output(partial)
        let job = job
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await self.runWriter(ffmpeg, arguments, source: fed) }
            group.addTask {
                // With this closed the encoder knows the sound has ended, however it ended.
                defer { try? feed.close() }
                var at = 0
                while at < job.segments.count {
                    let some = Array(job.segments[at..<min(at + Self.run, job.segments.count)])
                    try await self.decode(some, with: ffmpeg, as: samples, into: feed)
                    at += some.count
                }
            }
            // The first thing to go wrong is the error; the other program is then stopped.
            for try await _ in group {}
        }
    }

    /// Decodes a run of segments, one after another, into the encoder.
    private func decode(_ segments: [WriterSegment], with ffmpeg: URL, as samples: String, into feed: FileHandle) async throws {
        var arguments = ["-v", "error", "-nostdin"]
        var graph: [String] = []
        let layout = job.settings.channels == 1 ? "mono" : "stereo"
        for (index, segment) in segments.enumerated() {
            arguments += Self.input(segment)
            var chain = "[\(index):a:0]aresample=\(Int(job.settings.sampleRate)),aformat=sample_fmts=\(job.lossless ? "s16" : "flt"):channel_layouts=\(layout)"
            if segment.gain != 0 { chain += ",volume=\(String(format: "%.4f", segment.gain))dB" }
            graph.append(chain + "[a\(index)]")
        }
        graph.append(segments.indices.map { "[a\($0)]" }.joined() + "concat=n=\(segments.count):v=0:a=1[out]")
        arguments += ["-filter_complex", graph.joined(separator: ";"), "-map", "[out]", "-f", samples, "-"]
        let said = Mutex<[String]>([])
        let result = try await ToolRunner.run(ffmpeg, arguments, output: feed, cancel: job.cancel) { line in said.withLock { $0.append(line) } }
        let lines = said.withLock { $0 }
        guard result.status != 0 || !lines.isEmpty else { return }
        // Something in this run went wrong: which file, and does what was read of it count?
        try await refuseDamaged(segments, with: ffmpeg, copying: false)
        if result.status != 0 { throw WriterError.cannotRead("The audio couldn't be read: \(lines.last ?? "FFmpeg stopped with status \(result.status).")") }
    }

    // MARK: Joining as they are

    private func copy(_ ffmpeg: URL, marks: URL?, notes: URL, to partial: URL) async throws {
        var list = "ffconcat version 1.0\n"
        // The list is lines of text, and a file's name may hold anything, a line break included:
        // each file is listed by a plain name that points to it, never by its own.
        var links: [URL: String] = [:]
        for (index, segment) in job.segments.enumerated() {
            let source = segment.url.standardizedFileURL
            if links[source] == nil {
                let kind = source.pathExtension.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } ? source.pathExtension : ""
                let link = notes.appendingPathComponent("file-\(links.count + 1)" + (kind.isEmpty ? "" : ".\(kind)"))
                try FileManager.default.createSymbolicLink(at: link, withDestinationURL: source)
                links[source] = link.path
            }
            list += "file '\(links[source] ?? "")'\n"
            // Starting a file at its nought leaves out the encoder's run-in before it, which
            // belongs only at the very start of a track.
            if index > 0 || segment.start > 0 { list += "inpoint \(Self.seconds(segment.start))\n" }
            list += "outpoint \(Self.seconds(segment.start + segment.duration))\n"
        }
        let file = notes.appendingPathComponent("files.txt")
        try list.write(to: file, atomically: true, encoding: .utf8)
        var arguments = ["-v", "error", "-nostdin", "-y"] + Tools.localOnly + ["-f", "concat", "-safe", "0", "-i", file.path]
        // Each packet is placed right after the one before, so nothing overlaps at the joins.
        arguments += Self.marksInput(marks, at: 1) + ["-c", "copy", "-bsf:a", "setts=ts='if(N,PREV_OUTPTS+PREV_OUTDURATION,PTS)'"] + Self.output(partial)
        do {
            try await runWriter(ffmpeg, arguments, source: nil)
        } catch let WriterError.cannotWrite(message) {
            try await refuseDamaged(job.segments, with: ffmpeg, copying: true)
            throw WriterError.cannotWrite(message)
        }
    }

    // MARK: Shared

    /// Runs the FFmpeg that writes the file, reporting how far it is. Whatever it says of an
    /// error is one: a source it couldn't read to its end is looked for, then the writing fails.
    private func runWriter(_ ffmpeg: URL, _ arguments: [String], source: FileHandle?) async throws {
        let total = max(job.totalDuration, 0.001)
        var text = ""
        var last = 0.0
        let said = Mutex<[String]>([])
        let result = try await ToolRunner.stream(ffmpeg, arguments, source: source, cancel: job.cancel,
                                                 onErrorLine: { line in said.withLock { $0.append(line) } }) { piece in
            text += String(decoding: piece, as: UTF8.self)
            while let end = text.firstIndex(of: "\n") {
                let line = text[..<end]
                text = String(text[text.index(after: end)...])
                // FFmpeg's two names for the same number, the time written in microseconds.
                guard line.hasPrefix("out_time_us=") || line.hasPrefix("out_time_ms="), let micro = Double(line.split(separator: "=").last ?? "") else { continue }
                // The last hundredth is the finishing of the file.
                let now = min(0.99, micro / 1_000_000 / total)
                if now > last { last = now; job.progress(now) }
            }
        }
        let lines = said.withLock { $0 }
        if result.status != 0 || (source == nil && !lines.isEmpty) {
            throw WriterError.cannotWrite("The audiobook couldn't be written: \(lines.last ?? "FFmpeg stopped with status \(result.status).")")
        }
    }

    /// Looks at each segment by itself and throws for the first that FFmpeg can't read to
    /// (nearly) its end: the Mac's rule, a read that fails counts only when it got 98% of the way.
    private func refuseDamaged(_ segments: [WriterSegment], with ffmpeg: URL, copying: Bool) async throws {
        for segment in segments {
            let arguments = ["-v", "error", "-nostdin"] + Self.input(segment) + ["-map", "0:a:0"] + (copying ? ["-c", "copy"] : [])
                + ["-progress", "pipe:1", "-f", "null", "-"]
            let result = try await ToolRunner.run(ffmpeg, arguments, cancel: job.cancel)
            guard result.status != 0 || !result.errorTail.isEmpty else { continue }
            var reached = 0.0
            for line in String(decoding: result.output, as: UTF8.self).split(separator: "\n") where line.hasPrefix("out_time_us=") || line.hasPrefix("out_time_ms=") {
                reached = max(reached, (Double(line.split(separator: "=").last ?? "") ?? 0) / 1_000_000)
            }
            if segment.duration > 0, reached >= segment.duration * 0.98 { continue }
            let why = result.errorTail.split(separator: "\n").last.map { " (\($0))" } ?? ""
            throw WriterError.cannotRead("The file \"\(segment.url.lastPathComponent)\" appears to be damaged and can't be read\(why).")
        }
    }

    /// A segment as an FFmpeg input: its stretch of the file, to the sample.
    private static func input(_ segment: WriterSegment) -> [String] {
        (segment.start > 0 ? ["-ss", seconds(segment.start)] : []) + ["-t", seconds(segment.duration)] + Tools.localOnly + ["-i", segment.url.path]
    }

    /// The chapter marks as the input after the sound, or nothing when there are none.
    private static func marksInput(_ marks: URL?, at index: Int) -> [String] {
        guard let marks else { return ["-map", "0:a:0", "-map_metadata", "-1", "-map_chapters", "-1"] }
        // Only the file's own tags are dropped (the editor writes the book's): dropping them all
        // would take the chapters' names too.
        return ["-f", "ffmetadata", "-i", marks.path, "-map", "0:a:0", "-map_metadata:g", "-1", "-map_chapters", String(index)]
    }

    private static func output(_ partial: URL) -> [String] {
        ["-progress", "pipe:1", "-stats_period", "0.1", "-f", "mp4", partial.path]
    }

    private static func seconds(_ value: Double) -> String { String(format: "%.6f", max(0, value)) }

    /// The chapters as FFmpeg reads them, in thousandths of a second as the Mac writes them.
    static func chapterMarks(_ chapters: [WriterChapter]) -> String {
        var text = ";FFMETADATA1\n"
        for chapter in chapters {
            var title = chapter.title
            // A chapter's name is stored with its length in two bytes.
            while title.utf8.count > 65_000 { title.removeLast() }
            var escaped = ""
            for character in title {
                if "=;#\\\n".contains(character) { escaped.append("\\") }
                escaped.append(character)
            }
            let start = Int((chapter.start * 1000).rounded()), end = Int(((chapter.start + chapter.duration) * 1000).rounded())
            text += "[CHAPTER]\nTIMEBASE=1/1000\nSTART=\(start)\nEND=\(max(end, start))\ntitle=\(escaped)\n"
        }
        return text
    }

    private static func onOwnThread<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            Thread.detachNewThread { continuation.resume(with: Result { try work() }) }
        }
    }
}
