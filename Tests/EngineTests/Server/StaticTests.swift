#if canImport(SonusLibriServer)
import Foundation
import Testing
import HTTPTypes
import HummingbirdTesting
@testable import SonusLibriServer

/// The web interface's own files, carried inside the program.
@MainActor @Suite struct ThePage {
    /// The first script or style sheet the page names.
    static func asset(in page: String) -> String? {
        page.firstMatch(of: /\/assets\/[A-Za-z0-9._-]+\.(js|css)/).map { String($0.0) }
    }

    @Test func thePageIsServedAtTheRoot() async throws {
        try await TestServer.with { client, _ in
            let page = try await client.ask(.get, "/")
            let text = String(buffer: page.body)
            #expect(page.status == .ok && page.headers[.contentType] == "text/html; charset=utf-8")
            #expect(text.contains("<title>SonusLibri</title>") && Self.asset(in: text) != nil)
            // A new version of the program is a new page: the page itself is never kept by a browser.
            #expect(page.headers[.cacheControl] == "no-cache")
        }
    }

    @Test func thePageMayLoadOnlyItsOwnFiles() async throws {
        try await TestServer.with { client, _ in
            let page = try await client.ask(.get, "/")
            let policy = page.headers[.contentSecurityPolicy] ?? ""
            #expect(policy.contains("default-src 'self'") && policy.contains("frame-ancestors 'none'") && !policy.contains("http"))
            #expect(page.headers[.xContentTypeOptions] == "nosniff")
        }
    }

    @Test func anAssetIsServedWithItsTypeAndKeptLong() async throws {
        try await TestServer.with { client, _ in
            let page = String(buffer: try await client.ask(.get, "/").body)
            let name = try #require(Self.asset(in: page))
            let asset = try await client.ask(.get, name)
            #expect(asset.status == .ok && asset.body.readableBytes > 100)
            #expect(asset.headers[.contentType] == (name.hasSuffix(".js") ? "text/javascript; charset=utf-8" : "text/css; charset=utf-8"))
            // Its name changes with its content, so a browser may keep it for good.
            #expect(asset.headers[.cacheControl] == "public, max-age=31536000, immutable")
            #expect(asset.headers[.xContentTypeOptions] == "nosniff")
        }
    }

    @Test func anUnknownAssetIsNotFound() async throws {
        try await TestServer.with { client, _ in
            for path in ["/assets/nothing.js", "/assets/..%2Findex.html", "/assets/"] {
                let answer = try await client.ask(.get, path)
                #expect(answer.status == .notFound, "\(path)")
            }
        }
    }

    @Test func thePageAndItsFilesAreServedBeforeSigningIn() async throws {
        try await TestServer.with(listen: "0.0.0.0", access: "password") { client, _ in
            let page = try await client.ask(.get, "/", host: "192.168.1.20:8080")
            let name = try #require(Self.asset(in: String(buffer: page.body)))
            #expect(page.status == .ok)
            #expect(try await client.ask(.get, name, host: "192.168.1.20:8080").status == .ok)
            // What the page then asks for still needs the password.
            #expect(try await client.ask(.get, "/api/state", host: "192.168.1.20:8080").status == .unauthorized)
        }
    }
}
#endif
