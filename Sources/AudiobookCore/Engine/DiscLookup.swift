import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking // URLSession on Linux and Windows
#endif

/// An audio CD's table of contents: where each track starts, in CD frames (75 a second),
/// counted the way disc lookups count them (the first track usually at 150, after the
/// two-second lead-in).
package struct DiscTOC: Hashable, Sendable, Codable {
    package var firstTrack: Int
    /// Where the audio tracks start, counted from the lead-in.
    package var offsets: [Int]
    /// Where the audio ends: the first session's lead-out.
    package var leadout: Int
    /// On an enhanced CD, where the data track after the audio starts, and where the whole disc
    /// ends (its last session's lead-out). The disc databases count these differently (#5).
    package var dataTrack: Int? = nil
    package var discLeadout: Int? = nil

    package var lastTrack: Int { firstTrack + offsets.count - 1 }
    package var trackCount: Int { offsets.count }

    /// Stereo frames (samples) in a sector of 1/75 s.
    package static let framesPerSector = 588

    /// Where a track is, in sectors as the drive reads them: the table counts from the lead-in,
    /// so the first sector a drive can read (logical block 0) is block 150.
    package func sectors(ofTrack track: Int) -> Range<Int>? {
        blocks(ofTrack: track).map { $0.lowerBound - 150 ..< $0.upperBound - 150 }
    }

    /// The sectors a drive can read on the disc (up to the lead-out).
    package var readableSectors: Int { leadout - 150 }

    /// A track's length by the table: from its start to the next track's start (or the lead-out).
    package func seconds(ofTrack track: Int) -> Double? {
        blocks(ofTrack: track).map { Double($0.count) / 75 }
    }

    /// Where a track is in a stream of the disc's tracks, in frames from the first track's start
    /// (a rip's tracks laid end to end, as AccurateRip checks them).
    package func frames(ofTrack track: Int) -> Range<Int>? {
        blocks(ofTrack: track).map { ($0.lowerBound - offsets[0]) * Self.framesPerSector ..< ($0.upperBound - offsets[0]) * Self.framesPerSector }
    }

    /// Frames in that stream from the first track's start to the lead-out.
    package var streamFrames: Int { (leadout - offsets[0]) * Self.framesPerSector }

    private func blocks(ofTrack track: Int) -> Range<Int>? {
        let i = track - firstTrack
        guard offsets.indices.contains(i) else { return nil }
        return offsets[i] ..< (i + 1 < offsets.count ? offsets[i + 1] : leadout)
    }

    /// From the .TOC.plist macOS shows at the top of a mounted audio CD: the audio tracks of
    /// its first session, and on an enhanced CD the data track of the session after it (which
    /// the disc IDs count in their own ways).
    /// Checked against a real disc (an audiobook's CD 1): its table and its track
    /// lengths give the same offsets, and freedb knows the disc by them.
    package static func parse(_ data: Data) -> DiscTOC? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let sessions = (plist["Sessions"] as? [[String: Any]])?
                .sorted(by: { ($0["Session Number"] as? Int ?? 0) < ($1["Session Number"] as? Int ?? 0) }),
              let first = sessions.first,
              let leadout = first["Leadout Block"] as? Int,
              let tracks = first["Track Array"] as? [[String: Any]] else { return nil }
        let audio = tracks.filter { ($0["Data"] as? Bool) != true }
            .compactMap { t -> (point: Int, start: Int)? in
                guard let p = t["Point"] as? Int, let s = t["Start Block"] as? Int else { return nil }
                return (p, s)
            }
            .sorted { $0.point < $1.point }
        guard let firstPoint = audio.first?.point, let firstStart = audio.first?.start else { return nil }
        // macOS writes the blocks already counted from the lead-in (the first track at 150, as on
        // a real disc), so they are used as they are. Adding the lead-in again shifted every
        // offset by two seconds and made every disc ID wrong. A table counted from 0 instead
        // (first track below 150) still gets the lead-in added.
        let lead = firstStart < 150 ? 150 : 0
        var toc = DiscTOC(firstTrack: firstPoint, offsets: audio.map { $0.start + lead }, leadout: leadout + lead)
        let lastPoint = audio.last?.point ?? firstPoint
        if let later = sessions.dropFirst().last, let end = later["Leadout Block"] as? Int,
           let data = sessions.dropFirst().flatMap({ $0["Track Array"] as? [[String: Any]] ?? [] })
               .filter({ ($0["Data"] as? Bool) == true && ($0["Point"] as? Int ?? 0) > lastPoint })
               .min(by: { ($0["Point"] as? Int ?? 0) < ($1["Point"] as? Int ?? 0) }),
           let start = data["Start Block"] as? Int, start > leadout {
            toc.dataTrack = start + lead
            toc.discLeadout = end + lead
        }
        return toc
    }

    /// Between the audio's end and an enhanced CD's data track: the first session's lead-out
    /// (6,750 sectors), the next one's lead-in (4,500) and the data track's pregap (150).
    package static let sessionGap = 11_400

    /// Where MusicBrainz takes the audio to end: on an enhanced CD, the data track's start less
    /// the gap between the sessions (as libdiscid counts it), else the lead-out.
    package var musicBrainzLeadout: Int { dataTrack.map { $0 - Self.sessionGap } ?? leadout }

    /// The track starts and the end as CDDB (and AccurateRip's CDDB ID) count them: an
    /// enhanced CD's data track is one more track, and the disc ends after it.
    package var cddbOffsets: [Int] { offsets + [dataTrack].compactMap { $0 } }
    package var cddbLeadout: Int { discLeadout ?? leadout }

    /// From the tracks' lengths when the disc's own table can't be read: tracks back to back
    /// after the lead-in. Close enough for MusicBrainz's search by track lengths.
    package static func fromDurations(_ seconds: [Double]) -> DiscTOC {
        var offsets: [Int] = []
        var at = 150
        for s in seconds {
            offsets.append(at)
            at += Int((s * 75).rounded())
        }
        return DiscTOC(firstTrack: 1, offsets: offsets, leadout: at)
    }

    /// MusicBrainz's disc ID: SHA-1 of the first and last track numbers, the lead-out and 99
    /// track offsets as hex, in a URL-safe Base64.
    package var musicBrainzID: String {
        var text = String(format: "%02X%02X%08X", firstTrack, lastTrack, musicBrainzLeadout)
        for n in 1...99 {
            text += String(format: "%08X", n >= firstTrack && n <= lastTrack ? offsets[n - firstTrack] : 0)
        }
        return SHA1.hash(Data(text.utf8)).base64EncodedString()
            .replacingOccurrences(of: "+", with: ".")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "-")
    }

    /// The CDDB (freedb) disc ID: digit sums of the track start seconds, the playing length and
    /// the track count.
    package var cddbID: String {
        func digitSum(_ value: Int) -> Int {
            var n = value, sum = 0
            while n > 0 { sum += n % 10; n /= 10 }
            return sum
        }
        let starts = cddbOffsets
        let n = starts.reduce(0) { $0 + digitSum($1 / 75) }
        let t = cddbLeadout / 75 - (starts.first ?? 150) / 75
        return String(format: "%08x", ((n % 0xff) << 24) | (t << 8) | starts.count)
    }

    /// "first+last+leadout+offsets…", MusicBrainz's toc parameter.
    package var tocQuery: String { ([firstTrack, lastTrack, musicBrainzLeadout] + offsets).map(String.init).joined(separator: "+") }

    /// Identifies the disc in the library's list of imported CDs.
    package var key: String { musicBrainzID }

    package init(firstTrack: Int, offsets: [Int], leadout: Int, dataTrack: Int? = nil, discLeadout: Int? = nil) {
        self.firstTrack = firstTrack
        self.offsets = offsets
        self.leadout = leadout
        self.dataTrack = dataTrack
        self.discLeadout = discLeadout
    }
}

