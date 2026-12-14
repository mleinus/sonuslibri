import Foundation

/// The audiobook library: one folder holding every book, laid out Author / Title (/ CD n), as
/// iTunes keeps music. Each book's details (title, author, chapters, edition, discs, build
/// options…) are saved in a `book.json` in its own folder, next to its audio and cover, so
/// the folder is the whole truth: it can be copied, backed up or browsed in the Finder, and
/// nothing is lost if the app's own files are.
///
/// Files the app adds (copied audio, downloaded covers) wait in a hidden staging folder in the
/// library (`.sonuslibri`) until their book is written, then move into the book's folder.
/// Paths in `book.json` are relative to the book's folder; in memory they are full paths.
package struct Library {
    package static let bookFile = "book.json"
    package static let stateFolder = ".sonuslibri"
    /// The staging folder's name before the app was named SonusLibri (renamed when a library opens).
    package static let earlierStateFolder = ".audiobookmaker"
    package static let stateFile = "library.json"

    package let root: URL

    /// The folder is made when missing and taken by its real path: a folder reached through a
    /// link (`/var` is `/private/var`) is listed by its real path when the library is scanned,
    /// and books are recognised by their folders' paths.
    package init(root: URL) {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        self.root = Self.realPath(root.path).map { URL(fileURLWithPath: $0, isDirectory: true) } ?? root.standardizedFileURL
    }

    /// A path with its links followed, or nil when nothing is there. realpath, not
    /// resolvingSymlinksInPath: that one turns /private/var back into /var.
    private static func realPath(_ path: String) -> String? {
        guard let real = realpath(path, nil) else { return nil }
        defer { free(real) }
        return String(cString: real)
    }

    /// What a throwaway library's folder is called, before a number of its own.
    package static let throwawayPrefix = "SonusLibri Demo "

    /// A fresh library in the temporary folder, for pictures (`--screenshot`) and demo books,
    /// so they never write into the person's. The settings keep nothing about it.
    package static func throwaway() -> Library {
        Library(root: FileManager.default.temporaryDirectory.appendingPathComponent(throwawayPrefix + UUID().uuidString, isDirectory: true))
    }

    /// Whether a library folder is a throwaway one (`throwaway()`), still there or not.
    package static func isThrowaway(_ path: String) -> Bool {
        let folder = URL(fileURLWithPath: path)
        guard folder.lastPathComponent.hasPrefix(throwawayPrefix),
              let temporary = realPath(FileManager.default.temporaryDirectory.path) else { return false }
        return realPath(folder.deletingLastPathComponent().path) == temporary
    }

    package var isThrowaway: Bool { Self.isThrowaway(root.path) }

    package var staging: URL { root.appendingPathComponent(Self.stateFolder, isDirectory: true) }

    /// Whether a path is inside the library folder, links followed (its folder's real path):
    /// what a book's file list says can't make the app change files elsewhere.
    /// Paths with "." or ".." parts and links as the last part are refused outright, since
    /// the system follows a link before "..", which string rules don't.
    package func holds(_ path: String) -> Bool {
        let raw = path.split(separator: "/", omittingEmptySubsequences: true)
        guard path.hasPrefix("/"), let name = raw.last, !raw.contains(where: { $0 == ".." || $0 == "." }) else { return false }
        if (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType == .typeSymbolicLink { return false }
        guard let folder = Self.realPath(raw.dropLast().map(String.init).reduce("") { $0 + "/" + $1 }.ifEmpty("/")),
              let base = Self.realPath(root.path) else { return false }
        return (folder + "/" + name).hasPrefix(base + "/")
    }
    /// Added audio and pictures waiting in the staging folder for their book to be written.
    package var stagedAudio: URL { staging.appendingPathComponent("Audio", isDirectory: true) }
    package var stagedPictures: URL { staging.appendingPathComponent("Pictures", isDirectory: true) }

    /// Moves what waits in the staging folders earlier versions used into today's, once, when
    /// the library opens: the whole folder from before the app was named SonusLibri
    /// (`.audiobookmaker`), then its Imported and Images folders.
    package func moveEarlierStagingFolders() {
        let fm = FileManager.default
        moveEarlierStateFolder()
        for (old, new) in [("Imported", stagedAudio), ("Images", stagedPictures)] {
            let earlier = staging.appendingPathComponent(old, isDirectory: true)
            guard fm.fileExists(atPath: earlier.path) else { continue }
            if !fm.fileExists(atPath: new.path), (try? fm.moveItem(at: earlier, to: new)) != nil { continue }
            try? fm.createDirectory(at: new, withIntermediateDirectories: true)
            for item in (try? fm.contentsOfDirectory(atPath: earlier.path)) ?? [] where !fm.fileExists(atPath: new.appendingPathComponent(item).path) {
                try? fm.moveItem(at: earlier.appendingPathComponent(item), to: new.appendingPathComponent(item))
            }
            if ((try? fm.contentsOfDirectory(atPath: earlier.path)) ?? []).isEmpty { try? fm.removeItem(at: earlier) }
        }
    }

    /// The staging folder from before the app was named SonusLibri becomes today's. Left alone
    /// while an older copy still has the library open (its lock in there is held), so that
    /// copy's files don't move under it; the next opening moves it. When both folders exist,
    /// what only the earlier one has moves across.
    private func moveEarlierStateFolder() {
        let fm = FileManager.default
        let earlier = root.appendingPathComponent(Self.earlierStateFolder, isDirectory: true)
        guard fm.fileExists(atPath: earlier.path) else { return }
        let lock = (try? Data(contentsOf: earlier.appendingPathComponent("lock.json")))
            .flatMap { try? JSONDecoder().decode(LibraryLock.self, from: $0) }
        if let lock, lock.isHeld() { return }
        try? fm.removeItem(at: earlier.appendingPathComponent("lock.json"))
        if !fm.fileExists(atPath: staging.path), (try? fm.moveItem(at: earlier, to: staging)) != nil { return }
        try? fm.createDirectory(at: staging, withIntermediateDirectories: true)
        for item in (try? fm.contentsOfDirectory(atPath: earlier.path)) ?? [] where !fm.fileExists(atPath: staging.appendingPathComponent(item).path) {
            try? fm.moveItem(at: earlier.appendingPathComponent(item), to: staging.appendingPathComponent(item))
        }
        if ((try? fm.contentsOfDirectory(atPath: earlier.path)) ?? []).isEmpty { try? fm.removeItem(at: earlier) }
    }

    /// `~/Music/SonusLibri`, unless another folder is chosen in Settings → General.
    package static var defaultRoot: URL { defaultRoot(home: FileManager.default.homeDirectoryForCurrentUser) }

    package static func defaultRoot(home: URL) -> URL {
        home.appendingPathComponent("Music/SonusLibri", isDirectory: true)
    }

    /// The default library folder from before the app was named SonusLibri
    /// (`~/Music/Audiobook Maker`) becomes `~/Music/SonusLibri`, once, when the app starts with
    /// the default folder chosen. Nothing moves when both exist.
    package static func moveEarlierDefaultFolder(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let fm = FileManager.default
        let earlier = home.appendingPathComponent("Music/Audiobook Maker", isDirectory: true)
        let current = defaultRoot(home: home)
        guard fm.fileExists(atPath: earlier.path), !fm.fileExists(atPath: current.path) else { return }
        try? fm.moveItem(at: earlier, to: current)
    }

    // MARK: Reading

    /// Every book in the library: each `book.json` below the root (not inside another book's
    /// folder, not in the staging folder), with full paths.
    package func books() -> [Book] {
        bookFolders().compactMap(readBook)
    }

    package func bookFolders() -> [URL] {
        var found: [URL] = []
        let fm = FileManager.default
        guard let walk = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                       options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        if fm.fileExists(atPath: root.appendingPathComponent(Self.bookFile).path) { return [root] }
        for case let url as URL in walk {
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
            if walk.level > 6 { walk.skipDescendants(); continue }
            if fm.fileExists(atPath: url.appendingPathComponent(Self.bookFile).path) {
                found.append(url)
                walk.skipDescendants()
            }
        }
        return found
    }

    package func readBook(in folder: URL) -> Book? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(Self.bookFile)),
              let file = try? JSONDecoder().decode(BookFile.self, from: data) else { return nil }
        return Self.loaded(file.book, folder: folder)
    }

    /// What the library keeps beside the books: the disc IDs imported, the CD quality and the
    /// rename pattern last used.
    package func state() -> LibraryState {
        (try? Data(contentsOf: staging.appendingPathComponent(Self.stateFile)))
            .flatMap { try? JSONDecoder().decode(LibraryState.self, from: $0) } ?? LibraryState()
    }

    // MARK: Writing

    /// Writes a book into its folder: newly added audio and pictures (still in the staging
    /// folder) move into it, and `book.json` is saved with paths relative to the folder.
    /// Returns the book with its folder and the files' new places.
    /// A book whose author or title changed first moves its folder to the new Author / Title
    /// (`renamedFolder`), unless `rename` is off (its audio is being heard, say).
    @discardableResult
    package func write(_ book: Book, stagedAudio: URL, stagedImages: URL, rename: Bool = true) throws -> Book {
        let fm = FileManager.default
        var b = book
        if rename, let target = renamedFolder(for: b) { b = try move(b, to: target) }
        let folder = b.folderName.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? newFolder(for: b)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        b.folderName = folder.path

        // What the book lists already: no two of its files become one file on disk.
        var listed = Set(Self.listedPaths(of: b))
        // Where each staged file went: the chapters cut from one file (its own chapter marks)
        // all name it, and only the first finds it still staged.
        var went: [String: String] = [:]
        func adopt(_ path: String, from staged: URL, as preferred: String? = nil) throws -> String {
            let source = path.hasPrefix("/") ? URL(fileURLWithPath: path) : staged.appendingPathComponent(path)
            if let target = went[source.path] { return target }
            let target = try place(source, keeping: path, as: preferred)
            went[source.path] = target
            return target
        }
        func place(_ source: URL, keeping path: String, as preferred: String?) throws -> String {
            // Files elsewhere stay where they are; a staged file that has gone keeps its name.
            guard source.path.hasPrefix(staging.path + "/"), fm.fileExists(atPath: source.path) else { return path }
            let name = preferred.map { $0 + "." + source.pathExtension } ?? source.lastPathComponent
            // The folder may hold this very file already, left by a book removed and now added
            // again: that one is used, and no "Name 2" copy is put beside it.
            if let same = Self.sameFile(as: source, in: folder, preferred: name, besides: listed) {
                try? fm.removeItem(at: source)
                listed.insert(same.path)
                return same.path
            }
            let target = Self.unique(in: folder, preferred: name)
            try fm.moveItem(at: source, to: target)
            listed.insert(target.path)
            return target.path
        }
        for c in b.chapters.indices {
            for f in b.chapters[c].files.indices {
                b.chapters[c].files[f].storedName = try adopt(b.chapters[c].files[f].storedName, from: stagedAudio)
            }
            if let art = b.chapters[c].artName { b.chapters[c].artName = try adopt(art, from: stagedImages, as: "chapter art") }
        }
        if let cover = b.coverArtName { b.coverArtName = try adopt(cover, from: stagedImages, as: "cover") }
        b = b.keepingCreatedState(of: book)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(BookFile(book: Self.stored(b, folder: folder))).write(to: folder.appendingPathComponent(Self.bookFile), options: .atomic)
        return b
    }

    /// A book taken out of the library: its `book.json` goes at once (so it is no longer
    /// listed); its folder is moved to the Trash later (`trash`), so Undo can still bring it back.
    package func forget(folder: URL) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(Self.bookFile))
    }

    /// Moves a removed book's folder to the Trash, where it can still be recovered. Where the
    /// system has no Trash Foundation can reach (Linux, Windows), it goes into the library's
    /// `.sonuslibri/Removed` folder instead: never deleted outright.
    package func trash(folder: URL) {
        let fm = FileManager.default
        guard folder.path.hasPrefix(root.path + "/"), fm.fileExists(atPath: folder.path),
              !fm.fileExists(atPath: folder.appendingPathComponent(Self.bookFile).path) else { return }
        #if canImport(Darwin)
        try? fm.trashItem(at: folder, resultingItemURL: nil)
        #else
        let removed = staging.appendingPathComponent("Removed", isDirectory: true)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        try? fm.createDirectory(at: removed, withIntermediateDirectories: true)
        try? fm.moveItem(at: folder, to: removed.appendingPathComponent("\(folder.lastPathComponent) \(stamp)"))
        #endif
    }

    /// Deletes for good what a removed book left in the library: for a book whose removal can
    /// no longer be taken back, in a program that runs on. Its folder goes whole only when
    /// nothing in it belongs to a book still in the library: no `book.json` in it or below,
    /// and none of `kept`, the files those books list. Otherwise only `files`, what the removed
    /// book itself listed, go. Nothing outside the library is touched, by a link or by "..".
    package func delete(removed folder: URL, files: [String], keeping kept: Set<String>) {
        let fm = FileManager.default
        // Every path is compared by its real one, links followed: a file has one of those,
        // whatever name it was listed by.
        let keptPaths = Set(kept.map { Self.real($0) ?? URL(fileURLWithPath: $0).standardizedFileURL.path })
        var isFolder: ObjCBool = false
        if holds(folder.path), let real = Self.real(folder.path), !isOwn(real),
           fm.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue,
           !keptPaths.contains(where: { $0.hasPrefix(real + "/") }), !holdsABook(folder) {
            try? fm.removeItem(at: folder)
            // The author's folder, when this was its last book.
            removeIfEmpty(folder.deletingLastPathComponent())
            return
        }
        delete(files: files, keeping: kept)
    }

    /// Deletes books' files that nothing lists any more (`kept` are the paths still listed):
    /// plain files inside the library only, never its own record.
    package func delete(files: [String], keeping kept: Set<String>) {
        let fm = FileManager.default
        let keptPaths = Set(kept.map { Self.real($0) ?? URL(fileURLWithPath: $0).standardizedFileURL.path })
        for path in Set(files) where holds(path) {
            guard let real = Self.real(path), !isOwn(real), !keptPaths.contains(real),
                  (try? fm.attributesOfItem(atPath: path))?[.type] as? FileAttributeType == .typeRegular else { continue }
            try? fm.removeItem(atPath: path)
        }
    }

    /// The path the system reaches by `path`, every link followed; nil when nothing is there.
    private static func real(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// Whether a real path is the library's own record rather than a book's audio or pictures:
    /// its state folder, anything in it, or a `book.json`. Names are compared without case,
    /// as some disks keep them: that only ever refuses more.
    private func isOwn(_ real: String) -> Bool {
        let path = real.lowercased()
        let state = (Self.real(staging.path) ?? staging.standardizedFileURL.path).lowercased()
        return path == state || path.hasPrefix(state + "/") || (path as NSString).lastPathComponent == Self.bookFile.lowercased()
    }

    /// Whether a folder, or any folder below it, is a book's own (has its `book.json`).
    private func holdsABook(_ folder: URL) -> Bool {
        let fm = FileManager.default
        if fm.fileExists(atPath: folder.appendingPathComponent(Self.bookFile).path) { return true }
        return (fm.subpaths(atPath: folder.path) ?? []).contains { ($0 as NSString).lastPathComponent == Self.bookFile }
    }

    /// Files a removed book listed, in a folder another book has since taken (the same book
    /// added again): they go to the Trash one by one, as the folder itself stays. `kept` are the
    /// files the books now in the library list.
    package func trash(files: [String], notIn kept: Set<String>) {
        let fm = FileManager.default
        for path in Set(files) where path.hasPrefix(root.path + "/") && !kept.contains(path) && fm.fileExists(atPath: path) {
            let url = URL(fileURLWithPath: path)
            #if canImport(Darwin)
            try? fm.trashItem(at: url, resultingItemURL: nil)
            #else
            let removed = staging.appendingPathComponent("Removed", isDirectory: true)
            try? fm.createDirectory(at: removed, withIntermediateDirectories: true)
            try? fm.moveItem(at: url, to: Self.unique(in: removed, preferred: url.lastPathComponent))
            #endif
        }
    }

    /// Every file a book lists by full path: its audio, its chapters' pictures and its cover.
    package static func listedPaths(of book: Book) -> [String] {
        (book.chapters.flatMap { $0.files.map(\.storedName) + [$0.artName].compactMap { $0 } } + [book.coverArtName].compactMap { $0 })
            .filter { $0.hasPrefix("/") }
    }

    package func writeState(_ state: LibraryState) throws {
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: staging.appendingPathComponent(Self.stateFile), options: .atomic)
    }

    /// The author's folder name, in the library and in the output folder: "Unknown Author"
    /// when the book names none.
    package static func authorFolder(_ author: String) -> String {
        let author = author.trimmingCharacters(in: .whitespaces)
        return AudiobookFiles.safeFileName(author.isEmpty ? Book.unknownAuthor : author)
    }

    /// A free Author / Title folder for a new book ("Title 2" when another book has the name).
    package func newFolder(for book: Book) -> URL {
        let base = root.appendingPathComponent(Self.authorFolder(book.metadata.author), isDirectory: true)
        let title = AudiobookFiles.safeFileName(book.displayTitle)
        var folder = base.appendingPathComponent(title, isDirectory: true)
        var n = 2
        while FileManager.default.fileExists(atPath: folder.appendingPathComponent(Self.bookFile).path) {
            folder = base.appendingPathComponent("\(title) \(n)", isDirectory: true)
            n += 1
        }
        return folder
    }

    // MARK: Renaming a book's folder

    /// Where a book's folder belongs now that its author or title changed: a free Author /
    /// Title folder. nil when it is there already (also as "Title 2", the name a second book of
    /// the same name got), when the book has no title yet, when its folder isn't an Author /
    /// Title folder of the library (the library itself, one found deeper down) or isn't on disk.
    package func renamedFolder(for book: Book) -> URL? {
        let fm = FileManager.default
        guard let path = book.folderName, !book.metadata.title.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        guard folder.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path,
              fm.fileExists(atPath: folder.path) else { return nil }
        let author = Self.authorFolder(book.metadata.author)
        let title = AudiobookFiles.safeFileName(book.displayTitle)
        let current = folder.lastPathComponent
        let numbered = current.hasPrefix(title + " ") && Int(current.dropFirst(title.count + 1)) != nil
        if folder.deletingLastPathComponent().lastPathComponent == author, current == title || numbered { return nil }
        let base = root.appendingPathComponent(author, isDirectory: true)
        var target = base.appendingPathComponent(title, isDirectory: true)
        var n = 2
        // The same folder under another case of its name counts as free (a case-only rename).
        while fm.fileExists(atPath: target.path), !Self.sameItem(target, folder) {
            target = base.appendingPathComponent("\(title) \(n)", isDirectory: true)
            n += 1
        }
        return target
    }

    /// Moves a book's folder, with everything in it, and gives the book its files' new paths.
    /// An author's folder left empty goes too.
    package func move(_ book: Book, to target: URL) throws -> Book {
        let fm = FileManager.default
        guard let path = book.folderName else { return book }
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if Self.sameItem(folder, target) {
            // Only the case changes: through a temporary name, as the disk sees both as one.
            let temp = folder.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString)", isDirectory: true)
            try fm.moveItem(at: folder, to: temp)
            do { try fm.moveItem(at: temp, to: target) } catch {
                try? fm.moveItem(at: temp, to: folder)
                throw error
            }
        } else {
            try fm.moveItem(at: folder, to: target)
        }
        removeIfEmpty(folder.deletingLastPathComponent())
        return Self.relocated(book, from: folder, to: target)
    }

    /// The book with every path inside `old` moved to `new`.
    package static func relocated(_ book: Book, from old: URL, to new: URL) -> Book {
        var b = book
        let prefix = old.path.hasSuffix("/") ? old.path : old.path + "/"
        func moved(_ path: String) -> String {
            path.hasPrefix(prefix) ? new.appendingPathComponent(String(path.dropFirst(prefix.count))).path : path
        }
        for c in b.chapters.indices {
            for f in b.chapters[c].files.indices { b.chapters[c].files[f].storedName = moved(b.chapters[c].files[f].storedName) }
            b.chapters[c].artName = b.chapters[c].artName.map(moved)
        }
        b.coverArtName = b.coverArtName.map(moved)
        b.folderName = new.path
        return b
    }

    /// Whether two paths are the same file or folder on disk.
    package static func sameItem(_ a: URL, _ b: URL) -> Bool {
        let fm = FileManager.default
        guard let x = try? fm.attributesOfItem(atPath: a.path), let y = try? fm.attributesOfItem(atPath: b.path),
              let fx = x[.systemFileNumber] as? NSNumber, let fy = y[.systemFileNumber] as? NSNumber,
              let dx = x[.systemNumber] as? NSNumber, let dy = y[.systemNumber] as? NSNumber else { return false }
        return fx == fy && dx == dy
    }

    /// Removes a folder inside the library (never the library itself) when nothing is left in it.
    private func removeIfEmpty(_ folder: URL) {
        let fm = FileManager.default
        guard folder.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path + "/"),
              let items = try? fm.contentsOfDirectory(atPath: folder.path),
              items.allSatisfy({ $0 == ".DS_Store" }) else { return }
        try? fm.removeItem(at: folder)
    }

    // MARK: Paths in book.json

    /// The book as saved: paths inside its folder relative to it, its folder left out (the
    /// folder is where the file is).
    package static func stored(_ book: Book, folder: URL) -> Book {
        var b = book
        let prefix = folder.path.hasSuffix("/") ? folder.path : folder.path + "/"
        func relative(_ path: String) -> String { path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : path }
        for c in b.chapters.indices {
            for f in b.chapters[c].files.indices { b.chapters[c].files[f].storedName = relative(b.chapters[c].files[f].storedName) }
            b.chapters[c].artName = b.chapters[c].artName.map(relative)
        }
        b.coverArtName = b.coverArtName.map(relative)
        b.folderName = nil
        return b
    }

    /// The book as read: relative paths made full from its folder.
    package static func loaded(_ book: Book, folder: URL) -> Book {
        var b = book
        func full(_ path: String) -> String { path.hasPrefix("/") ? path : folder.appendingPathComponent(path).path }
        for c in b.chapters.indices {
            for f in b.chapters[c].files.indices { b.chapters[c].files[f].storedName = full(b.chapters[c].files[f].storedName) }
            b.chapters[c].artName = b.chapters[c].artName.map(full)
        }
        b.coverArtName = b.coverArtName.map(full)
        b.folderName = folder.path
        return b
    }

    /// A name in `folder` no file has yet: `preferred`, else "Name 2.ext", "Name 3.ext"…
    package static func unique(in folder: URL, preferred: String) -> URL {
        var n = 1
        while FileManager.default.fileExists(atPath: numbered(preferred, n, in: folder).path) { n += 1 }
        return numbered(preferred, n, in: folder)
    }

    /// `preferred` itself as the first, then "Name 2.ext", "Name 3.ext"…
    private static func numbered(_ preferred: String, _ n: Int, in folder: URL) -> URL {
        guard n > 1 else { return folder.appendingPathComponent(preferred) }
        let base = (preferred as NSString).deletingPathExtension, ext = (preferred as NSString).pathExtension
        return folder.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
    }

    /// A file in `folder` under `preferred` or one of its numbered names that holds exactly what
    /// `source` holds, and is none of `besides`.
    package static func sameFile(as source: URL, in folder: URL, preferred: String, besides: Set<String>) -> URL? {
        let fm = FileManager.default
        func size(_ url: URL) -> UInt64? { (try? fm.attributesOfItem(atPath: url.path))?[.size] as? UInt64 }
        guard let wanted = size(source) else { return nil }
        var n = 1
        while true {
            let candidate = numbered(preferred, n, in: folder)
            var isFolder: ObjCBool = false
            guard fm.fileExists(atPath: candidate.path, isDirectory: &isFolder) else { return nil }
            if !isFolder.boolValue, !besides.contains(candidate.path), size(candidate) == wanted,
               fm.contentsEqual(atPath: source.path, andPath: candidate.path) { return candidate }
            n += 1
        }
    }

    // MARK: Folders without a book.json

    /// Folders of audio in the library that no `book.json` describes yet (ripped or copied
    /// there before the library existed, or by hand): a folder of audio files, or one whose
    /// "CD n" folders hold the audio. Each becomes a book.
    package func looseBookFolders() -> [URL] {
        let fm = FileManager.default
        let books = Set(bookFolders().map(\.standardizedFileURL.path))
        var found: [URL] = []
        guard let walk = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                       options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        for case let url as URL in walk {
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
            if books.contains(url.standardizedFileURL.path) || walk.level > 6 { walk.skipDescendants(); continue }
            let children = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            let audio = children.contains { AudioProbe.isAudio($0) && !BookGrouping.playlistExtensions.contains($0.pathExtension.lowercased()) }
            let discs = children.contains { BookGrouping.isDiscFolder($0.lastPathComponent) && Self.holdsAudio($0) }
            if BookGrouping.isDiscFolder(url.lastPathComponent) { continue }
            if audio || discs {
                found.append(url)
                walk.skipDescendants()
            }
        }
        return found
    }

    private static func holdsAudio(_ folder: URL) -> Bool {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
            .contains(where: AudioProbe.isAudio)
    }
}

