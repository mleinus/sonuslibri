import Foundation
import Hummingbird
import AudiobookCore
import AudiobookEngine

/// The drives, the disc being set up for importing, and the discs whose rip was cut short.
struct DiscsView: Encodable {
    struct Drive: Encodable {
        var name: String
        /// The drive's read offset in samples, when known.
        var offset: Int?
        /// What Settings says of the offset: "remembered", "looking it up…".
        var note: String
    }

    struct Track: Encodable {
        var number: Int
        var name: String
        var include: Bool
    }

    struct Match: Encodable {
        var id: UUID
        var service: String
        var album: String
        var artist: String
        var year: Int?
        var discNumber: Int?
        var discCount: Int?
    }

    struct Edition: Encodable {
        var id: String
        var source: String
        var title: String
        var author: String
        var narrator: String?
        var year: Int?
    }

    /// The disc in the drive as worked out so far, and what was chosen for it.
    struct Session: Encodable {
        var disc: String
        var tracks: [Track]
        /// Still reading the disc or asking about it; `trying` names the service being asked.
        var working: Bool
        var trying: String?
        var matches: [Match]
        var chosen: UUID?
        /// "new" or the id of the book the disc goes into.
        var target: String
        var title: String
        var author: String
        var narrator: String
        var number: Int
        var discCount: String
        /// The discs the book it goes into has already, and those being read for it now.
        var done: [Int]
        var ripping: [Int]
        var discLabel: String
        var editions: [Edition]
        var edition: String?
        var findingEditions: Bool
        var editionNote: String?
        var hasCover: Bool
        var audio: AudioSettings
        var lossless: Bool
        var asSingleFile: Bool
        var music: Bool
        var unattended: Bool
        var importing: Bool
        var canImport: Bool
        var error: String?
        var askAgain: Bool
        var askAgainText: String
    }

    struct Waiting: Encodable {
        var key: String
        var label: String
        var progress: String
        var book: UUID
    }

    /// The set being imported: its book and the discs still to go. Each next disc of it is
    /// ripped by itself when it goes in.
    struct DiscSet: Encodable {
        var book: UUID
        var remaining: [Int]
        /// How many discs the set has, when that is known.
        var count: Int?
        /// The discs already in the book, and those being read now (in any drive).
        var done: [Int]
        var ripping: [Int]
    }

    var drives: [Drive]
    var session: Session?
    var set: DiscSet?
    var waiting: [Waiting]
    /// The status display's two lines when nothing runs: the disc in the drive, or the one to insert next.
    var lines: [String]?

    enum CodingKeys: String, CodingKey { case drives, session, set, waiting, lines }

    // No disc is said as null: a page tells "no disc" from "not told".
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(drives, forKey: .drives)
        try container.encode(session, forKey: .session)
        try container.encode(set, forKey: .set)
        try container.encode(waiting, forKey: .waiting)
        try container.encode(lines, forKey: .lines)
    }
}

struct DrivesView: Encodable {
    var drives: [DriveState]
}

extension EngineServer {
    func discsView() -> DiscsView {
        guard options.discs else { return DiscsView(drives: [], session: nil, set: nil, waiting: [], lines: nil) }
        let session = engine.cdImport
        let reading = engine.reservedDiscs(of: session.targetBook?.id)
        let shown = session.cd.map { cd in
            DiscsView.Session(
                disc: cd.shownName, tracks: session.tracks.map { .init(number: $0.number, name: $0.name, include: $0.include) },
                working: session.working, trying: session.trying,
                matches: session.matches.map { .init(id: $0.id, service: $0.service, album: $0.album, artist: $0.artist, year: $0.year, discNumber: $0.discNumber, discCount: $0.discCount) },
                chosen: session.chosen, target: session.target, title: session.title, author: session.author, narrator: session.narrator,
                number: session.disc, discCount: session.discCountText, done: (session.targetBook?.importedDiscs ?? []).subtracting(reading).sorted(), ripping: reading.sorted(), discLabel: session.discLabel,
                editions: session.editions.map { .init(id: $0.id, source: $0.source, title: $0.title, author: $0.author, narrator: $0.narrator, year: $0.year) },
                edition: session.edition, findingEditions: session.findingEditions, editionNote: session.editionNote, hasCover: session.cover != nil,
                audio: session.settings, lossless: session.lossless, asSingleFile: session.asSingleFile, music: session.music, unattended: session.unattended,
                importing: session.importing, canImport: session.canImport,
                error: session.errorText, askAgain: session.askAgain, askAgainText: session.askAgainText)
        }
        return DiscsView(
            drives: AppSettings.shared.drives.map { .init(name: $0.name, offset: $0.offset, note: $0.note) },
            session: shown,
            set: session.setBook.map { id in
                let book = engine.data.books.first { $0.id == id }
                let ripping = engine.reservedDiscs(of: id)
                return .init(book: id, remaining: session.setRemaining, count: book?.discCount,
                             done: (book?.importedDiscs ?? []).subtracting(ripping).sorted(), ripping: ripping.sorted())
            },
            waiting: engine.waitingRips.map { .init(key: $0.discKey, label: $0.label, progress: $0.progress, book: $0.bookID) },
            lines: session.driveLines.map { [$0.0, $0.1] })
    }

