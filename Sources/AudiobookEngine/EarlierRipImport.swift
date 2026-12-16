import Foundation
import Observation
import AudiobookCore
/// An earlier rip's files as the rip checks read them (#18): the disc's samples cut into its
/// tracks by its table of contents, as WAV files like the ones a drive's reading gives.
nonisolated package enum EarlierRipAudio {
    /// Exact copies of CD audio, so AccurateRip and the CUETools database can check them.
    package static func checkable(_ files: [AudioFile]) -> Bool {
        !files.isEmpty && files.allSatisfy { $0.isLossless && $0.sampleRate == 44_100 && $0.channels == 2 }
    }

    /// Writes each track of the disc into `folder` from the rip's files laid end to end, after
    /// `skip` frames (audio before the first track). Files cut at other places than the
    /// tracks (gaps kept with the track before or after, one file for the disc) give the same
    /// tracks, as the table of contents decides where each starts.
    package static func tracks(of files: [URL], toc: DiscTOC, skip: Int, into folder: URL, cancel: CancelFlag) async throws -> [RippedDisc.Track] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let spans = (toc.firstTrack...toc.lastTrack).compactMap { n in toc.frames(ofTrack: n).map { (number: n, frames: $0.count) } }
            .filter { $0.frames > 0 }
        var done: [RippedDisc.Track] = []
        var index = 0
        var writer: WAVWriter?
        var skipBytes = skip * 4
        func open() throws {
            guard index < spans.count else { writer = nil; return }
            let url = folder.appendingPathComponent(String(format: "Track %02d.wav", spans[index].number))
            writer = try WAVWriter(url)
        }
        func close() throws {
            guard let w = writer else { return }
            try w.finish()
            done.append(RippedDisc.Track(number: spans[index].number, source: w.url))
        }
        try open()
        for url in files {
            try await Platform.sound.readCDAudio(url) { data in
                if cancel.isSet { throw WriterError.canceled }
                var bytes = data[...]
                if skipBytes > 0 {
                    let n = min(skipBytes, bytes.count)
                    bytes = bytes.dropFirst(n)
                    skipBytes -= n
                }
                while !bytes.isEmpty, let w = writer {
                    let room = (spans[index].frames - w.frames) * 4
                    let part = bytes.prefix(room)
                    try w.write(part)
                    bytes = bytes.dropFirst(part.count)
                    if w.frames == spans[index].frames {
                        try close()
                        index += 1
                        try open()
                    }
                }
            }
        }
        // Files shorter than the disc: the track they end in is checked as far as it goes.
        if let w = writer, w.frames > 0 { try close() }
        return done
    }
}

/// A 44.1 kHz 16-bit stereo WAV file written as the samples come; its sizes are filled in at
/// the end.
nonisolated private final class WAVWriter {
    let url: URL
    private let handle: FileHandle
    private(set) var frames = 0

    init(_ url: URL) throws {
        self.url = url
        guard FileManager.default.createFile(atPath: url.path, contents: Self.header(dataBytes: 0)) else {
            throw WriterError.cannotRead("“\(url.lastPathComponent)” can't be written.")
        }
        handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
    }

    func write(_ bytes: Data.SubSequence) throws {
        try handle.write(contentsOf: bytes)
        frames += bytes.count / 4
    }

    func finish() throws {
        try handle.seek(toOffset: 0)
        try handle.write(contentsOf: Self.header(dataBytes: frames * 4))
        try handle.close()
    }

    private static func header(dataBytes: Int) -> Data {
        var d = Data()
        func tag(_ s: String) { d.append(contentsOf: Array(s.utf8)) }
        func le32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func le16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        tag("RIFF"); le32(36 + dataBytes); tag("WAVE")
        tag("fmt "); le32(16); le16(1); le16(2); le32(44_100); le32(44_100 * 4); le16(4); le16(16)
        tag("data"); le32(dataBytes)
        return d
    }
}

extension LibraryEngine {
    /// What the book keeps about an earlier rip's disc: its length, and how the rip went by its
    /// log and, for a lossless rip, by the rip checks (AccurateRip, the CUETools database) run on
    /// the files themselves. Their notes go to the status display.
    func checkEarlierRip(_ rip: EarlierRip, toc: DiscTOC, stored: [URL], files: [AudioFile], activity: Activity,
                         label: String) async -> (disc: AddedDisc, notes: [String]) {
        var problems: [RipProblem] = []
        var notes: [String] = []
        var checked = false
        if EarlierRipAudio.checkable(files) {
            activity.step = "Checking \(label)…"
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Earlier rip \(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let skip = rip.leadingFrames, stop = activity.stop
            do {
                let tracks = try await Task.detached {
                    try await EarlierRipAudio.tracks(of: stored, toc: toc, skip: skip, into: folder, cancel: stop)
                }.value
                let disc = RippedDisc(toc: toc, tracks: tracks, corrected: true)
                var checking = RipChecking()
                for checker in Plugins.registry.enabled((any RipChecker).self) {
                    guard let report = await activity.saying(checker, of: label, { await checking.ask(checker, about: disc) }) else { continue }
                    problems += report.problems
                    if let note = report.note { notes.append(note) }
                }
                checked = true
            } catch WriterError.canceled {
                return (AddedDisc(number: rip.discNumber, count: rip.cue?.discCount, length: Self.length(of: toc)), [])
            } catch {
                notes.append("\(label) couldn't be checked: \(error.localizedDescription)")
            }
        }
        problems += rip.log?.problems(includeAccuracy: !checked) ?? []
        let check = checked || rip.log != nil
            ? DiscCheck.from(skipped: [], problems: problems, trackCount: toc.trackCount).withRipLog(rip.log?.summary)
            : nil
        return (AddedDisc(number: rip.discNumber, count: rip.cue?.discCount, length: Self.length(of: toc), check: check), notes)
    }

    package static func length(of toc: DiscTOC) -> Double {
        Double(toc.leadout - (toc.offsets.first ?? 150)) / 75
    }
}

extension DiscCheck {
    func withRipLog(_ line: String?) -> DiscCheck {
        var check = self
        check.ripLog = line
        return check
    }
}
