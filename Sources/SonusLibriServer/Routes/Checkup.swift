import Foundation
import Hummingbird
import AudiobookCore
import AudiobookEngine

/// What Check Library reads from the disk, taken on the main thread and read off it. (The
/// Mac's reading lives with its Check Library window; this is the same reading for a server.)
struct LibraryReading: Sendable {
    var audio: [String]
    var pictures: [String]
    var folders: [String]
    var ripsFolder: String
    var keptForRips: Set<String>
    var created: [(book: UUID, files: [String])]
    var halfRipped: [(label: String, progress: String, book: UUID, discKey: String)]

    func read() -> LibraryInventory {
        let fm = FileManager.default
        var inventory = LibraryInventory()
        inventory.missing = Set((audio + pictures).filter { !fm.fileExists(atPath: $0) })
        for path in Set(pictures) where !inventory.missing.contains(path) {
            guard let size = Platform.pictures.size(ofPictureAt: URL(fileURLWithPath: path)) else { continue }
            inventory.pictureSides[path] = max(size.width, size.height)
        }
        for folder in folders {
            guard let walk = fm.enumerator(at: URL(fileURLWithPath: folder, isDirectory: true), includingPropertiesForKeys: [.isRegularFileKey],
                                           options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in walk where (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                inventory.files.append(url.path)
            }
        }
        inventory.keptForRips = keptForRips
        let rips = (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: ripsFolder, isDirectory: true), includingPropertiesForKeys: nil,
                                                options: [.skipsHiddenFiles])) ?? []
        inventory.leftoverFolders = rips.filter { !fm.fileExists(atPath: $0.appendingPathComponent(LibraryEngine.journalName).path) }
            .map { $0.path + "/" }
        inventory.createdFilesGone = Set(created.filter { !$0.files.isEmpty && !$0.files.allSatisfy(fm.fileExists(atPath:)) }.map(\.book))
        inventory.halfRipped = halfRipped
        return inventory
    }
}

struct FindingsView: Encodable {
    struct Finding: Encodable {
        var id: String
        var kind: String
        var kindTitle: String
        var explanation: String
        var books: [UUID]
        var title: String
        var detail: String
        var paths: [String]
        var discKey: String?
        /// An out-of-date audiobook whose details can be written into it without making it again.
        var canUpdateDetails: Bool
    }

    var findings: [Finding]
}

extension EngineServer {
    private var listedBooks: [Book] { engine.data.books.filter(\.isListed) }

    private func audioPath(_ stored: String) -> String { LibraryEngine.audioURL(stored, in: engine.importedFolder).path }
    private func picturePath(_ name: String) -> String { engine.imageURL(name).path }

    /// What the library's books use on the disk: nothing of this is ever thrown away from a page.
    private func usedPaths() -> (audio: Set<String>, pictures: Set<String>, rips: Set<String>) {
        let books = listedBooks
        let kept = engine.pausedRips.flatMap { journal in journal.done.map(\.file) + journal.done.flatMap(\.chapter.files).map { audioPath($0.storedName) } }
        return (Set(books.flatMap { LibraryCheckup.audioFiles(of: $0, path: audioPath) }),
                Set(books.flatMap { LibraryCheckup.pictures(of: $0, path: picturePath) }), Set(kept))
    }

    func libraryReading() -> LibraryReading {
        let books = listedBooks
        let used = usedPaths()
        let waiting = Set(engine.waitingRips.map(\.discKey))
        return LibraryReading(audio: books.flatMap { LibraryCheckup.audioFiles(of: $0, path: audioPath) },
                              pictures: books.flatMap { LibraryCheckup.pictures(of: $0, path: picturePath) },
                              folders: books.compactMap(\.folderName) + [engine.importedFolder.path, engine.imagesFolder.path],
                              ripsFolder: engine.ripsFolder.path, keptForRips: used.rips,
                              created: books.filter { $0.lastCreated != nil }.map { ($0.id, $0.createdFiles ?? []) },
                              halfRipped: engine.pausedRips.filter { waiting.contains($0.discKey) }.map { ($0.label, $0.progress, $0.bookID, $0.discKey) })
    }

