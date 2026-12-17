import Foundation
import AudiobookCore

/// The home servers audiobooks can be sent to (#17). Each reads books its own way, so each is a
/// service of its own with its own settings.
package enum HomeServer: String, CaseIterable, Sendable {
    case audiobookshelf, plex, jellyfin

    package var name: String {
        switch self {
        case .audiobookshelf: return "Audiobookshelf"
        case .plex: return "Plex"
        case .jellyfin: return "Jellyfin"
        }
    }

    /// The address shown as an example, on the port the server answers on unless changed.
    package var exampleAddress: String {
        switch self {
        case .audiobookshelf: return "http://nas.local:13378"
        case .plex: return "http://nas.local:32400"
        case .jellyfin: return "http://nas.local:8096"
        }
    }

    /// What the server calls the key the app uses with it.
    package var tokenName: String {
        switch self {
        case .audiobookshelf: return "API token"
        case .plex: return "Plex token"
        case .jellyfin: return "API key"
        }
    }

    /// Where the key is found on the server.
    package var tokenHelp: String {
        switch self {
        case .audiobookshelf: return "Audiobookshelf → Settings → Users → your account → API token."
        case .plex: return "Plex's X-Plex-Token: in Plex Web, open any item's ⋯ → Get Info → View XML; the token is at the end of the address that opens."
        case .jellyfin: return "Jellyfin → Dashboard → API Keys → +."
        }
    }
}

/// How books reach Audiobookshelf: uploaded over the network, or copied into its folder.
package enum ShelfMethod: String, CaseIterable, Sendable {
    case upload, folder
}

/// One folder of one of Audiobookshelf's book libraries: where an upload goes.
package struct ShelfFolder: Codable, Hashable, Sendable {
    package var libraryID: String
    package var libraryName: String
    package var folderID: String
    package var path: String

    package init(libraryID: String, libraryName: String, folderID: String, path: String) {
        self.libraryID = libraryID
        self.libraryName = libraryName
        self.folderID = folderID
        self.path = path
    }

    package var label: String { "\(libraryName) (\(path))" }
}

