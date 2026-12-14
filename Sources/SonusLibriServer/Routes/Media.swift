import Foundation
import Hummingbird
import HTTPTypes
import NIOCore
import AudiobookCore
import AudiobookEngine
import PlatformTools

/// A file handle taken across to the place that reads it; read by one reader at a time.
private final class Reading: @unchecked Sendable {
    let handle: FileHandle
    init(_ handle: FileHandle) { self.handle = handle }

    /// The next piece, read off the cooperative threads (a pipe's read waits for the program);
    /// empty at the end.
    func next(_ most: Int = 64 << 10) async -> Data {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async { continuation.resume(returning: (try? self.handle.read(upToCount: most)) ?? Data()) }
        }
    }
}

enum Media {
    /// What browsers play as it is, by the file's extension.
    static let types: [String: String] = [
        "mp3": "audio/mpeg", "m4a": "audio/mp4", "m4b": "audio/mp4", "mp4": "audio/mp4", "aac": "audio/aac",
        "wav": "audio/wav", "flac": "audio/flac", "ogg": "audio/ogg", "oga": "audio/ogg", "opus": "audio/ogg",
    ]

    /// The content type to send a file with as it is; nil when a browser couldn't play it
    /// (Apple Lossless in an MPEG-4 file, AIFF, WMA…) and it has to be converted while sent.
    static func typeAsItIs(_ url: URL, formatID: UInt32?) -> String? {
        let kind = url.pathExtension.lowercased()
        guard let type = types[kind] else { return nil }
        if ["m4a", "m4b", "mp4"].contains(kind), let formatID, ![AudioFormat.aac, AudioFormat.heAAC, AudioFormat.heAACv2].contains(formatID) { return nil }
        return type
    }

    enum Wanted: Equatable {
        case all
        case part(ClosedRange<Int64>)
        case none
    }

    /// The bytes a `Range` header asks for of a file of `size` bytes (one range; several, or a
    /// unit other than bytes, mean the whole file as the standard allows).
    static func wanted(_ header: String?, size: Int64) -> Wanted {
        guard let header, header.hasPrefix("bytes="), !header.contains(",") else { return .all }
        let ends = header.dropFirst(6).split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard ends.count == 2 else { return .all }
        if ends[0].isEmpty {
            // "-n": the last n bytes.
            guard let last = Int64(ends[1]), last > 0 else { return ends[1].isEmpty ? .all : .none }
            return size == 0 ? .none : .part(max(0, size - last)...(size - 1))
        }
        guard let first = Int64(ends[0]), first >= 0 else { return .all }
        guard first < size else { return .none }
        guard !ends[1].isEmpty else { return .part(first...(size - 1)) }
        guard let last = Int64(ends[1]), last >= first else { return .all }
        return .part(first...min(last, size - 1))
    }

    /// A file sent as it is, whole or the part asked for.
    static func file(_ url: URL, type: String, range header: String?) throws -> Response {
        // The size is asked of the open file, not of its path: the library may move the file
        // (a book just added is filed into its folder) while it is being sent.
        guard let handle = try? FileHandle(forReadingFrom: url), let end = try? handle.seekToEnd(), (try? handle.seek(toOffset: 0)) != nil else {
            throw HTTPError(.notFound, message: "The file isn't where the library keeps it.")
        }
        let size = Int64(end)
        var headers: HTTPFields = [.contentType: type, .acceptRanges: "bytes", .cacheControl: "private, no-cache"]
        let part: ClosedRange<Int64>
        var status = HTTPResponse.Status.ok
        switch wanted(header, size: size) {
        case .none:
            try? handle.close()
            headers[.contentRange] = "bytes */\(size)"
            return Response(status: .rangeNotSatisfiable, headers: headers)
        case .all:
            part = 0...max(0, size - 1)
        case .part(let asked):
            part = asked
            status = .partialContent
            headers[.contentRange] = "bytes \(asked.lowerBound)-\(asked.upperBound)/\(size)"
        }
        let length = size == 0 ? 0 : part.upperBound - part.lowerBound + 1
        headers[.contentLength] = String(length)
        let reading = Reading(handle)
        return Response(status: status, headers: headers, body: ResponseBody(contentLength: Int(length)) { writer in
            defer { try? reading.handle.close() }
            try reading.handle.seek(toOffset: UInt64(part.lowerBound))
            var left = length
            while left > 0 {
                let piece = await reading.next(Int(min(left, 256 << 10)))
                guard !piece.isEmpty else { break }
                left -= Int64(piece.count)
                try await writer.write(ByteBuffer(bytes: piece))
            }
            try await writer.finish(nil)
        })
    }