    private func checked() async -> [CheckupFinding] {
        let reading = libraryReading()
        let inventory = await Task.detached { reading.read() }.value
        return LibraryCheckup.findings(listedBooks, inventory: inventory, pictureLimit: AppSettings.shared.largestPicture,
                                       audioPath: audioPath, picturePath: picturePath)
    }

    /// Check Library: what is wrong with the library on the disk, and putting it right.
    func addCheckupRoutes(to router: Router<ServerContext>) {
        action(router, "/api/library/check") { asked in
            let server = asked.server, engine = asked.engine
            let findings = await server.checked().map { finding in
                let updatable = finding.kind == .outOfDate && finding.books.first.flatMap { id in engine.data.books.first { $0.id == id } }.map(engine.canUpdateDetails) == true
                return FindingsView.Finding(id: finding.id, kind: finding.kind.rawValue, kindTitle: finding.kind.title, explanation: finding.kind.explanation,
                                            books: finding.books, title: finding.title, detail: finding.detail, paths: finding.paths,
                                            discKey: finding.discKey, canUpdateDetails: updatable)
            }
            return ["findings": try Wire.object(findings)]
        }

        // The files a book lists that are gone are taken out of it (Undo puts them back).
        action(router, "/api/library/check/remove-missing") { asked in
            let server = asked.server, engine = asked.engine
            let id = try asked.book(try asked.id("book")).id
            guard let paths = asked.body["paths"] as? [String] else { throw Asked.wrong("“paths” is needed, as a list of the missing files.") }
            // Only files that really are gone: a page's word doesn't take a file that is there out of its book.
            let gone = Set(paths.filter { !FileManager.default.fileExists(atPath: $0) })
            guard !gone.isEmpty else { throw Asked.cannot("Those files are there; nothing was taken out.") }
            engine.edit { data in
                guard let b = data.bookIndex(of: id) else { return }
                for c in data.books[b].chapters.indices {
                    data.books[b].chapters[c].files.removeAll { gone.contains(server.audioPath($0.storedName)) }
                    if let art = data.books[b].chapters[c].artName, gone.contains(server.picturePath(art)) { data.books[b].chapters[c].artName = nil }
                }
                data.books[b].chapters.removeAll { $0.files.isEmpty }
                if let cover = data.books[b].coverArtName, gone.contains(server.picturePath(cover)) { data.books[b].coverArtName = nil }
            }
            return [:]
        }

        // Missing files are copied back from a folder of a source, by name.
        action(router, "/api/library/check/locate") { asked in
            let server = asked.server, engine = asked.engine
            guard let paths = asked.body["paths"] as? [String] else { throw Asked.wrong("“paths” is needed, as a list of the missing files.") }
            let places = server.places
            let folder = try places.resolve(asked.has("path") ? try asked.string("path") : "", in: try places.source(try asked.int("source")))
            let used = server.usedPaths()
            let library = engine.library
            let outcome = await Task.detached { () -> (restored: Int, failed: [String]) in
                let fm = FileManager.default
                var byName: [String: URL] = [:]
                if let walk = fm.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
                    for case let url as URL in walk where byName[url.lastPathComponent] == nil {
                        // A link may lead out of the source: only files that are there themselves.
                        let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                        if values?.isRegularFile == true, values?.isSymbolicLink != true { byName[url.lastPathComponent] = url }
                    }
                }
                var restored = 0
                var failed: [String] = []
                for path in paths {
                    let target = URL(fileURLWithPath: path)
                    // Copied back only where a book lists a file, and only into the library.
                    guard used.audio.contains(path) || used.pictures.contains(path), library.holds(path) else {
                        failed.append("\(target.lastPathComponent): not a file a book of this library lists")
                        continue
                    }
                    guard !fm.fileExists(atPath: path), let source = byName[target.lastPathComponent] else { continue }
                    do {
                        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try fm.copyItem(at: source, to: target)
                        restored += 1
                    } catch {
                        failed.append("\(target.lastPathComponent): \(error.localizedDescription)")
                    }
                }
                return (restored, failed)
            }.value
            return ["restored": outcome.restored, "failed": outcome.failed]
        }

