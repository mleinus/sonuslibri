import SwiftUI
import ImageIO
import AudiobookCore

/// Library → Check Library (#14): reads the library (nothing is changed) and lists what is wrong,
/// by kind, each with the fix that suits it. After a fix the library is read again.
struct CheckupSheet: View {
    let doc: LibraryDocument
    @Environment(\.dismiss) private var dismiss
    @ViewState private var findings: [CheckupFinding]?
    @ViewState private var reading = false
    /// How much of the library is read (0…1), once the first folder is.
    @ViewState private var readFraction: Double?
    @ViewState private var trashing: CheckupFinding?
    @ViewState private var throwingAway: CheckupFinding?
    @ViewState private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Check Library").font(.headline)
            Text("Reads every book's folder and the library's working folder, and lists what needs looking at. Nothing is changed until you choose a fix.")
                .font(.callout).foregroundStyle(.secondaryText).fixedSize(horizontal: false, vertical: true)
            Group {
                if let findings, !reading {
                    if findings.isEmpty {
                        ContentUnavailableView("Nothing to Fix", systemImage: "checkmark.circle",
                                               description: Text("Every book has its files, and nothing is left over."))
                    } else {
                        list(findings)
                    }
                } else {
                    VStack(spacing: 8) {
                        // A big library on a network disk takes a while: the bar shows how far it is.
                        ProgressView(value: readFraction).frame(width: 220)
                        Text("Reading \(Format.counted(doc.data.books.filter(\.isListed).count, "book"))…").font(.callout).foregroundStyle(.secondaryText)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(height: 380)
            HStack {
                HelpButton(topic: HelpTopic.sheet(.checkup))
                if let note { Text(note).font(.caption).foregroundStyle(.secondaryText).lineLimit(2) }
                Spacer()
                Button("Check Again") { Task { await check() } }.disabled(reading)
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 640)
        // Done is the only way out, so Esc does what it does too.
        .onExitCommand { dismiss() }
        .task { await check() }
        .confirmationDialog("Move \(trashing.map { Format.counted($0.paths.count, $0.paths.first?.hasSuffix("/") == true ? "folder" : "item") } ?? "") to the Trash?",
                            isPresented: Binding(get: { trashing != nil }, set: { if !$0 { trashing = nil } })) {
            Button("Move to Trash", role: .destructive) {
                if let finding = trashing { Task { await moveToTrash(finding) } }
            }
        } message: {
            Text("No book uses them. They can be taken back out of the Trash until it is emptied.")
        }
        .confirmationDialog("Throw away what was ripped of \(throwingAway?.title ?? "this disc")?",
                            isPresented: Binding(get: { throwingAway != nil }, set: { if !$0 { throwingAway = nil } })) {
            Button("Throw Away", role: .destructive) {
                if let key = throwingAway?.discKey { doc.discardPausedRip(key) }
                Task { await check() }
            }
        } message: {
            Text("The tracks ripped so far are deleted; the disc can be imported again from the start.")
        }
    }

    private func list(_ findings: [CheckupFinding]) -> some View {
        List {
            ForEach(CheckupKind.allCases) { kind in
                let items = findings.filter { $0.kind == kind }
                if !items.isEmpty {
                    Section {
                        ForEach(items) { row($0) }
                    } header: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(kind.title)
                            Text("\(items.count)").monospacedDigit().foregroundStyle(.secondaryText)
                            Spacer()
                            sectionAction(kind, items)
                        }
                    } footer: {
                        Text(kind.explanation).font(.caption).foregroundStyle(.secondaryText)
                    }
                }
            }
        }
        .listStyle(.inset)
    }

    @ViewBuilder private func sectionAction(_ kind: CheckupKind, _ items: [CheckupFinding]) -> some View {
        switch kind {
        case .largePictures where items.count > 1:
            Button("Shrink All") { Task { await shrink(items.flatMap(\.paths)) } }.controlSize(.small)
        case .outOfDate where items.count > 1:
            Button("Create All Again") { createAgain(items.flatMap(\.books)) }.controlSize(.small).disabled(doc.busy)
        default:
            EmptyView()
        }
    }