    /// What FFmpeg said went wrong, once it has ended: empty when nothing did.
    private final class Said: @unchecked Sendable {
        private let lock = NSLock()
        private var said: String?
        var words: String? {
            get { lock.withLock { said } }
            set { lock.withLock { said = newValue } }
        }
    }

    /// FFmpeg converting a file for one listener. Ends FFmpeg when it is let go of, however
    /// that happens: the sound sent to its end, the listener gone, or the answer never begun.
    private final class Conversion: Sendable {
        let stop = CancelFlag()
        let reading: Reading
        let failure = Said()

        init(_ ffmpeg: URL, _ arguments: [String]) {
            let pipe = ToolRunner.pipe()
            reading = Reading(pipe.fileHandleForReading)
            let writing = Reading(pipe.fileHandleForWriting)
            Task.detached { [stop, failure] in
                do {
                    let result = try await ToolRunner.run(ffmpeg, arguments, output: writing.handle, cancel: stop)
                    failure.words = result.status == 0 ? "" : result.errorTail
                } catch {
                    failure.words = "\(error)"
                }
                // The program's own copy of the pipe went with it; with this one closed too,
                // the reader sees the end.
                try? writing.handle.close()
            }
        }

        deinit {
            stop.set()
            try? reading.handle.close()
        }
    }

    /// A file a browser can't play, converted to AAC while it is sent, from `start` seconds on.
    /// FFmpeg makes it no faster than the page takes it, and is ended the moment the page goes
    /// (a seek is a new request: the old one's FFmpeg is gone with its connection). When FFmpeg
    /// can make nothing of the file, that is said in words instead of sending silence.
    static func converted(_ url: URL, from start: Double) async throws -> Response {
        guard let ffmpeg = Tools.find("ffmpeg") else {
            throw HTTPError(.serviceUnavailable, message: "FFmpeg is needed to play this file here, and it wasn't found.")
        }
        guard FileManager.default.fileExists(atPath: url.path) else { throw HTTPError(.notFound, message: "The file isn't where the library keeps it.") }
        let arguments = ["-v", "error", "-nostdin", "-ss", Tools.time(max(0, start)), "-i", url.path, "-vn", "-map", "0:a:0",
                         "-c:a", "aac", "-b:a", "128k", "-f", "adts", "-"]
        let conversion = Conversion(ffmpeg, arguments)
        let first = await conversion.reading.next()
        guard !first.isEmpty else {
            // Nothing came: FFmpeg is done, and its last words say why (a start past the end says nothing).
            for _ in 0..<40 where conversion.failure.words == nil { try? await Task.sleep(for: .milliseconds(25)) }
            let said = conversion.failure.words ?? ""
            throw HTTPError(said.isEmpty ? .rangeNotSatisfiable : .internalServerError,
                            message: said.isEmpty ? "There is no sound from there on." : "FFmpeg couldn't convert the file: \(said)")
        }
        return Response(status: .ok, headers: [.contentType: "audio/aac", .cacheControl: "no-store"], body: ResponseBody { writer in
            try await withTaskCancellationHandler {
                var piece = first
                while !piece.isEmpty {
                    try await writer.write(ByteBuffer(bytes: piece))
                    piece = await conversion.reading.next()
                }
                try await writer.finish(nil)
            } onCancel: {
                conversion.stop.set()
            }
        })
    }

    /// "image/jpeg" and the like, from how the picture's bytes begin.
    static func pictureType(_ data: Data) -> String {
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "image/png" }
        if data.starts(with: [0x47, 0x49, 0x46]) { return "image/gif" }
        if data.count > 12, data.starts(with: [0x52, 0x49, 0x46, 0x46]), data[data.startIndex + 8..<data.startIndex + 12].elementsEqual([0x57, 0x45, 0x42, 0x50]) { return "image/webp" }
        return "image/jpeg"
    }
}

extension EngineServer {
    /// The largest picture a page may send.
    static let largestUpload = 30 << 20

