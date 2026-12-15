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

    /// `peer` is the address each request comes from: one on the home network unless said.
    static func withServer(listen: String = "127.0.0.1", access: String? = nil, sources: [URL] = [], readOnly: [URL] = [], discs: Bool = false,
                           clock: TestClock? = nil, largestUpload: Int? = nil, peer: TestPeer = TestPeer(),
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
        // The test router has no network under it: the address is the test's.
        options.peer = { _ in peer.address }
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

/// Where a test's requests come from; moved by the test between them.
final class TestPeer: @unchecked Sendable {
    private let lock = NSLock()
    private var kept: String
    init(_ address: String = "192.168.1.20") { kept = address }
    var address: String {
        get { lock.withLock { kept } }
        set { lock.withLock { kept = newValue } }
    }
}

extension TestResponse {
    /// The session cookie the answer sets, as a browser sends it back.
    var cookie: String? {
        guard let set = headers[.setCookie], let pair = set.split(separator: ";").first else { return nil }
        return String(pair)
    }

    /// The answer's JSON object; empty when it isn't one.
    var json: [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(buffer: body))) as? [String: Any] ?? [:]
    }

    var words: String { json["error"] as? String ?? "" }
}

extension TestClientProtocol {
    /// What a page gets by opening a server without a password: its session cookie.
    func pass(host: String = "localhost:8080") async throws -> String {
        let answer = try await ask(.post, "/api/session", host: host, json: [:])
        guard answer.status == .ok, let cookie = answer.cookie else { throw TestServer.Missing(what: "the page's pass: \(answer.status) \(answer.words)") }
        return cookie
    }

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
