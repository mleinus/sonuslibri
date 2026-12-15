import Foundation

/// What is said when a disc's rip ends and its checks found something: in the Mac's alert as
/// text, and on the web page with a row for each track in doubt.
package struct DiscReport: Codable, Hashable, Sendable {
    /// The book the disc went into.
    package var book: UUID
    package var disc: Int
    package var level: DiscCheck.Level
    /// "Disc 1 may have read errors".
    package var title: String
    /// What the tracks in doubt have in common, before they are listed.
    package var intro: String
    package var tracks: [TrackCheck]
    /// The tracks in words, those with the same finding together: "Tracks 14 and 15 don't
    /// match AccurateRip or CUETools.", then `general`.
    package var lines: [String]
    /// What was found of no single track, said as it is.
    package var general: [String]
    /// What to do about it: clean the disc and import it again.
    package var advice: String

    /// The alert's message where the report can't be drawn as rows.
    package var text: String { (lines + [advice]).joined(separator: "\n") }

    /// The report of a disc imported into `book`, from its check. `skipped`, some of its tracks
    /// couldn't be read at all; `general`, what was found of no single track.
    package init(book: UUID, disc: Int, check: DiscCheck, skipped: Bool, general: [String] = []) {
        let tracks = check.tracks ?? []
        self.book = book
        self.disc = disc
        level = check.level
        self.tracks = tracks
        let differ = tracks.contains { $0.services.contains { $0.verdict == .differs } }
        let found = tracks.contains { !$0.found.isEmpty }
        title = skipped ? "Some tracks of disc \(disc) couldn't be imported"
            : tracks.contains(where: \.severe) ? "Disc \(disc) wasn't read completely"
            : "Disc \(disc) may have read errors"
        intro = differ && found ? "These tracks may be missing sound or don't match other people's rips of the disc:"
            : differ ? "These tracks don't match other people's rips of the disc:"
            : "These tracks may be missing sound:"
        self.general = general
        lines = Self.sentences(tracks) + general
        advice = skipped ? "They may be on a dirty, scratched or partly unreadable part of the disc. Clean the disc and import it again."
            : !tracks.isEmpty && tracks.allSatisfy(\.carefully) ? "They were already read carefully. Clean the disc and import it again."
            : "Clean the disc and import it again."
    }

    /// One sentence for each finding, its tracks together, in the order of their first track.
    static func sentences(_ tracks: [TrackCheck]) -> [String] {
        var said: [(what: String, tracks: [Int])] = []
        func add(_ what: String, _ track: Int) {
            if let i = said.firstIndex(where: { $0.what == what }) { said[i].tracks.append(track) }
            else { said.append((what, [track])) }
        }
        for track in tracks {
            let differing = track.services.filter { $0.verdict == .differs }.map(\.service)
            if !differing.isEmpty { add("match " + differing.joined(separator: " or "), track.track) }
            for finding in track.found { add(finding, track.track) }
        }
        return said.map { item in
            let one = item.tracks.count == 1
            let who = (one ? "Track " : "Tracks ") + list(item.tracks.map(String.init))
            if item.what.hasPrefix("match ") { return "\(who) \(one ? "doesn't" : "don't") \(item.what)." }
            if item.what == "couldn't be read" { return "\(who) couldn't be read." }
            return "\(who): \(item.what)."
        }
    }

    /// "14", "14 and 15", "3, 4 and 5".
    static func list(_ items: [String]) -> String {
        items.count < 2 ? items.joined() : items.dropLast().joined(separator: ", ") + " and " + items.last!
    }
}
