import Foundation
import Hummingbird
import NIOCore
import AudiobookCore
import AudiobookEngine

/// Audio sent from the browser: dropped on the page or chosen from the computer it runs on.
/// Files of one drop share a batch, wait under it in the library's hidden folder, and are
/// added from there as a folder picked in a source is. The library keeps its own copy of
/// what it adds, so a batch goes as soon as it has been added.
extension EngineServer {
    /// Inside the library's own hidden folder: beside the books it could be taken for an
    /// author's folder (an author can be called "Uploads").
    var uploadsFolder: URL { engine.library.staging.appendingPathComponent("Uploads", isDirectory: true) }

    /// Takes away the batches an earlier run left: nothing is being sent when the program
    /// starts, so they were never added. Only folders named as batches are; anything else
    /// in there isn't this program's to delete.
    package nonisolated static func clearLeftUploads(in folder: URL) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        where UUID(uuidString: name.hasPrefix(sealed) ? String(name.dropFirst(sealed.count)) : name) != nil {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name, isDirectory: true))
        }
    }

    func addUploadRoutes(to router: Router<ServerContext>) {
        Self.clearLeftUploads(in: uploadsFolder)

        router.get("/api/uploads") { [self] _, _ in
            try await json(Uploadable(kinds: Self.kinds.sorted(), largest: options.largestAudioUpload))
        }
        router.put("/api/uploads/{batch}") { [self] request, context in
            let query = request.uri.queryParameters
            let place = try Self.place(name: query.get("name") ?? "", folder: query.get("folder") ?? "")
            let batch = try await batchFolder(context.parameters.get("batch") ?? "")
            let most = await options.largestAudioUpload
            if let length = request.headers[.contentLength].flatMap(Int.init), length > most { throw Self.tooLarge(most) }
            try await Self.keep(request.body, at: batch.appendingPathComponent(place), upTo: most)
            return try await json([String: String]())
        }
        action(router, "/api/uploads/{batch}", method: .delete) { asked in
            try? FileManager.default.removeItem(at: try asked.server.batchFolder(asked.parameters.get("batch") ?? ""))
            return [:]
        }
        action(router, "/api/uploads/{batch}/add") { asked in
            let arrived = try asked.server.batchFolder(asked.parameters.get("batch") ?? "")
            let target = try asked.addTarget()
            // The batch is set aside under a name no page can send to, so what is checked
            // below is exactly what gets added: a file arriving from now on is another batch.
            let folder = asked.server.uploadsFolder.appendingPathComponent(Self.sealed + UUID().uuidString, isDirectory: true)
            guard (try? FileManager.default.moveItem(at: arrived, to: folder)) != nil else { throw Asked.missing("Nothing was uploaded to add.") }
            let sent = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension != Self.unfinished }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            guard !sent.isEmpty else {
                try? FileManager.default.removeItem(at: folder)
                throw Asked.missing("Nothing was uploaded to add.")
            }
            // Read as adding will read it, off the main thread. A playlist or cue sheet that
            // was sent may name any file on the server: only what lies in the batch is added.
            let found = await Task.detached { LibraryEngine.audioFiles(in: sent) }.value
            if let stray = found.files.map(\.url).first(where: { !Places.isInside($0, folder) }) {
                try? FileManager.default.removeItem(at: folder)
                throw HTTPError(.forbidden, message: "“\(stray.lastPathComponent)” isn't among the files that were sent, so nothing was added.")
            }
            if case .book(let id) = target { asked.engine.openBook(id) }
            asked.engine.addFiles(sent, into: target)
            asked.server.removeWhenAdded(folder, of: sent)
            return [:]
        }
    }

    /// A batch's folder, by the id the page made for it.
    func batchFolder(_ id: String) throws -> URL {
        guard let batch = UUID(uuidString: id) else { throw Asked.wrong("An upload's batch is named by an id.") }
        return uploadsFolder.appendingPathComponent(batch.uuidString, isDirectory: true)
    }

    /// Takes the batch away once the engine has read it into the library: adding either
    /// started when it was asked for or waits its turn, and is over when neither holds.
    private func removeWhenAdded(_ folder: URL, of sent: [URL]) {
        Task { @MainActor [engine] in
            while engine.queuedAdds.contains(where: { $0.urls == sent }) || engine.activity?.kind == .adding {
                try? await Task.sleep(for: .milliseconds(250))
            }
            try? FileManager.default.removeItem(at: folder)
        }
    }

    /// What a page may send, by ending: audio, playlists and what describes a rip.
    nonisolated static let kinds = AudioProbe.audioExtensions.union(AudioProbe.playlistExtensions).union(companions)

    /// What the page is told before it sends anything.
    struct Uploadable: Encodable {
        var kinds: [String]
        var largest: Int
    }

    /// How a batch set aside for adding is named.
    nonisolated private static let sealed = "adding-"

    /// The ending of a file still arriving; it gets its own name when it is whole.
    nonisolated private static let unfinished = "uploading"

    nonisolated private static func tooLarge(_ most: Int) -> HTTPError {
        HTTPError(.contentTooLarge, message: "That file is too large to send from a browser (the limit is \(most >> 20) MB). Put it in a source folder and add it from there.")
    }

    /// Where in its batch a file goes: the folders it was dropped in, then its name. Each is
    /// one plain name, so nothing lands outside the batch; only audio, playlists and what
    /// describes a rip are taken.
    nonisolated static func place(name: String, folder: String) throws -> String {
        let folders = folder.isEmpty ? [] : folder.components(separatedBy: "/")
        guard folders.count <= 12, (folders + [name]).allSatisfy(isPlainName) else {
            throw HTTPError(.badRequest, message: "A file is sent by its name, and the folders it lies in, as plain names.")
        }
        let kind = (name as NSString).pathExtension.lowercased()
        guard kinds.contains(kind) else {
            throw HTTPError(.unsupportedMediaType, message: "“\(name)” isn't an audio file SonusLibri reads, so it wasn't taken.")
        }
        return (folders + [name]).joined(separator: "/")
    }

    nonisolated private static func isPlainName(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 255 && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\\")
            && !name.unicodeScalars.contains { $0.value < 32 || $0.value == 127 }
    }

    /// Writes what arrives to the file, never holding more than a piece of it. A file that
    /// stops short or grows past the limit leaves nothing behind.
    nonisolated private static func keep(_ body: RequestBody, at destination: URL, upTo most: Int) async throws {
        let files = FileManager.default
        let arriving = destination.appendingPathExtension(unfinished)
        try files.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard files.createFile(atPath: arriving.path, contents: nil) else { throw HTTPError(.internalServerError, message: "The library's folder can't be written to.") }
        do {
            let handle = try FileHandle(forWritingTo: arriving)
            defer { try? handle.close() }
            var written = 0
            for try await piece in body {
                written += piece.readableBytes
                guard written <= most else { throw tooLarge(most) }
                try handle.write(contentsOf: Data(buffer: piece))
            }
            _ = try? files.removeItem(at: destination)
            try files.moveItem(at: arriving, to: destination)
        } catch {
            try? files.removeItem(at: arriving)
            throw error
        }
    }
}
