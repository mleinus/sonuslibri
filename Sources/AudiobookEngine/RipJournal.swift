import Foundation
import Observation
import AudiobookCore
/// A disc being ripped, written after each track, so a rip cut short (the app quit, or
/// stopped running) continues where it stopped when the disc goes back in. It is kept with the
/// tracks as read in the library's staging folder (`.sonuslibri/Ripping/<disc ID>/`) and
/// removed when the disc is in its book, or dropped with Stop.
package struct RipJournal: Codable, Identifiable {
    /// The disc, by its table of contents.
    package var discKey: String
    package var discName: String
    /// What was chosen for the disc in the Import CD window.
    package var plan: CDImport
    package var bookID: UUID
    package var title: String
    package var author: String
    /// Tracks (or, imported as one file, the one file) the disc gives, and those done.
    var jobCount: Int
    package var done: [Done] = []
    /// Tracks read from the disc into the folder (a track read but not yet encoded isn't read again).
    package var read: [Read] = []
    var started = Date()

    package struct Done: Codable {
        /// The track's number (1 for a disc imported as one file).
        package var job: Int
        package var chapter: Chapter
        package var file: String

        package init(job: Int, chapter: Chapter, file: String) {
            self.job = job
            self.chapter = chapter
            self.file = file
        }
    }

    package struct Read: Codable {
        package var track: Int
        /// The file's name in the disc's folder.
        package var source: String

        package init(track: Int, source: String) {
            self.track = track
            self.source = source
        }
    }

    package init(discKey: String, discName: String, plan: CDImport, bookID: UUID, title: String, author: String, jobCount: Int,
                 done: [Done] = [], read: [Read] = [], started: Date = Date()) {
        self.discKey = discKey
        self.discName = discName
        self.plan = plan
        self.bookID = bookID
        self.title = title
        self.author = author
        self.jobCount = jobCount
        self.done = done
        self.read = read
        self.started = started
    }

    package var id: String { discKey }

    /// "Disc 3 of “Myrskylyhty”".
    package var label: String {
        let book = title.isEmpty ? discName : "“\(title)”"
        return "Disc \(plan.disc) of \(book)"
    }

    /// "7 of 18 tracks done".
    package var progress: String {
        plan.asSingleFile ? "\(read.count) of \(plan.tracks.count) tracks read"
            : "\(done.count) of \(Format.counted(jobCount, "track")) done"
    }

    /// What to do with it, wherever it is listed.
    package var toContinue: String { "Half-ripped (\(progress)): insert the disc to continue" }

    package static let throwAwayHelp = "Throw away what was ripped of it; the disc can be imported again from the start"
}

extension LibraryEngine {
    package nonisolated static let journalName = "journal.json"

    package var ripsFolder: URL { stagingFolder.appendingPathComponent("Ripping", isDirectory: true) }

    /// The folder a disc is read into and its journal kept in (disc IDs are safe file names).
    package func ripFolder(for discKey: String) -> URL {
        ripsFolder.appendingPathComponent(discKey.replacingOccurrences(of: "/", with: "_"), isDirectory: true)
    }

    /// The rips left unfinished in the library, read when it opens.
    func loadPausedRips() -> [RipJournal] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: ripsFolder, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { folder in
            (try? Data(contentsOf: folder.appendingPathComponent(Self.journalName)))
                .flatMap { try? JSONDecoder().decode(RipJournal.self, from: $0) }
        }.sorted { $0.started < $1.started }
    }

    package func pausedRip(for discKey: String) -> RipJournal? { pausedRips.first { $0.discKey == discKey } }

    package func saveJournal(_ journal: RipJournal) {
        let folder = ripFolder(for: journal.discKey)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(journal).write(to: folder.appendingPathComponent(Self.journalName), options: .atomic)
        pausedRips.removeAll { $0.discKey == journal.discKey }
        pausedRips.append(journal)
    }

    /// A book's folder was renamed: its paused rips' finished tracks are found at the new place.
    func relocatePausedRips(from old: String, to new: String) {
        let prefix = old.hasSuffix("/") ? old : old + "/"
        func moved(_ path: String) -> String { path.hasPrefix(prefix) ? (new as NSString).appendingPathComponent(String(path.dropFirst(prefix.count))) : path }
        for var journal in pausedRips where journal.done.contains(where: { $0.file.hasPrefix(prefix) }) {
            for d in journal.done.indices {
                journal.done[d].file = moved(journal.done[d].file)
                for f in journal.done[d].chapter.files.indices {
                    journal.done[d].chapter.files[f].storedName = moved(journal.done[d].chapter.files[f].storedName)
                }
            }
            saveJournal(journal)
        }
    }

    /// Forgets a disc's rip: its folder of tracks as read and its journal.
    package func dropJournal(_ discKey: String) {
        try? FileManager.default.removeItem(at: ripFolder(for: discKey))
        pausedRips.removeAll { $0.discKey == discKey }
    }

    /// Throws away a half-ripped disc: the files of its finished tracks, its journal, and its
    /// book when the disc was all it had. Not a disc ripping now, whose journal is kept as it goes.
    package func discardPausedRip(_ discKey: String) {
        guard let journal = pausedRip(for: discKey), !rips.contains(where: { $0.discKey == discKey }) else { return }
        for done in journal.done { try? FileManager.default.removeItem(atPath: done.file) }
        if let first = journal.done.first { removeEmptyFolders(from: URL(fileURLWithPath: first.file).deletingLastPathComponent()) }
        dropJournal(discKey)
        if let i = data.bookIndex(of: journal.bookID), data.books[i].chapters.isEmpty, !isRipping(into: journal.bookID) {
            edit { $0.remove([journal.bookID]) }
        }
        status = StatusNote(text: "\(journal.label) was thrown away")
    }
}