    private func row(_ finding: CheckupFinding) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(finding.title).lineLimit(1)
                Text(finding.detail).font(.caption).foregroundStyle(.secondaryText).lineLimit(2)
            }
            .help(finding.paths.prefix(20).joined(separator: "\n"))
            Spacer(minLength: 8)
            actions(finding).controlSize(.small)
        }
    }

    @ViewBuilder private func actions(_ finding: CheckupFinding) -> some View {
        switch finding.kind {
        case .missingFiles:
            Button("Locate…") { locate(finding) }
                .help("Choose a folder holding the missing files: those with the same names are copied back into the book")
            Button("Remove from Book") { removeMissing(finding) }
                .help("Take the missing files out of the book (Undo puts them back)")
        case .halfRipped:
            Button("Throw Away…") { throwingAway = finding }
                .help(RipJournal.throwAwayHelp)
        case .missingDiscs:
            Button("Show Book") { show(finding.books, open: true) }
        case .duplicates:
            Button("Show in Library") { show(finding.books, open: false) }
                .help("Select these books in the library, to compare them or remove one")
        case .outOfDate:
            if let id = finding.books.first, let book = doc.data.books.first(where: { $0.id == id }), doc.canUpdateDetails(book) {
                Button("Update Details") { doc.updateDetails([id]); dismiss() }.disabled(doc.busy)
            } else {
                Button("Create Again") { createAgain(finding.books) }.disabled(doc.busy)
            }
        case .largePictures:
            Button("Shrink") { Task { await shrink(finding.paths) } }
                .help("Scale the pictures down to Settings' size, keeping their shape")
        case .leftovers:
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(finding.paths.prefix(50).map { URL(fileURLWithPath: $0) }) }
            Button("Move to Trash…") { trashing = finding }
        }
    }

    // MARK: Reading

    private func check() async {
        reading = true
        let books = doc.data.books.filter(\.isListed)
        let request = doc.inventoryRequest()
        readFraction = nil
        let inventory = await Task.detached {
            request.read { done, of in
                Task { @MainActor in readFraction = max(readFraction ?? 0, Double(done) / Double(max(of, 1))) }
            }
        }.value
        let imported = doc.importedFolder, images = doc.imagesFolder
        findings = LibraryCheckup.findings(books, inventory: inventory, pictureLimit: AppSettings.shared.largestPicture,
                                           audioPath: { LibraryDocument.audioURL($0, in: imported).path },
                                           picturePath: { $0.hasPrefix("/") ? $0 : images.appendingPathComponent($0).path })
        reading = false
    }

    // MARK: Fixes

    private func locate(_ finding: CheckupFinding) {
        let panel = NSOpenPanel()
        panel.title = "Choose the Folder with the Missing Files"
        panel.prompt = "Choose"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let fm = FileManager.default
        var byName: [String: URL] = [:]
        if let walk = fm.enumerator(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for case let url as URL in walk where byName[url.lastPathComponent] == nil { byName[url.lastPathComponent] = url }
        }
        var restored = 0
        var failed: [String] = []
        for path in finding.paths {
            let target = URL(fileURLWithPath: path)
            // Copied back only into the library, whatever a book's file list says.
            guard doc.library.holds(path) else {
                failed.append("\(target.lastPathComponent): outside the library")
                continue
            }
            guard let source = byName[target.lastPathComponent] else { continue }
            do {
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: source, to: target)
                restored += 1
            } catch {
                failed.append("\(target.lastPathComponent): \(error.localizedDescription)")
            }
        }
        note = failed.isEmpty ? "\(Format.counted(restored, "file")) of \(finding.paths.count) put back"
            : "\(Format.counted(restored, "file")) put back; " + failed.joined(separator: "; ")
        Task { await check() }
    }

    private func removeMissing(_ finding: CheckupFinding) {
        guard let id = finding.books.first else { return }
        let gone = Set(finding.paths), imported = doc.importedFolder
        doc.edit { data in
            guard let b = data.bookIndex(of: id) else { return }
            for c in data.books[b].chapters.indices {
                data.books[b].chapters[c].files.removeAll { gone.contains(LibraryDocument.audioURL($0.storedName, in: imported).path) }
                if let art = data.books[b].chapters[c].artName, gone.contains(doc.imageURL(art).path) { data.books[b].chapters[c].artName = nil }
            }
            data.books[b].chapters.removeAll { $0.files.isEmpty }
            if let cover = data.books[b].coverArtName, gone.contains(doc.imageURL(cover).path) { data.books[b].coverArtName = nil }
        }
        note = "Taken out of “\(finding.title)”; Undo puts them back"
        Task { await check() }
    }

    private func show(_ ids: [UUID], open: Bool) {
        doc.librarySearch = ""
        doc.showsQueue = false
        if doc.openBookID != nil { doc.closeBook() }
        doc.selectedBooks = Set(ids)
        if open, let id = ids.first { doc.openBook(id) }
        dismiss()
    }

    private func createAgain(_ ids: [UUID]) {
        doc.createAudiobooksAsking(ids)
        dismiss()
    }

    private func shrink(_ paths: [String]) async {
        let limit = AppSettings.shared.largestPicture
        guard limit > 0 else { return }
        let library = doc.library
        let moved = await Task.detached { PictureShrinker.shrink(paths, longestSide: limit, in: library) }.value
        for (old, new) in moved.renamed { doc.keepPictureMoved(from: old, to: new) }
        note = moved.failed.isEmpty ? "\(Format.counted(moved.done, "picture")) scaled down to \(limit) pixels at most"
            : "\(Format.counted(moved.done, "picture")) scaled down; couldn't: " + moved.failed.joined(separator: ", ")
        await check()
    }

    private func moveToTrash(_ finding: CheckupFinding) async {
        var failed: [String] = []
        for path in finding.paths {
            guard doc.library.holds(path.hasSuffix("/") ? String(path.dropLast()) : path) else {
                failed.append((path as NSString).lastPathComponent)
                continue
            }
            do { try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil) } catch {
                failed.append((path as NSString).lastPathComponent)
            }
        }
        note = failed.isEmpty ? "Moved to the Trash" : "Couldn't move to the Trash: " + failed.joined(separator: ", ")
        await check()
    }
}

