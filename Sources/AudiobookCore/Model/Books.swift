import Foundation

/// One added file's chapters and what its tags say about its book.
package struct AddedFile {
    /// The folder (one book's folder inside a dropped folder) or playlist the file came from;
    /// nil for a file dropped on its own.
    package var source: String?
    package var chapters: [Chapter]
    package var cover: Data?
    package var tags: BookTags

    package init(source: String? = nil, chapters: [Chapter], cover: Data? = nil, tags: BookTags) {
        self.source = source
        self.chapters = chapters
        self.cover = cover
        self.tags = tags
    }
}

/// Added files that belong to one book.
package struct AddedBook {
    package var name: String?
    package var chapters: [Chapter] = []
    package var cover: Data?
    package var tags = BookTags()

    package init(name: String? = nil, chapters: [Chapter] = [], cover: Data? = nil, tags: BookTags = BookTags()) {
        self.name = name
        self.chapters = chapters
        self.cover = cover
        self.tags = tags
    }
}

/// Tells the books apart in what was added: each folder of audio is a book (disc folders like
/// "CD 1" stay with their book), a playlist is a book, files dropped on their own are told
/// apart by their album tag, and folders whose files share an album tag stay one book. Sibling
/// folders that are the discs of one set ("Myrskylyhty CD1", "Myrskylyhty CD2"; or CD-length rips with
/// no names of their own, "Untitled (2)", "Unknown Album (21-03-2006 10-12-33)") are one book
/// too (`sets`).
package enum BookGrouping {
    package static let playlistExtensions: Set<String> = ["m3u", "m3u8", "pls"]

    package static func isDiscFolder(_ name: String) -> Bool {
        name.range(of: #"^(cd|disc|disk|part)[\s._-]*\d+$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The folder that is a file's book inside a dropped folder: the folder holding the file,
    /// or the one above it when that is a disc folder.
    package static func source(of file: String, droppedFolder folder: String) -> String {
        let base = (folder as NSString).standardizingPath
        var parent = ((file as NSString).standardizingPath as NSString).deletingLastPathComponent
        guard parent.hasPrefix(base) else { return base }
        if parent != base, isDiscFolder((parent as NSString).lastPathComponent) {
            parent = (parent as NSString).deletingLastPathComponent
        }
        return parent.count < base.count ? base : parent
    }

    package static func bookName(_ source: String) -> String {
        let last = (source as NSString).lastPathComponent
        return playlistExtensions.contains((last as NSString).pathExtension.lowercased()) ? (last as NSString).deletingPathExtension : last
    }

    package static func group(_ files: [AddedFile]) -> [AddedBook] {
        var books: [AddedBook] = []
        var firstSource: [String?] = []
        var bySource: [String: Int] = [:]
        var byAlbum: [String: Int] = [:]
        var lastLoose: Int?
        for f in files {
            let album = f.tags.album.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.flatMap { $0.isEmpty ? nil : $0 }
            var index = f.source.flatMap { bySource[$0] } ?? album.flatMap { byAlbum[$0] }
            if index == nil, f.source == nil, album == nil { index = lastLoose }
            let i: Int
            if let index {
                i = index
            } else {
                books.append(AddedBook(name: f.source.map(bookName)))
                firstSource.append(f.source)
                i = books.count - 1
            }
            if let source = f.source, bySource[source] == nil { bySource[source] = i }
            if let album, byAlbum[album] == nil { byAlbum[album] = i }
            if f.source == nil { lastLoose = i }
            books[i].chapters += f.chapters
            if books[i].cover == nil { books[i].cover = f.cover }
            if books[i].tags.isEmpty { books[i].tags = f.tags }
        }
        return joiningDiscSets(books, sources: firstSource)
    }

    /// Books from sibling folders that `sets` finds to be the discs of one book, joined in folder
    /// order and named after what the discs share (else the folder holding them). A joined set
    /// then stands for the folder holding it, so sets in unnamed folders side by side
    /// ("Myrskylyhty/Unknown/…" and "Myrskylyhty/Unknown Artist/…", two rip sessions) join too.
    private static func joiningDiscSets(_ found: [AddedBook], sources found_sources: [String?]) -> [AddedBook] {
        var books = found
        var sources = found_sources
        var discSets = Array(repeating: false, count: books.count)
        for _ in 0..<3 {
            var siblings: [String: [Int]] = [:]
            var parents: [String] = []
            for (i, source) in sources.enumerated() {
                guard let source, !playlistExtensions.contains((source as NSString).pathExtension.lowercased()) else { continue }
                let parent = (source as NSString).deletingLastPathComponent
                if siblings[parent] == nil { parents.append(parent) }
                siblings[parent, default: []].append(i)
            }
            var joined = Set<Int>()
            for parent in parents {
                guard let list = siblings[parent], list.count > 1 else { continue }
                let ordered = list.sorted { (sources[$0] ?? "").localizedStandardCompare(sources[$1] ?? "") == .orderedAscending }
                let pieces = ordered.map { i in
                    Piece(name: bookName(sources[i] ?? ""), seconds: books[i].chapters.reduce(0) { $0 + $1.duration },
                          album: books[i].tags.album, artist: books[i].tags.artist ?? books[i].tags.albumArtist, discSet: discSets[i])
                }
                for set in sets(pieces) where set.count > 1 {
                    let members = set.map { ordered[$0] }
                    let target = members.min() ?? members[0]
                    var book = books[members[0]]
                    book.chapters = members.flatMap { books[$0].chapters }
                    book.cover = members.lazy.compactMap { books[$0].cover }.first
                    book.name = setName(set.map { pieces[$0] }, parent: parent)
                    book.tags = setTags(book.tags)
                    books[target] = book
                    sources[target] = parent
                    discSets[target] = true
                    joined.formUnion(members.filter { $0 != target })
                }
            }
            guard !joined.isEmpty else { break }
            let kept = books.indices.filter { !joined.contains($0) }
            books = kept.map { books[$0] }
            sources = kept.map { sources[$0] }
            discSets = kept.map { discSets[$0] }
        }
        return books
    }

    // MARK: Discs of one book

    /// What a folder of audio says about the book it belongs to.
    package struct Piece {
        package var name: String
        package var seconds: Double
        package var album: String?
        package var artist: String?
        /// Already the discs of one book (joined from the folders inside it).
        package var discSet: Bool

        package init(name: String, seconds: Double, album: String? = nil, artist: String? = nil, discSet: Bool = false) {
            self.name = name
            self.seconds = seconds
            self.album = album
            self.artist = artist
            self.discSet = discSet
        }
    }

    /// The longest a folder ripped from one audio CD plays (a CD holds about 80 minutes).
    package static let discLength: Double = 84 * 60

    /// Sibling folders of audio (in name order) grouped into books, each group in order:
    /// - folders with the same meaningful album tag are one book (disc markers aside: "Myrskylyhty:
    ///   romaani CD 1" and "… CD 2");
    /// - folders whose names differ only by a disc marker ("Dune CD1", "Dune CD2") are one book,
    ///   as are names differing only by a number when each folder is CD-length ("Book (2)",
    ///   "Book (3)"), but not whole books named "Starfall 1" and "Starfall 2";
    /// - CD-length folders with no name or tag of their own ("Untitled - 21-03-06 (2)", "Unknown
    ///   Album (…)") are the discs of the one set of discs among them, or of one unnamed book;
    /// - folders whose artists differ are never one book.
    package static func sets(_ pieces: [Piece]) -> [[Int]] {
        var sets: [[Int]] = []
        var byKey: [String: Int] = [:]
        var unnamed: [Int] = []
        for (i, piece) in pieces.enumerated() {
            guard let key = identity(piece) else { unnamed.append(i); continue }
            if let s = byKey[key], sets[s].allSatisfy({ sameBook(pieces[$0], piece) }) {
                sets[s].append(i)
            } else {
                sets.append([i])
                byKey[key] = sets.count - 1
            }
        }
        // Unnamed discs, by artist (discs without one go with the only artist there is).
        var byArtist: [String: [Int]] = [:]
        var artists: [String] = []
        for i in unnamed {
            let pieceIsDisc = isDisc(pieces[i])
            guard pieceIsDisc else { sets.append([i]); continue }
            let artist = artistKey(pieces[i]) ?? ""
            if byArtist[artist] == nil { artists.append(artist) }
            byArtist[artist, default: []].append(i)
        }
        let named = artists.filter { !$0.isEmpty }
        if named.count == 1, let loose = byArtist[""] {
            byArtist[named[0], default: []] += loose
            byArtist[""] = nil
            artists.removeAll { $0.isEmpty }
        }
        // Only discs themselves take in unnamed discs: a book already joined from the folders
        // inside it doesn't take in its unnamed neighbours.
        let discSets = sets.indices.filter { s in sets[s].allSatisfy { isDisc(pieces[$0]) && !pieces[$0].discSet } }
        for artist in artists {
            guard let discs = byArtist[artist] else { continue }
            // One set of discs among the folders: the unnamed ones belong to it.
            if sets.count == 1, discSets == [0], discs.allSatisfy({ !pieces[$0].discSet }),
               sets[0].allSatisfy({ artistKey(pieces[$0]) == nil || artist.isEmpty || artistKey(pieces[$0]) == artist }) {
                sets[0] += discs
            } else {
                sets.append(discs)
            }
        }
        return sets.map { $0.sorted() }.sorted { $0[0] < $1[0] }
    }

    /// Whether two pieces with the same identity are one book: never with different artists;
    /// by name only when a disc marker says so or both are CD-length.
    private static func sameBook(_ a: Piece, _ b: Piece) -> Bool {
        if let x = artistKey(a), let y = artistKey(b), x != y { return false }
        if albumKey(a) != nil { return true }
        return discMarker(in: a.name) != nil || (isDisc(a) && isDisc(b))
    }

    private static func isDisc(_ piece: Piece) -> Bool {
        piece.discSet || discMarker(in: piece.name) != nil || (piece.seconds > 0 && piece.seconds <= discLength)
    }

    /// The book a piece names: its meaningful album tag, else its meaningful folder name, both
    /// without a disc marker (numbers masked when there is none, so "Book (2)" and "Book (3)"
    /// match); nil when neither names anything.
    private static func identity(_ piece: Piece) -> String? {
        albumKey(piece).map { "album:" + $0 } ?? (meaningful(piece.name) ? "name:" + key(piece.name) : nil)
    }

    private static func albumKey(_ piece: Piece) -> String? {
        guard let album = piece.album, meaningful(album) else { return nil }
        return key(album)
    }

    private static func artistKey(_ piece: Piece) -> String? {
        guard let artist = piece.artist, meaningful(artist) else { return nil }
        return folded(artist).filter { $0.isLetter || $0.isNumber }
    }

    private static func key(_ text: String) -> String {
        let marked = discMarker(in: text) != nil
        var out = ""
        var lastWasNumber = false
        for c in folded(withoutDisc(text)) {
            if c.isNumber, !marked {
                if !lastWasNumber { out.append("#") }
                lastWasNumber = true
            } else {
                lastWasNumber = false
                if c.isLetter || c.isNumber { out.append(c) }
            }
        }
        return out
    }

    /// Whether a name or tag says something about the book: not only words like "Unknown
    /// Album", "Untitled", "CD", dates and numbers.
    package static func meaningful(_ text: String) -> Bool {
        let words = folded(text).split { !$0.isLetter }.map(String.init)
        return words.contains { !genericWords.contains($0) }
    }

    private static let genericWords: Set<String> = [
        "unknown", "album", "artist", "artists", "various", "untitled", "audio", "audiobook", "cd", "cds", "disc", "disk",
        "track", "tracks", "new", "folder", "no", "title", "of", "the", "and",
        "tuntematon", "nimeton", "levy", "uusi", "kansio", "okand", "unbekannt", "inconnu", "desconocido", "sconosciuto",
    ]

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// "CD 3", "CD03", "Disc 2 of 12", "Levy 4", "(Disk 1)" anywhere in a name, when it has one.
    private static func discMarker(in text: String) -> Range<String.Index>? {
        DiscMarker.find(in: text, last: false)?.range
    }

    /// The text without its disc marker and the separators left around it: "Myrskylyhty: romaani CD 3"
    /// → "Myrskylyhty: romaani", "Dune (Disc 2)" → "Dune", "CD1 - Myrskylyhty" → "Myrskylyhty". Folder names
    /// put the marker anywhere, unlike the disc lookup's titles (`DiscMatch.stripDisc`).
    package static func withoutDisc(_ text: String) -> String {
        guard let marker = discMarker(in: text) else { return text }
        var t = text
        t.removeSubrange(marker)
        t = t.replacingOccurrences(of: #"\(\s*\)|\[\s*\]"#, with: "", options: .regularExpression)
        return t.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-–—_,.:;([")))
    }

    /// A joined set's tags: the album without its disc marker ("Myrskylyhty: romaani CD 1" →
    /// "Myrskylyhty: romaani"); "Unknown Album (…)" or "Unknown Artist" don't name the book.
    package static func setTags(_ tags: BookTags) -> BookTags {
        var t = tags
        if let album = t.album { t.album = meaningful(album) ? withoutDisc(album) : nil }
        if let artist = t.artist, !meaningful(artist) { t.artist = nil }
        if let artist = t.albumArtist, !meaningful(artist) { t.albumArtist = nil }
        return t
    }

    /// A joined set's name: the discs' shared name ("Myrskylyhty" from "Myrskylyhty CD1"), else the
    /// folder holding them.
    package static func setName(_ pieces: [Piece], parent: String) -> String {
        let first = withoutDisc(pieces[0].name)
        if meaningful(first), pieces.allSatisfy({ key($0.name) == key(pieces[0].name) }) { return first }
        return (parent as NSString).lastPathComponent
    }

    /// The files without the identical copies Finder makes beside a file ("01 Track 1 2.mp3"
    /// holding the same bytes as "01 Track 1.mp3"): within one folder, files of the same size
    /// and content count once, as the one with the shortest name.
    package static func withoutCopies(_ files: [URL]) -> (kept: [URL], copies: Int) {
        var groups: [String: [Int]] = [:]
        for (i, url) in files.enumerated() {
            guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > 0 else { continue }
            groups[url.deletingLastPathComponent().path + "\u{0}\(size)", default: []].append(i)
        }
        var dropped = Set<Int>()
        for (_, same) in groups where same.count > 1 {
            var originals: [Int] = []
            for i in same.sorted(by: { files[$0].lastPathComponent.count < files[$1].lastPathComponent.count }) {
                if originals.contains(where: { sameContent(files[$0], files[i]) }) { dropped.insert(i) } else { originals.append(i) }
            }
        }
        return (files.indices.filter { !dropped.contains($0) }.map { files[$0] }, dropped.count)
    }

    private static func sameContent(_ a: URL, _ b: URL) -> Bool {
        guard let x = try? FileHandle(forReadingFrom: a), let y = try? FileHandle(forReadingFrom: b) else { return false }
        defer { try? x.close(); try? y.close() }
        while true {
            let p = x.readData(ofLength: 1 << 20), q = y.readData(ofLength: 1 << 20)
            if p != q { return false }
            if p.isEmpty { return true }
        }
    }
}

/// Changes across the library's books. Each keeps a sensible book selected.
extension LibraryData {
    private var booksWithChapters: Set<UUID> { Set(books.filter { !$0.chapters.isEmpty }.map(\.id)) }

    /// Drops books a move left without chapters (a book that was empty already, like a new
    /// one waiting for files, stays) and selects the given book.
    private mutating func tidy(select id: UUID, hadChapters: Set<UUID>) {
        let emptied = Set(books.filter { $0.chapters.isEmpty && hadChapters.contains($0.id) }.map(\.id))
        if emptied.count < books.count { books.removeAll { emptied.contains($0.id) } }
        currentBook = bookIndex(of: id) ?? current
    }

    private mutating func takeFiles(_ ids: Set<UUID>) -> [AudioFile] {
        var taken: [AudioFile] = []
        for b in books.indices {
            for c in books[b].chapters.indices {
                taken += books[b].chapters[c].files.filter { ids.contains($0.id) }
                books[b].chapters[c].files.removeAll { ids.contains($0.id) }
            }
        }
        return taken
    }

    private mutating func dropEmptyChapters() {
        for b in books.indices { books[b].chapters.removeAll { $0.files.isEmpty } }
    }

    /// Moves chapters (from any book) into a book, before the chapter now at `position`.
    package mutating func moveChapters(_ ids: Set<UUID>, toBook bookID: UUID, at position: Int?) {
        guard let t = bookIndex(of: bookID) else { return }
        let before = booksWithChapters
        let list = books[t].chapters
        let from = min(max(position ?? list.count, 0), list.count)
        let anchor = list[from...].first { !ids.contains($0.id) }?.id
        var moving: [Chapter] = []
        for b in books.indices {
            moving += books[b].chapters.filter { ids.contains($0.id) }
            books[b].chapters.removeAll { ids.contains($0.id) }
        }
        guard !moving.isEmpty else { return }
        let at = anchor.flatMap { a in books[t].chapters.firstIndex { $0.id == a } } ?? books[t].chapters.count
        books[t].chapters.insert(contentsOf: moving, at: at)
        tidy(select: bookID, hadChapters: before)
    }

    /// Moves files (from any chapter of any book) into a chapter, before the file now at `position`.
    package mutating func moveFiles(_ ids: Set<UUID>, toChapter chapterID: UUID, at position: Int?) {
        guard let t = bookIndex(containing: chapterID),
              let c = books[t].chapters.firstIndex(where: { $0.id == chapterID }) else { return }
        let bookID = books[t].id
        let before = booksWithChapters
        let list = books[t].chapters[c].files
        let from = min(max(position ?? list.count, 0), list.count)
        let anchor = list[from...].first { !ids.contains($0.id) }?.id
        let moving = takeFiles(ids)
        guard !moving.isEmpty else { return }
        let target = books[t].chapters[c].files
        let at = anchor.flatMap { a in target.firstIndex { $0.id == a } } ?? target.count
        books[t].chapters[c].files.insert(contentsOf: moving, at: at)
        dropEmptyChapters()
        tidy(select: bookID, hadChapters: before)
    }

    /// Makes the files (from anywhere) a new chapter of a book, before the chapter now at `position`.
    package mutating func moveFilesToNewChapter(_ ids: Set<UUID>, inBook bookID: UUID, at position: Int?) {
        guard let t = bookIndex(of: bookID) else { return }
        let before = booksWithChapters
        let list = books[t].chapters
        let from = min(max(position ?? list.count, 0), list.count)
        let anchor = list[from...].first { ch in !ch.files.allSatisfy { ids.contains($0.id) } }?.id
        let moving = takeFiles(ids)
        guard let first = moving.first else { return }
        dropEmptyChapters()
        let at = anchor.flatMap { a in books[t].chapters.firstIndex { $0.id == a } } ?? books[t].chapters.count
        books[t].chapters.insert(Chapter(name: first.name, files: moving), at: at)
        tidy(select: bookID, hadChapters: before)
    }

    /// Reorders books, placing the moved ones before the book now at `position`.
    package mutating func moveBooks(_ ids: Set<UUID>, to position: Int) {
        let currentID = book.id
        let moving = books.filter { ids.contains($0.id) }
        guard !moving.isEmpty, moving.count < books.count else { return }
        let from = min(max(position, 0), books.count)
        let anchor = books[from...].first { !ids.contains($0.id) }?.id
        books.removeAll { ids.contains($0.id) }
        let at = anchor.flatMap { a in books.firstIndex { $0.id == a } } ?? books.count
        books.insert(contentsOf: moving, at: at)
        currentBook = bookIndex(of: currentID) ?? 0
    }

    /// Removes books, chapters and files by id; chapters left without files go too. A book
    /// only goes when it is removed itself, so emptying a book keeps its details.
    package mutating func remove(_ ids: Set<UUID>) {
        let currentID = book.id
        let keptIndex = current
        books.removeAll { ids.contains($0.id) }
        for b in books.indices {
            books[b].chapters.removeAll { ids.contains($0.id) }
            for c in books[b].chapters.indices { books[b].chapters[c].files.removeAll { ids.contains($0.id) } }
        }
        dropEmptyChapters()
        currentBook = bookIndex(of: currentID) ?? min(keptIndex, books.count - 1)
    }

    /// Moves chapters and files of the selected book into a new book right after it, with the
    /// same build settings. Returns the new book's id, or nil when nothing was picked.
    package mutating func separate(_ ids: Set<UUID>) -> UUID? {
        let source = current
        var moving: [Chapter] = []
        for ch in books[source].chapters {
            let picked = ch.files.filter { ids.contains($0.id) }
            if ids.contains(ch.id) || (!picked.isEmpty && picked.count == ch.files.count) {
                moving.append(ch)
            } else if !picked.isEmpty {
                moving.append(Chapter(name: picked[0].name, files: picked))
            }
        }
        guard !moving.isEmpty else { return nil }
        let movedFiles = Set(moving.flatMap { $0.files.map(\.id) })
        for c in books[source].chapters.indices { books[source].chapters[c].files.removeAll { movedFiles.contains($0.id) } }
        books[source].chapters.removeAll { $0.files.isEmpty }
        let new = Book(chapters: moving, audiobookOptions: books[source].audiobookOptions)
        books.insert(new, at: source + 1)
        currentBook = source + 1
        return new.id
    }

    package var canPassthrough: Bool { book.canPassthrough }
    package var plannedParts: [PartPlan] { book.plannedParts }
    package var estimatedOutputBytes: Int64 { book.estimatedOutputBytes }

}

extension Book {
    /// Whether the book's files can be joined as they are (see AudioSettings.canJoinUnchanged).
    package var canPassthrough: Bool { audiobookOptions.audio.canJoinUnchanged(chapters.flatMap(\.files)) }

    /// Whether creating the book joins its files as they are: Keep Files as They Are on, the
    /// files able to, and the volume not levelled.
    package var joinsUnchanged: Bool { audiobookOptions.passesThrough(chapters.flatMap(\.files)) }

    package var plannedParts: [PartPlan] { PartPlanner.plan(chapters: chapters, options: audiobookOptions) }

    /// About how large the finished audiobook will be.
    package var estimatedOutputBytes: Int64 { audiobookOptions.estimatedBytes(for: chapters) }
}
