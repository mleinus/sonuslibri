import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking // URLSession on Linux and Windows
#endif
import AudiobookCore

/// CRC-32 as zlib and CUETools compute it (IEEE polynomial, reflected, starting from all ones
/// and inverted at the end), with what CTDB's check needs besides: joining two CRCs of pieces
/// laid end to end, and a window slid along the samples one frame at a time.
package enum CRC32 {
    private static let polynomial: UInt32 = 0xEDB8_8320

    /// Eight tables of 256, for reading eight bytes at a time.
    private static let table: [UInt32] = {
        var t = [UInt32](repeating: 0, count: 8 * 256)
        for i in 0..<256 {
            var c = UInt32(i)
            for _ in 0..<8 { c = c & 1 != 0 ? (c >> 1) ^ polynomial : c >> 1 }
            t[i] = c
        }
        for k in 1..<8 {
            for i in 0..<256 {
                let previous = t[(k - 1) * 256 + i]
                t[k * 256 + i] = (previous >> 8) ^ t[Int(previous & 0xFF)]
            }
        }
        return t
    }()

    /// The register after `bytes`, from `start` (no inversions).
    private static func register(_ start: UInt32, _ bytes: UnsafeRawBufferPointer) -> UInt32 {
        var c = start
        var i = 0
        let n = bytes.count
        table.withUnsafeBufferPointer { (t: UnsafeBufferPointer<UInt32>) -> Void in
            while i + 8 <= n {
                let lo: UInt32 = UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: i, as: UInt32.self)) ^ c
                let hi: UInt32 = UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: i + 4, as: UInt32.self))
                // Split up: one long chain of ^ is more than Swift 6.2 type-checks in time.
                let low: UInt32 = t[7 * 256 + Int(lo & 0xFF)] ^ t[6 * 256 + Int((lo >> 8) & 0xFF)]
                    ^ t[5 * 256 + Int((lo >> 16) & 0xFF)] ^ t[4 * 256 + Int(lo >> 24)]
                let high: UInt32 = t[3 * 256 + Int(hi & 0xFF)] ^ t[2 * 256 + Int((hi >> 8) & 0xFF)]
                    ^ t[256 + Int((hi >> 16) & 0xFF)] ^ t[Int(hi >> 24)]
                c = low ^ high
                i += 8
            }
            while i < n {
                c = (c >> 8) ^ t[Int((c ^ UInt32(bytes[i])) & 0xFF)]
                i += 1
            }
        }
        return c
    }

    package static func checksum(_ bytes: UnsafeRawBufferPointer) -> UInt32 { ~register(~0, bytes) }

    package static func checksum(_ data: Data) -> UInt32 { data.withUnsafeBytes { checksum($0) } }

    /// Frames as the disc holds them: each a little-endian UInt32 (left low, left high, right
    /// low, right high), as AccurateRip counts them too.
    package static func checksum(_ frames: ArraySlice<UInt32>) -> UInt32 { frames.withUnsafeBytes { checksum($0) } }

    /// a·b modulo the polynomial, both in the reflected order (zlib's multmodp).
    package static func multiply(_ a: UInt32, _ b: UInt32) -> UInt32 {
        guard a != 0 else { return 0 }
        var m: UInt32 = 1 << 31, p: UInt32 = 0, b = b
        while true {
            if a & m != 0 {
                p ^= b
                if a & (m &- 1) == 0 { break }
            }
            m >>= 1
            b = b & 1 != 0 ? (b >> 1) ^ polynomial : b >> 1
        }
        return p
    }

    /// x to the power 8n modulo the polynomial: what n bytes after a piece do to its register.
    package static func shift(bytes n: Int) -> UInt32 {
        var result: UInt32 = 1 << 31, base: UInt32 = 1 << 23, k = n
        while k > 0 {
            if k & 1 != 0 { result = multiply(result, base) }
            base = multiply(base, base)
            k >>= 1
        }
        return result
    }

    /// The CRC of A followed by B, from A's CRC, B's CRC and B's length (zlib's crc32_combine).
    package static func combine(_ a: UInt32, _ b: UInt32, bytesOfB: Int) -> UInt32 { multiply(shift(bytes: bytesOfB), a) ^ b }

    /// The CRCs of `count` frames starting at `first`, `first + 1`, … for `positions` starts:
    /// the first worked out in full, each next by taking a frame off the front and adding one
    /// at the end. `frames` must reach `first + positions - 1 + count`.
    package static func sliding(_ frames: [UInt32], first: Int, count: Int, positions: Int) -> [UInt32] {
        precondition(first >= 0 && first + positions - 1 + count <= frames.count && count > 0)
        let n = count * 4
        // Taking a byte b off the front of an n-byte window, the register loses b followed by
        // n zero bytes and keeps the start value's part for one byte fewer.
        let past = shift(bytes: n)
        let leaving = (0..<256).map { multiply(past, table[$0]) }
        let constant = multiply(shift(bytes: n + 1), ~0) ^ multiply(past, ~0)
        var out = [UInt32]()
        out.reserveCapacity(positions)
        frames.withUnsafeBytes { raw in
            var c = register(~0, UnsafeRawBufferPointer(rebasing: raw[(first * 4)..<(first * 4 + n)]))
            out.append(~c)
            table.withUnsafeBufferPointer { t in
                leaving.withUnsafeBufferPointer { gone in
                    for step in 1..<max(1, positions) {
                        let start = (first + step - 1) * 4
                        for j in 0..<4 {
                            c = (c >> 8) ^ t[Int((c ^ UInt32(raw[start + n + j])) & 0xFF)]
                            c ^= gone[Int(raw[start + j])] ^ constant
                        }
                        out.append(~c)
                    }
                }
            }
        }
        return out
    }
}

