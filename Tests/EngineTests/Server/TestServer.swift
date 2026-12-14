#if canImport(SonusLibriServer)
import Foundation
import Hummingbird
import HummingbirdTesting
import HTTPTypes
import NIOCore
import AudiobookCore
import AudiobookEngine
import SonusLibriServer

/// The server on a fresh library with stand-in subsystems, asked as a page would ask it.
@MainActor enum TestServer {
    /// `listen` is where the server would listen; `access` what was chosen in setup, if anything.
    static func with(listen: String = "127.0.0.1", access: String? = nil,
                     _ body: @MainActor @Sendable (any TestClientProtocol, LibraryEngine) async throws -> Void) async throws {
        try await withServer(listen: listen, access: access) { client, server in try await body(client, server.engine) }
    }

    static func withServer(listen: String = "127.0.0.1", access: String? = nil, sources: [URL] = [], readOnly: [URL] = [], discs: Bool = false,
                           clock: TestClock? = nil, largestUpload: Int? = nil,
                           _ body: @MainActor @Sendable (any TestClientProtocol, EngineServer) async throws -> Void) async throws {
        let (engine, _, root) = FakePlatform.engine()
        var options = ServerOptions(config: root.appendingPathComponent("config", isDirectory: true))
        options.listen = listen
        options.sources = sources
        // One stand-in drive for all the tests: only the disc tests' servers watch it.
        options.discs = discs
        options.drives = { [DriveState(device: "/dev/sr0", name: "FAKE DRIVE 1.0", why: nil),
                            DriveState(device: "/dev/sr1", name: nil, why: "The account SonusLibri runs as may not open /dev/sr1.")] }
        options.readOnlySources = Set(readOnly.map(\.path))
        // A password is hashed in a moment here; the program's own count of rounds takes a debug build many seconds.
        options.passwordRounds = 1000
        if let clock { options.now = { clock.now } }
        if let largestUpload { options.largestAudioUpload = largestUpload }
        // Each server its own kept choices: the tests run side by side.
        options.settings = MemorySettingsStore()
        options.secrets = MemorySecretsStore()
        if let access { options.settings.set(access, forKey: Access.choiceKey) }
        // A page protected by a password has one kept: a choice of "password" without one is
        // a reset password, which setup asks about again.
        if access == "password" { options.secrets.setSecret(Password.hashed("testien salasana", rounds: 1000), for: Password.service) }
        let server = EngineServer(engine: engine, options: options)
        try await server.application().test(.router) { client in try await body(client, server) }
    }

    /// A book of two files added to the engine as a person adds a folder; its id.
    static func addBook(_ title: String, to engine: LibraryEngine) async throws -> UUID {
        let key = UUID().uuidString.prefix(8)
        let names = ["\(key)-1.mp3", "\(key)-2.mp3"]
        let folder = try FakePlatform.audioFolder(title, files: names)
        for name in names { FakeAudioEngine.shared.script(name, tags: BookTags(album: title, artist: "Aleksis Kivi")) }
        engine.addFiles([folder], into: .newBooks)
        _ = await FakePlatform.wait { engine.activity == nil && engine.data.books.contains { $0.metadata.title == title && $0.chapters.count == 2 } }
        guard let book = engine.data.books.first(where: { $0.metadata.title == title }) else { throw Missing(what: title) }
        return book.id
    }

    struct Missing: Error { var what: String }
}

extension TestResponse {
    /// The answer's JSON object; empty when it isn't one.
    var json: [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(buffer: body))) as? [String: Any] ?? [:]
    }

    var words: String { json["error"] as? String ?? "" }
}

extension TestClientProtocol {
    /// A request as a browser on this computer makes it.
    func ask(_ method: HTTPRequest.Method = .get, _ uri: String, host: String = "localhost:8080", origin: String? = nil,
             cookie: String? = nil, json: [String: Any]? = nil, range: String? = nil, ifNoneMatch: String? = nil,
             bytes: Data? = nil, bearer: String? = nil) async throws -> TestResponse {
        var headers: HTTPFields = [HTTPField.Name("Host")!: host]
        if let bearer { headers[.authorization] = "Bearer \(bearer)" }
        if let range { headers[.range] = range }
        if let ifNoneMatch { headers[.ifNoneMatch] = ifNoneMatch }
        if let cookie { headers[.cookie] = cookie }
        if let origin { headers[.origin] = origin }
        var body: ByteBuffer?
        if let json {
            headers[.contentType] = "application/json"
            body = ByteBuffer(data: try JSONSerialization.data(withJSONObject: json))
        }
        if let bytes { body = ByteBuffer(data: bytes) }
        return try await execute(uri: uri, method: method, headers: headers, body: body)
    }
}
#endif
