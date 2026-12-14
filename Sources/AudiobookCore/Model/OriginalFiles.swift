import Foundation

/// One file a book was added from, as Update Original Files rewrites it.
package struct OriginalFile: Hashable, Sendable {
    package var path: String
    /// The book's chapter marks that start in this file, on the file's own timeline. Each runs
    /// to the next mark; the last one's duration is `.infinity`, cut to the file's length when
    /// the file is written.
    package var chapters: [PartChapter]

    package init(path: String, chapters: [PartChapter]) {
        self.path = path
        self.chapters = chapters
    }
}

/// What Update Original Files would do with a book: its original files, or why it can't.
package struct OriginalsPlan: Hashable, Sendable {
    package var files: [OriginalFile] = []
    /// Why the originals can't be updated, in a sentence; nil when they can.
    package var problem: String?

    package var canUpdate: Bool { problem == nil && !files.isEmpty }
}

/// Update Original Files: the files a book was added from get the book's details (tags and
/// cover) and, when asked, its chapter marks, their audio copied as it is. Only MPEG-4 files
/// holding AAC qualify: that is the one kind whose tags and chapters the system can write
/// while copying the audio unchanged.
package enum OriginalFiles {
    package static let extensions: Set<String> = ["m4b", "m4a", "mp4"]

    /// Where a file of the book came from: the file Add Files copied it from, or the file itself
    /// when the library reads it where it is (a folder found in the library).
    package static func path(of file: AudioFile) -> String? {
        if let original = file.originalPath, !original.isEmpty { return original }
        return file.storedName.hasPrefix("/") ? file.storedName : nil
    }

    /// Whether the book's audio already is M4B: every file it was added from (or that it reads
    /// in the library) is an .m4b. Such a book counts as done on its checklist without being
    /// made again.
    package static func isAlreadyM4B(_ book: Book) -> Bool {
        let pieces = book.chapters.flatMap(\.files)
        return !pieces.isEmpty && pieces.allSatisfy { (((path(of: $0) ?? $0.storedName) as NSString).pathExtension.lowercased()) == "m4b" }
    }

    /// The files these books were added from that lie outside the library (`root`), each once:
    /// what clearing a made book's sources may also move to the Trash. Ripped CDs and folders
    /// found in the library have none; their audio is the book's folder itself.
    package static func addedFrom(_ books: [Book], outside root: String) -> [String] {
        let library = root.hasSuffix("/") ? root : root + "/"
        var paths: [String] = []
        for book in books {
            for file in book.chapters.flatMap(\.files) {
                guard let path = file.originalPath, !path.isEmpty, !path.hasPrefix(library), !paths.contains(path) else { continue }
                paths.append(path)
            }
        }
        return paths
    }

    /// Where a set of added files is, in a line: "1,715 files in 38 folders, in
    /// /Volumes/Storage/Books and ~/Downloads/Books". One folder is named itself; more are
    /// counted and placed by the folders they are in, two of those named and the rest counted.
    package static func placesSummary(of paths: [String], home: String) -> String {
        func short(_ path: String) -> String { path == home || path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path }
        func unique(_ items: [String]) -> [String] {
            var seen = Set<String>()
            return items.filter { seen.insert($0).inserted }
        }
        let files = Format.counted(paths.count, "file")
        let folders = unique(paths.map { ($0 as NSString).deletingLastPathComponent })
        guard folders.count > 1 else { return "\(files) in \(short(folders.first ?? ""))" }
        let places = unique(folders.map { ($0 as NSString).deletingLastPathComponent }).map(short)
        let named: String
        switch places.count {
        case 1: named = places[0]
        case 2: named = "\(places[0]) and \(places[1])"
        default: named = "\(places[0]), \(places[1]) and \(Format.counted(places.count - 2, "other place"))"
        }
        return "\(files) in \(folders.count) folders, in \(named)"
    }

    /// The book's original files in the order its chapters use them, each with the chapter
    /// marks that start in it. A chapter that runs on into another file is marked again where
    /// that file starts, so every file opens on a named chapter.
    package static func plan(_ book: Book, exists: (String) -> Bool) -> OriginalsPlan {
        let pieces = book.chapters.flatMap(\.files)
        guard !pieces.isEmpty else { return OriginalsPlan(problem: "The book has no audio.") }
        var order: [String] = []
        var marks: [String: [PartChapter]] = [:]
        for (c, chapter) in book.chapters.enumerated() {
            var previous: String?
            for piece in chapter.files {
                guard let path = path(of: piece) else {
                    return OriginalsPlan(problem: "“\(piece.name)” was ripped from a CD or added before its original was kept, so there is no original file to update.")
                }
                let name = (path as NSString).lastPathComponent
                guard extensions.contains((path as NSString).pathExtension.lowercased()) else {
                    return OriginalsPlan(problem: "“\(name)” isn't an MPEG-4 audio file (.m4b or .m4a): only those can have their details written in.")
                }
                guard AudioFile.canPassThrough([piece], encoder: .aac) || AudioFile.canPassThrough([piece], encoder: .heAAC) else {
                    return OriginalsPlan(problem: "“\(name)” doesn't hold AAC audio, so its audio can't be copied as it is.")
                }
                guard exists(path) else {
                    return OriginalsPlan(problem: "“\(name)” is no longer where it was added from (\((path as NSString).deletingLastPathComponent)).")
                }
                if marks[path] == nil {
                    order.append(path)
                    marks[path] = []
                }
                if path != previous {
                    marks[path]?.append(PartChapter(chapterIndex: c, title: chapter.name, start: piece.startInFile,
                                                    duration: .infinity, artName: chapter.artName))
                }
                previous = path
            }
        }
        let files = order.map { path -> OriginalFile in
            var kept: [PartChapter] = []
            for mark in (marks[path] ?? []).sorted(by: { $0.start < $1.start }) where kept.last.map({ mark.start - $0.start > PartPlanner.slack }) ?? true {
                kept.append(mark)
            }
            for i in kept.indices.dropLast() { kept[i].duration = kept[i + 1].start - kept[i].start }
            return OriginalFile(path: path, chapters: kept)
        }
        return OriginalsPlan(files: files)
    }
}