/// What `book.json` holds.
package struct BookFile: Codable {
    package var version = 1
    package var book: Book

    package init(version: Int = 1, book: Book) {
        self.version = version
        self.book = book
    }
}

/// What the library keeps beside its books.
package struct LibraryState: Codable, Equatable {
    package var importAudio = AudioSettings()
    package var renameOptions = RenameOptions()
    /// Discs imported by earlier versions (their table-of-contents keys). No longer read: a list
    /// kept apart from the books went on saying a disc was in the library after its tracks were
    /// removed. Each ripped file now carries its disc's key (`AudioFile.discKey`) instead.
    package var importedCDs: [String] = []
    /// The disc information the person chose for a disc (table-of-contents key → the match's
    /// label, or `DiscChoice.none` for "Don't Use Disc Information"), so a disc the lookup
    /// services name wrongly is named the same way the next time it goes in.
    package var discChoices: [String: String]?

    package init(importAudio: AudioSettings = AudioSettings(), renameOptions: RenameOptions = RenameOptions(),
                 discChoices: [String: String] = [:]) {
        self.importAudio = importAudio
        self.renameOptions = renameOptions
        self.discChoices = discChoices.isEmpty ? nil : discChoices
    }
}

/// What a remembered disc information choice holds when the person said not to use any.
package enum DiscChoice {
    package static let none = "\u{1}none"
}