/// What a lookup service knows about a disc.
package struct DiscMatch: Identifiable, Hashable, Sendable, Codable {
    package var id = UUID()
    package var service: String
    package var album: String
    package var artist: String
    package var year: Int?
    package var discNumber: Int?
    package var discCount: Int?
    package var tracks: [String]
    /// Language code of the release's text, when the service records it (MusicBrainz does).
    package var language: String? = nil

    /// The album without a disc marker like " (Disc 2)" or ", CD 3": the book's title.
    package var bookTitle: String { Self.stripDisc(album) }

    package var label: String {
        var text = album.isEmpty ? "Unknown Album" : album
        if !artist.isEmpty { text += " — \(artist)" }
        var extras: [String] = []
        if let discNumber, let discCount, discCount > 1, !album.lowercased().contains("disc"), !album.lowercased().contains("cd") {
            extras.append("Disc \(discNumber) of \(discCount)")
        }
        if let year { extras.append(String(year)) }
        extras.append(service)
        return text + " (" + extras.joined(separator: ", ") + ")"
    }

    /// A title in comparable form, without its disc marker: "Myrskylyhty CD03" and "Myrskylyhty" match.
    package static func titleKey(_ title: String) -> String {
        stripDisc(title).lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// The album without the disc marker it ends with ("Saga, CD 3" → "Saga"); a title that
    /// is only a marker ("Disc 1") stays as it is.
    package static func stripDisc(_ album: String) -> String {
        guard let marker = DiscMarker.find(in: album, last: true) else { return album }
        let rest = album[..<marker.range.lowerBound].trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? album : rest
    }

    /// The disc number (and count) an album name ends with, like "Book (Disc 2 of 9)".
    package static func discNumber(in album: String) -> (number: Int, count: Int?)? {
        DiscMarker.find(in: album, last: true).map { ($0.number, $0.count) }
    }

    package init(id: UUID = UUID(), service: String, album: String, artist: String, year: Int? = nil, discNumber: Int? = nil, discCount: Int? = nil, tracks: [String], language: String? = nil) {
        self.id = id
        self.service = service
        self.album = album
        self.artist = artist
        self.year = year
        self.discNumber = discNumber
        self.discCount = discCount
        self.tracks = tracks
        self.language = language
    }
}

package enum DiscLookup {
    package struct Attempt: Hashable, Sendable {
        package var service: String
        package var outcome: String

        package init(service: String, outcome: String) {
            self.service = service
            self.outcome = outcome
        }
    }

    /// Asks each turned-on service in order and stops at the first that knows the disc.
    /// Asks the disc information plugins in order and stops at the first that knows the disc;
    /// what each answered is kept.
    package static func lookup(_ toc: DiscTOC, providers: [any DiscInfoProvider],
                               trying: @escaping @Sendable (String) async -> Void = { _ in }) async -> DiscLookupResult {
        var attempts: [Attempt] = []
        for provider in providers {
            let result = await provider.lookUp(toc, trying: trying)
            attempts += result.attempts
            if !result.matches.isEmpty { return DiscLookupResult(matches: result.matches, attempts: attempts) }
        }
        return DiscLookupResult(matches: [], attempts: attempts)
    }

    package static let clientName = "SonusLibriForMac"
    package static var clientVersion: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        var parts = short.split(separator: ".").map(String.init)
        while parts.count < 3 { parts.append("0") }
        return "v" + parts.joined(separator: ".")
    }

    /// The greeting's "user+host+program+version": the email address split at @, or a generic one.
}
