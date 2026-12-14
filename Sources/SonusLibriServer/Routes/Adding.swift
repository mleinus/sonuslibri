import Foundation
import Hummingbird
import AudiobookCore
import AudiobookEngine

/// A folder of a source as the browser shows it.
struct Listing: Encodable {
    struct Folder: Encodable {
        var name: String
        var path: String
    }

    struct File: Encodable {
        var name: String
        var path: String
        var bytes: Int64
        /// The file's extension, lower case: "mp3", "flac", "cue".
        var kind: String
    }

    var source: Int
    var path: String
    /// The folder above, as a path in the source; nil at the source's top.
    var parent: String?
    var folders: [Folder]
    var files: [File]

    enum CodingKeys: String, CodingKey { case source, path, parent, folders, files }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(source, forKey: .source)
        try container.encode(path, forKey: .path)
        try container.encode(parent, forKey: .parent)
        try container.encode(folders, forKey: .folders)
        try container.encode(files, forKey: .files)
    }
}

struct SourcesView: Encodable {
    struct Entry: Encodable {
        var index: Int
        var name: String
        var path: String
        var writable: Bool
    }

    var sources: [Entry]
}

struct OriginalsView: Encodable {
    var files: [String]
    var canUpdate: Bool
    var problem: String?
}

extension EngineServer {
    var places: Places { Places(options: options) }

    /// What describes a rip beside its audio: adding reads these too.
    nonisolated static let companions: Set<String> = ["cue", "log", "m3u", "m3u8", "pls"]

    /// Why the page may not rewrite the files a book was added from; nil when it may. They
    /// have to lie in a source, and one the program may write to.
    func originalsRefusal(_ book: Book) -> String? {
        let places = self.places
        // Where the book came from, and exactly the files that would be rewritten.
        let paths = Set(OriginalFiles.addedFrom([book], outside: engine.library.root.path) + engine.originals(of: book).files.map(\.path))
        let nowhere = "The files this book was added from aren't in a source folder, so they are left as they are."
        guard !paths.isEmpty else { return nowhere }
        for path in paths.sorted() {
            let holding = places.sources(holding: path)
            guard !holding.isEmpty else { return nowhere }
            if let closed = holding.first(where: { !$0.writable }) {
                return "“\(closed.name)” is read-only, so the files this book was added from are left as they are."
            }
        }
        return nil
    }

    /// Adding audio: the sources, the folder browser over them, adding what was picked (earlier
    /// rips are known by their cue sheets and logs, as on the Mac), and Update Original Files.
    func addAddingRoutes(to router: Router<ServerContext>) {
        router.get("/api/sources") { [self] _, _ in try await sourcesAnswer() }
        router.get("/api/browse") { [self] request, _ in
            guard let index = request.uri.queryParameters.get("source", as: Int.self) else {
                throw HTTPError(.badRequest, message: "“source” is needed: the number of a source folder.")
            }
            return try await browseAnswer(request.uri.queryParameters.get("path") ?? "", source: index)
        }
        router.get("/api/books/{id}/originals") { [self] _, context in try await originalsAnswer(context.parameters.get("id") ?? "") }

        action(router, "/api/add") { asked in
            let places = asked.server.places
            let source = try places.source(try asked.int("source"))
            guard let paths = asked.body["paths"] as? [String], !paths.isEmpty else { throw Asked.wrong("“paths” is needed: what to add, as paths in the source.") }
            let urls = try paths.map { try places.resolve($0, in: source) }
            // Read as adding will read it (folders, links and playlists followed), off the main
            // thread: a large folder takes a moment.
            let found = await Task.detached { LibraryEngine.audioFiles(in: urls) }.value
            try places.checkStaysInside(found.files.map(\.url), of: source)
            let target = try asked.addTarget()
            if case .book(let id) = target { asked.engine.openBook(id) }
            asked.engine.addFiles(urls, into: target)
            return [:]
        }
        action(router, "/api/books/{id}/update-originals") { asked in
            let book = try asked.book()
            let plan = asked.engine.originals(of: book)
            // Whether the page may write there comes before whether the files could be written.
            if let refusal = asked.server.originalsRefusal(book) { throw HTTPError(.forbidden, message: refusal) }
            guard plan.canUpdate else { throw Asked.cannot(plan.problem ?? "The files this book was added from can't be updated.") }
            guard !asked.engine.busy else { throw Asked.cannot("Something else is being done; try again when it is finished.") }
            AudiobookCreator.updateOriginals(asked.engine, books: [book.id], chapters: try asked.bool("chapters", or: true))
            return [:]
        }
    }

    private func sourcesAnswer() throws -> Response {
        try json(SourcesView(sources: places.sources.map { .init(index: $0.index, name: $0.name, path: $0.url.path, writable: $0.writable) }))
    }

    private func browseAnswer(_ path: String, source index: Int) throws -> Response {
        try json(browse(path, in: try places.source(index)))
    }

    private func originalsAnswer(_ id: String) throws -> Response {
        guard let book = engine.data.books.first(where: { $0.id == UUID(uuidString: id) }) else {
            throw HTTPError(.notFound, message: "There is no such book in the library.")
        }
        let plan = engine.originals(of: book)
        let problem = originalsRefusal(book) ?? plan.problem ?? (plan.files.isEmpty ? "The files this book was added from can't be updated." : nil)
        return try json(OriginalsView(files: plan.files.map(\.path), canUpdate: problem == nil, problem: problem))
    }

    private func browse(_ path: String, in source: Source) throws -> Listing {
        let folder = try places.resolve(path, in: source)
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue else {
            throw HTTPError(.badRequest, message: "“\(path)” is a file, not a folder.")
        }
        let parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        let here = parts.joined(separator: "/")
        var listing = Listing(source: source.index, path: here, parent: parts.isEmpty ? nil : parts.dropLast().joined(separator: "/"), folders: [], files: [])
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { !$0.hasPrefix(".") }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        for name in names {
            let url = folder.appendingPathComponent(name)
            // What a link leads to outside the source isn't the source's to show.
            guard Places.isInside(url, source.url) else { continue }
            let inSource = here.isEmpty ? name : here + "/" + name
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else { continue }
            if isFolder.boolValue {
                listing.folders.append(.init(name: name, path: inSource))
            } else {
                let kind = url.pathExtension.lowercased()
                guard AudioProbe.audioExtensions.contains(kind) || Self.companions.contains(kind) else { continue }
                let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
                listing.files.append(.init(name: name, path: inSource, bytes: bytes, kind: kind))
            }
        }
        return listing
    }
}
