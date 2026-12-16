import Foundation
import Hummingbird
import HTTPTypes
import NIOCore
import AudiobookCore
import AudiobookEngine

/// What a page sent with an action: the JSON object in its body and the ids in its address.
/// Whatever is missing or of the wrong kind is refused in words (400), and what names
/// something the library doesn't hold is "not found" (404).
@MainActor
struct Asked {
    let server: EngineServer
    let body: [String: Any]
    let parameters: Parameters

    var engine: LibraryEngine { server.engine }
    /// The name of the Mac that asks, when one does.
    var mac: String? { (body["mac"] as? String).map(server.mac.name) }

    static func wrong(_ words: String) -> HTTPError { HTTPError(.badRequest, message: words) }
    static func missing(_ words: String) -> HTTPError { HTTPError(.notFound, message: words) }
    static func cannot(_ words: String) -> HTTPError { HTTPError(.conflict, message: words) }

    /// Where what is added goes, from “into”: new books, wherever the engine finds fitting, or one book.
    func addTarget() throws -> LibraryEngine.AddTarget {
        switch try string("into") {
        case "new": return .newBooks
        case "auto": return .automatic
        case let id:
            guard let book = UUID(uuidString: id) else { throw Asked.wrong("“into” is “new”, “auto” or a book's id.") }
            return .book(try self.book(book).id)
        }
    }

    /// Whether JSON's reader made the number of `true` or `false`: 0 and 1 pass for a Bool
    /// when cast, so the number's own kind is asked ("c" on the Mac, "B" elsewhere).
    static func isSwitch(_ number: NSNumber) -> Bool {
        let kind = String(cString: number.objCType)
        return kind == "c" || kind == "B"
    }

    func has(_ key: String) -> Bool { body[key] != nil && !(body[key] is NSNull) }

    func string(_ key: String) throws -> String {
        guard let value = body[key] as? String else { throw Self.wrong("“\(key)” is needed, as text.") }
        return value
    }

    func int(_ key: String) throws -> Int {
        // A switch is a number to JSON's reader, but not to a person.
        guard let value = body[key] as? NSNumber, !Self.isSwitch(value), value.doubleValue == Double(value.intValue) else {
            throw Self.wrong("“\(key)” is needed, as a whole number.")
        }
        return value.intValue
    }

    func optionalInt(_ key: String) throws -> Int? { has(key) ? try int(key) : nil }

    func double(_ key: String) throws -> Double {
        guard let value = body[key] as? NSNumber, !Self.isSwitch(value) else { throw Self.wrong("“\(key)” is needed, as a number.") }
        return value.doubleValue
    }

    func bool(_ key: String, or fallback: Bool? = nil) throws -> Bool {
        if !has(key), let fallback { return fallback }
        guard let value = body[key] as? NSNumber, Self.isSwitch(value) else { throw Self.wrong("“\(key)” is needed, as true or false.") }
        return value.boolValue
    }

    func id(_ key: String) throws -> UUID {
        guard let value = UUID(uuidString: try string(key)) else { throw Self.wrong("“\(key)” isn't an id.") }
        return value
    }

    func ids(_ key: String) throws -> [UUID] {
        guard let list = body[key] as? [String] else { throw Self.wrong("“\(key)” is needed, as a list of ids.") }
        return try list.map {
            guard let id = UUID(uuidString: $0) else { throw Self.wrong("“\($0)” in “\(key)” isn't an id.") }
            return id
        }
    }

    /// Refuses a number no book could have: the engine counts with what it is given, and a
    /// page (or whoever writes to the API in its place) can send any.
    static func check<Number: Comparable>(_ value: Number?, _ name: String, in range: ClosedRange<Number>) throws {
        guard let value, !range.contains(value) else { return }
        throw wrong("“\(name)” has to be from \(range.lowerBound) to \(range.upperBound).")
    }

    /// The book the address names (`/api/books/{id}/…`).
    func book() throws -> Book {
        guard let id = UUID(uuidString: parameters.get("id") ?? "") else { throw Self.wrong("That isn't a book's id.") }
        return try book(id)
    }

    func book(_ id: UUID) throws -> Book {
        guard let book = engine.data.books.first(where: { $0.id == id }) else { throw Self.missing("There is no such book in the library.") }
        return book
    }

