import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking // URLSession on Linux and Windows
#endif
import AudiobookCore

/// A CD lookup service the person can add, turn off and order in Settings.
package struct DiscService: Codable, Identifiable, Hashable, Sendable {
    package enum Kind: String, Codable, CaseIterable, Identifiable {
        case musicBrainz = "MusicBrainz"
        case cddb = "CDDB"
        package var id: String { rawValue }
        package var exampleAddress: String {
            self == .musicBrainz ? "https://musicbrainz.org/ws/2" : "https://gnudb.gnudb.org/~cddb/cddb.cgi"
        }
    }

    package var id = UUID()
    package var kind: Kind
    package var name: String
    package var address: String
    /// The email address a CDDB server's greeting carries. gnudb answers only greetings with
    /// one; left blank, a generic greeting is sent. It goes to this server only.
    package var greeting: String = ""
    package var enabled = true

    package static var defaults: [DiscService] {
        [DiscService(kind: .musicBrainz, name: "MusicBrainz", address: Kind.musicBrainz.exampleAddress),
         freedb,
         DiscService(kind: .cddb, name: "gnudb", address: Kind.cddb.exampleAddress)]
    }

    /// dBpoweramp's copy of the freedb CDDB data: answers without an email address, over http only.
    package static var freedb: DiscService {
        DiscService(kind: .cddb, name: "freedb (dBpoweramp)", address: "http://freedb.dbpoweramp.com/~cddb/cddb.cgi")
    }

    package init(id: UUID = UUID(), kind: Kind, name: String, address: String, greeting: String = "", enabled: Bool = true) {
        self.id = id
        self.kind = kind
        self.name = name
        self.address = address
        self.greeting = greeting
        self.enabled = enabled
    }
}

/// Asking MusicBrainz and CDDB servers about a disc.
extension DiscLookup {
    package static func lookup(_ toc: DiscTOC, services: [DiscService],
                       trying: @escaping @Sendable (String) async -> Void = { _ in }) async -> (matches: [DiscMatch], attempts: [Attempt]) {
        var attempts: [Attempt] = []
        for service in services where service.enabled {
            await trying(service.name)
            do {
                let found = service.kind == .musicBrainz ? try await musicBrainz(toc, service) : try await cddb(toc, service)
                attempts.append(Attempt(service: service.name, outcome: found.isEmpty ? "doesn't know this disc" : "found it"))
                if !found.isEmpty { return (found, attempts) }
            } catch {
                attempts.append(Attempt(service: service.name, outcome: error.localizedDescription))
            }
        }
        return ([], attempts)
    }

    // MARK: MusicBrainz

