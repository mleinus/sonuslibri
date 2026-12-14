import Foundation
import Observation
import AudiobookCore
/// A book read from a folder of audio in the library, before it is added.
package nonisolated struct LooseBook: Sendable {
    package var folder: URL
    package var book: Book
    package var cover: Data?
    package var tags: BookTags
    /// Joined from the disc folders inside its folder.
    var discSet = false

    package init(folder: URL, book: Book, cover: Data?, tags: BookTags, discSet: Bool = false) {
        self.folder = folder
        self.book = book
        self.cover = cover
        self.tags = tags
        self.discSet = discSet
    }
}

/// Books that come into the library without being ripped or added: folders of audio already
/// in the library folder.
extension LibraryEngine {
    /// Listens once to the stereo files of books adopted before adoption checked them, to note
    /// the ones that carry one voice twice, so Same as Source makes those books in mono. A file
    /// it can't tell about (silence, unreadable) is noted as stereo, as it would be encoded
    /// anyway, so it isn't listened to again at every start. Files that are missing are left
    /// for when they are back.
    /// Two things put right in books that are their own audiobook, each once for a library.
    /// Books with no reader or no description get them from their file: audiobooks added back
    /// before 2026-12-08 were read without them, though their files carry both. And books
    /// that count as changed though they hold just what their file holds are up to date
    /// again: until then, the cover moving into the book's folder counted as a change.
    /// The libraries done are listed in `settings`; the work, when there is any, is returned.
    @discardableResult
    package func mendMadeBooks(settings defaults: any SettingsStore = Platform.settings) -> Task<Void, Never>? {
        // Pictures and demo books open a fresh library at every run: remembered, each run would
        // add a folder that is soon gone to the lists.
        guard !library.isThrowaway else { return nil }
        let detailsKey = "madeDetailsReadFor", stateKey = "madeStateCheckedFor", root = library.root.path
        // Throwaway libraries remembered before they were told apart drop out of the lists.
        func done(_ key: String) -> Bool {
            let listed = defaults.stringArray(forKey: key) ?? []
            let kept = listed.filter { !Library.isThrowaway($0) }
            if kept.count < listed.count { defaults.set(kept, forKey: key) }
            return kept.contains(root)
        }
        let fill = !done(detailsKey), restamp = !done(stateKey)
        guard fill || restamp else { return nil }
        let own = data.books.filter { book in
            book.readsItsAudiobook && ((fill && (book.metadata.narratedBy.isEmpty || book.metadata.description.isEmpty))
                                       || (restamp && book.createdState == .detailsChanged))
        }
        let files = own.map { book -> (UUID, [URL], String?) in
            var paths: [String] = []
            for path in book.chapters.flatMap(\.files).map(\.storedName) where !paths.contains(path) { paths.append(path) }
            return (book.id, paths.map { URL(fileURLWithPath: $0) }, book.coverArtName)
        }
        return Task(priority: .utility) {
            var tags: [UUID: BookTags] = [:]
            var held: [UUID: (Metadata, [String])] = [:]
            var unread = false
            let rules = AddingRules(nameFromTitleTag: true, splitAtFileChapters: true)
            for (id, urls, cover) in files {
                // Read as it was when it was added, to see what the book would hold untouched.
                var added: [AddedFile] = []
                for url in urls {
                    guard var probed = try? await AudioProbe.probe(url) else { break }
                    if tags[id] == nil { tags[id] = probed.tags }
                    if (probed.tags.album ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
                        probed.tags.album = url.deletingPathExtension().lastPathComponent
                    }
                    let file = AudioFile(probed: probed, name: AudioProbe.name(of: url, probed: probed, rules: rules), storedName: url.path)
                    added.append(AddedFile(chapters: file.chapters(splitAt: probed.chapters), cover: probed.artwork, tags: probed.tags))
                }
                guard added.count == urls.count else { unread = true; continue }
                // Files that wouldn't make one book, or a book with another cover, aren't judged.
                let books = BookGrouping.group(added)
                let fromFile = books.first?.cover.flatMap { PictureSize.prepared($0, longestSide: AppSettings.shared.largestPicture)?.data }
                guard books.count == 1, fromFile == cover.flatMap({ try? Data(contentsOf: self.imageURL($0)) }) else { continue }
                var details = Metadata()
                details.fillEmpty(from: books[0].tags)
                held[id] = (details, books[0].chapters.map(\.name))
            }
            if fill { fillDetails(fromOwnAudiobooks: tags) }
            if restamp { restampUnchanged(held) }
            // A file that couldn't be read (its disk away, say) is tried again at the next launch.
            guard !unread else { return }
            for (key, wanted) in [(detailsKey, fill), (stateKey, restamp)] where wanted {
                defaults.set((defaults.stringArray(forKey: key) ?? []) + [root], forKey: key)
            }
        }
    }

