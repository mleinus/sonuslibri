import Foundation

/// The kinds of problem Check Library finds (#14), in the order it lists them.
package enum CheckupKind: String, CaseIterable, Identifiable, Sendable {
    case missingFiles, halfRipped, missingDiscs, duplicates, outOfDate, largePictures, leftovers
    package var id: String { rawValue }

    package var title: String {
        switch self {
        case .missingFiles: return "Missing Files"
        case .halfRipped: return "Half-Ripped Discs"
        case .missingDiscs: return "Discs Still to Import"
        case .duplicates: return "Duplicates"
        case .outOfDate: return "Out of Date"
        case .largePictures: return "Large Pictures"
        case .leftovers: return "Files No Book Uses"
        }
    }

    package var explanation: String {
        switch self {
        case .missingFiles: return "Audio or pictures a book lists that are no longer in its folder."
        case .halfRipped: return "Discs whose ripping stopped part way; inserting the disc goes on from where it stopped."
        case .missingDiscs: return "CD sets with discs not imported yet."
        case .duplicates: return "Books with the same title and author, or one CD imported twice."
        case .outOfDate: return "Books changed since their audiobook was made, or whose audiobook files were moved."
        case .largePictures: return "Covers and chapter pictures larger than Settings → General allows; only new pictures are scaled down."
        case .leftovers: return "Files in book folders and the working folder that no book uses."
        }
    }
}

/// One problem, with the books and files it concerns.
package struct CheckupFinding: Identifiable, Hashable, Sendable {
    package var kind: CheckupKind
    package var books: [UUID]
    package var title: String
    package var detail: String
    package var paths: [String]
    /// For a half-ripped disc: its disc key, to throw it away.
    package var discKey: String?

    package var id: String { "\(kind.rawValue)|\(books.map(\.uuidString).joined(separator: ","))|\(discKey ?? "")|\(paths.joined(separator: "|"))" }

    package init(kind: CheckupKind, books: [UUID], title: String, detail: String, paths: [String] = [], discKey: String? = nil) {
        self.kind = kind
        self.books = books
        self.title = title
        self.detail = detail
        self.paths = paths
        self.discKey = discKey
    }
}

/// What Check Library read from the disk, for `LibraryCheckup.findings`: gathered off the main
/// thread, nothing changed.
package struct LibraryInventory: Sendable {
    /// Files books list that aren't there (full paths).
    package var missing: Set<String> = []
    /// The longest side, in pixels, of each picture books list.
    package var pictureSides: [String: Int] = [:]
    /// Every file in the books' folders and the working folder's Audio and Pictures folders.
    package var files: [String] = []
    /// Files kept for half-ripped discs (their finished tracks), which no book lists yet.
    package var keptForRips: Set<String> = []
    /// Folders in the working folder left by rips that have no journal any more.
    package var leftoverFolders: [String] = []
    /// Books whose audiobook files were moved or removed since they were made.
    package var createdFilesGone: Set<UUID> = []
    /// Half-ripped discs: their label, book and disc key.
    package var halfRipped: [(label: String, progress: String, book: UUID, discKey: String)] = []

    package init() {}
}

