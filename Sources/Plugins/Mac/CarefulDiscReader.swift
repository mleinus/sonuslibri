import Foundation
import IOKit.storage
import Synchronization
import AudiobookCore
import CDPlugins

/// Raw audio sectors from the disc's device (`/dev/rdiskN`), with the I/O control macOS's CD
/// driver offers for it (DKIOCCDREAD). Checked against a real disc: sector N here is sector N of
/// the track files macOS shows, byte for byte.
struct MacSectorReader: SectorReader {
    let device: String

    /// _IOWR('d', 96, dk_cd_read_t): read and write, the structure's size, group 'd', number 96.
    private static let readCD: UInt = 0xC000_0000 | (UInt(MemoryLayout<dk_cd_read_t>.size) << 16) | (UInt(UInt8(ascii: "d")) << 8) | 96

    func read(sector: Int, count: Int) throws -> Data {
        let fd = open(device, O_RDONLY)
        guard fd >= 0 else { throw WriterError.cannotRead("The disc can't be opened for reading (\(String(cString: strerror(errno)))).") }
        defer { close(fd) }
        var buffer = Data(count: count * CarefulReading.sectorBytes)
        let result = buffer.withUnsafeMutableBytes { raw -> Int32 in
            var request = dk_cd_read_t()
            request.offset = UInt64(sector * CarefulReading.sectorBytes)
            request.sectorArea = UInt8(kCDSectorAreaUser.rawValue)
            request.sectorType = UInt8(kCDSectorTypeCDDA.rawValue)
            request.bufferLength = UInt32(raw.count)
            request.buffer = raw.baseAddress
            return ioctl(fd, Self.readCD, &request)
        }
        guard result == 0 else { throw WriterError.cannotRead("Sectors \(sector)… can't be read (\(String(cString: strerror(errno)))).") }
        return buffer
    }
}