/// Who has a library open. One copy of the app at a time writes into a library: a second
/// (another build, or another Mac on a shared folder) opens it read-only. The holder renews the
/// lock every few minutes; a lock left by a program that ended without letting go (a crash)
/// is taken over once it is old, or at once when that program is gone from this computer.
package struct LibraryLock: Codable, Hashable, Sendable {
    package var pid: Int32
    package var host: String
    package var date: Date

    package init(pid: Int32, host: String, date: Date) {
        self.pid = pid
        self.host = host
        self.date = date
    }

    package static let lifetime: TimeInterval = 600
    package static let renewal: TimeInterval = 120
    /// This computer's name as the system has it set. (Foundation's `hostName` asks the
    /// network and differs from run to run: "my-mac.local", then "my-mac.localdomain".)
    package static let thisHost: String = {
        #if os(Windows)
        return ProcessInfo.processInfo.hostName
        #else
        var name = [CChar](repeating: 0, count: 256)
        guard gethostname(&name, name.count) == 0 else { return ProcessInfo.processInfo.hostName }
        return String(decoding: name.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        #endif
    }()

    /// Whether a lock's computer is this one: the name's first part, in any case, so a lock
    /// written under another form of the same name counts.
    package static func sameHost(_ a: String, _ b: String) -> Bool {
        func short(_ s: String) -> String { s.split(separator: ".").first.map(String.init)?.lowercased() ?? s.lowercased() }
        return short(a) == short(b)
    }

    package static var mine: LibraryLock {
        LibraryLock(pid: ProcessInfo.processInfo.processIdentifier, host: thisHost, date: Date())
    }

    package var isMine: Bool { pid == ProcessInfo.processInfo.processIdentifier && Self.sameHost(host, Self.thisHost) }

    /// Whether the program that took it still holds it.
    package func isHeld(now: Date = Date()) -> Bool {
        guard now.timeIntervalSince(date) < Self.lifetime else { return false }
        #if os(Windows)
        return true
        #else
        guard Self.sameHost(host, Self.thisHost) else { return true }
        return kill(pid, 0) == 0 || errno == EPERM
        #endif
    }
}

extension Library {
    private var lockURL: URL { staging.appendingPathComponent("lock.json") }

    private func readLock() -> LibraryLock? {
        (try? Data(contentsOf: lockURL)).flatMap { try? JSONDecoder().decode(LibraryLock.self, from: $0) }
    }

    /// Takes the library for this program. nil when it has it; otherwise the lock of the
    /// program that does, and this one should only read.
    package func acquireLock() -> LibraryLock? {
        if let held = readLock(), !held.isMine, held.isHeld() { return held }
        try? FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        try? JSONEncoder().encode(LibraryLock.mine).write(to: lockURL, options: .atomic)
        return nil
    }

    /// Renews this program's lock (every `LibraryLock.renewal` seconds while open).
    package func renewLock() {
        guard readLock()?.isMine == true else { return }
        try? JSONEncoder().encode(LibraryLock.mine).write(to: lockURL, options: .atomic)
    }

    package func releaseLock() {
        if readLock()?.isMine == true { try? FileManager.default.removeItem(at: lockURL) }
    }
}

private extension String {
    func ifEmpty(_ other: String) -> String { isEmpty ? other : self }
}
