#if canImport(SonusLibriServer)
import Foundation
import Testing
import HummingbirdTesting
import AudiobookCore
import AudiobookEngine
import SonusLibriServer

@MainActor @Suite struct StartingTheServer {
    @Test func aboutSaysWhatIsRunning() async throws {
        try await TestServer.with { client, _ in
            let about = try await client.ask(.get, "/api/about")
            #expect(about.status == .ok)
            #expect(about.json["name"] as? String == "SonusLibri" && (about.json["version"] as? String)?.isEmpty == false)
            #expect(about.json["system"] as? String == "Linux" && about.json["access"] as? String == "local")
            #expect(about.json["setupDone"] as? Bool == false)
        }
    }

    @Test func aRequestForAnotherHostIsRefused() async throws {
        // A page elsewhere that points its own name at this computer must not be answered:
        // with no password, the name asked for is all that tells it from the person's own page.
        try await TestServer.with { client, _ in
            let other = try await client.ask(.get, "/api/about", host: "evil.example")
            #expect(other.status == .forbidden && other.words.contains("evil.example"))
            for own in ["localhost:8080", "127.0.0.1:8080", "[::1]:8080", "localhost"] {
                let status1 = try await client.ask(.get, "/api/about", host: own).status
                #expect(status1 == .ok, "\(own)")
            }
        }
        // Reached over the network without a password: by address or by a name of the home network.
        try await TestServer.with(listen: "0.0.0.0", access: "open") { client, _ in
            for own in ["192.168.1.20:8080", "tower:8080", "tower.local:8080", "nas.lan", "[fe80::1]:8080"] {
                let status2 = try await client.ask(.get, "/api/about", host: own).status
                #expect(status2 == .ok, "\(own)")
            }
            let status3 = try await client.ask(.get, "/api/about", host: "books.evil.example:8080").status
            #expect(status3 == .forbidden)
        }
        // With a password the name doesn't matter: a stranger's page has no session.
        try await TestServer.with(listen: "0.0.0.0", access: "password") { client, _ in
            let status4 = try await client.ask(.get, "/api/about", host: "books.example.org").status
            #expect(status4 == .ok)
        }
    }

    @Test func aPageFromAnotherOriginCannotAct() async throws {
        try await TestServer.with { client, _ in
            let theirs = try await client.ask(.post, "/api/about", origin: "http://evil.example")
            #expect(theirs.status == .forbidden && !theirs.words.isEmpty)
            // The program's own page names the same host it asks; a tool like curl names none.
            let own = try await client.ask(.post, "/api/nothing-here", origin: "http://localhost:8080")
            #expect(own.status == .notFound, "let through to the routes: \(own.status)")
            let status5 = try await client.ask(.post, "/api/nothing-here").status
            #expect(status5 == .notFound)
            let status6 = try await client.ask(.get, "/api/about", origin: "http://evil.example").status
            #expect(status6 == .forbidden)
        }
    }

    @Test func listeningBeyondThisComputerNeedsTheAccessChoice() async throws {
        try await TestServer.with(listen: "0.0.0.0") { client, _ in
            let about = try await client.ask(.get, "/api/about", host: "192.168.1.20:8080")
            #expect(about.status == .ok && about.json["access"] as? String == "undecided")
            let status7 = try await client.ask(.get, "/", host: "192.168.1.20:8080").status
            #expect(status7 == .ok, "the page that asks for the choice")
            let state = try await client.ask(.get, "/api/state", host: "192.168.1.20:8080")
            #expect(state.status == .forbidden && state.words.contains("password"), "\(state.words)")
            let status8 = try await client.ask(.get, "/api/setup", host: "192.168.1.20:8080").status
            #expect(status8 != .forbidden)
        }
    }

    @Test func withAPasswordNothingIsAnsweredWithoutASession() async throws {
        try await TestServer.withServer(listen: "0.0.0.0", access: "password") { client, server in
            for path in ["/api/state", "/api/events", "/api/books/\(UUID())", "/api/setup"] {
                let closed = try await client.ask(.get, path, host: "books.example.org")
                #expect(closed.status == .unauthorized && closed.words.contains("Sign in"), "\(path): \(closed.status)")
            }
            let undo = try await client.ask(.post, "/api/undo", host: "books.example.org")
            #expect(undo.status == .unauthorized)
            // Who it is and the page that asks for the password are for everyone.
            let about = try await client.ask(.get, "/api/about", host: "books.example.org").status
            let page = try await client.ask(.get, "/", host: "books.example.org").status
            #expect(about == .ok && page == .ok)
            // A session is what sign-in hands out; a made-up one opens nothing.
            let token = server.access.sessions.start()
            let open = try await client.ask(.get, "/api/state", host: "books.example.org", cookie: "other=1; \(Sessions.cookie)=\(token)")
            #expect(open.status == .ok)
            let forged = try await client.ask(.get, "/api/state", host: "books.example.org", cookie: "\(Sessions.cookie)=\(String(repeating: "0", count: 64))")
            #expect(forged.status == .unauthorized)
            server.access.sessions.end(token)
            let after = try await client.ask(.get, "/api/state", host: "books.example.org", cookie: "\(Sessions.cookie)=\(token)")
            #expect(after.status == .unauthorized)
        }
    }

    @Test func whatIsNotThereIsSaidInWords() async throws {
        try await TestServer.with { client, _ in
            let missing = try await client.ask(.get, "/api/no-such-thing")
            #expect(missing.status == .notFound && !missing.words.isEmpty)
        }
    }
}
#endif