/// Reads each track twice and compares, re-reading pieces that differ until two readings agree
/// (CarefulReading). When AccurateRip already confirms the first reading, the track isn't read
/// again, so known discs rip nearly as fast as with the macOS reader. As a rip check it reports
/// the spots that never read the same twice.
package struct CarefulDiscReader: DiscReader, RipChecker {
    package init() {}
    package let id = "careful-disc-reader"
    package let name = "Careful CD Reader"
    package let summary = "Reads each track twice and compares, re-reading spots that differ: for scratched or worn discs. Slower."
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.cds
    package let about = """
        Reads the disc itself rather than through macOS, each track twice, comparing the readings \
        a piece (a third of a second) at a time. A piece that differs is read again, after reading \
        elsewhere so the drive can't answer from its cache, until two readings agree. Pieces that \
        never agree are kept as read most often and reported after the disc. A track AccurateRip \
        confirms after the first reading isn't read again. Choose it in Settings → CDs → Read discs with. \
        While the macOS reader reads the discs, this one reads again a track macOS can't read, and \
        a track AccurateRip or the CUETools database doubts, before the disc comes out.
        """
    package var settings: [PluginSetting] {
        [PluginSetting(key: "rereads", title: "Read a spot that differs up to",
                       help: "More tries help a damaged disc and take longer when a spot never reads the same.",
                       kind: .number(range: 2...40, step: 1, default: 10, unit: "more times")),
         PluginSetting(key: "trustAccurateRip", title: "Read a track only once when AccurateRip confirms it",
                       help: "A track whose checksum other people's rips agree on was read exactly; reading it again changes nothing.",
                       kind: .toggle(default: true)),
         PluginSetting(key: "rereadDoubted", title: "Read tracks the macOS reader gets wrong again, carefully",
                       help: "While the macOS reader reads the discs: a track it can't read, or one AccurateRip or the CUETools database doubts, is read again with this reader before the disc comes out.",
                       kind: .toggle(default: true))]
    }

    package var readsCarefully: Bool { true }
    package var rereadsDoubtedTracks: Bool { stored.bool("rereadDoubted") }

    private let macOS = MacDiscReader()
    package func audioDiscs() -> [AudioCD] { macOS.audioDiscs() }
    package func tableOfContents(of disc: AudioCD) -> DiscTOC? { macOS.tableOfContents(of: disc) }
    package func driveName(of disc: AudioCD) -> String? { macOS.driveName(of: disc) }
    package func eject(_ disc: AudioCD) throws { try macOS.eject(disc) }

    /// What reading found in each track, by the file read, until the rip check reports it.
    private static let outcomes = Mutex<[String: (track: Int, outcome: CarefulReading.Outcome)]>([:])

    package func readTrack(_ track: CDTrack, of disc: AudioCD, into folder: URL, cancel: CancelFlag?,
                           progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard let toc = tableOfContents(of: disc), let device = CDLibrary.device(of: disc),
              toc.offsets.indices.contains(track.number - toc.firstTrack) else {
            throw WriterError.cannotRead("The disc's table of contents can't be read, so it can't be read carefully.")
        }
        let reader = MacSectorReader(device: device.replacingOccurrences(of: "/dev/disk", with: "/dev/rdisk"))
        guard let sectors = toc.sectors(ofTrack: track.number) else {
            throw WriterError.cannotRead("Track \(track.number) isn't in the disc's table of contents.")
        }
        let (start, end) = (sectors.lowerBound, sectors.upperBound)
        let careful = CarefulReading(device: reader, discSectors: toc.readableSectors, rereads: Int(stored.number("rereads")))
        let dest = folder.appendingPathComponent(String(format: "%02d.wav", track.number))
        let drive = driveName(of: disc)
        let trust = stored.bool("trustAccurateRip")
        let outcome = try await Task.detached {
            try await careful.readTrack(start..<end, to: dest, cancel: cancel, progress: progress) { file in
                guard trust else { return false }
                return await Self.confirmed(file, track: track.number, sectors: start..<end, toc: toc, drive: drive, reader: reader)
            }
        }.value
        Self.outcomes.withLock { $0[dest.path] = (track.number, outcome) }
        // Without the note the report would only leave out this track's spots after a pause.
        try? outcome.save(beside: dest)
        return dest
    }

    /// Whether AccurateRip has the track as first read: its checksums at the drive's read offset
    /// (the frames the offset moves past the track's end, or before its start, read from the disc).
    private static func confirmed(_ url: URL, track: Int, sectors: Range<Int>, toc: DiscTOC, drive: String?,
                                  reader: MacSectorReader) async -> Bool {
        guard let entries = try? await AccurateRip.cachedLookUp(toc) else { return false }
        // The disc isn't fully read yet, so the offset can't be worked out from it here: only
        // a remembered or listed one is used (AccurateRipCheck.knownOffset).
        guard let offset = await AccurateRipCheck().knownOffset(of: drive),
              let file = try? CDAudioFile(url), var frames = try? file.frames(from: 0, count: file.frameCount) else { return false }
        if offset != 0 {
            let spare = (abs(offset) + AccurateRip.framesPerSector - 1) / AccurateRip.framesPerSector
            let from = offset > 0 ? sectors.upperBound : sectors.lowerBound - spare
            let inside = max(0, from) ..< min(toc.readableSectors, from + spare)
            var extra = [UInt32](repeating: 0, count: spare * AccurateRip.framesPerSector)
            if !inside.isEmpty, let data = try? reader.read(sector: inside.lowerBound, count: inside.count) {
                let at = (inside.lowerBound - from) * AccurateRip.framesPerSector
                data.withUnsafeBytes { raw in
                    for (k, frame) in raw.bindMemory(to: UInt32.self).enumerated() { extra[at + k] = frame }
                }
            }
            frames = AccurateRip.shifted(frames, by: offset, before: extra, after: extra)
        }
        let sums = AccurateRip.checksums(frames, isFirst: track == toc.firstTrack, isLast: track == toc.lastTrack)
        return AccurateRip.isAccurate(sums, track: track - toc.firstTrack, in: entries) != nil
    }

    /// After the disc: the spots that never read the same twice, and a word on how it went.
    /// Tracks read before the app last quit (a paused rip) are reported from their notes.
    package func check(_ disc: RippedDisc) async -> RipReport {
        let read = Self.outcomes.withLock { all -> [(track: Int, outcome: CarefulReading.Outcome)] in
            disc.tracks.compactMap { track in
                all.removeValue(forKey: track.source.path)
                    ?? CarefulReading.Outcome.load(beside: track.source).map { (track.number, $0) }
            }
        }
        guard !read.isEmpty else { return RipReport() }
        let problems = read.filter { !$0.outcome.unstable.isEmpty }.map { item -> RipProblem in
            let spots = item.outcome.unstable
            let places = spots.prefix(4).map { Format.clock($0.start) }.joined(separator: ", ")
            return RipProblem(track: item.track, message: "Track \(item.track): \(spots.count == 1 ? "a spot" : "\(spots.count) spots") "
                + "never read the same twice (at \(places)\(spots.count > 4 ? " and more" : "")); it may click there. Cleaning the disc may help.",
                              severe: spots.count > 4,
                              short: "\(spots.count == 1 ? "a spot" : "\(spots.count) spots") never read the same twice")
        }
        let confirmed = read.filter(\.outcome.confirmedByAccurateRip).count
        let corrected = read.reduce(0) { $0 + $1.outcome.corrected }
        // Only some of the disc's tracks read here: those the macOS reader got wrong, read again.
        let some = read.count < disc.tracks.count
        var parts: [String] = []
        if confirmed > 0 { parts.append("\(confirmed) of \(read.count) tracks confirmed by AccurateRip") }
        if read.count > confirmed {
            let rest = confirmed > 0 ? "the rest" : read.count == 1 ? (some ? "it" : "the track")
                : some ? (read.count == 2 ? "both" : "all \(read.count)") : "every track"
            parts.append(problems.isEmpty ? "\(rest) read the same twice"
                         : "\(problems.count) of \(read.count - confirmed) with spots that never read the same")
        }
        if corrected > 0 { parts.append("\(corrected) \(corrected == 1 ? "spot" : "spots") read again until right") }
        let numbers = read.map(\.track).sorted().map(String.init)
        let which = numbers.count == 1 ? "track \(numbers[0])" : "tracks " + numbers.dropLast().joined(separator: ", ") + " and " + numbers[numbers.count - 1]
        return RipReport(problems: problems, note: "Careful reading" + (some ? " of \(which)" : "") + ": " + parts.joined(separator: ", "))
    }
}