/// The CUETools database (db.cuetools.net): other people's rips of a disc, each kept as a
/// CRC-32 of the whole disc and of each track (and parity data, for repairing, not used here).
/// Its lookup and checksums as CUETools computes them (CUETools.CTDB, CUETools.AccurateRip),
/// checked against the database with a real disc (an audiobook's CD 1: the disc's CRC
/// 1adcc88e and all 18 tracks' at the drive's offset +102).
package enum CTDB {
    /// One rip in the database: how many people's agree, the disc's CRC and each track's.
    package struct Entry: Sendable, Hashable {
        package var id: Int
        package var confidence: Int
        package var crc: UInt32
        package var trackCRCs: [UInt32]
        package var toc: String
        /// For repairing: how many syndromes each column has, the first column's (base64 of
        /// little-endian words), and where the rest are (a path on the server); nil without.
        package var npar: Int?
        package var syndrome: String?
        package var parityPath: String?

        package init(id: Int, confidence: Int, crc: UInt32, trackCRCs: [UInt32], toc: String,
                     npar: Int? = nil, syndrome: String? = nil, parityPath: String? = nil) {
            self.id = id
            self.confidence = confidence
            self.crc = crc
            self.trackCRCs = trackCRCs
            self.toc = toc
            self.npar = npar
            self.syndrome = syndrome
            self.parityPath = parityPath
        }
    }

    /// The frames left out at each end of the disc (10 sectors' worth of 16-bit words: CTDB's
    /// stride), as drives can't read all of them. A drive's offset within this is found.
    package static let margin = 5880

    /// The disc as CTDB names it: each track's start in sectors from the first readable one,
    /// a data track's with a minus, then the disc's end ("0:21862:…:344544").
    package static func tocString(_ toc: DiscTOC) -> String {
        var parts = toc.offsets.map { String($0 - 150) }
        if let data = toc.dataTrack { parts.append("-\(data - 150)") }
        parts.append(String(toc.cddbLeadout - 150))
        return parts.joined(separator: ":")
    }

    /// Plain HTTP, as CUETools itself asks: the server's certificate doesn't validate (checked
    /// 2026-11-22). Only the table of contents goes out, and the answer only says whether a rip
    /// matches; it changes no audio.
    package static func url(_ toc: DiscTOC) -> URL? {
        URL(string: "http://db.cuetools.net/lookup2.php?version=3&ctdb=1&fuzzy=0&metadata=none&toc=\(tocString(toc))")
    }

    /// The entries of a lookup's answer (XML, read without an XML parser so it builds everywhere).
    package static func parse(_ data: Data) -> [Entry] {
        let text = String(decoding: data, as: UTF8.self)
        var entries: [Entry] = []
        var rest = text[...]
        while let open = rest.range(of: "<entry ") {
            guard let close = rest[open.upperBound...].range(of: ">") else { break }
            let attributes = Self.attributes(rest[open.upperBound..<close.lowerBound])
            rest = rest[close.upperBound...]
            guard let crc = attributes["crc32"].flatMap({ UInt32($0, radix: 16) }),
                  let confidence = attributes["confidence"].flatMap(Int.init),
                  let toc = attributes["toc"] else { continue }
            let tracks = (attributes["trackcrcs"] ?? "").split(separator: " ").compactMap { UInt32($0, radix: 16) }
            // Parity is only of use in the stride this app reads in.
            let repairable = attributes["stride"].flatMap(Int.init) == margin
            entries.append(Entry(id: attributes["id"].flatMap(Int.init) ?? 0, confidence: confidence, crc: crc, trackCRCs: tracks, toc: toc,
                                 npar: repairable ? attributes["npar"].flatMap(Int.init) : nil,
                                 syndrome: repairable ? attributes["syndrome"] : nil,
                                 parityPath: repairable ? attributes["hasparity"].flatMap { $0.isEmpty ? nil : $0 } : nil))
        }
        return entries
    }

    private static func attributes(_ tag: Substring) -> [String: String] {
        var out: [String: String] = [:]
        var rest = tag
        while let eq = rest.range(of: "=\"") {
            let name = rest[..<eq.lowerBound].trimmingCharacters(in: .whitespaces)
            guard let end = rest[eq.upperBound...].firstIndex(of: "\"") else { break }
            out[name] = String(rest[eq.upperBound..<end])
            rest = rest[rest.index(after: end)...]
        }
        return out
    }

    package enum LookupError: Error, LocalizedError {
        case notInDatabase
        case unreachable(String)

        package var errorDescription: String? {
            switch self {
            case .notInDatabase: return "The disc isn't in the CUETools database"
            case .unreachable(let why): return "The CUETools database couldn't be reached: \(why)"
            }
        }
    }

    /// The rips of exactly this disc (the same tracks and length).
    package static func lookUp(_ toc: DiscTOC) async throws -> [Entry] {
        guard let url = url(toc) else { throw LookupError.notInDatabase }
        let answer: Web.Answer
        do { answer = try await Web.get(url, timeout: 15) } catch {
            throw LookupError.unreachable(Web.why(error))
        }
        if answer.status == 404 { throw LookupError.notInDatabase }
        guard answer.status == 200 else { throw LookupError.unreachable("it answered \(answer.status)") }
        let mine = tocString(toc)
        let entries = parse(answer.data).filter { $0.toc == mine && $0.trackCRCs.count == toc.trackCount }
        if entries.isEmpty { throw LookupError.notInDatabase }
        return entries
    }

    /// Where each track's CRC is taken, in frames from the first track's start once the drive's
    /// offset is put right: the first track from the margin on, the last up to the margin and
    /// what doesn't fill a whole stride before it.
    package static func windows(_ toc: DiscTOC) -> [Range<Int>] {
        let total = toc.streamFrames
        let end = total - margin - total % margin
        return (toc.firstTrack...toc.lastTrack).compactMap { track in
            guard let span = toc.frames(ofTrack: track) else { return nil }
            let start = track == toc.firstTrack ? max(span.lowerBound, margin) : span.lowerBound
            let stop = track == toc.lastTrack ? min(span.upperBound, end) : span.upperBound
            return start < stop ? start..<stop : nil
        }
    }

    /// What comparing the rip with the database found, at the offset that matched best.
    package struct Comparison: Sendable, Equatable {
        /// Frames the tracks as read are moved by (the drive's offset, and any between pressings).
        package var offset: Int
        /// Tracks that match, with how many people's rips agree.
        package var accurate: [Int: Int]
        package var differing: [Int]
        /// The whole disc matches an entry: how many agree.
        package var wholeDisc: Int?

        package init(offset: Int, accurate: [Int: Int], differing: [Int], wholeDisc: Int?) {
            self.offset = offset
            self.accurate = accurate
            self.differing = differing
            self.wholeDisc = wholeDisc
        }
    }

    /// Compares the tracks as read with the entries at every offset within the margin, and
    /// returns the best: the whole disc matching, else the most tracks (the drive's own offset
    /// first when as good). Nil when nothing matches at any offset.
    package static func compare(_ stream: DiscStream, with entries: [Entry], preferring preferred: Int?) throws -> Comparison? {
        let toc = stream.toc
        let reach = margin - 1
        let positions = 2 * reach + 1
        let read = Set(stream.tracks)
        let tracks = Array(toc.firstTrack...toc.lastTrack)
        let windows = windows(toc)
        guard windows.count == tracks.count, !entries.isEmpty else { return nil }
        // Each track's CRC at every offset from -reach to +reach.
        var crcs: [[UInt32]?] = []
        for (track, window) in zip(tracks, windows) {
            guard read.contains(track),
                  let frames = try stream.frames(window.lowerBound - reach ..< window.upperBound + reach) else {
                crcs.append(nil)
                continue
            }
            crcs.append(CRC32.sliding(frames, first: 0, count: window.count, positions: positions))
        }
        let shifts = windows.map { CRC32.shift(bytes: $0.count * 4) }
        let order = (0..<positions).sorted { a, b in
            let oa = a - reach, ob = b - reach
            if oa == preferred { return ob != preferred }
            if ob == preferred { return false }
            return abs(oa) != abs(ob) ? abs(oa) < abs(ob) : oa < ob
        }

        func matches(at p: Int) -> [Int: Int] {
            var out: [Int: Int] = [:]
            for (k, track) in tracks.enumerated() {
                guard let crc = crcs[k]?[p] else { continue }
                let agreeing = entries.filter { $0.trackCRCs.indices.contains(k) && $0.trackCRCs[k] == crc }.map(\.confidence).max()
                if let agreeing { out[track] = agreeing }
            }
            return out
        }

        if crcs.allSatisfy({ $0 != nil }) {
            for p in order {
                var disc = crcs[0]![p]
                for k in 1..<crcs.count { disc = CRC32.multiply(shifts[k], disc) ^ crcs[k]![p] }
                if let entry = entries.filter({ $0.crc == disc }).max(by: { $0.confidence < $1.confidence }) {
                    return Comparison(offset: p - reach, accurate: Dictionary(uniqueKeysWithValues: tracks.map { ($0, entry.confidence) }),
                                      differing: [], wholeDisc: entry.confidence)
                }
            }
        }
        var best: (p: Int, found: [Int: Int])?
        for p in order {
            let found = matches(at: p)
            if found.count > (best?.found.count ?? 0) { best = (p, found) }
        }
        guard let best else { return nil }
        let differing = tracks.filter { track in best.found[track] == nil && crcs[track - toc.firstTrack] != nil }
        return Comparison(offset: best.p - reach, accurate: best.found, differing: differing, wholeDisc: nil)
    }
}