    /// Listening to the library's audio and made audiobooks, and the books' pictures.
    func addMediaRoutes(to router: Router<ServerContext>) {
        router.get("/api/files/{id}/audio") { [self] request, context in
            guard let id = UUID(uuidString: context.parameters.get("id") ?? "") else { throw HTTPError(.badRequest, message: "That isn't a file's id.") }
            let start = request.uri.queryParameters.get("t", as: Double.self) ?? 0
            guard start.isFinite, start >= 0, start < 1_000_000 else { throw HTTPError(.badRequest, message: "“t” is where to start, in seconds.") }
            let (url, format) = try await audio(of: id)
            if let type = Media.typeAsItIs(url, formatID: format) {
                do {
                    return try Media.file(url, type: type, range: request.headers[.range])
                } catch let error as HTTPError where error.status == .notFound {
                    // Moved by the library between being looked up and being opened: once more, where it is now.
                    let (now, _) = try await audio(of: id)
                    guard now != url else { throw error }
                    return try Media.file(now, type: type, range: request.headers[.range])
                }
            }
            do {
                return try await Media.converted(url, from: start)
            } catch let error as HTTPError where error.status == .internalServerError {
                // The library moves a book's audio when it files the book (just added, renamed):
                // a file that went between being looked up and FFmpeg opening it is asked for
                // once more where it is now.
                let (now, _) = try await audio(of: id)
                guard FileManager.default.fileExists(atPath: now.path) else { throw error }
                return try await Media.converted(now, from: start)
            }
        }
        // The file as it is in the library, never converted: for another computer taking a
        // disc ripped here into its own library (#204).
        router.get("/api/files/{id}/original") { [self] request, context in
            guard let id = UUID(uuidString: context.parameters.get("id") ?? "") else { throw HTTPError(.badRequest, message: "That isn't a file's id.") }
            let (url, _) = try await audio(of: id)
            return try Media.file(url, type: "application/octet-stream", range: request.headers[.range])
        }
        router.get("/api/books/{id}/created/{n}") { [self] request, context in
            let url = try await created(context.parameters.get("id") ?? "", context.parameters.get("n", as: Int.self))
            return try Media.file(url, type: Media.types[url.pathExtension.lowercased()] ?? "application/octet-stream", range: request.headers[.range])
        }
        router.get("/api/books/{id}/cover") { [self] request, context in
            let url = try await cover(of: context.parameters.get("id") ?? "")
            return try picture(at: url, size: request.uri.queryParameters.get("size", as: Int.self), ifNoneMatch: request.headers[.ifNoneMatch])
        }
        router.get("/api/images/{name}") { [self] request, context in
            let url = try await image(named: context.parameters.get("name") ?? "")
            return try picture(at: url, size: request.uri.queryParameters.get("size", as: Int.self), ifNoneMatch: request.headers[.ifNoneMatch])
        }
        router.get("/api/chapters/{id}/picture") { [self] request, context in
            let url = try await picture(ofChapter: context.parameters.get("id") ?? "")
            return try picture(at: url, size: request.uri.queryParameters.get("size", as: Int.self), ifNoneMatch: request.headers[.ifNoneMatch])
        }
        router.put("/api/books/{id}/cover") { [self] request, context in
            var request = request
            let bytes = try await request.collectBody(upTo: Self.largestUpload)
            return try await setCover(Data(buffer: bytes), of: context.parameters.get("id") ?? "")
        }
        router.delete("/api/books/{id}/cover") { [self] _, context in try await setCover(nil, of: context.parameters.get("id") ?? "") }
        router.put("/api/chapters/{id}/picture") { [self] request, context in
            var request = request
            let bytes = try await request.collectBody(upTo: Self.largestUpload)
            return try await setPicture(Data(buffer: bytes), ofChapter: context.parameters.get("id") ?? "")
        }
        router.delete("/api/chapters/{id}/picture") { [self] _, context in try await setPicture(nil, ofChapter: context.parameters.get("id") ?? "") }
    }

    private func book(_ id: String) throws -> Book {
        guard let id = UUID(uuidString: id) else { throw HTTPError(.badRequest, message: "That isn't a book's id.") }
        guard let book = engine.data.books.first(where: { $0.id == id }) else { throw HTTPError(.notFound, message: "There is no such book in the library.") }
        return book
    }