package enum LibraryCheckup {
    /// The files a book lists, as `path` turns its stored names into full paths: its audio
    /// files, its cover and its chapter pictures.
    package static func audioFiles(of book: Book, path: (String) -> String) -> [String] {
        var seen = Set<String>()
        return book.chapters.flatMap(\.files).map { path($0.storedName) }.filter { seen.insert($0).inserted }
    }

    package static func pictures(of book: Book, path: (String) -> String) -> [String] {
        ([book.coverArtName] + book.chapters.map(\.artName)).compactMap { $0 }.map(path)
    }

    /// Books with the same title and author (ignoring case and accents), in groups of two or more.
    package static func sameBooks(_ books: [Book]) -> [[Book]] {
        var groups: [String: [Book]] = [:]
        for book in books where !book.metadata.title.trimmingCharacters(in: .whitespaces).isEmpty {
            let key = (book.metadata.title + "|" + book.metadata.author)
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .components(separatedBy: .whitespaces).filter { !$0.isEmpty }.joined(separator: " ")
            groups[key, default: []].append(book)
        }
        return groups.values.filter { $0.count > 1 }.sorted { $0[0].displayTitle.localizedStandardCompare($1[0].displayTitle) == .orderedAscending }
    }

    /// CDs imported more than once: a disc key found in two books, or under two disc numbers
    /// of one book. Each with the books and disc numbers it is in.
    package static func sameDiscs(_ books: [Book]) -> [(key: String, places: [(book: Book, disc: Int?)])] {
        var places: [String: [(book: Book, disc: Int?)]] = [:]
        for book in books {
            var seen = Set<String>()
            for file in book.chapters.flatMap(\.files) {
                guard let key = file.discKey, seen.insert("\(key)|\(file.disc ?? 0)").inserted else { continue }
                places[key, default: []].append((book, file.disc))
            }
        }
        return places.filter { $0.value.count > 1 }.map { ($0.key, $0.value) }.sorted { $0.key < $1.key }
    }

    /// Files no book uses: not listed by a book, not kept for a half-ripped disc, and not the
    /// library's own (`book.json`, hidden files).
    package static func unused(_ files: [String], used: Set<String>) -> [String] {
        files.filter { path in
            let name = (path as NSString).lastPathComponent
            return !name.hasPrefix(".") && name != Library.bookFile && !used.contains(path)
        }.sorted()
    }

    /// Every problem in the library, by kind. `path` turns a book's stored names into full
    /// paths; `pictureLimit` is Settings' longest side (0 keeps pictures as they are).
    package static func findings(_ books: [Book], inventory: LibraryInventory, pictureLimit: Int,
                                 audioPath: (String) -> String, picturePath: (String) -> String) -> [CheckupFinding] {
        var found: [CheckupFinding] = []
        var used = inventory.keptForRips
        for book in books {
            let audio = audioFiles(of: book, path: audioPath), pictures = pictures(of: book, path: picturePath)
            used.formUnion(audio)
            used.formUnion(pictures)
            let gone = (audio + pictures).filter { inventory.missing.contains($0) }
            if !gone.isEmpty {
                let goneAudio = audio.filter { inventory.missing.contains($0) }.count
                let parts = [goneAudio > 0 ? counted(goneAudio, "audio file") : nil,
                             gone.count > goneAudio ? counted(gone.count - goneAudio, "picture") : nil].compactMap { $0 }
                found.append(CheckupFinding(kind: .missingFiles, books: [book.id], title: book.listTitle,
                                            detail: parts.joined(separator: " and ") + " missing", paths: gone))
            }
            if !book.missingDiscs.isEmpty, let count = book.discCount {
                found.append(CheckupFinding(kind: .missingDiscs, books: [book.id], title: book.listTitle,
                                            detail: "\(book.importedDiscs.count) of \(count) discs in · still to go: \(CDRip.discList(book.missingDiscs))"))
            }
            switch book.createdState {
            case .audioChanged:
                found.append(CheckupFinding(kind: .outOfDate, books: [book.id], title: book.listTitle, detail: "Its audio changed since its audiobook was made"))
            case .detailsChanged:
                found.append(CheckupFinding(kind: .outOfDate, books: [book.id], title: book.listTitle, detail: "Its details changed since its audiobook was made"))
            default:
                if inventory.createdFilesGone.contains(book.id) {
                    found.append(CheckupFinding(kind: .outOfDate, books: [book.id], title: book.listTitle,
                                                detail: "Its audiobook files were moved or removed"))
                }
            }
            if pictureLimit > 0 {
                let large = pictures.filter { (inventory.pictureSides[$0] ?? 0) > pictureLimit }
                if !large.isEmpty {
                    let sides = large.compactMap { inventory.pictureSides[$0] }.max() ?? 0
                    found.append(CheckupFinding(kind: .largePictures, books: [book.id], title: book.listTitle,
                                                detail: counted(large.count, "picture") + ", the largest \(sides) pixels on its longest side", paths: large))
                }
            }
        }
        for rip in inventory.halfRipped {
            found.append(CheckupFinding(kind: .halfRipped, books: [rip.book], title: rip.label, detail: rip.progress, discKey: rip.discKey))
        }
        for group in sameBooks(books) {
            found.append(CheckupFinding(kind: .duplicates, books: group.map(\.id), title: group[0].listTitle,
                                        detail: "\(group.count) books with this title and author"))
        }
        for disc in sameDiscs(books) {
            let names = disc.places.map { place in place.disc.map { "CD \($0) of “\(place.book.displayTitle)”" } ?? "“\(place.book.displayTitle)”" }
            var ids: [UUID] = []
            for place in disc.places where !ids.contains(place.book.id) { ids.append(place.book.id) }
            found.append(CheckupFinding(kind: .duplicates, books: ids, title: "One CD imported \(disc.places.count) times",
                                        detail: names.joined(separator: ", ")))
        }
        let unusedFiles = unused(inventory.files, used: used)
        if !unusedFiles.isEmpty {
            found.append(CheckupFinding(kind: .leftovers, books: [], title: counted(unusedFiles.count, "file") + " no book uses",
                                        detail: unusedFiles.prefix(3).map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")
                                            + (unusedFiles.count > 3 ? "…" : ""),
                                        paths: unusedFiles))
        }
        if !inventory.leftoverFolders.isEmpty {
            found.append(CheckupFinding(kind: .leftovers, books: [], title: counted(inventory.leftoverFolders.count, "folder") + " left by stopped rips",
                                        detail: "Tracks read from discs whose rip was thrown away or finished", paths: inventory.leftoverFolders.sorted()))
        }
        return found.sorted { a, b in
            let ia = CheckupKind.allCases.firstIndex(of: a.kind)!, ib = CheckupKind.allCases.firstIndex(of: b.kind)!
            return ia != ib ? ia < ib : a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
    }

    private static func counted(_ n: Int, _ word: String) -> String { n == 1 ? "1 \(word)" : "\(n) \(word)s" }
}