extension CTDB {
    /// What putting a rip right from the database came to.
    package enum RepairOutcome: Sendable {
        /// The repaired tracks, written beside the others, how many samples changed, and how
        /// many people's rips the disc now agrees with.
        case repaired(tracks: [Int: URL], samples: Int, confidence: Int)
        case notRepaired(String)
    }

    /// Where an entry's parity is: the database gives a whole address or a path on its server.
    /// Only the database's own hosts: the address comes from its answer, which must not send
    /// the app to a file or anywhere else on the network.
    package static func parityURL(_ path: String) -> URL? {
        guard let url = URL(string: path.hasPrefix("/") ? "http://db.cuetools.net" + path : path),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host?.lowercased(), host == "cuetools.net" || host.hasSuffix(".cuetools.net"),
              url.user == nil, url.port == nil else { return nil }
        return url
    }

    /// The CRCs of the disc and of each track, with the drive's offset put right and `fixes`
    /// applied, as the database computes them.
    package static func crcs(_ stream: DiscStream, offset: Int, fixes: [CTDBRepair.Fix]) throws -> (disc: UInt32, tracks: [UInt32])? {
        var tracks: [UInt32] = []
        var next = fixes.startIndex
        var disc: UInt32?
        for window in windows(stream.toc) {
            guard var frames = try stream.frames(window.lowerBound + offset ..< window.upperBound + offset) else { return nil }
            while next < fixes.endIndex, fixes[next].frame < window.lowerBound { next += 1 }
            while next < fixes.endIndex, fixes[next].frame < window.upperBound {
                frames[fixes[next].frame - window.lowerBound] ^= fixes[next].frameXOR
                next += 1
            }
            let crc = CRC32.checksum(frames[...])
            tracks.append(crc)
            disc = disc.map { CRC32.combine($0, crc, bytesOfB: window.count * 4) } ?? crc
        }
        return disc.map { ($0, tracks) }
    }

