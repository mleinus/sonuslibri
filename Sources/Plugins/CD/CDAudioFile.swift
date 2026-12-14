import Foundation
import AudiobookCore

/// A track as read from a CD: an AIFF, AIFF-C or WAV file of 44.1 kHz 16-bit stereo samples.
/// Read here without the platform's audio engine, so the exact samples come out and it works
/// everywhere Core does. A stereo frame is one `UInt32`: left then right, each little-endian
/// (the CD's own order, and the order AccurateRip's checksums use).
package struct CDAudioFile: Sendable {
    package let url: URL
    /// Where the samples start in the file, and how many stereo frames there are.
    package let dataStart: UInt64
    package let frameCount: Int
    /// AIFF stores samples big-endian unless it says 'sowt'; WAV is little-endian.
    package let bigEndian: Bool

    package enum ReadError: LocalizedError {
        case notCDAudio(String)
        package var errorDescription: String? {
            switch self { case .notCDAudio(let name): return "“\(name)” isn't 44.1 kHz 16-bit stereo audio as read from a CD." }
        }
    }

    package init(_ url: URL) throws {
        self.url = url
        guard let handle = FileHandle(forReadingAtPath: url.path) else { throw ReadError.notCDAudio(url.lastPathComponent) }
        defer { try? handle.close() }
        let head = (try? handle.read(upToCount: 1 << 16)) ?? Data()
        let bytes = [UInt8](head)
        func tag(_ at: Int) -> String { at + 4 <= bytes.count ? String(decoding: bytes[at..<at + 4], as: UTF8.self) : "" }
        func be32(_ at: Int) -> Int { bytes.bigEndian(at: at, count: 4) }
        func le32(_ at: Int) -> Int { bytes.littleEndian(at: at, count: 4) }
        func le16(_ at: Int) -> Int { bytes.littleEndian(at: at, count: 2) }
        func be16(_ at: Int) -> Int { bytes.bigEndian(at: at, count: 2) }

        var start: Int?, frames: Int?, big = true, isCDAudio = false
        if tag(0) == "FORM", tag(8) == "AIFF" || tag(8) == "AIFC" {
            var p = 12
            while p + 8 <= bytes.count {
                let id = tag(p), size = be32(p + 4)
                if id == "COMM", p + 26 <= bytes.count {
                    let channels = be16(p + 8), bits = be16(p + 14)
                    frames = be32(p + 10)
                    // The 80-bit sample rate: 44100 is 0x400E AC44 0000…
                    isCDAudio = channels == 2 && bits == 16 && be16(p + 16) == 0x400E && be16(p + 18) == 0xAC44
                    if tag(8) == "AIFC", p + 30 <= bytes.count { big = tag(p + 26) != "sowt" }
                }
                if id == "SSND", p + 16 <= bytes.count { start = p + 16 + be32(p + 8); break }
                p += 8 + size + (size & 1)
            }
        } else if tag(0) == "RIFF", tag(8) == "WAVE" {
            big = false
            var p = 12
            while p + 8 <= bytes.count {
                let id = tag(p), size = le32(p + 4)
                if id == "fmt ", p + 24 <= bytes.count {
                    isCDAudio = le16(p + 8) == 1 && le16(p + 10) == 2 && le32(p + 12) == 44_100 && le16(p + 22) == 16
                }
                if id == "data" { start = p + 8; frames = size / 4; break }
                p += 8 + size + (size & 1)
            }
        }
        guard isCDAudio, let start, let frames else { throw ReadError.notCDAudio(url.lastPathComponent) }
        dataStart = UInt64(start)
        frameCount = frames
        bigEndian = big
    }

    /// `count` frames from frame `first` of the file (fewer at its end).
    package func frames(from first: Int, count: Int) throws -> [UInt32] {
        let from = max(0, first), upTo = min(frameCount, first + count)
        guard upTo > from else { return [] }
        guard let handle = FileHandle(forReadingAtPath: url.path) else { throw ReadError.notCDAudio(url.lastPathComponent) }
        defer { try? handle.close() }
        try handle.seek(toOffset: dataStart + UInt64(from) * 4)
        let data = try handle.read(upToCount: (upTo - from) * 4) ?? Data()
        var frames = [UInt32](repeating: 0, count: data.count / 4)
        _ = frames.withUnsafeMutableBytes { data.copyBytes(to: $0) }
        if bigEndian { for i in frames.indices { let v = frames[i]; frames[i] = (v & 0x00FF_00FF) << 8 | (v >> 8) & 0x00FF_00FF } }
        // Frames are read in the machine's order: on little-endian machines (all that run
        // this) a frame's bytes L-lo L-hi R-lo R-hi are the UInt32 AccurateRip uses.
        return frames
    }
}

extension CDAudioFile {
    /// Writes frames as a WAV file of CD audio (44.1 kHz, 16-bit stereo, little-endian).
    package static func writeWAV(_ frames: [UInt32], to url: URL) throws {
        let dataBytes = frames.count * 4
        var head = Data()
        func le32(_ v: Int) { head += withUnsafeBytes(of: UInt32(v).littleEndian) { Data($0) } }
        func le16(_ v: Int) { head += withUnsafeBytes(of: UInt16(v).littleEndian) { Data($0) } }
        head += Data("RIFF".utf8); le32(36 + dataBytes); head += Data("WAVE".utf8)
        head += Data("fmt ".utf8); le32(16); le16(1); le16(2); le32(44_100); le32(44_100 * 4); le16(4); le16(16)
        head += Data("data".utf8); le32(dataBytes)
        // Frames are held in the machine's order, which is little-endian everywhere this runs.
        let body = frames.withUnsafeBytes { Data($0) }
        try (head + body).write(to: url, options: .atomic)
    }
}

/// A ripped disc's samples as one stream, laid out by its table of contents, for reading
/// across track ends (a drive's read offset moves each track by some samples).
package struct DiscStream: Sendable {
    package let toc: DiscTOC
    private let files: [Int: CDAudioFile]

    package init(toc: DiscTOC, sources: [Int: URL]) throws {
        self.toc = toc
        files = try sources.mapValues { try CDAudioFile($0) }
    }

    /// Where a track starts and ends on the disc, in frames from the first track's start.
    package func range(of track: Int) -> Range<Int>? { toc.frames(ofTrack: track) }

    /// Frames `wanted` of the disc; silence outside the disc; nil when part of it is in a
    /// track that wasn't read.
    package func frames(_ wanted: Range<Int>) throws -> [UInt32]? {
        var out = [UInt32]()
        out.reserveCapacity(wanted.count)
        let discEnd = toc.streamFrames
        var at = wanted.lowerBound
        while at < wanted.upperBound {
            if at < 0 || at >= discEnd {
                let stop = at < 0 ? min(0, wanted.upperBound) : wanted.upperBound
                out += [UInt32](repeating: 0, count: stop - at)
                at = stop
                continue
            }
            guard let track = (toc.firstTrack...toc.lastTrack).first(where: { range(of: $0)?.contains(at) == true }),
                  let span = range(of: track), let file = files[track] else { return nil }
            let stop = min(span.upperBound, wanted.upperBound)
            var part = try file.frames(from: at - span.lowerBound, count: stop - at)
            // A file a little shorter than its track (it shouldn't be) reads as silence there.
            if part.count < stop - at { part += [UInt32](repeating: 0, count: stop - at - part.count) }
            out += part
            at = stop
        }
        return out
    }

    package var tracks: [Int] { files.keys.sorted() }
}