    package static func musicBrainz(_ toc: DiscTOC, _ service: DiscService) async throws -> [DiscMatch] {
        let base = service.address.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: "\(base)/discid/\(toc.musicBrainzID)?toc=\(toc.tocQuery)&inc=artist-credits+recordings&fmt=json")
        else { throw MessageError(message: "The address isn't valid.") }
        let answer = try await Web.get(url, timeout: 15, retryWhenBusy: true)
        let (data, status) = (answer.data, answer.status)
        if status == 404 { return [] }
        guard (200..<300).contains(status) else { throw MessageError(message: "answered \(status)") }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        return parseMusicBrainz(json, discID: toc.musicBrainzID, trackCount: toc.trackCount, service: service.name)
    }

    package static func parseMusicBrainz(_ json: [String: Any], discID: String, trackCount: Int, service: String) -> [DiscMatch] {
        var out: [DiscMatch] = []
        for release in json["releases"] as? [[String: Any]] ?? [] {
            let media = release["media"] as? [[String: Any]] ?? []
            let medium = media.first { m in (m["discs"] as? [[String: Any]] ?? []).contains { $0["id"] as? String == discID } }
                ?? media.first { ($0["track-count"] as? Int) == trackCount }
                ?? media.first
            let tracks = (medium?["tracks"] as? [[String: Any]] ?? []).map { $0["title"] as? String ?? "" }
            let artist = (release["artist-credit"] as? [[String: Any]] ?? [])
                .map { ($0["name"] as? String ?? "") + ($0["joinphrase"] as? String ?? "") }
                .joined().trimmingCharacters(in: .whitespaces)
            let several = media.count > 1
            var match = DiscMatch(service: service, album: release["title"] as? String ?? "", artist: artist,
                                  year: BookLookup.year(in: release["date"] as? String),
                                  discNumber: several ? medium?["position"] as? Int : nil,
                                  discCount: several ? media.count : nil, tracks: tracks)
            match.language = BookLanguage.code(from: (release["text-representation"] as? [String: Any])?["language"] as? String)
            if !out.contains(where: { $0.album == match.album && $0.artist == match.artist && $0.tracks == match.tracks && $0.discNumber == match.discNumber }) {
                out.append(match)
            }
        }
        return out
    }

    // MARK: CDDB

    package struct CDDBEntry: Hashable {
        package var category: String
        package var discID: String
        package var title: String

        package init(category: String, discID: String, title: String) {
            self.category = category
            self.discID = discID
            self.title = title
        }
    }

    package static func cddb(_ toc: DiscTOC, _ service: DiscService) async throws -> [DiscMatch] {
        let query = "cddb+query+\(toc.cddbID)+\(toc.cddbOffsets.count)+" + toc.cddbOffsets.map(String.init).joined(separator: "+") + "+\(toc.cddbLeadout / 75)"
        let entries = try parseCDDBQuery(try await cddbCommand(service, query),
                                         hasEmail: service.greeting.contains("@"))
        var out: [DiscMatch] = []
        for entry in entries.prefix(5) {
            let record = try await cddbCommand(service, "cddb+read+\(entry.category)+\(entry.discID)")
            // An enhanced CD's record names its data track too: only the audio tracks are kept.
            if var match = parseXMCD(record, service: service.name) {
                match.tracks = Array(match.tracks.prefix(toc.trackCount))
                out.append(match)
            }
        }
        return out
    }

    /// How the app names itself to CDDB servers. gnudb refuses short, generic program names
    /// ("AudiobookMaker 1.0", from before the app was named SonusLibri, got "500 Unknown application") and asks for a long, descriptive
    /// name with a full version, like "PortoBigCDPlayer v2.5.0" (gnudb.org/howtognudb.php).
    package static func hello(_ greeting: String) -> String {
        let text = greeting.trimmingCharacters(in: .whitespaces)
        let parts = text.split(separator: "@", maxSplits: 1).map(String.init)
        let user = parts.count == 2 ? parts[0] : (text.isEmpty ? "sonuslibri" : text)
        let host = parts.count == 2 ? parts[1] : "localhost"
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._")
        return [user, host, clientName, clientVersion].map { $0.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0 }
            .joined(separator: "+")
    }

    private static func cddbCommand(_ service: DiscService, _ command: String) async throws -> String {
        let base = service.address.trimmingCharacters(in: .whitespaces)
        let joiner = base.contains("?") ? "&" : "?"
        guard let url = URL(string: "\(base)\(joiner)cmd=\(command)&hello=\(hello(service.greeting))&proto=6")
        else { throw MessageError(message: "The address isn't valid.") }
        let answer = try await Web.get(url, timeout: 15, retryWhenBusy: true)
        let (data, status) = (answer.data, answer.status)
        guard (200..<300).contains(status) else { throw MessageError(message: "answered \(status)") }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
    }

    package static func parseCDDBQuery(_ text: String, hasEmail: Bool = false) throws -> [CDDBEntry] {
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let first = lines.first, let code = Int(first.prefix(3)) else { throw MessageError(message: "gave no answer") }
        func entry(_ line: Substring) -> CDDBEntry? {
            let parts = line.split(separator: " ", maxSplits: 2).map(String.init)
            return parts.count == 3 ? CDDBEntry(category: parts[0], discID: parts[1], title: parts[2]) : nil
        }
        var entries: [CDDBEntry] = []
        switch code {
        case 200: entries = entry(first.dropFirst(4)).map { [$0] } ?? []
        case 210, 211: entries = lines.dropFirst().prefix { $0 != "." }.compactMap { entry(Substring($0)) }
        case 202: return []
        default: throw MessageError(message: "answered \"\(first)\"")
        }
        // gnudb lists one "500 Unknown application / developer email" entry instead of the
        // matches when it won't answer this program: without an email address in the greeting,
        // or when it doesn't accept the program's name.
        if entries.contains(where: { $0.title.hasPrefix("500 ") }) {
            throw MessageError(message: hasEmail
                ? "refused this app (\"Unknown application\") although an email address was given; it may answer later"
                : "only answers programs that give an email address: add one to it in Settings → CDs, or leave it to be skipped")
        }
        return entries
    }

    /// An xmcd record from "cddb read": DTITLE "Artist / Album", DYEAR and TTITLEn, each
    /// possibly split over several lines.
    package static func parseXMCD(_ text: String, service: String) -> DiscMatch? {
        let lines = text.components(separatedBy: .newlines)
        guard let first = lines.first, first.hasPrefix("210") else { return nil }
        var values: [String: String] = [:]
        for line in lines.dropFirst() where !line.hasPrefix("#") {
            guard let eq = line.firstIndex(of: "=") else { continue }
            values[String(line[..<eq]), default: ""] += String(line[line.index(after: eq)...])
        }
        let title = values["DTITLE"] ?? ""
        let pieces = title.components(separatedBy: " / ")
        let artist = pieces.count > 1 ? pieces[0] : ""
        let album = pieces.count > 1 ? pieces.dropFirst().joined(separator: " / ") : title
        var tracks: [String] = []
        var n = 0
        while let name = values["TTITLE\(n)"] { tracks.append(name); n += 1 }
        guard !album.isEmpty || !tracks.isEmpty else { return nil }
        let disc = DiscMatch.discNumber(in: album)
        return DiscMatch(service: service, album: album, artist: artist, year: values["DYEAR"].flatMap { Int($0.trimmingCharacters(in: .whitespaces)) },
                         discNumber: disc?.number, discCount: disc?.count, tracks: tracks)
    }
}
