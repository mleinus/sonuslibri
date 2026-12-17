import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking // URLRequest on Linux and Windows
#endif
import AudiobookCore

/// What the home servers are asked over the network: Audiobookshelf's upload and scan, Plex's
/// and Jellyfin's library scans, and whether the address and key work.
package enum HomeServerAPI {
    // MARK: Checking

    package static func check(_ server: HomeServer, address: String, token: String) async throws -> (summary: String, folders: [ShelfFolder], ok: Bool) {
        let base = try baseURL(address)
        switch server {
        case .audiobookshelf:
            let folders = try await shelfFolders(base: base, token: token)
            let libraries = Set(folders.map(\.libraryID)).count
            var summary = folders.isEmpty ? "Connected, but Audiobookshelf has no book library"
                : "Connected: \(libraries) book \(libraries == 1 ? "library" : "libraries")"
            var ok = !folders.isEmpty
            if let me = try? json(await call(base.appendingPathComponent("api/me"), method: "GET", server: server, token: token)),
               !canUpload(me) {
                summary += " · your account isn't allowed to upload (Settings → Users → your account → Can Upload)"
                ok = false
            }
            return (summary, folders, ok)
        case .plex:
            let sections = try await plexSections(base: base, token: token)
            return ("Connected: \(sections.count) \(sections.count == 1 ? "library" : "libraries")", [], true)
        case .jellyfin:
            let info = try json(await call(base.appendingPathComponent("System/Info"), method: "GET", server: server, token: token))
            let name = info?["ServerName"] as? String
            return (name.map { "Connected to “\($0)”" } ?? "Connected", [], true)
        }
    }

    /// Audiobookshelf's account answer (`/api/me`): whether it may upload (root and admin
    /// accounts always may).
    package static func canUpload(_ me: [String: Any]?) -> Bool {
        guard let me else { return true }
        if let type = me["type"] as? String, type == "root" || type == "admin" { return true }
        return (me["permissions"] as? [String: Any])?["upload"] as? Bool ?? true
    }

    /// Each folder of each of Audiobookshelf's book libraries (not its podcast ones).
    static func shelfFolders(base: URL, token: String) async throws -> [ShelfFolder] {
        let answer = try await call(base.appendingPathComponent("api/libraries"), method: "GET", server: .audiobookshelf, token: token)
        guard let folders = shelfFolders(fromLibraries: answer) else {
            throw MessageError(message: "its answer wasn't in the expected form.")
        }
        return folders
    }

    /// The book libraries' folders in Audiobookshelf's answer to `/api/libraries`.
    package static func shelfFolders(fromLibraries data: Data) -> [ShelfFolder]? {
        guard let items = (try? json(data))?["libraries"] as? [[String: Any]] else { return nil }
        return items.filter { $0["mediaType"] as? String == "book" }.flatMap { library -> [ShelfFolder] in
            guard let id = library["id"] as? String else { return [] }
            let name = library["name"] as? String ?? id
            return (library["folders"] as? [[String: Any]] ?? []).compactMap { folder in
                guard let folderID = folder["id"] as? String else { return nil }
                return ShelfFolder(libraryID: id, libraryName: name, folderID: folderID, path: folder["fullPath"] as? String ?? "")
            }
        }
    }

    // MARK: Uploading (Audiobookshelf)

    /// Uploads one book to Audiobookshelf (`POST /api/upload`): its files, cover and details in
    /// one form, which the server puts in `layout` (Author, Series, Title) inside the folder.
    /// Since 2.39 the server writes over files it has only when told to (`replacing`).
    package static func upload(_ files: [URL], names: [String]? = nil, cover: Data?, metadata: Data?, layout: [String], to target: ShelfFolder,
                       address: String, token: String, replacing: Bool = false, progress: @escaping @Sendable (Double) -> Void) async throws {
        let base = try baseURL(address)
        var fields = [("library", target.libraryID), ("folder", target.folderID), ("title", layout.last ?? "Untitled")]
        if let author = layout.first, layout.count > 1 { fields.append(("author", author)) }
        if layout.count > 2 { fields.append(("series", layout[1])) }
        if replacing { fields.append(("overwrite", "true")) }
        var parts = zip(files, names ?? files.map(\.lastPathComponent)).map { UploadPart(fileName: $1, source: .file($0)) }
        if let cover { parts.append(UploadPart(fileName: "cover.jpg", source: .data(cover))) }
        if let metadata { parts.append(UploadPart(fileName: "metadata.json", source: .data(metadata))) }
        let boundary = "SonusLibri-\(UUID().uuidString)"
        let body = FileManager.default.temporaryDirectory.appendingPathComponent("upload-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: body) }
        try writeForm(to: body, boundary: boundary, fields: fields, parts: parts)
        var request = URLRequest(url: base.appendingPathComponent("api/upload"), timeoutInterval: 300)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        try checkUpload(try await uploadFile(request, from: body, progress: progress), replacing: replacing)
    }

    /// What is where a book would go on the server: nothing, the book itself, or another
    /// book's folder around it, inside which Audiobookshelf takes no other.
    package enum Place: Equatable, Sendable {
        case free, taken
        case inside(String)

        /// Why nothing can be sent there as it is; nil when something can.
        package var problem: String? {
            switch self {
            case .free: return nil
            case .taken: return "it's already there."
            case .inside(let title):
                return "it would go inside the folder of \(title.isEmpty ? "another book" : "“\(title)”") there. Move that book's files into a folder of their own on the server first."
            }
        }
    }

    /// Asks Audiobookshelf what is at `layout` in the folder, as its own upload page does. A
    /// server too old to be asked this way counts as having nothing there.
    package static func place(of layout: [String], in target: ShelfFolder, address: String, token: String) async throws -> Place {
        var request = request(try baseURL(address).appendingPathComponent("api/filesystem/pathexists"), method: "POST", server: .audiobookshelf, token: token)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["directory": layout.map(folderName).joined(separator: "/"), "folderPath": target.path])
        let answer = try await Web.send(request)
        guard answer.ok, let found = try? json(answer.data), found["exists"] as? Bool == true else { return .free }
        return (found["libraryItemTitle"] as? String).map(Place.inside) ?? .taken
    }

    /// A folder's name as Audiobookshelf writes it: no dots or spaces at its end, single spaces.
    package static func folderName(_ name: String) -> String {
        var name = name.precomposedStringWithCanonicalMapping
        while let last = name.last, last == "." || last == " " { name.removeLast() }
        return name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Says in words why Audiobookshelf didn't take an upload.
    package static func checkUpload(_ answer: Web.Answer, replacing: Bool) throws {
        guard !answer.ok else { return }
        let said = try? json(answer.data)
        let place: Place
        switch (answer.status, said?["code"] as? String) {
        case (409, "UPLOAD_LIBRARY_ITEM_EXISTS"): place = .inside(said?["libraryItemTitle"] as? String ?? "")
        case (409, "UPLOAD_DUPLICATE_FILENAME"): throw MessageError(message: "two of its files have the same name.")
        case (409, _) where replacing: throw MessageError(message: "something there can't be replaced.")
        case (409, _): place = .taken
        case (403, "UPLOAD_FOLDER_NOT_WRITABLE"): throw MessageError(message: "the server can't write to this library's folder.")
        case (403, _) where replacing:
            throw MessageError(message: "your account isn't allowed to replace books (Settings → Users → your account → Can Update and Can Delete).")
        default: return try checkStatus(answer.status, server: .audiobookshelf)
        }
        if let problem = place.problem { throw MessageError(message: problem) }
    }

    /// A file of a form being uploaded: from disk, or made in memory.
    package struct UploadPart: Sendable {
        package enum Source: Sendable {
            case file(URL)
            case data(Data)
        }

        package var fileName: String
        package var source: Source

        package init(fileName: String, source: Source) {
            self.fileName = fileName
            self.source = source
        }
    }

    /// Writes a multipart form (fields, then files named 0, 1, 2…, as Audiobookshelf's own web
    /// page sends them) to `url`, copying the files a few megabytes at a time.
    package static func writeForm(to url: URL, boundary: String, fields: [(String, String)], parts: [UploadPart]) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
            throw MessageError(message: "The upload couldn't be prepared in the temporary folder.")
        }
        let out = try FileHandle(forWritingTo: url)
        defer { try? out.close() }
        func text(_ s: String) throws { try out.write(contentsOf: Data(s.utf8)) }
        for (name, value) in fields {
            try text("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n")
        }
        for (i, part) in parts.enumerated() {
            let fileName = part.fileName.replacingOccurrences(of: "\"", with: "'")
            try text("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(i)\"; filename=\"\(fileName)\"\r\n"
                     + "Content-Type: application/octet-stream\r\n\r\n")
            switch part.source {
            case .data(let data):
                try out.write(contentsOf: data)
            case .file(let file):
                let input = try FileHandle(forReadingFrom: file)
                defer { try? input.close() }
                while let chunk = try input.read(upToCount: 4 << 20), !chunk.isEmpty { try out.write(contentsOf: chunk) }
            }
            try text("\r\n")
        }
        try text("--\(boundary)--\r\n")
    }

    /// Sends `request` with the body in `file`, telling how much is across (0…1), and returns
    /// the answer. Stopping the task stops the upload.
    private static func uploadFile(_ request: URLRequest, from file: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> Web.Answer {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let running = RunningTask()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Web.Answer, any Error>) in
                let task = session.uploadTask(with: request, fromFile: file) { data, response, error in
                    running.finish()
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: Web.Answer(data: data ?? Data(), status: (response as? HTTPURLResponse)?.statusCode ?? 0))
                    }
                }
                running.start(task)
                Task {
                    while let sent = running.fraction {
                        progress(sent)
                        try? await Task.sleep(nanoseconds: 250_000_000)
                    }
                }
            }
        } onCancel: {
            running.cancel()
        }
    }

    /// The upload under way, shared between the task, its progress and stopping it.
    private final class RunningTask: @unchecked Sendable {
        private let lock = NSLock()
        private var task: URLSessionTask?
        private var done = false

        func start(_ task: URLSessionTask) {
            lock.lock()
            self.task = task
            let stopped = done
            lock.unlock()
            if stopped { task.cancel() } else { task.resume() }
        }

        func finish() {
            lock.lock()
            done = true
            lock.unlock()
        }

        func cancel() {
            lock.lock()
            done = true
            let task = self.task
            lock.unlock()
            task?.cancel()
        }

        /// How much is across while it runs; nil once it is over.
        var fraction: Double? {
            lock.lock()
            defer { lock.unlock() }
            guard !done, let task else { return done ? nil : 0 }
            let expected = task.countOfBytesExpectedToSend
            return expected > 0 ? min(1, Double(task.countOfBytesSent) / Double(expected)) : 0
        }
    }

    // MARK: Scanning

    /// Asks the server to look for new books after they were copied into `folder`.
    package static func scan(_ server: HomeServer, address: String, token: String, folder: String) async throws {
        let base = try baseURL(address)
        switch server {
        case .audiobookshelf:
            for library in Set(try await shelfFolders(base: base, token: token).map(\.libraryID)) {
                try await scanShelf(address: address, token: token, library: library)
            }
        case .plex:
            let sections = try await plexSections(base: base, token: token)
            for key in plexSectionsToScan(sections, folder: folder) {
                let url = base.appendingPathComponent("library/sections").appendingPathComponent(key).appendingPathComponent("refresh")
                let status = try await status(of: url, method: "GET", server: server, token: token)
                // Newer servers may want PUT for it.
                if status == 404 || status == 405 {
                    try checkStatus(try await self.status(of: url, method: "PUT", server: server, token: token), server: server)
                } else {
                    try checkStatus(status, server: server)
                }
            }
        case .jellyfin:
            _ = try await call(base.appendingPathComponent("Library/Refresh"), method: "POST", server: server, token: token)
        }
    }

    package static func scanShelf(address: String, token: String, library: String) async throws {
        let base = try baseURL(address)
        _ = try await call(base.appendingPathComponent("api/libraries").appendingPathComponent(library).appendingPathComponent("scan"),
                           method: "POST", server: .audiobookshelf, token: token)
    }

    /// One of Plex's libraries: its key, kind ("artist" for music) and the folders it reads.
    package struct PlexSection: Equatable, Sendable {
        package var key: String
        package var type: String
        package var paths: [String]

        package init(key: String, type: String, paths: [String]) {
            self.key = key
            self.type = type
            self.paths = paths
        }
    }

    static func plexSections(base: URL, token: String) async throws -> [PlexSection] {
        let data = try await call(base.appendingPathComponent("library/sections"), method: "GET", server: .plex, token: token)
        guard let sections = plexSections(from: data) else { throw MessageError(message: "its answer wasn't in the expected form.") }
        return sections
    }

    /// The libraries in Plex's answer to `/library/sections` (asked for as JSON).
    package static func plexSections(from data: Data) -> [PlexSection]? {
        guard let container = (try? json(data))?["MediaContainer"] as? [String: Any] else { return nil }
        return (container["Directory"] as? [[String: Any]] ?? []).compactMap { item in
            guard let key = item["key"] as? String else { return nil }
            let paths = (item["Location"] as? [[String: Any]] ?? []).compactMap { $0["path"] as? String }
            return PlexSection(key: key, type: item["type"] as? String ?? "", paths: paths)
        }
    }

    /// The libraries to scan: the one reading a folder of the same name as the folder the Mac
    /// copied into (the server sees it under another path); else its music libraries, where
    /// Plex keeps audiobooks; else every library.
    package static func plexSectionsToScan(_ sections: [PlexSection], folder: String) -> [String] {
        let name = (folder as NSString).lastPathComponent.lowercased()
        let same = sections.filter { $0.paths.contains { ($0 as NSString).lastPathComponent.lowercased() == name } }
        if !same.isEmpty { return same.map(\.key) }
        let music = sections.filter { $0.type == "artist" }
        return (music.isEmpty ? sections : music).map(\.key)
    }

    // MARK: Asking

    package static func baseURL(_ address: String) throws -> URL {
        let trimmed = address.trimmingCharacters(in: .whitespaces)
        guard let base = URL(string: trimmed.hasSuffix("/") ? String(trimmed.dropLast()) : trimmed),
              base.scheme == "http" || base.scheme == "https", base.host != nil else {
            throw MessageError(message: "“\(address)” isn't a web address (it starts with http:// or https://).")
        }
        return base
    }

    private static func request(_ url: URL, method: String, server: HomeServer, token: String) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        switch server {
        case .audiobookshelf: request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        case .plex: request.setValue(token, forHTTPHeaderField: "X-Plex-Token")
        case .jellyfin: request.setValue("MediaBrowser Token=\"\(token)\"", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private static func status(of url: URL, method: String, server: HomeServer, token: String) async throws -> Int {
        try await Web.send(request(url, method: method, server: server, token: token)).status
    }

    private static func call(_ url: URL, method: String, server: HomeServer, token: String) async throws -> Data {
        let answer = try await Web.send(request(url, method: method, server: server, token: token))
        try checkStatus(answer.status, server: server)
        return answer.data
    }

    private static func checkStatus(_ status: Int, server: HomeServer) throws {
        if status == 401 || status == 403 { throw MessageError(message: "it didn't accept the \(server.tokenName).") }
        guard status == 0 || (200..<300).contains(status) else { throw MessageError(message: "it answered with error \(status).") }
    }

    private static func json(_ data: Data) throws -> [String: Any]? {
        try JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}

/// The key each home server is used with, kept in the keychain rather than in the preferences
/// file. Only where the system has a keychain (Apple's); elsewhere there is none, and no scan.
package enum HomeServerToken {
    /// Audiobookshelf's entry; the others are named the same way.
    package static let service = "SonusLibri: Audiobookshelf"
    /// Where the token was kept before the app was named SonusLibri; moved on first read.
    package static let earlierService = "Audiobook Maker: Audiobookshelf"
    package static func service(_ server: HomeServer) -> String { "SonusLibri: \(server.name)" }
    private static func earlierService(_ server: HomeServer) -> String? { server == .audiobookshelf ? earlierService : nil }

    /// `asking` false leaves a key the person would have to allow first alone, and answers nil.
    package static func read(_ server: HomeServer, asking: Bool = true) -> String? {
        guard asking else { return Platform.secrets.secretWithoutAsking(for: service(server)) }
        return read(service: service(server), earlierService: earlierService(server))
    }

    /// Keeps the key; an empty one removes it (and any left under the earlier name).
    @discardableResult
    package static func save(_ token: String, for server: HomeServer) -> Bool {
        if token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let earlier = earlierService(server) { save("", service: earlier) }
        return save(token, service: service(server))
    }

    /// Whether a key is kept, without reading it (which can ask the person to allow it).
    package static func isSaved(_ server: HomeServer) -> Bool {
        ([service(server)] + [earlierService(server)].compactMap { $0 }).contains { Platform.secrets.hasSecret(for: $0) }
    }

    /// The key under `service`; one still kept under `earlierService` is moved there first.
    package static func read(service: String, earlierService: String?, in store: any SecretsStore = Platform.secrets) -> String? {
        if let token = store.secret(for: service) { return token }
        guard let earlierService, let token = store.secret(for: earlierService) else { return nil }
        if save(token, service: service, in: store) { save("", service: earlierService, in: store) }
        return token
    }

    @discardableResult
    package static func save(_ token: String, service: String, in store: any SecretsStore = Platform.secrets) -> Bool {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.setSecret(token.isEmpty ? nil : token, for: service)
    }
}