/// Sends each finished audiobook, with its cover, to one home server: Audiobookshelf by upload
/// (or into its folder), Plex and Jellyfin into their library folder, laid out as that server
/// reads it. With the server's address and key, it is asked to scan afterwards. Books already
/// made can be sent the same way from the library.
package struct HomeServerTarget: OutputTarget {
    package let server: HomeServer

    package init(_ server: HomeServer) { self.server = server }

    package var id: String { server.rawValue }
    package var name: String { server.name }
    package var summary: String {
        switch server {
        case .audiobookshelf:
            return "Uploads each audiobook, with its cover and details, to an Audiobookshelf book library, or copies it into the library's folder."
        case .plex:
            return "Copies each audiobook, with its cover, into a Plex library's folder as Author/Title, and asks Plex to scan it."
        case .jellyfin:
            return "Copies each audiobook, with its cover, into a Jellyfin library's folder as Author/Title, and asks Jellyfin to scan it."
        }
    }
    package var about: String {
        switch server {
        case .audiobookshelf:
            return """
                With the server's address and an API token (Audiobookshelf → Settings → Users → your \
                account), each audiobook is uploaded into the chosen library as Author/Series/Book N - \
                Title, with the cover as cover.jpg and its details as metadata.json (series, readers, \
                description, genres, language, ISBN). Or it is copied into the library's folder (a \
                shared folder from the server open on the Mac), and the server asked to scan. The token \
                is kept in the keychain. A book that is already there is replaced only if you say so.
                """
        case .plex, .jellyfin:
            return """
                Each audiobook is copied into the folder the server's library reads (a shared folder \
                from the server open on the Mac) as Author/Title, with the cover as cover.jpg; \(server.name) \
                reads the rest from the audiobook's tags. With its address and \(server.tokenName), it is \
                asked to scan afterwards. The key is kept in the keychain. A book that is already there \
                is replaced only if you say so.
                """
        }
    }
    package let version = "2.0.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.services
    package let formats: Set<OutputFormat> = [.m4b, .m4a]
    package let onByDefault = false

    package var settings: [PluginSetting] {
        var list: [PluginSetting] = []
        if server == .audiobookshelf {
            list.append(PluginSetting(key: "method", title: "Send books by:",
                                      help: "Uploading needs only the address and token; copying needs the server's library folder open on the Mac.",
                                      kind: .choice(options: [(ShelfMethod.upload.rawValue, "Uploading them"),
                                                              (ShelfMethod.folder.rawValue, "Copying them into its folder")],
                                                    default: ShelfMethod.upload.rawValue)))
        }
        list.append(PluginSetting(key: "address", title: "Address:", help: "Where the server answers, as you open it in a browser.",
                                  kind: .text(default: "", prompt: server.exampleAddress)))
        list.append(PluginSetting(key: "token", title: "\(server.tokenName):", help: "\(server.tokenHelp) Kept in the keychain.", kind: .custom))
        if server == .audiobookshelf {
            list.append(PluginSetting(key: "library", title: "Library:", help: "The book library uploads go to. Check Connection lists them.", kind: .custom))
        }
        list.append(PluginSetting(key: "folder", title: "Library folder:",
                                  help: "The folder the server's audiobook library reads, as the Mac sees it (for example a shared folder from the server).",
                                  kind: .custom))
        return list
    }

    // MARK: Settings

    package var address: String { stored.string("address").trimmingCharacters(in: .whitespaces) }
    package var folder: String { stored.string("folder").trimmingCharacters(in: .whitespaces) }
    package func setFolder(_ path: String) { stored.set(path, "folder") }
    package var method: ShelfMethod {
        server == .audiobookshelf ? ShelfMethod(rawValue: stored.string("method")) ?? .upload : .folder
    }
    package var uploads: Bool { method == .upload }
    package var shelfFolder: ShelfFolder? { stored.decoded(ShelfFolder.self, "library") }
    package func setShelfFolder(_ folder: ShelfFolder?) { stored.set(encoded: folder, "library") }
    package var hasToken: Bool { HomeServerToken.isSaved(server) }

    /// What still has to be filled in before books can be sent, as it would be asked for; nil
    /// when everything is there.
    package var missing: String? {
        if uploads {
            if address.isEmpty { return "the server's address" }
            if !hasToken { return "the \(server.tokenName)" }
            if shelfFolder == nil { return "a library (Check Connection lists them)" }
            return nil
        }
        return folder.isEmpty ? "the library folder" : nil
    }

    package var isReady: Bool { missing == nil }

    // MARK: Sending

    package func deliver(_ files: [URL], format: OutputFormat, book: Metadata) async throws {
        try await send(files, book: book, cover: nil) { _ in }
    }

    package func deliver(_ files: [URL], format: OutputFormat, book: Metadata, cover: Data?) async throws {
        try await send(files, book: book, cover: cover) { _ in }
    }

    /// What is where this book would go on the server. Throws when the server can't be asked.
    package func place(of book: Metadata) async throws -> HomeServerAPI.Place {
        let parts = Self.subfolder(for: book, server: server).components(separatedBy: "/")
        if uploads, let target = shelfFolder {
            guard let token = HomeServerToken.read(server) else { return .free }
            return try await HomeServerAPI.place(of: parts, in: target, address: address, token: token)
        }
        let there = try? FileManager.default.contentsOfDirectory(atPath: destination(parts).path)
        return there?.contains { !$0.hasPrefix(".") } == true ? .taken : .free
    }

    /// The names the files go by on the server. A file made while an older one of its name was
    /// still in the folder is called "Name 2" here; sent as that, it would lie beside the older
    /// one on the server, and the book would play twice.
    package static func sentNames(_ files: [URL], title: String) -> [String] {
        let own = files.map(\.lastPathComponent), whole = AudiobookFiles.safeFileName(title)
        let names = files.map { file in
            let name = file.deletingPathExtension().lastPathComponent
            guard let number = name.range(of: " [0-9]+$", options: .regularExpression), name != whole else { return file.lastPathComponent }
            let plain = String(name[..<number.lowerBound]), plainFile = "\(plain).\(file.pathExtension)"
            let older = file.deletingLastPathComponent().appendingPathComponent(plainFile)
            let wasTaken = files.count == 1 && plain == whole || FileManager.default.fileExists(atPath: older.path) && !own.contains(plainFile)
            return wasTaken ? plainFile : file.lastPathComponent
        }
        return Set(names.map { $0.lowercased() }).count == names.count ? names : own
    }

    /// The book's own folder in the library folder.
    private func destination(_ parts: [String]) -> URL {
        parts.reduce(URL(fileURLWithPath: folder, isDirectory: true)) { $0.appendingPathComponent($1, isDirectory: true) }
    }

    /// Sends one book's files, telling how far it is (0…1) as it goes. A book the server has
    /// already is written over only when `replacing`.
    package func send(_ files: [URL], book: Metadata, cover: Data?, replacing: Bool = false, progress: @escaping @Sendable (Double) -> Void) async throws {
        if let missing { throw MessageError(message: "\(name) needs \(missing) first: Settings → Services → \(name).") }
        let metadata = server == .audiobookshelf ? Self.metadataJSON(book) : nil
        let parts = Self.subfolder(for: book, server: server).components(separatedBy: "/")
        let names = Self.sentNames(files, title: book.title)
        if uploads, let target = shelfFolder {
            guard let token = HomeServerToken.read(server) else {
                throw MessageError(message: "The \(server.tokenName) couldn't be read from the keychain.")
            }
            // Asked first, so that a long book isn't sent to a server that won't take it.
            do {
                _ = try await HomeServerAPI.check(server, address: address, token: token)
            } catch let answered as MessageError {
                throw MessageError(message: "Nothing was sent to \(name): \(answered.message)")
            } catch {
                throw MessageError(message: "Nothing was sent: \(name) isn't answering (\(Web.why(error))).")
            }
            if !replacing, let problem = try await place(of: book).problem { throw MessageError(message: problem) }
            try await HomeServerAPI.upload(files, names: names, cover: cover, metadata: metadata, layout: parts, to: target,
                                           address: address, token: token, replacing: replacing, progress: progress)
            do {
                try await HomeServerAPI.scanShelf(address: address, token: token, library: target.libraryID)
            } catch {
                throw MessageError(message: "The audiobook was uploaded, but Audiobookshelf couldn't be asked to scan: \(error.localizedDescription)")
            }
            return
        }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder), isFolder.boolValue else {
            throw MessageError(message: "The library folder “\(folder)” isn't there. Is the server's shared folder open in the Finder?")
        }
        if !replacing, let problem = try await place(of: book).problem { throw MessageError(message: problem) }
        try Self.copy(files, names: names, cover: cover, metadata: metadata, into: destination(parts), progress: progress)
        guard !address.isEmpty, hasToken, let token = HomeServerToken.read(server) else { return }
        do {
            try await HomeServerAPI.scan(server, address: address, token: token, folder: folder)
        } catch {
            throw MessageError(message: "The files were copied, but \(name) couldn't be asked to scan: \(error.localizedDescription)")
        }
    }

    /// Asks the server whether the address and key work, and for Audiobookshelf which book
    /// libraries uploads can go to. Says what it found, in a sentence.
    package func checkConnection(token: String?) async throws -> (summary: String, folders: [ShelfFolder], ok: Bool) {
        var notes: [String] = []
        var folders: [ShelfFolder] = []
        var ok = true
        if !address.isEmpty {
            guard let token else { throw MessageError(message: "Save the \(server.tokenName) first.") }
            let found = try await HomeServerAPI.check(server, address: address, token: token)
            notes.append(found.summary)
            folders = found.folders
            ok = found.ok
        } else if uploads {
            throw MessageError(message: "Fill in the server's address first.")
        }
        if !uploads {
            var isFolder: ObjCBool = false
            if folder.isEmpty {
                notes.append("no library folder chosen yet")
                ok = false
            } else if FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder), isFolder.boolValue {
                notes.append("the library folder is there")
            } else {
                notes.append("the library folder isn't there: is the server's shared folder open in the Finder?")
                ok = false
            }
        }
        let summary = notes.joined(separator: " · ")
        return (summary.prefix(1).uppercased() + summary.dropFirst(), folders, ok)
    }

    // MARK: Settings from before each server had its own

    /// Moves the settings of the earlier single “Copy to Home Server” service (one server chosen
    /// from three) to that server's own service, and switches it on if the earlier one was on
    /// and had a folder to copy to.
    /// Returns the server moved to, nil when there was nothing to move.
    @discardableResult
    package static func moveEarlierSettings(in defaults: any SettingsStore = Platform.settings) -> HomeServer? {
        let old = "plugin.home-server."
        let serverKey = old + "server", folderKey = old + "folder", addressKey = old + "address"
        let onList = defaults.stringArray(forKey: "plugins.on") ?? [], offList = defaults.stringArray(forKey: "plugins.off") ?? []
        let wasOn = onList.contains("home-server")
        let folder = defaults.string(forKey: folderKey) ?? "", address = defaults.string(forKey: addressKey) ?? ""
        guard defaults.object(forKey: serverKey) != nil || !folder.isEmpty || !address.isEmpty
                || wasOn || offList.contains("home-server") else { return nil }
        let server = defaults.string(forKey: serverKey).flatMap(HomeServer.init) ?? .audiobookshelf
        let new = "plugin.\(server.rawValue)."
        if !folder.isEmpty, defaults.object(forKey: new + "folder") == nil { defaults.set(folder, forKey: new + "folder") }
        if !address.isEmpty, defaults.object(forKey: new + "address") == nil { defaults.set(address, forKey: new + "address") }
        // It copied into a folder; it goes on doing that until uploading is chosen.
        if server == .audiobookshelf, !folder.isEmpty, defaults.object(forKey: new + "method") == nil {
            defaults.set(ShelfMethod.folder.rawValue, forKey: new + "method")
        }
        var on = onList.filter { $0 != "home-server" }
        // Only a service that had somewhere to copy to stays on: one switched on but never set up
        // would only fail with every new audiobook.
        if wasOn, !folder.isEmpty, !on.contains(server.rawValue) { on.append(server.rawValue) }
        defaults.set(on.sorted(), forKey: "plugins.on")
        defaults.set(offList.filter { $0 != "home-server" }, forKey: "plugins.off")
        for key in [serverKey, folderKey, addressKey] { defaults.set(nil, forKey: key) }
        return server
    }

    // MARK: Layout

    /// Where a book goes inside the library folder: Author/Series/Book N - Title (or
    /// Author/Title) for Audiobookshelf, which reads series from the folders; Author/Title for
    /// Plex and Jellyfin.
    package static func subfolder(for book: Metadata, server: HomeServer) -> String {
        let author = Library.authorFolder(book.author)
        let trimmed = book.title.trimmingCharacters(in: .whitespaces)
        let title = trimmed.isEmpty ? "Untitled" : trimmed
        let series = book.series.trimmingCharacters(in: .whitespaces), number = book.seriesPosition.trimmingCharacters(in: .whitespaces)
        if server == .audiobookshelf, !series.isEmpty {
            return author + "/" + AudiobookFiles.safeFileName(series) + "/" + AudiobookFiles.safeFileName(number.isEmpty ? title : "Book \(number) - \(title)")
        }
        return author + "/" + AudiobookFiles.safeFileName(title)
    }

    /// Names of several people in one field ("Ann Lee & Bo Ek", "Ann Lee, Bo Ek"), one each.
    package static func people(_ field: String) -> [String] {
        var names = [field]
        for separator in [" & ", "; ", ", ", " and "] {
            names = names.flatMap { $0.components(separatedBy: separator) }
        }
        return names.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// What Audiobookshelf reads from `metadata.json` beside a book, as its own export writes it.
    package struct ShelfMetadata: Codable, Equatable {
        package var title: String
        package var authors: [String]
        package var narrators: [String]
        package var series: [String]
        package var genres: [String]
        package var publishedYear: String?
        package var description: String?
        package var language: String?
        package var isbn: String?
        package var abridged: Bool

        package init(title: String, authors: [String], narrators: [String], series: [String], genres: [String], publishedYear: String?,
                     description: String?, language: String?, isbn: String?, abridged: Bool) {
            self.title = title
            self.authors = authors
            self.narrators = narrators
            self.series = series
            self.genres = genres
            self.publishedYear = publishedYear
            self.description = description
            self.language = language
            self.isbn = isbn
            self.abridged = abridged
        }
    }

    package static func shelfMetadata(_ book: Metadata) -> ShelfMetadata {
        let series = book.series.trimmingCharacters(in: .whitespaces), number = book.seriesPosition.trimmingCharacters(in: .whitespaces)
        let description = book.description.trimmingCharacters(in: .whitespacesAndNewlines)
        return ShelfMetadata(
            title: book.title.trimmingCharacters(in: .whitespaces),
            authors: people(book.author),
            narrators: people(book.narratedBy),
            series: series.isEmpty ? [] : [number.isEmpty ? series : "\(series) #\(number)"],
            genres: book.realGenres,
            publishedYear: book.year.map(String.init),
            description: description.isEmpty ? nil : description,
            // Audiobookshelf shows and filters languages by their English names.
            language: book.language.flatMap { Locale(identifier: "en").localizedString(forLanguageCode: $0) },
            isbn: book.isbns?.first,
            abridged: book.edition == .abridged)
    }

    package static func metadataJSON(_ book: Metadata) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        // Plain strings, arrays and a Bool: encoding can't fail.
        return (try? encoder.encode(shelfMetadata(book))) ?? Data("{}".utf8)
    }

    // MARK: Copying

    /// Copies the files, the cover (as cover.jpg) and the details file into `folder`, each
    /// through a hidden file first, so a copy stopped halfway leaves no broken file under the
    /// real name; a file of the same name is replaced. `progress` hears how far it is (0…1).
    package static func copy(_ files: [URL], names: [String]? = nil, cover: Data?, metadata: Data?, into folder: URL,
                             progress: ((Double) -> Void)? = nil) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let sizes = files.map { ((try? fm.attributesOfItem(atPath: $0.path))?[.size] as? NSNumber)?.int64Value ?? 0 }
        let total = max(1, sizes.reduce(0, +))
        var done: Int64 = 0
        for (i, (file, size)) in zip(files, sizes).enumerated() {
            let before = done
            try place(folder.appendingPathComponent(names?[i] ?? file.lastPathComponent)) { temp in
                try copyFile(file, to: temp) { copied in progress?(Double(before + copied) / Double(total)) }
            }
            done += size
        }
        if let cover { try place(folder.appendingPathComponent("cover.jpg")) { try cover.write(to: $0) } }
        if let metadata { try place(folder.appendingPathComponent("metadata.json")) { try metadata.write(to: $0) } }
        progress?(1)
    }

    /// A file copied a few megabytes at a time, saying how many bytes are across.
    private static func copyFile(_ source: URL, to destination: URL, copied: (Int64) -> Void) throws {
        guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
            throw MessageError(message: "“\(destination.deletingLastPathComponent().path)” can't be written to.")
        }
        let input = try FileHandle(forReadingFrom: source), output = try FileHandle(forWritingTo: destination)
        defer {
            try? input.close()
            try? output.close()
        }
        var total: Int64 = 0
        while let chunk = try input.read(upToCount: 4 << 20), !chunk.isEmpty {
            if Task.isCancelled { throw CancellationError() }
            try output.write(contentsOf: chunk)
            total += Int64(chunk.count)
            copied(total)
        }
    }

    private static func place(_ destination: URL, _ make: (URL) throws -> Void) throws {
        let fm = FileManager.default
        let temp = destination.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).partial")
        do {
            try make(temp)
            if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
            try fm.moveItem(at: temp, to: destination)
        } catch {
            try? fm.removeItem(at: temp)
            throw error
        }
    }
}