    /// Books that are their own audiobook and count as changed in their details, though they
    /// hold just the details and chapter names their file does (`held`), are up to date again.
    /// Says how many.
    @discardableResult
    package func restampUnchanged(_ held: [UUID: (Metadata, [String])]) -> Int {
        var mended = 0
        for (id, file) in held {
            guard let i = data.bookIndex(of: id), data.books[i].createdState == .detailsChanged else { continue }
            var details = data.books[i].metadata
            details.detailSources = nil
            details.isbns = nil
            guard details == file.0, data.books[i].chapters.map(\.name) == file.1 else { continue }
            data.books[i].createdAs = data.books[i].createdKey
            mended += 1
        }
        return mended
    }

    /// Fills the empty details of these books from their files' tags; a book that was up to
    /// date with its file still is. Says how many books gained something.
    @discardableResult
    package func fillDetails(fromOwnAudiobooks tags: [UUID: BookTags]) -> Int {
        var changed = 0
        for (id, found) in tags {
            guard let i = data.bookIndex(of: id) else { continue }
            let wasUpToDate = data.books[i].createdState == .upToDate
            var details = data.books[i].metadata
            details.fillEmpty(from: found)
            guard details != data.books[i].metadata else { continue }
            data.books[i].metadata = details
            if wasUpToDate { data.books[i].createdAs = data.books[i].createdKey }
            changed += 1
        }
        return changed
    }

    package func checkStereoFiles() {
        let unchecked = data.stereoFilesUnchecked
        guard !unchecked.isEmpty else { return }
        let imported = importedFolder
        Task(priority: .utility) {
            var found: [String: Bool] = [:]
            for (i, stored) in unchecked.enumerated() {
                let url = Self.audioURL(stored, in: imported)
                guard FileManager.default.fileExists(atPath: url.path) else { continue }
                found[stored] = await AudioProbe.isTrueStereo(url).map { !$0 } ?? false
                // Noted as it goes, so a large library keeps what was learnt if the app quits.
                if found.count == 20 || i == unchecked.count - 1 {
                    keepMonoContent(found)
                    found.removeAll()
                }
            }
            keepMonoContent(found)
        }
    }

