import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking // URLSession on Linux and Windows
#endif
import AudiobookCore
import Synchronization

/// AccurateRip (accuraterip.com): a database of checksums of the tracks of CDs other people
/// ripped. A track whose checksum is there was read exactly as they read it. Implemented as
/// described at hydrogenaud.io (topic 97603) and in ARver (github.com/arcctgx/ARver), and
/// checked against the database with a real disc (an audiobook's CD 1: track 2's v1
/// 89287451 and v2 ed7ffcb3 at the drive's offset +667).
package enum AccurateRip {
    /// Frames per CD sector, and the sectors left out at the start of the first track and the
    /// end of the last (drives can't read there reliably).
    package static let framesPerSector = DiscTOC.framesPerSector

    /// A track's frames as a drive with this read offset should have given them: moved by
    /// `offset` frames, the gap filled from the frames just `before` or `after` the track (which
    /// must hold at least `abs(offset)`). The same as reading a `DiscStream` at the offset.
    package static func shifted(_ frames: [UInt32], by offset: Int, before: [UInt32], after: [UInt32]) -> [UInt32] {
        if offset > 0 { return Array(frames.dropFirst(offset)) + after.prefix(offset) }
        if offset < 0 { return Array(before.suffix(-offset)) + frames.dropLast(-offset) }
        return frames
    }
    package static let skippedFrames = 5 * DiscTOC.framesPerSector

    // MARK: The disc

    /// The disc's two AccurateRip IDs and its CDDB ID, from its table of contents: sums of
    /// the audio track starts counted from the first track (not from the lead-in). On an
    /// enhanced CD the data track is left out of the sums but the disc's end is after it, and
    /// the CDDB ID counts it (as EAC, CUETools and whipper do).
    package static func ids(_ toc: DiscTOC) -> (id1: UInt32, id2: UInt32, cddb: UInt32) {
        var id1: UInt32 = 0, id2: UInt32 = 0
        for (i, offset) in toc.offsets.enumerated() {
            let start = UInt32(max(0, offset - 150))
            id1 &+= start
            id2 &+= max(start, 1) &* UInt32(toc.firstTrack + i)
        }
        let leadout = UInt32(max(0, toc.cddbLeadout - 150))
        id1 &+= leadout
        id2 &+= leadout &* UInt32(toc.offsets.count + 1)
        return (id1, id2, UInt32(toc.cddbID, radix: 16) ?? 0)
    }

    /// Where the database keeps the disc: …/a/b/c/dBAR-018-00346e36-02b094a9-1711f112.bin, the
    /// folders being the last three hex digits of the first ID.
    package static func url(_ toc: DiscTOC) -> URL? {
        let (id1, id2, cddb) = ids(toc)
        let hex = String(format: "%08x", id1)
        let digits = Array(hex)
        return URL(string: "http://www.accuraterip.com/accuraterip/\(digits[7])/\(digits[6])/\(digits[5])/"
            + String(format: "dBAR-%03d-%08x-%08x-%08x.bin", toc.trackCount, id1, id2, cddb))
    }

    /// One submitted rip of the disc: per track, how many people's rips agree (confidence),
    /// the track's checksum (v1 or v2: the file doesn't say which) and the checksum of its
    /// sector 450 (0 in v2 entries).
    package struct Entry: Sendable, Hashable {
        package struct Track: Sendable, Hashable {
            package var confidence: Int
            package var checksum: UInt32
            package var sector450: UInt32
        }
        package var tracks: [Track]
    }

    /// The database's answer: one or more entries, each a 13-byte header (track count and the
    /// three IDs) and 9 bytes per track, all little-endian. nil when it doesn't fit the disc.
    package static func parse(_ data: Data, trackCount: Int) -> [Entry]? {
        let bytes = [UInt8](data)
        func le32(_ at: Int) -> UInt32 { UInt32(bytes.littleEndian(at: at, count: 4)) }
        var entries: [Entry] = []
        var p = 0
        while p < bytes.count {
            guard p + 13 <= bytes.count, Int(bytes[p]) == trackCount, p + 13 + 9 * trackCount <= bytes.count else { return nil }
            p += 13
            var tracks: [Entry.Track] = []
            for _ in 0..<trackCount {
                tracks.append(Entry.Track(confidence: Int(bytes[p]), checksum: le32(p + 1), sector450: le32(p + 5)))
                p += 9
            }
            entries.append(Entry(tracks: tracks))
        }
        return entries.isEmpty ? nil : entries
    }

    package enum LookupError: LocalizedError {
        case notInDatabase
        case unreachable(String)
        package var errorDescription: String? {
            switch self {
            case .notInDatabase: return "AccurateRip doesn't know this disc yet."
            case .unreachable(let why): return "AccurateRip couldn't be reached: \(why)"
            }
        }
    }

    package static func lookUp(_ toc: DiscTOC) async throws -> [Entry] {
        guard let url = url(toc) else { throw LookupError.notInDatabase }
        let answer: Web.Answer
        do { answer = try await Web.get(url, timeout: 15) } catch {
            throw LookupError.unreachable(Web.why(error))
        }
        if answer.status == 404 { throw LookupError.notInDatabase }
        guard answer.status == 200 else { throw LookupError.unreachable("it answered \(answer.status)") }
        guard let entries = parse(answer.data, trackCount: toc.trackCount) else { throw LookupError.unreachable("its answer couldn't be read") }
        return entries
    }

    /// The answers for discs asked about while the app runs (the careful reader and the check
    /// ask about the same disc): entries, or none for a disc the database doesn't know.
    private static let answers = Mutex<[String: [Entry]]>([:])

    /// `lookUp`, asking the database once per disc.
    package static func cachedLookUp(_ toc: DiscTOC) async throws -> [Entry] {
        if let known = answers.withLock({ $0[toc.key] }) {
            if known.isEmpty { throw LookupError.notInDatabase }
            return known
        }
        do {
            let entries = try await lookUp(toc)
            answers.withLock { $0[toc.key] = entries }
            return entries
        } catch LookupError.notInDatabase {
            answers.withLock { $0[toc.key] = [] }
            throw LookupError.notInDatabase
        }
    }

    /// Whether a track's checksums (v1 or v2) are among those other rips agree on.
    package static func isAccurate(_ checksums: (v1: UInt32, v2: UInt32), track index: Int, in entries: [Entry]) -> Int? {
        entries.compactMap { e -> Int? in
            guard e.tracks.indices.contains(index) else { return nil }
            let t = e.tracks[index]
            return t.confidence > 0 && (t.checksum == checksums.v1 || t.checksum == checksums.v2) ? t.confidence : nil
        }.max()
    }

    // MARK: Checksums

    /// A track's v1 and v2 checksums. Each stereo frame (a UInt32) is multiplied by its place
    /// in the track, counting from 1; v1 adds the low 32 bits of the products, v2 the low and
    /// high bits. The first track leaves out its first 5 sectors and the last its last 5.
    package static func checksums(_ frames: [UInt32], isFirst: Bool, isLast: Bool) -> (v1: UInt32, v2: UInt32) {
        let from = isFirst ? UInt64(skippedFrames) : 0
        let to = isLast ? UInt64(frames.count - skippedFrames) : UInt64(frames.count)
        var low: UInt32 = 0, high: UInt32 = 0
        frames.withUnsafeBufferPointer { buffer in
            for (i, frame) in buffer.enumerated() {
                let place = UInt64(i + 1)
                guard place >= from, place <= to else { continue }
                let product = UInt64(frame) &* place
                low &+= UInt32(truncatingIfNeeded: product)
                high &+= UInt32(truncatingIfNeeded: product >> 32)
            }
        }
        return (low, low &+ high)
    }

    /// The v1 checksums of a middle track read at every offset in `offsets`: `frames` holds the
    /// track and `offsets.lowerBound`…`offsets.upperBound` frames around it (frames[0] is the
    /// track's first frame moved by the lowest offset). Each offset follows from the one before
    /// it in constant time, so trying thousands of them costs about one checksum:
    /// C(o+1) = C(o) − S(o) + N·x(o+N) and S(o+1) = S(o) − x(o) + x(o+N), where S is the plain sum.
    package static func v1AtOffsets(_ frames: [UInt32], trackFrames n: Int, offsets: ClosedRange<Int>) -> [Int: UInt32] {
        guard frames.count >= n + offsets.count - 1 else { return [:] }
        var c: UInt32 = 0, sum: UInt32 = 0
        for m in 0..<n {
            c &+= frames[m] &* UInt32(truncatingIfNeeded: m + 1)
            sum &+= frames[m]
        }
        var out: [Int: UInt32] = [offsets.lowerBound: c]
        let count = UInt32(truncatingIfNeeded: n)
        for (k, offset) in offsets.dropLast().enumerated() {
            let leaving = frames[k], arriving = frames[k + n]
            c = c &- sum &+ count &* arriving
            sum = sum &- leaving &+ arriving
            out[offset + 1] = c
        }
        return out
    }
}