    /// Opens the book and selects in it what the page had selected: the engine's editing acts
    /// on the open book's selection, as the Mac's window does, and each page has its own.
    func open(_ book: Book, selecting key: String = "selection") throws {
        let selected = has(key) ? try ids(key) : []
        let known = Set(book.chapters.map(\.id) + book.chapters.flatMap(\.files).map(\.id))
        guard selected.allSatisfy(known.contains) else { throw Self.missing("What was selected isn't in the book any more.") }
        engine.openBook(book.id)
        engine.selection = Set(selected)
    }

    /// A value with the fields a page named changed and the rest kept; `null` clears one.
    func merged<Value: Codable>(into value: Value, skipping skipped: Set<String> = []) throws -> Value {
        guard var object = try JSONSerialization.jsonObject(with: Wire.encode(value)) as? [String: Any] else { throw Self.wrong("That can't be changed this way.") }
        for (key, new) in body where !skipped.contains(key) {
            if new is NSNull { object[key] = nil } else { object[key] = new }
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(Value.self, from: JSONSerialization.data(withJSONObject: object))
        } catch let error as DecodingError {
            throw Self.wrong(Self.words(for: error))
        }
    }

    static func words(for error: DecodingError) -> String {
        func name(_ context: DecodingError.Context) -> String { context.codingPath.map(\.stringValue).joined(separator: ".") }
        switch error {
        case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context):
            return "“\(name(context))” isn't the kind of value it has to be."
        case .keyNotFound(let key, _):
            return "“\(key.stringValue)” is needed."
        @unknown default:
            return "The values sent can't be read."
        }
    }
}

/// `{"revision": n}`: the page's change is in every state from that revision on.
struct Done: Encodable {
    var revision: Int
}

extension EngineServer {
    /// An action a page takes: `work` runs on the engine with what the page sent; what changed
    /// goes to every page at once, and the answer names the revision it is in (with whatever
    /// else `work` hands back beside it).
    func action(_ router: Router<ServerContext>, _ path: RouterPath, method: HTTPRequest.Method = .post,
                _ work: @escaping @MainActor @Sendable (Asked) async throws -> [String: Any]) {
        router.on(path, method: method) { [self] request, context in
            var request = request
            let bytes = try await request.collectBody(upTo: 1 << 20)
            return try await perform(Data(buffer: bytes), context.parameters, work)
        }
    }

    private func perform(_ bytes: Data, _ parameters: Parameters, _ work: @MainActor @Sendable (Asked) async throws -> [String: Any]) async throws -> Response {
        var body: [String: Any] = [:]
        if !bytes.isEmpty {
            guard let object = (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any] else {
                throw Asked.wrong("What was sent isn't a JSON object.")
            }
            body = object
        }
        return try done(try await work(Asked(server: self, body: body, parameters: parameters)))
    }

    /// What a page reads: `view` is made on the engine's thread and answered as JSON.
    func reading(_ router: Router<ServerContext>, _ path: RouterPath, _ view: @escaping @MainActor @Sendable (EngineServer) async -> [String: Any]) {
        router.get(path) { [self] _, _ in try await read(view) }
    }

    private func read(_ view: @MainActor @Sendable (EngineServer) async -> [String: Any]) async throws -> Response {
        try shown(await view(self))
    }

    func shown(_ answer: [String: Any]) throws -> Response {
        let data = try JSONSerialization.data(withJSONObject: answer, options: [.sortedKeys])
        return Response(status: .ok, headers: [.contentType: "application/json; charset=utf-8", .cacheControl: "no-store"],
                        body: .init(byteBuffer: ByteBuffer(bytes: data)))
    }

    /// The answer to a change made: what changed goes to every page at once, and the answer
    /// names the revision it is in.
    func done(_ answer: [String: Any] = [:]) throws -> Response {
        var answer = answer
        events.sendNow()
        answer["revision"] = events.revision
        let data = try JSONSerialization.data(withJSONObject: answer, options: [.sortedKeys])
        return Response(status: .ok, headers: [.contentType: "application/json; charset=utf-8", .cacheControl: "no-store"],
                        body: .init(byteBuffer: ByteBuffer(bytes: data)))
    }
}
