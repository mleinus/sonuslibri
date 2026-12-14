import Foundation
import Hummingbird
import HTTPTypes
import NIOCore

/// One file of the web interface as `WebFiles` (made by web/embed.mjs) carries it.
struct WebFile {
    var type: String
    var base64: String
}

/// The web interface, served from inside the program: the page at the root and what it
/// loads under /assets. Both are answered before signing in, as the page is what asks for
/// the password.
enum Page {
    /// The files as bytes, unpacked once.
    private static let files: [String: (type: String, bytes: ByteBuffer)] = WebFiles.files.compactMapValues { file in
        Data(base64Encoded: file.base64).map { (file.type, ByteBuffer(data: $0)) }
    }

    /// The page may load and ask only what this server gives it. Styles set on elements are
    /// allowed: the page's own code writes them.
    private static let policy = "default-src 'self'; img-src 'self' data: blob:; media-src 'self' blob:; "
        + "style-src 'self' 'unsafe-inline'; object-src 'none'; base-uri 'none'; form-action 'self'; frame-ancestors 'none'"

    private static let referrerPolicy = HTTPField.Name("Referrer-Policy")!

    static func index() throws -> Response {
        guard let page = files["index.html"] else { throw HTTPError(.notFound) }
        // A new version of the program is a new page, so a browser asks for it every time.
        return Response(status: .ok,
                        headers: [.contentType: page.type, .cacheControl: "no-cache", .contentSecurityPolicy: policy,
                                  .xContentTypeOptions: "nosniff", referrerPolicy: "no-referrer"],
                        body: .init(byteBuffer: page.bytes))
    }

    /// A file under /assets. Its name changes with its content, so a browser may keep it.
    static func asset(_ name: String) throws -> Response {
        guard let file = files["assets/" + name] else { throw HTTPError(.notFound) }
        return Response(status: .ok,
                        headers: [.contentType: file.type, .cacheControl: "public, max-age=31536000, immutable",
                                  .xContentTypeOptions: "nosniff"],
                        body: .init(byteBuffer: file.bytes))
    }
}