/// Scales pictures down in place, for Check Library.
enum PictureShrinker {
    /// Each picture larger than `longestSide` scaled down; one that changes kind (a PNG with no
    /// transparency becomes a JPEG) gets the new extension, and `renamed` says where it went.
    /// Only pictures inside `library` are changed.
    nonisolated static func shrink(_ paths: [String], longestSide: Int, in library: Library) -> (done: Int, renamed: [(String, String)], failed: [String]) {
        var done = 0
        var renamed: [(String, String)] = []
        var failed: [String] = []
        let fm = FileManager.default
        for path in paths {
            let url = URL(fileURLWithPath: path)
            guard library.holds(path) else {
                failed.append("\(url.lastPathComponent) (outside the library)")
                continue
            }
            guard let data = try? Data(contentsOf: url), let prepared = PictureSize.prepared(data, longestSide: longestSide) else {
                failed.append(url.lastPathComponent)
                continue
            }
            let sameKind = ["jpg", "jpeg"].contains(url.pathExtension.lowercased()) ? prepared.fileExtension == "jpg"
                : url.pathExtension.lowercased() == prepared.fileExtension
            let target = sameKind ? url : Library.unique(in: url.deletingLastPathComponent(),
                                                         preferred: url.deletingPathExtension().lastPathComponent + "." + prepared.fileExtension)
            do {
                try prepared.data.write(to: target, options: .atomic)
                if target != url {
                    try fm.removeItem(at: url)
                    renamed.append((path, target.path))
                }
                done += 1
            } catch {
                failed.append(url.lastPathComponent)
            }
        }
        return (done, renamed, failed)
    }
}