    /// Puts a rip right from an entry's parity: the rip's syndromes are compared with the
    /// entry's, the words that differ are found, and only when the mended disc then has the
    /// entry's CRCs (the whole disc and every track) are repaired copies of the tracks written
    /// into `folder`, as WAV. Entries with the most agreeing rips are tried first.
    package static func repair(_ stream: DiscStream, sources: [Int: URL], offset: Int, entries: [Entry],
                               into folder: URL) async throws -> RepairOutcome {
        let candidates = entries.filter { $0.parityPath != nil && ($0.npar ?? 0) >= 2 }.sorted { $0.confidence > $1.confidence }
        guard !candidates.isEmpty else { return .notRepaired("the database has no repair data for this disc") }
        let toc = stream.toc
        let rows = CTDBRepair.rows(frames: toc.streamFrames)
        guard let ours = try await Task.detached(operation: {
            try CTDBRepair.syndromes(frameCount: toc.streamFrames) { try stream.frames($0.lowerBound + offset ..< $0.upperBound + offset) }
        }).value else { return .notRepaired("the tracks as read couldn't all be opened") }
        var why = "the damage is more than the database's repair data can mend"
        for entry in candidates {
            let npar = min(entry.npar ?? 0, CTDBRepair.maxNpar)
            guard let path = entry.parityPath, let url = parityURL(path) else { continue }
            var request = URLRequest(url: url, timeoutInterval: 30)
            request.setValue("bytes=0-\(npar * CTDBRepair.stride * 2 - 1)", forHTTPHeaderField: "Range")
            let answer: Web.Answer
            do { answer = try await Web.send(request) } catch {
                why = "its repair data couldn't be fetched (\(error.localizedDescription))"
                continue
            }
            guard answer.ok, let theirs = CTDBRepair.syndromes(from: answer.data, npar: npar) else {
                why = "its repair data couldn't be fetched (it answered \(answer.status))"
                continue
            }
            // The first column's must be what the lookup said, or the data is for another rip.
            if let given = entry.syndrome.flatMap({ Data(base64Encoded: $0) }),
               let first = CTDBRepair.syndromes(from: given, npar: min(npar, given.count / 2), columns: 1),
               Array(theirs.values.prefix(first.npar)) != first.values { continue }
            guard let fixes = CTDBRepair.fixes(ours: ours, theirs: theirs, rows: rows), !fixes.isEmpty else { continue }
            // Every fix must land in a track that was read.
            let placed = fixes.map { fix -> (track: Int, frame: Int, xor: UInt32)? in
                let read = fix.frame + offset
                guard let track = stream.tracks.first(where: { stream.range(of: $0)?.contains(read) == true }),
                      let span = stream.range(of: track), sources[track] != nil else { return nil }
                return (track, read - span.lowerBound, fix.frameXOR)
            }
            guard placed.allSatisfy({ $0 != nil }) else { continue }
            guard let mended = try await Task.detached(operation: { try crcs(stream, offset: offset, fixes: fixes) }).value,
                  mended.disc == entry.crc, mended.tracks == entry.trackCRCs else { continue }
            var written: [Int: URL] = [:]
            for (track, changes) in Dictionary(grouping: placed.compactMap { $0 }, by: \.track) {
                guard let source = sources[track] else { continue }
                let file = try CDAudioFile(source)
                var frames = try file.frames(from: 0, count: file.frameCount)
                for change in changes where frames.indices.contains(change.frame) { frames[change.frame] ^= change.xor }
                let url = folder.appendingPathComponent("Track \(track) repaired.wav")
                try CDAudioFile.writeWAV(frames, to: url)
                written[track] = url
            }
            let samples = Set(fixes.map(\.word)).count
            return .repaired(tracks: written, samples: samples, confidence: entry.confidence)
        }
        return .notRepaired(why)
    }
}

