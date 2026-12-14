import Foundation
import AudiobookCore

/// Raw audio sectors of a CD (2352 bytes, 588 stereo frames each), as the drive gives them.
/// Sectors count from the first track's start (a table-of-contents offset minus 150). The Mac
/// reads them with an I/O control on the disc's device; a port would use libcdio.
package protocol SectorReader: Sendable {
    func read(sector: Int, count: Int) throws -> Data
}

/// Reading a track carefully: read it, then read it again and compare, piece by piece. A piece
/// that reads differently is read again until two readings agree, each time after reading
/// somewhere far away first, so the drive's cache can't hand back what it read before. A piece
/// that never reads the same twice is kept as read most often, and reported. Before the second
/// reading, AccurateRip may already confirm the track; then it isn't read again.
///
/// A spot a drive reads wrong the same way twice can't be told from a right one by reading
/// alone (true of every read-and-compare ripper); AccurateRip, where it knows the disc, can.
package struct CarefulReading: Sendable {
    package static let sectorBytes = 2352
    /// Sectors read at a time (under 64 KB, which every drive takes in one request).
    package static let piece = 26
    /// Sectors read far away to empty the drive's cache (about 4.7 MB: more than drives keep).
    package static let cacheFlush = 2000

    package let device: any SectorReader
    /// Sectors on the disc's audio session, so the flush stays on the disc.
    package let discSectors: Int
    /// How many more times a piece that differs is read before giving up on it.
    package let rereads: Int

    package init(device: any SectorReader, discSectors: Int, rereads: Int) {
        self.device = device
        self.discSectors = discSectors
        self.rereads = rereads
    }

    /// A stretch of a track that never read the same twice: from `start` for `length` seconds.
    package struct UnstableSpot: Sendable, Hashable, Codable {
        package var start: Double
        package var length: Double

        package init(start: Double, length: Double) {
            self.start = start
            self.length = length
        }
    }

    package struct Outcome: Sendable, Hashable, Codable {
        /// Stretches that never read the same, in seconds from the track's start.
        package var unstable: [UnstableSpot]
        /// Pieces that read differently once and then agreed (the reading put right).
        package var corrected: Int
        /// AccurateRip confirmed the first reading, so the second was skipped.
        package var confirmedByAccurateRip: Bool

        package init(unstable: [UnstableSpot], corrected: Int, confirmedByAccurateRip: Bool) {
            self.unstable = unstable
            self.corrected = corrected
            self.confirmedByAccurateRip = confirmedByAccurateRip
        }

        /// Kept beside the track as read (“02.wav.careful.json”), so a rip paused and continued
        /// after the app opens again still reports the tracks read before the pause (#4). It
        /// goes with the disc's reading folder.
        package static func noteURL(for track: URL) -> URL { track.appendingPathExtension("careful.json") }

        package func save(beside track: URL) throws {
            try JSONEncoder().encode(self).write(to: Self.noteURL(for: track), options: .atomic)
        }

        package static func load(beside track: URL) -> Outcome? {
            (try? Data(contentsOf: noteURL(for: track))).flatMap { try? JSONDecoder().decode(Outcome.self, from: $0) }
        }
    }

    /// Reads sectors `sectors` of the disc into a WAV file at `url`. `confirm` is asked after
    /// the first reading (with the file) whether the track is already known to be exact.
    package func readTrack(_ sectors: Range<Int>, to url: URL, cancel: CancelFlag?,
                           progress: @Sendable (Double) -> Void,
                           confirm: (URL) async -> Bool) async throws -> Outcome {
        let pieces = stride(from: sectors.lowerBound, to: sectors.upperBound, by: Self.piece).map {
            $0 ..< min($0 + Self.piece, sectors.upperBound)
        }
        let bytes = sectors.count * Self.sectorBytes
        guard FileManager.default.createFile(atPath: url.path, contents: Self.wavHeader(dataBytes: bytes)),
              let file = FileHandle(forUpdatingAtPath: url.path) else {
            throw WriterError.cannotWrite("The track can't be written to \(url.lastPathComponent).")
        }
        defer { try? file.close() }
        let headerBytes = UInt64(Self.wavHeader(dataBytes: 0).count)
        try file.seek(toOffset: headerBytes)

        // First reading: straight through, remembering what each piece read as.
        var first: [UInt64] = []
        first.reserveCapacity(pieces.count)
        for (i, piece) in pieces.enumerated() {
            if cancel?.isSet == true { throw WriterError.canceled }
            let data = readOrSilence(piece)
            first.append(Self.hash(data))
            try file.write(contentsOf: data)
            progress(Double(i + 1) / Double(pieces.count) * 0.5)
        }
        try file.synchronize()
        if await confirm(url) {
            progress(1)
            return Outcome(unstable: [], corrected: 0, confirmedByAccurateRip: true)
        }

        // Second reading, after emptying the cache; pieces that differ are settled.
        flushCache(near: sectors.lowerBound)
        var unstable: [UnstableSpot] = []
        var corrected = 0
        for (i, piece) in pieces.enumerated() {
            if cancel?.isSet == true { throw WriterError.canceled }
            let again = readOrSilence(piece)
            if Self.hash(again) != first[i] {
                var readings: [Data] = [again]
                var settled: Data?
                for _ in 0..<rereads {
                    if cancel?.isSet == true { throw WriterError.canceled }
                    flushCache(near: piece.lowerBound)
                    let next = readOrSilence(piece)
                    if readings.contains(next) || Self.hash(next) == first[i] { settled = next; break }
                    readings.append(next)
                }
                let chosen = settled ?? Self.mostCommon(readings)
                if settled == nil {
                    let start = Double(piece.lowerBound - sectors.lowerBound) / 75
                    unstable.append(UnstableSpot(start: start, length: Double(piece.count) / 75))
                } else {
                    corrected += 1
                }
                if Self.hash(chosen) != first[i] {
                    try file.seek(toOffset: headerBytes + UInt64((piece.lowerBound - sectors.lowerBound) * Self.sectorBytes))
                    try file.write(contentsOf: chosen)
                }
            }
            progress(0.5 + Double(i + 1) / Double(pieces.count) * 0.5)
        }
        return Outcome(unstable: Self.joined(unstable), corrected: corrected, confirmedByAccurateRip: false)
    }

    /// A piece as read, or silence where the drive can't read it at all (that reading then
    /// differs from a good one and is read again).
    private func readOrSilence(_ piece: Range<Int>) -> Data {
        (try? device.read(sector: piece.lowerBound, count: piece.count)) ?? Data(count: piece.count * Self.sectorBytes)
    }

    /// Reads a stretch far from `sector`, so the drive's cache holds that instead.
    private func flushCache(near sector: Int) {
        let far = sector < discSectors / 2 ? max(0, discSectors - Self.cacheFlush - 1) : 0
        var at = far
        while at < min(far + Self.cacheFlush, discSectors) {
            _ = try? device.read(sector: at, count: min(Self.piece, discSectors - at))
            at += Self.piece
        }
    }

    /// The reading that came most often; of equally common ones, the latest.
    private static func mostCommon(_ readings: [Data]) -> Data {
        var best = readings[readings.count - 1], bestCount = 0
        for r in readings.reversed() {
            let count = readings.filter { $0 == r }.count
            if count > bestCount { best = r; bestCount = count }
        }
        return best
    }

    /// Spots next to each other become one.
    private static func joined(_ spots: [UnstableSpot]) -> [UnstableSpot] {
        var out: [UnstableSpot] = []
        for spot in spots {
            if let last = out.last, abs(last.start + last.length - spot.start) < 0.001 {
                out[out.count - 1].length += spot.length
            } else {
                out.append(spot)
            }
        }
        return out
    }

    /// FNV-1a: enough to tell two readings of a piece apart.
    package static func hash(_ data: Data) -> UInt64 {
        data.withUnsafeBytes { raw in
            var h: UInt64 = 0xcbf2_9ce4_8422_2325
            for byte in raw { h = (h ^ UInt64(byte)) &* 0x100_0000_01b3 }
            return h
        }
    }

    /// A WAV header for 44.1 kHz 16-bit stereo with `dataBytes` of samples.
    package static func wavHeader(dataBytes: Int) -> Data {
        func le32(_ v: Int) -> [UInt8] { [UInt8](littleEndian: v, count: 4) }
        func le16(_ v: Int) -> [UInt8] { [UInt8](littleEndian: v, count: 2) }
        var header = Array("RIFF".utf8) + le32(36 + dataBytes) + Array("WAVEfmt ".utf8) + le32(16)
        header += le16(1) + le16(2) + le32(44_100) + le32(176_400) + le16(4) + le16(16)
        header += Array("data".utf8) + le32(dataBytes)
        return Data(header)
    }
}