    /// Folders of audio in the library that have no `book.json` yet (CDs ripped there before
    /// the library existed, books copied in by hand) become books where they are: nothing is
    /// copied or moved. Their details come from the files' tags and the folder names, the disc
    /// of each file from its "CD n" folder. Sibling folders that are the discs of one book
    /// become that one book (`BookGrouping.sets`); folders whose files a book already plays are
    /// left alone.
    package func adoptLooseFolders() {
        let library = self.library
        let rules = AppSettings.shared.addingRules
        // Paths compared with links resolved: the same folder can be named "/tmp/…" or "/private/tmp/…".
        let stored = data.books.flatMap { $0.chapters.flatMap { $0.files.map(\.storedName) } }
        Task {
            let folders = await Task.detached {
                let used = Set(stored.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().deletingLastPathComponent().path })
                return library.looseBookFolders().filter { folder in
                    let path = folder.resolvingSymlinksInPath().path
                    return !used.contains { $0 == path || $0.hasPrefix(path + "/") }
                }
            }.value
            guard !folders.isEmpty else { return }
            var found: [LooseBook] = []
            for folder in folders {
                if let book = await Self.book(fromFolder: folder, root: library.root, rules: rules) { found.append(book) }
            }
            guard !found.isEmpty else { return }
            let books = Self.joiningDiscSets(found, root: library.root).map { item -> Book in
                var b = item.book
                if let cover = item.cover { b.coverArtName = storeImage(cover) }
                return b
            }
            add(books: books)
        }
    }

    /// A book from a folder of audio, read in place, its files named and split as Add Files
    /// would. Identical copies of a file in the same folder ("01 Track 1 2.mp3" beside
    /// "01 Track 1.mp3") are left out.
    package nonisolated static func book(fromFolder folder: URL, root: URL, rules: AddingRules) async -> LooseBook? {
        var chapters: [Chapter] = []
        var tags = BookTags()
        var cover: Data?
        for url in BookGrouping.withoutCopies(AudioProbe.expand([folder])).kept {
            guard let p = try? await AudioProbe.probe(url) else { continue }
            let parent = url.deletingLastPathComponent().lastPathComponent
            let disc = BookGrouping.isDiscFolder(parent) ? Int(parent.filter(\.isNumber)) : nil
            chapters += await AudioProbe.libraryChapters(of: url, probed: p, stored: url, storedName: url.path,
                                                         originalPath: nil, disc: disc, rules: rules)
            if tags.isEmpty { tags = p.tags }
            if cover == nil { cover = p.artwork }
        }
        guard !chapters.isEmpty else { return nil }
        return LooseBook(folder: folder, book: book(chapters: chapters, folder: folder, tags: tags, title: nil, root: root),
                         cover: cover, tags: tags)
    }

    /// The book for chapters read from a folder: details from the tags, else the folder names
    /// (Author / Title).
    nonisolated private static func book(chapters: [Chapter], folder: URL, tags: BookTags, title: String?, root: URL) -> Book {
        var book = Book()
        book.chapters = chapters
        book.folderName = folder.path
        book.metadata.fillEmpty(from: tags)
        if book.metadata.title.isEmpty { book.metadata.title = title ?? folder.lastPathComponent }
        let above = folder.deletingLastPathComponent()
        if book.metadata.author.isEmpty, above.standardizedFileURL.path != root.standardizedFileURL.path {
            book.metadata.author = above.lastPathComponent
        }
        let discs = Set(chapters.compactMap(\.disc))
        if !discs.isEmpty { book.discsImported = discs.max() }
        return book
    }

    /// Sibling folders that are the discs of one book, joined into it in folder order, each
    /// file numbered with its disc (a joined set's files keep theirs, later sets follow on).
    /// When they are all the folder above holds and the book is named after it, that folder is
    /// the book's ("Myrskylyhty" holding "Untitled (2)" … "Untitled (21)"), and the book stands for
    /// it in the next round, so two rip sessions' folders side by side join too; else the first
    /// disc's folder is the book's.
    package nonisolated static func joiningDiscSets(_ found: [LooseBook], root: URL) -> [LooseBook] {
        let rootPath = root.standardizedFileURL.path
        var books = found
        for _ in 0..<3 {
            var siblings: [String: [Int]] = [:]
            var parents: [String] = []
            for (i, item) in books.enumerated() {
                let parent = item.folder.deletingLastPathComponent().standardizedFileURL.path
                guard parent != rootPath else { continue }
                if siblings[parent] == nil { parents.append(parent) }
                siblings[parent, default: []].append(i)
            }
            var out = books
            var joined = Set<Int>()
            for parent in parents {
                guard let list = siblings[parent], list.count > 1 else { continue }
                let ordered = list.sorted { books[$0].folder.lastPathComponent.localizedStandardCompare(books[$1].folder.lastPathComponent) == .orderedAscending }
                let pieces = ordered.map { i in
                    BookGrouping.Piece(name: books[i].folder.lastPathComponent,
                                       seconds: books[i].book.chapters.reduce(0) { $0 + $1.duration },
                                       album: books[i].tags.album, artist: books[i].tags.artist ?? books[i].tags.albumArtist,
                                       discSet: books[i].discSet)
                }
                let sets = BookGrouping.sets(pieces)
                let deeper = books.contains { item in
                    let path = item.folder.standardizedFileURL.path
                    return path.hasPrefix(parent + "/") && item.folder.deletingLastPathComponent().standardizedFileURL.path != parent
                }
                let onlyBook = sets.count == 1 && !deeper
                for set in sets where set.count > 1 {
                    let members = set.map { ordered[$0] }
                    var chapters: [Chapter] = []
                    var discs = 0
                    for i in members {
                        let own = books[i].book.chapters.flatMap { $0.files.compactMap(\.disc) }.max() ?? 0
                        for var chapter in books[i].book.chapters {
                            for f in chapter.files.indices { chapter.files[f].disc = discs + (chapter.files[f].disc ?? 1) }
                            chapters.append(chapter)
                        }
                        discs += max(own, 1)
                    }
                    let tags = BookGrouping.setTags(books[members[0]].tags)
                    let name = BookGrouping.setName(set.map { pieces[$0] }, parent: parent)
                    // Discs with a name of their own ("Myrskylyhty CD1" in "Aarni Vuorela") keep the
                    // folder above free for the author's other books.
                    let inParent = onlyBook && name == (parent as NSString).lastPathComponent
                    let folder = inParent ? URL(fileURLWithPath: parent, isDirectory: true) : books[members[0]].folder
                    let target = members.min() ?? members[0]
                    out[target] = LooseBook(folder: folder, book: book(chapters: chapters, folder: folder, tags: tags, title: name, root: root),
                                            cover: members.lazy.compactMap { books[$0].cover }.first, tags: tags, discSet: inParent)
                    joined.formUnion(members.filter { $0 != target })
                }
            }
            guard !joined.isEmpty else { break }
            books = out.indices.filter { !joined.contains($0) }.map { out[$0] }
        }
        return books
    }

    /// Adds books to the library (taking the place of the empty book a new library starts with).
    package func add(books: [Book]) {
        guard !books.isEmpty else { return }
        edit { d in
            let onlyEmpty = d.books.count == 1 && d.books[0].isBlank
            if onlyEmpty { d.books = books } else { d.books += books }
            d.currentBook = onlyEmpty ? 0 : d.books.count - books.count
        }
    }
}
