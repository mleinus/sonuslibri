import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking // URLSession on Linux and Windows
#endif
import AudiobookCore

/// Checks each ripped track against AccurateRip: when other people's rips of the same disc have
/// the same checksum, the track was read exactly. It checks the tracks as the drive gave them,
/// so an AAC rip is checked too (the encoding comes after). Needs the drive's read offset: the
/// one remembered for the drive, else AccurateRip's list of drives, else worked out from the
/// disc itself; whichever is found is remembered.
package struct AccurateRipCheck: RipChecker {
    package init() {}
    package let id = "accuraterip"
    package let name = "AccurateRip"
    package var service: String? { "AccurateRip" }
    package let summary = "Checks each ripped track against other people's rips of the same disc (accuraterip.com)."
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.cds
    package let about = """
        After each disc, the tracks as the drive read them are compared with the checksums in \
        AccurateRip, a database of other people's rips. A track that matches was read exactly; one \
        that doesn't may have read errors (clean the disc and import it again, or use the careful \
        reader). Discs nobody has ripped before aren't in it. Only the disc's ID is sent.
        """
    package var settings: [PluginSetting] {
        [PluginSetting(key: "lookUpOffsets", title: "Look up drives' read offsets on accuraterip.com",
                       help: "Each drive model reads a few samples early or late; AccurateRip lists the correction for most.",
                       kind: .toggle(default: true)),
         PluginSetting(key: "offsets", title: "Drive read offsets", kind: .custom)]
    }

    /// The read offset of each drive used so far, in samples (stereo frames).
    package var offsets: [String: Int] { stored.decoded([String: Int].self, "offsets") ?? [:] }

    package func setOffset(_ offset: Int?, for drive: String) {
        var all = offsets
        all[drive] = offset
        stored.set(encoded: all, "offsets")
    }

    /// The drive's read offset as far as it is known without the disc: the one remembered,
    /// else AccurateRip's list when looking up is on (then remembered). Every rip check asks here.
    package func knownOffset(of drive: String?) async -> Int? {
        guard let drive, !drive.isEmpty else { return nil }
        if let remembered = offsets[drive] { return remembered }
        guard stored.bool("lookUpOffsets"), let listed = await Self.listedOffset(of: drive) else { return nil }
        setOffset(listed, for: drive)
        return listed
    }

    /// The status note for a lookup that gave no rips to compare with.
    package static func note(for error: any Error) -> String? {
        if case AccurateRip.LookupError.unreachable(let why) = error { return "AccurateRip: not checked (\(why))" }
        return (error as? LocalizedError)?.errorDescription.map { "AccurateRip: " + Self.lowercasedFirst($0) }
    }

    /// What to do about a track that doesn't match other people's rips. One read carefully
    /// already is helped only by a clean disc.
    package static func readErrors(carefully: Bool) -> String {
        carefully ? "it may have read errors, though it was read carefully. Clean the disc and import it again."
            : "it may have read errors. Clean the disc and import it again, or read it with the careful reader."
    }

    /// What is said of a disc compared with other people's rips: the tracks that match (with
    /// how many rips agree) and those that don't, of `tracks` that were ripped; `carefully`, the
    /// tracks read carefully.
    package static func report(accurate: [Int: Int], differing: [Int], tracks: Int, carefully: Set<Int> = []) -> RipReport {
        let checked = accurate.count + differing.count
        guard checked > 0 else { return RipReport(note: "AccurateRip: no track could be checked") }
        // Nothing matching at all is more likely another pressing of the disc than every track
        // being wrong.
        if accurate.isEmpty {
            return RipReport(note: "AccurateRip: none of the \(checked) tracks match (perhaps another pressing of the disc)")
        }
        let confidence = accurate.values.min() ?? 0
        let note = differing.isEmpty
            ? "AccurateRip: \(checked == 1 ? "the track is" : "all \(checked) tracks") accurate (\(Self.people(confidence)))"
            : "AccurateRip: \(accurate.count) of \(checked) tracks accurate"
        let problems = differing.map { track in
            RipProblem(track: track, message: "Track \(track) doesn't match AccurateRip, where other rips of this disc agree on it: "
                + readErrors(carefully: carefully.contains(track)))
        }
        return RipReport(problems: problems, note: note, confirmed: differing.isEmpty && accurate.count == tracks,
                         matched: Set(accurate.keys))
    }

    package func check(_ disc: RippedDisc) async -> RipReport {
        guard let toc = disc.toc, !disc.tracks.isEmpty else { return RipReport() }
        let entries: [AccurateRip.Entry]
        do { entries = try await AccurateRip.cachedLookUp(toc) } catch {
            return RipReport(note: Self.note(for: error))
        }
        let stream: DiscStream
        do {
            stream = try DiscStream(toc: toc, sources: Dictionary(disc.tracks.map { ($0.number, $0.source) }, uniquingKeysWith: { a, _ in a }))
        } catch {
            return RipReport(note: "AccurateRip: the tracks as read couldn't be opened (\(error.localizedDescription))")
        }
        // Only here, with the whole disc read, can the offset be worked out from the disc itself.
        let remembered = disc.corrected ? 0 : await knownOffset(of: disc.drive)
        func compared(at offset: Int) -> (accurate: [Int: Int], differing: [Int]) {
            var accurate: [Int: Int] = [:], differing: [Int] = []
            for track in disc.tracks.map(\.number).sorted() {
                guard let span = stream.range(of: track),
                      let frames = try? stream.frames(span.lowerBound + offset ..< span.upperBound + offset) else { continue }
                let sums = AccurateRip.checksums(frames, isFirst: track == toc.firstTrack, isLast: track == toc.lastTrack)
                if let confidence = AccurateRip.isAccurate(sums, track: track - toc.firstTrack, in: entries) {
                    accurate[track] = confidence
                } else {
                    differing.append(track)
                }
            }
            return (accurate, differing)
        }
        var result = remembered.map(compared)
        // No offset yet, or the one remembered matches nothing (another drive by the same name,
        // or a wrong one typed in): the disc itself says, and the drive keeps that from now on.
        if result?.accurate.isEmpty != false, let detected = Self.detectOffset(stream, entries), detected != remembered {
            let again = compared(at: detected)
            if result == nil || !again.accurate.isEmpty {
                result = again
                if let drive = disc.drive, !drive.isEmpty { setOffset(detected, for: drive) }
            }
        }
        guard let (accurate, differing) = result else {
            return RipReport(note: "AccurateRip knows this disc, but the drive's read offset is unknown, so it couldn't be checked")
        }
        return Self.report(accurate: accurate, differing: differing, tracks: disc.tracks.count, carefully: disc.carefullyRead)
    }

    private static func people(_ n: Int) -> String { n == 1 ? "one other rip agrees" : "\(n) other rips agree" }
    private static func lowercasedFirst(_ s: String) -> String { s.prefix(1).lowercased() + s.dropFirst() }

    // MARK: The drive's read offset

    /// The offset AccurateRip lists for the drive model ("LG Electronics - BD-RE EF56GH78 | +667"),
    /// matched by its product name, as the list names some makers differently (HL-DT-ST is
    /// listed as LG Electronics).
    package static func listedOffset(of drive: String) async -> Int? {
        guard let list = await offsetList() else { return nil }
        return offset(of: drive, inList: list)
    }

    /// AccurateRip's list of drives and their offsets (a web page); nil when it can't be fetched.
    package static func offsetList() async -> String? {
        guard let url = URL(string: "http://www.accuraterip.com/driveoffsets.htm"),
              let answer = try? await Web.get(url, timeout: 15), answer.ok else { return nil }
        return String(decoding: answer.data, as: UTF8.self)
    }

    package static func offset(of drive: String, inList html: String) -> Int? {
        let wanted = normalized(drive)
        for row in html.components(separatedBy: "<tr>").dropFirst() {
            let cells = row.components(separatedBy: "</font>").compactMap { cell -> String? in
                guard let start = cell.range(of: ">", options: .backwards) else { return nil }
                return String(cell[start.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard cells.count >= 2, let offset = Int(cells[1].replacingOccurrences(of: "+", with: "")) else { continue }
            let listed = cells[0].components(separatedBy: " - ")
            let product = normalized(listed.count > 1 ? listed.dropFirst().joined(separator: " - ") : listed[0])
            if !product.isEmpty, wanted == product || wanted.hasSuffix(" " + product) { return offset }
        }
        return nil
    }

    private static func normalized(_ s: String) -> String {
        s.uppercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The offset at which a track's v1 checksum is in AccurateRip, tried for every offset
    /// within ±5 sectors on a middle track (and confirmed on a second when there is one).
    package static func detectOffset(_ stream: DiscStream, _ entries: [AccurateRip.Entry]) -> Int? {
        let toc = stream.toc
        let window = AccurateRip.skippedFrames
        let middle = stream.tracks.filter { $0 != toc.firstTrack && $0 != toc.lastTrack }
        var found: [Int] = []
        for track in middle.prefix(3) {
            let i = track - toc.firstTrack
            let known = Set(entries.compactMap { $0.tracks[i].confidence > 0 ? $0.tracks[i].checksum : nil })
            guard !known.isEmpty, let span = stream.range(of: track),
                  let frames = try? stream.frames(span.lowerBound - window ..< span.upperBound + window) else { continue }
            let sums = AccurateRip.v1AtOffsets(frames, trackFrames: span.count, offsets: -window...window)
            let matches = sums.filter { known.contains($0.value) }.map(\.key)
            if matches.count == 1 { found.append(matches[0]) }
            if found.count == 2 { break }
        }
        guard let first = found.first, found.allSatisfy({ $0 == first }) else { return nil }
        return first
    }
}