/// Checks a rip against the CUETools database, as AccurateRip does against its own: it knows
/// many discs AccurateRip doesn't, and checks the whole disc at once. Finds the drive's offset
/// by itself (and another pressing's), so it works on a drive used for the first time too.
package struct CTDBCheck: RipChecker {
    package init() {}
    package let id = "ctdb"
    package let name = "CUETools Database"
    package let summary = "Checks the ripped disc against other people's rips in the CUETools database (db.cuetools.net)."
    package let version = "1.1.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.cds
    package let about = """
        After each disc, the tracks as the drive read them are compared with the rips of the same \
        disc in the CUETools database, as with AccurateRip. It knows many discs AccurateRip doesn't \
        and finds the drive's read offset by itself. Discs nobody has ripped before aren't in it. \
        A track read wrong can be put right from the database's repair data, when the damage is \
        small enough (up to about half a second in one place) and the mended disc then matches \
        the other rips exactly. Only the disc's table of contents is sent, and nothing at all for \
        a disc AccurateRip has already confirmed track by track.
        """
    package var settings: [PluginSetting] {
        [PluginSetting(key: "repair", title: "Repair read errors from the database",
                       help: "When a ripped disc differs from the other rips, put the wrong samples right from the database's repair data, if the mended disc then matches exactly.",
                       kind: .toggle(default: true))]
    }

    /// The status note for a lookup that gave no rips to compare with.
    package static func note(for error: any Error) -> String? {
        if case CTDB.LookupError.unreachable(let why) = error { return "CTDB: not checked (\(why))" }
        return (error as? LocalizedError)?.errorDescription.map { "CTDB: " + $0.prefix(1).lowercased() + $0.dropFirst() }
    }

    /// AccurateRip is asked first; a disc it confirms track by track isn't told here as well.
    package var secondOpinion: Bool { true }
    package var service: String? { "CUETools" }

    package func check(_ disc: RippedDisc) async -> RipReport {
        guard let toc = disc.toc, !disc.tracks.isEmpty else { return RipReport() }
        let entries: [CTDB.Entry]
        do { entries = try await CTDB.lookUp(toc) } catch {
            return RipReport(note: Self.note(for: error))
        }
        let preferred = disc.corrected ? 0 : await AccurateRipCheck().knownOffset(of: disc.drive)
        let sources = Dictionary(disc.tracks.map { ($0.number, $0.source) }, uniquingKeysWith: { a, _ in a })
        let found: CTDB.Comparison?
        do {
            found = try await Task.detached {
                try CTDB.compare(try DiscStream(toc: toc, sources: sources), with: entries, preferring: preferred)
            }.value
        } catch {
            return RipReport(note: "CTDB: the tracks as read couldn't be opened (\(error.localizedDescription))")
        }
        guard let found else {
            return RipReport(note: "CTDB: no track matches (perhaps another pressing of the disc)")
        }
        var repairNote = ""
        // Damaged tracks are put right from the database where that can be done exactly.
        if !found.differing.isEmpty, let folder = disc.repairFolder, stored.bool("repair") {
            let outcome: CTDB.RepairOutcome
            do {
                outcome = try await CTDB.repair(try DiscStream(toc: toc, sources: sources), sources: sources,
                                                offset: found.offset, entries: entries, into: folder)
            } catch {
                outcome = .notRepaired(error.localizedDescription)
            }
            switch outcome {
            case .repaired(let tracks, let samples, let confidence):
                let which = tracks.keys.sorted().map(String.init)
                let list = which.count == 1 ? "track \(which[0])" : "tracks " + which.dropLast().joined(separator: ", ") + " and " + which.last!
                let people = confidence == 1 ? "one other rip" : "\(confidence) other rips"
                return RipReport(note: "CTDB: repaired \(samples == 1 ? "1 sample" : "\(samples) samples") in \(list); the whole disc now matches \(people)",
                                 repaired: tracks)
            case .notRepaired(let why):
                repairNote = " (not repaired: \(why))"
            }
        }
        let checked = found.accurate.count + found.differing.count
        let agree = found.wholeDisc ?? found.accurate.values.min() ?? 0
        let people = agree == 1 ? "one other rip agrees" : "\(agree) other rips agree"
        let note = found.differing.isEmpty
            ? "CTDB: \(found.wholeDisc != nil ? "the whole disc is" : checked == 1 ? "the track is" : "all \(checked) tracks") accurate (\(people))"
            : "CTDB: \(found.accurate.count) of \(checked) tracks accurate" + repairNote
        let problems = found.differing.map { track in
            RipProblem(track: track, message: "Track \(track) doesn't match the CUETools database, where other rips of this disc agree on it: "
                + AccurateRipCheck.readErrors(carefully: disc.carefullyRead.contains(track)))
        }
        return RipReport(problems: problems, note: note, matched: Set(found.accurate.keys))
    }
}