/// What Check Library reads from the disk, taken on the main thread and read off it.
struct InventoryRequest: Sendable {
    var audio: [String]
    var pictures: [String]
    var bookFolders: [String]
    var stagedFolders: [String]
    var ripsFolder: String
    var keptForRips: Set<String>
    var created: [(book: UUID, files: [String])]
    var halfRipped: [(label: String, progress: String, book: UUID, discKey: String)]

    /// The folders walked: what the reading's progress counts.
    nonisolated var steps: Int { bookFolders.count + stagedFolders.count }

    /// `progress` is told after each folder how many are read, of how many.
    nonisolated func read(progress: (@Sendable (_ done: Int, _ of: Int) -> Void)? = nil) -> LibraryInventory {
        let fm = FileManager.default
        var inventory = LibraryInventory()
        inventory.missing = Set((audio + pictures).filter { !fm.fileExists(atPath: $0) })
        for path in Set(pictures) where !inventory.missing.contains(path) {
            guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { continue }
            inventory.pictureSides[path] = max(properties[kCGImagePropertyPixelWidth] as? Int ?? 0, properties[kCGImagePropertyPixelHeight] as? Int ?? 0)
        }
        for (n, folder) in (bookFolders + stagedFolders).enumerated() {
            defer { progress?(n + 1, steps) }
            guard let walk = fm.enumerator(at: URL(fileURLWithPath: folder, isDirectory: true), includingPropertiesForKeys: [.isRegularFileKey],
                                           options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in walk where (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                inventory.files.append(url.path)
            }
        }
        inventory.keptForRips = keptForRips
        let rips = (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: ripsFolder, isDirectory: true), includingPropertiesForKeys: nil,
                                                options: [.skipsHiddenFiles])) ?? []
        inventory.leftoverFolders = rips.filter { !fm.fileExists(atPath: $0.appendingPathComponent(LibraryDocument.journalName).path) }
            .map { $0.path + "/" }
        inventory.createdFilesGone = Set(created.filter { !$0.files.isEmpty && !$0.files.allSatisfy(fm.fileExists(atPath:)) }.map(\.book))
        inventory.halfRipped = halfRipped
        return inventory
    }
}

extension InventoryRequest {
    /// What Check Library reads for these books of `library`, with its half-ripped discs.
    static func make(books: [Book], library: Library, rips: [RipJournal], ripsFolder: URL) -> InventoryRequest {
        let imported = library.stagedAudio, images = library.stagedPictures
        let audio = books.flatMap { LibraryCheckup.audioFiles(of: $0) { LibraryDocument.audioURL($0, in: imported).path } }
        let pictures = books.flatMap { LibraryCheckup.pictures(of: $0) { $0.hasPrefix("/") ? $0 : images.appendingPathComponent($0).path } }
        let kept = Set(rips.flatMap { journal in
            journal.done.map(\.file) + journal.done.flatMap(\.chapter.files).map { LibraryDocument.audioURL($0.storedName, in: imported).path }
        })
        return InventoryRequest(audio: audio, pictures: pictures, bookFolders: books.compactMap(\.folderName),
                                stagedFolders: [imported.path, images.path], ripsFolder: ripsFolder.path, keptForRips: kept,
                                created: books.filter { $0.lastCreated != nil }.map { ($0.id, $0.createdFiles ?? []) },
                                halfRipped: rips.map { ($0.label, $0.progress, $0.bookID, $0.discKey) })
    }
}

extension LibraryDocument {
    /// What Check Library needs to read, from the library as it is now. Rips going on now keep
    /// their files too (Check Library waits for them, but a paused one's journal lists them).
    func inventoryRequest() -> InventoryRequest {
        var request = InventoryRequest.make(books: data.books.filter(\.isListed), library: library, rips: pausedRips, ripsFolder: ripsFolder)
        let waiting = Set(waitingRips.map(\.discKey))
        request.halfRipped = request.halfRipped.filter { waiting.contains($0.discKey) }
        return request
    }
}