    private func audio(of id: UUID) throws -> (URL, UInt32) {
        for book in engine.data.books {
            for chapter in book.chapters {
                if let file = chapter.files.first(where: { $0.id == id }) { return (engine.audioURL(file), file.formatID) }
            }
        }
        throw HTTPError(.notFound, message: "There is no such file in the library.")
    }

    private func created(_ id: String, _ index: Int?) throws -> URL {
        let book = try book(id)
        guard let files = engine.createdFilesInPlace(book), let index, files.indices.contains(index) else {
            throw HTTPError(.notFound, message: "The audiobook hasn't been made, or isn't where it was made any more.")
        }
        return files[index]
    }

    private func cover(of id: String) throws -> URL {
        guard let name = try book(id).coverArtName else { throw HTTPError(.notFound, message: "The book has no cover.") }
        return engine.imageURL(name)
    }

    /// A picture the library keeps, by its plain name: never a path.
    private func image(named name: String) throws -> URL {
        guard !name.isEmpty, !name.contains("/"), !name.contains("\\"), name != "..", name != ".", !name.contains("\0") else {
            throw HTTPError(.forbidden, message: "A picture is asked for by its name alone.")
        }
        return engine.imageURL(name)
    }

    /// A picture file, at most `size` pixels on its longest side when asked. The tag is the
    /// file's time of change, so a page keeps its copy until the picture is another.
    private nonisolated func picture(at url: URL, size: Int?, ifNoneMatch: String?) throws -> Response {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let changed = attributes[.modificationDate] as? Date, let bytes = attributes[.size] as? NSNumber else {
            throw HTTPError(.notFound, message: "There is no such picture.")
        }
        if let size, !(16...8000).contains(size) { throw HTTPError(.badRequest, message: "“size” is the longest side in pixels, from 16 to 8000.") }
        let tag = "\"\(Int(changed.timeIntervalSince1970 * 1000))-\(bytes.int64Value)-\(size ?? 0)\""
        let headers: HTTPFields = [.eTag: tag, .cacheControl: "private, no-cache"]
        if ifNoneMatch == tag { return Response(status: .notModified, headers: headers) }
        guard var data = FileManager.default.contents(atPath: url.path) else { throw HTTPError(.notFound, message: "There is no such picture.") }
        if let size, let smaller = PictureSize.prepared(data, longestSide: size) { data = smaller.data }
        var sent = headers
        sent[.contentType] = Media.pictureType(data)
        return Response(status: .ok, headers: sent, body: .init(byteBuffer: ByteBuffer(bytes: data)))
    }

    /// Whether the bytes are a picture the picture tools read; said in words otherwise, before
    /// anything of the book's is changed.
    private func checked(_ data: Data?) throws {
        guard let data else { return }
        guard !data.isEmpty, PictureSize.prepared(data, longestSide: AppSettings.shared.largestPicture) != nil else {
            throw HTTPError(.badRequest, message: "That isn't a picture that can be read. JPEG and PNG pictures work.")
        }
    }

    private func setCover(_ data: Data?, of id: String) throws -> Response {
        let book = try book(id)
        try checked(data)
        engine.openBook(book.id)
        engine.setCoverArt(data)
        return try done()
    }

    /// Where a chapter's own picture is now: in the working folder, or in its book's folder
    /// once the library has put it there.
    private func picture(ofChapter id: String) throws -> URL {
        guard let id = UUID(uuidString: id) else { throw HTTPError(.badRequest, message: "That isn't a chapter's id.") }
        guard let chapter = engine.data.books.lazy.flatMap(\.chapters).first(where: { $0.id == id }) else {
            throw HTTPError(.notFound, message: "There is no such chapter in the library.")
        }
        guard let name = chapter.artName else { throw HTTPError(.notFound, message: "The chapter has no picture of its own.") }
        return engine.imageURL(name)
    }

    private func setPicture(_ data: Data?, ofChapter id: String) throws -> Response {
        guard let id = UUID(uuidString: id) else { throw HTTPError(.badRequest, message: "That isn't a chapter's id.") }
        guard let book = engine.data.books.first(where: { $0.chapters.contains { $0.id == id } }) else {
            throw HTTPError(.notFound, message: "There is no such chapter in the library.")
        }
        try checked(data)
        engine.openBook(book.id)
        engine.setChapterArt(id, data)
        return try done()
    }
}