        // Pictures larger than Settings allows are scaled down in place.
        action(router, "/api/library/check/shrink") { asked in
            let server = asked.server, engine = asked.engine
            guard let paths = asked.body["paths"] as? [String] else { throw Asked.wrong("“paths” is needed, as a list of the pictures.") }
            let limit = AppSettings.shared.largestPicture
            guard limit > 0 else { throw Asked.cannot("Settings → General sets no largest picture size, so there is nothing to scale down to.") }
            let pictures = server.usedPaths().pictures
            let library = engine.library
            let outcome = await Task.detached { () -> (done: Int, renamed: [(String, String)], failed: [String]) in
                var done = 0
                var renamed: [(String, String)] = []
                var failed: [String] = []
                for path in paths {
                    let url = URL(fileURLWithPath: path)
                    guard pictures.contains(path), library.holds(path) else {
                        failed.append("\(url.lastPathComponent) (not a picture a book of this library uses)")
                        continue
                    }
                    guard let data = try? Data(contentsOf: url), let prepared = PictureSize.prepared(data, longestSide: limit) else {
                        failed.append(url.lastPathComponent)
                        continue
                    }
                    // A picture that changes kind (a PNG with no transparency becomes a JPEG) gets the new extension.
                    let sameKind = ["jpg", "jpeg"].contains(url.pathExtension.lowercased()) ? prepared.fileExtension == "jpg"
                        : url.pathExtension.lowercased() == prepared.fileExtension
                    let target = sameKind ? url : Library.unique(in: url.deletingLastPathComponent(),
                                                                 preferred: url.deletingPathExtension().lastPathComponent + "." + prepared.fileExtension)
                    do {
                        try prepared.data.write(to: target, options: .atomic)
                        if target != url {
                            try FileManager.default.removeItem(at: url)
                            renamed.append((path, target.path))
                        }
                        done += 1
                    } catch {
                        failed.append(url.lastPathComponent)
                    }
                }
                return (done, renamed, failed)
            }.value
            for (old, new) in outcome.renamed { engine.keepPictureMoved(from: old, to: new) }
            return ["done": outcome.done, "failed": outcome.failed, "limit": limit]
        }

        // Files no book uses are put away (where the system has no Trash, into a
        // ".sonuslibri-removed" folder beside them): never deleted outright.
        action(router, "/api/library/check/trash") { asked in
            let server = asked.server, engine = asked.engine
            guard let paths = asked.body["paths"] as? [String] else { throw Asked.wrong("“paths” is needed, as a list of the files.") }
            let used = server.usedPaths()
            let library = engine.library
            let rips = engine.ripsFolder.path + "/"
            var failed: [String] = []
            for path in paths {
                let plain = path.hasSuffix("/") ? String(path.dropLast()) : path
                let name = (plain as NSString).lastPathComponent
                var leftover = library.holds(plain) && !name.hasPrefix(".") && name != Library.bookFile
                    && !used.audio.contains(plain) && !used.pictures.contains(plain) && !used.rips.contains(plain)
                // A folder: only one a rip left behind, with no journal to continue it from.
                if path.hasSuffix("/") {
                    leftover = leftover && plain.hasPrefix(rips) && !plain.dropFirst(rips.count).contains("/")
                        && !FileManager.default.fileExists(atPath: plain + "/" + LibraryEngine.journalName)
                } else {
                    var isFolder: ObjCBool = false
                    leftover = leftover && FileManager.default.fileExists(atPath: plain, isDirectory: &isFolder) && !isFolder.boolValue
                }
                guard leftover else {
                    failed.append(name)
                    continue
                }
                do { try Trash.move(URL(fileURLWithPath: plain)) } catch { failed.append(name) }
            }
            return ["failed": failed]
        }
    }
}
