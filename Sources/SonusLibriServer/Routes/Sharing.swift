import Foundation
import Hummingbird
import AudiobookCore
import AudiobookEngine

extension EngineServer {
    /// What this server and the Macs that use it lend each other, as its page shows it.
    private struct SharingView: Encodable {
        struct Mac: Encodable {
            var name: String
            var here: Bool
            var listening: Bool
        }
        /// Whether programs with the token may use the CD drive.
        var drive: Bool
        /// Whether this server listens on a Mac, and whether books wait for one that is away.
        var listening: Bool
        var waits: Bool
        /// What listens here, when anything does.
        var listensHere: String?
        var macs: [Mac]
    }

    /// Words from a Mac about a long file are more than a page ever sends.
    private nonisolated static let largestReport = 64 << 20

    private nonisolated func told<Value: Decodable>(_ request: Request, as: Value.Type, upTo limit: Int = 1 << 20) async throws -> Value {
        var request = request
        let bytes = try await request.collectBody(upTo: limit)
        guard let value = try? JSONDecoder().decode(Value.self, from: Data(buffer: bytes)) else { throw HTTPError(.badRequest, message: "What was sent isn't what a Mac says.") }
        return value
    }

    func addSharingRoutes(to router: Router<ServerContext>) {
        // Under "access": only the server's own page chooses (`Access.isForAPerson`).
        router.get("/api/access/sharing") { [self] _, _ in
            try json(SharingView(drive: access.sharesDrive, listening: mac.isWanted, waits: mac.waits, listensHere: options.listensHere()?.name,
                                       macs: mac.macs.map { .init(name: $0.hello.name, here: $0.here, listening: $0.hello.listening != nil) }))
        }
        action(router, "/api/access/sharing", method: .put) { asked in
            for (name, key) in [("drive", BorrowedMac.driveKey), ("listening", BorrowedMac.listeningKey), ("waits", BorrowedMac.waitsKey)] where asked.has(name) {
                asked.server.options.settings.set(try asked.bool(name), forKey: key)
            }
            asked.server.lookAtMacs()
            return [:]
        }
        router.post("/api/mac/hello") { [self] request, _ in
            var hello = try await told(request, as: Sharing.Hello.self)
            guard !hello.mac.isEmpty, hello.mac.count <= 64 else { throw HTTPError(.badRequest, message: "“mac” is needed, as the Mac's own id.") }
            hello.name = hello.name.isEmpty ? "Your Mac" : String(hello.name.prefix(80))
            mac.said(hello)
            await lookAtMacs()
            return try json(Sharing.Welcome(drive: access.sharesDrive, driveInUse: await !engine.rips.isEmpty, wantsListening: mac.isWanted))
        }
        router.post("/api/mac/next") { [self] request, _ in
            struct Asking: Decodable { var mac: String }
            let asking = try await told(request, as: Asking.self)
            return try json(Sharing.Next(job: await mac.next(for: asking.mac)))
        }
        router.get("/api/mac/jobs/{id}/audio") { [self] request, context in
            guard let url = UUID(uuidString: context.parameters.get("id") ?? "").flatMap(mac.audio) else {
                throw HTTPError(.notFound, message: "Nobody waits for this to be heard any more.")
            }
            return try Media.file(url, type: "application/octet-stream", range: request.headers[.range])
        }
        router.post("/api/mac/heard") { [self] request, _ in
            try json(Sharing.Wanted(wanted: mac.heard(try await told(request, as: Sharing.Report.self, upTo: Self.largestReport))))
        }
    }
}