    /// Importing CDs: what the Import CD window does on the Mac, from a page.
    func addDiscRoutes(to router: Router<ServerContext>) {
        router.get("/api/drives") { [self] _, _ in
            // Asking each drive takes a moment: not on the main thread.
            let ask = options.drives
            return try json(DrivesView(drives: await Task.detached { ask() }.value))
        }

        /// The session with a disc in the drive; said in words when there is none.
        @MainActor func withDisc(_ asked: Asked) throws -> CDImportSession {
            guard asked.server.options.discs else { throw Asked.cannot("This program isn't watching any disc drive.") }
            let session = asked.engine.cdImport
            // A disc whose rip ended is set aside; asked about again, it is looked at anew.
            if session.cd == nil { session.refresh() }
            guard session.cd != nil else { throw Asked.cannot("There is no audio CD in the drive.") }
            return session
        }

        action(router, "/api/discs/session") { asked in
            let session = try withDisc(asked)
            if asked.has("disc") {
                let number = try asked.int("disc")
                try Asked.check(number, "disc", in: 1...999)
                session.choose(disc: number)
            }
            if let count = asked.body["discCount"] {
                // As text (the page's field) or as a number: either way a count a set can have.
                let text = (count as? String)?.trimmingCharacters(in: .whitespaces)
                if count is NSNull || text == "" { session.discCountText = "" } else {
                    let number = try text.map { Int($0) ?? 0 } ?? asked.int("discCount")
                    try Asked.check(number, "discCount", in: 1...999)
                    session.discCountText = String(number)
                }
            }
            if asked.has("target") {
                let target = try asked.string("target")
                if target != CDImportSession.newBook { _ = try asked.book(try asked.id("target")) }
                session.target = target
            }
            if asked.has("title") { session.title = try asked.string("title") }
            if asked.has("author") { session.author = try asked.string("author") }
            if asked.has("narrator") { session.narrator = try asked.string("narrator") }
            if asked.body["chosen"] is NSNull { session.chosenByPerson = nil } else if asked.has("chosen") {
                let id = try asked.id("chosen")
                guard session.matches.contains(where: { $0.id == id }) else { throw Asked.missing("That isn't one of the names found for this disc.") }
                session.chosenByPerson = id
            }
            if asked.body["edition"] is NSNull { session.edition = nil } else if asked.has("edition") {
                let id = try asked.string("edition")
                guard id == CDImportSession.noEdition || session.editions.contains(where: { $0.id == id }) else { throw Asked.missing("That isn't one of the CD sets found.") }
                session.edition = id
            }
            // Discs are ripped as audiobooks only for now (owner, December 2026): "music" isn't
            // taken (`session.music = try asked.bool("music")` brings it back).
            if asked.has("lossless") { session.lossless = try asked.bool("lossless") }
            if asked.has("asSingleFile") { session.asSingleFile = try asked.bool("asSingleFile") }
            if asked.has("unattended") { session.unattended = try asked.bool("unattended") }
            if let audio = asked.body["audio"] as? [String: Any] {
                let merged = try Asked(server: asked.server, body: audio, parameters: asked.parameters).merged(into: session.settings)
                try Asked.check(merged.dataRate, "audio.dataRate", in: 0...2_000_000)
                try Asked.check(merged.channels, "audio.channels", in: 1...8)
                try Asked.check(merged.sampleRate, "audio.sampleRate", in: 8_000...192_000)
                session.settings = merged
            }
            if let tracks = asked.body["tracks"] as? [[String: Any]] {
                for change in tracks {
                    guard let number = (change["number"] as? NSNumber)?.intValue, let index = session.tracks.firstIndex(where: { $0.number == number }) else {
                        throw Asked.missing("The disc has no such track.")
                    }
                    if let name = change["name"] as? String { session.tracks[index].name = name }
                    if let include = change["include"] as? NSNumber, Asked.isSwitch(include) { session.tracks[index].include = include.boolValue }
                }
            }
            return [:]
        }
        action(router, "/api/discs/refresh") { asked in
            guard asked.server.options.discs else { throw Asked.cannot("This program isn't watching any disc drive.") }
            asked.engine.cdImport.refresh()
            return [:]
        }
        // Re-check: the drive looked at anew, and the disc in it looked up again.
        action(router, "/api/discs/recheck") { asked in
            guard asked.server.options.discs else { throw Asked.cannot("This program isn't watching any disc drive.") }
            asked.engine.cdImport.recheck()
            return [:]
        }
        action(router, "/api/discs/lookup") { asked in
            try withDisc(asked).lookUp()
            return [:]
        }
        action(router, "/api/discs/find-editions") { asked in
            let session = try withDisc(asked)
            session.findEditions(title: asked.has("title") ? try asked.string("title") : nil, author: asked.has("author") ? try asked.string("author") : nil)
            return [:]
        }
        // Import, as the window's button: rips, or says what has to be decided first.
        action(router, "/api/discs/confirm") { asked in
            let session = try withDisc(asked)
            guard session.canImport else { throw Asked.cannot(session.errorText ?? "The disc isn't ready to import yet.") }
            session.askedBy = asked.mac
            session.confirm()
            return ["askAgain": session.askAgain, "askAgainText": session.askAgain ? session.askAgainText : "", "error": session.errorText ?? ""]
        }
        // Import without asking again: after the person said yes to replacing what is there.
        action(router, "/api/discs/rip") { asked in
            let session = try withDisc(asked)
            guard session.canImport else { throw Asked.cannot(session.errorText ?? "The disc isn't ready to import yet.") }
            session.askAgain = false
            session.askedBy = asked.mac
            session.rip()
            return [:]
        }
        action(router, "/api/discs/resume") { asked in
            try withDisc(asked).resume()
            return [:]
        }
        action(router, "/api/discs/end-set") { asked in
            guard asked.server.options.discs else { throw Asked.cannot("This program isn't watching any disc drive.") }
            asked.engine.cdImport.endSet()
            return [:]
        }
        action(router, "/api/discs/eject") { asked in
            let session = try withDisc(asked)
            guard !session.importing, let cd = session.cd else { throw Asked.cannot("The disc is being ripped; stop the rip first.") }
            do { try Plugins.discReader.eject(cd) } catch { throw Asked.cannot("The disc couldn't be ejected: \(error.localizedDescription)") }
            return [:]
        }

        // Stop drops the disc, as on the Mac: half a disc would count as imported and leave a
        // gap in the set. (The program being ended keeps what is done; see continue.)
        action(router, "/api/rips/{key}/stop") { asked in
            let key = asked.parameters.get("key") ?? ""
            guard let rip = asked.engine.rips.first(where: { $0.discKey == key }) else { throw Asked.missing("That disc isn't being ripped.") }
            rip.canceled = true
            return [:]
        }
        action(router, "/api/rips/{key}/continue") { asked in
            let key = asked.parameters.get("key") ?? ""
            guard let paused = asked.engine.pausedRip(for: key), asked.engine.waitingRips.contains(where: { $0.discKey == key }) else {
                throw Asked.missing("There is no half-ripped disc like that.")
            }
            guard asked.engine.activity == nil else { throw Asked.cannot("It continues by itself when what is being done now is finished.") }
            let session = asked.engine.cdImport
            // Looked at anew, the disc in the drive continues by itself once it is known to be
            // this one, as when it goes back in.
            if session.cd == nil { session.refresh() }
            guard session.cd != nil else { throw Asked.cannot("Insert \(paused.label) to continue it.") }
            if let toc = session.toc, !session.working {
                guard toc.key == key else { throw Asked.cannot("Another disc is in the drive. Insert \(paused.label) to continue it.") }
                session.resume()
            }
            return [:]
        }
        action(router, "/api/rips/{key}/discard") { asked in
            let key = asked.parameters.get("key") ?? ""
            guard asked.engine.waitingRips.contains(where: { $0.discKey == key }) else { throw Asked.missing("There is no half-ripped disc like that.") }
            asked.engine.discardPausedRip(key)
            return [:]
        }
    }
}
