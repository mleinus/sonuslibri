import Foundation
import Hummingbird
import HTTPTypes
import Synchronization
import AudiobookCore

/// The people signed in: each has a token only sign-in hands out, kept in a cookie the page's
/// own scripts can't read. Sessions last until sign-out or until the program stops.
package final class Sessions: Sendable {
    package static let cookie = "sonuslibri_session"
    private let tokens = Mutex<Set<String>>([])

    /// A new session's token: 32 bytes from the system's random source, in hex.
    package func start() -> String {
        var random = SystemRandomNumberGenerator()
        let token = (0..<4).map { _ in String(random.next() as UInt64, radix: 16).leftPadded(to: 16) }.joined()
        tokens.withLock { _ = $0.insert(token) }
        return token
    }

    package func end(_ token: String) { tokens.withLock { _ = $0.remove(token) } }
    package func endAll(except kept: String? = nil) { tokens.withLock { $0 = $0.filter { $0 == kept } } }
    package func holds(_ token: String?) -> Bool { token.map { held in tokens.withLock { $0.contains(held) } } ?? false }

    /// The session token among a request's cookies.
    static func token(in cookies: String?) -> String? {
        for pair in (cookies ?? "").split(separator: ";") {
            let parts = pair.trimmingCharacters(in: .whitespaces).split(separator: "=", maxSplits: 1)
            if parts.count == 2, parts[0] == cookie { return String(parts[1]) }
        }
        return nil
    }
}

/// Who may use the server: how the page is protected, and which requests are the program's
/// own page asking.
package struct Access: Sendable {
    package static let choiceKey = "server.access"
    package static let setupDoneKey = "server.setupDone"
    /// Names the server may be asked for by, beyond the ones it takes by itself.
    package static let hostNamesKey = "server.hostNames"
    /// Networks let in beside the home network, like a VPN's.
    package static let networksKey = "server.networks"

    package enum Choice: String, Sendable {
        case password
        /// Without a password, chosen on purpose.
        case open
    }

    let options: ServerOptions
    package let sessions = Sessions()
    let tries = Tries()
    let checking = OneAtATime()
    let turnedAway = TurnedAway()

    package init(options: ServerOptions) { self.options = options }

    /// What anyone may ask, signed in or not: who the program is, the page itself (which asks
    /// for the password), and signing in.
    static func isForEveryone(_ path: String) -> Bool {
        path == "/" || path == "/api/about" || path == "/api/session" || path.hasPrefix("/assets/")
    }

    /// Whether a request comes from someone signed in: a person's session, or a program's token.
    func knows(_ request: Request) -> Bool {
        if sessions.holds(Sessions.token(in: request.headers[.cookie])) { return true }
        guard let sent = request.headers[.authorization], sent.hasPrefix("Bearer ") else { return false }
        return ProgramToken.matches(String(sent.dropFirst(7)), secrets: options.secrets)
    }

    /// What only a person signed in with the password may ask, never a program with a token:
    /// setup and access whole, and any change to settings, plugins or speech models. Nil for a
    /// path written in a way no page of the program writes it (doubled slashes, escaped or
    /// capital letters): nothing is guessed about where such a path would lead.
    static func isForAPerson(_ path: String, _ method: HTTPRequest.Method) -> Bool? {
        guard path.hasPrefix("/"), !path.contains("//"), !path.contains("%"), !path.contains("\\") else { return nil }
        let parts = path.split(separator: "/")
        guard let first = parts.first, first.lowercased() == "api" else { return false }
        guard first == "api", parts.count > 1, parts[1] == parts[1].lowercased() else { return nil }
        let area = parts[1]
        if area == "setup" || area == "access" { return true }
        return method != .get && method != .head && ["settings", "plugins", "speech"].contains(String(area))
    }

    /// Whether a program's token is good for the CD drive. Not chosen: the token is from before
    /// there was anything to choose, and goes on as it was (a new one starts with nothing shared).
    var sharesDrive: Bool {
        options.settings.object(forKey: BorrowedMac.driveKey) as? Bool ?? options.secrets.hasSecret(for: ProgramToken.service)
    }

    /// What is done with the CD drive, as `isForAPerson` reads paths.
    static func isAboutTheDrive(_ path: String) -> Bool {
        let parts = path.split(separator: "/")
        return parts.count > 1 && parts[0] == "api" && ["discs", "drives", "rips"].contains(parts[1])
    }

    /// How the page is protected. A password chosen but surely no longer kept counts as nothing
    /// chosen: `sonuslibri reset-password`, run beside the running server, clears it from the
    /// secrets file, while the settings this server read at its start still say "password".
    /// Setup then asks again, instead of shutting everyone out. A secrets file that can't be
    /// read leaves the page locked: it doesn't open setup to everyone on the network.
    package var choice: Choice? {
        let kept = options.settings.string(forKey: Self.choiceKey).flatMap(Choice.init)
        return kept == .password && options.secrets.surelyLacks(Password.service) ? nil : kept
    }
    package var setupDone: Bool { options.settings.bool(forKey: Self.setupDoneKey) }

    package var name: String {
        if options.isLocalOnly { return "local" }
        return choice?.rawValue ?? "undecided"
    }

    /// Listening beyond this computer with the choice not made: only setup is answered.
    var waitsForChoice: Bool { !options.isLocalOnly && choice == nil }

    /// The networks approved in Settings.
    var networks: [NetworkRange] { (options.settings.stringArray(forKey: Self.networksKey) ?? []).compactMap(NetworkRange.init) }

    /// Whether a request from this address is answered: one from the home network, or from a
    /// network approved in Settings. Listening on this computer only, nobody else can ask.
    func admits(_ address: String?) -> Bool {
        if options.isLocalOnly { return true }
        guard let address else { return false }
        return Networks.isHome(address) || networks.contains { $0.contains(address) }
    }

    /// A host as asked for, without its port, in small letters; an IPv6 address without brackets.
    static func hostName(_ host: String) -> String {
        let host = host.lowercased()
        if host.hasPrefix("["), let end = host.firstIndex(of: "]") { return String(host[host.index(after: host.startIndex)..<end]) }
        if let colon = host.lastIndex(of: ":"), host[host.index(after: colon)...].allSatisfy(\.isNumber), host.firstIndex(of: ":") == colon {
            return String(host[..<colon])
        }
        return host
    }

    /// Whether a request asking for this host is answered.
    ///
    /// A page on another site can point a name of its own at this computer and so reach the
    /// server from the person's browser. With a password such a page has no session. Without
    /// one, the name it asks for is what gives it away: such a name is a public one, so only
    /// addresses and names that can't be public are taken.
    func answers(host: String) -> Bool {
        let name = Self.hostName(host)
        if ["localhost", "127.0.0.1", "::1"].contains(name) { return true }
        if options.isLocalOnly { return false }
        if choice == .password { return true }
        if name.isEmpty { return false }
        let isAddress = name.contains(":") || (name.split(separator: ".").count == 4 && name.allSatisfy { $0.isNumber || $0 == "." })
        let isHomeName = !name.contains(".") || [".local", ".lan", ".home", ".home.arpa", ".internal"].contains { name.hasSuffix($0) }
        return isAddress || isHomeName || (options.settings.stringArray(forKey: Self.hostNamesKey) ?? []).contains(name)
    }
}

/// Lets through only what the program's own page (or a program with the token) asks, from the
/// home network or a network approved in Settings.
struct Gate<Context: RemoteAddressRequestContext>: RouterMiddleware {
    let access: Access

    func handle(_ request: Request, context: Context, next: (Request, Context) async throws -> Response) async throws -> Response {
        let address = access.options.peer(context.remoteAddress?.ipAddress)
        guard access.admits(address) else {
            access.turnedAway.note(address, at: access.options.now())
            return refusal(.forbidden, "This server answers only its home network. Approve this network in Settings, Access, from a computer at home.")
        }
        let host = request.headers[HTTPField.Name("Host")!] ?? request.head.authority ?? ""
        guard access.answers(host: host) else {
            return refusal(.forbidden, "This server doesn't answer to the name “\(Access.hostName(host))”. Open it by its address, or add the name in Settings, Access.")
        }
        // A browser says which page asks. The program's own page is at the host it asks.
        if let origin = request.headers[.origin] {
            let from = origin.split(separator: "/", omittingEmptySubsequences: true).dropFirst().first.map { $0.lowercased() }
            guard from == host.lowercased() else {
                return refusal(.forbidden, "Only SonusLibri's own page may ask this.")
            }
        }
        let path = request.uri.path
        if access.waitsForChoice {
            guard Access.isForEveryone(path) || path == "/api/setup" || path.hasPrefix("/api/setup/") else {
                return refusal(.forbidden, "First choose in setup how this page is protected: with a password, or without one on purpose.")
            }
        } else if !access.options.isLocalOnly, !Access.isForEveryone(path) {
            // Reached over the network, a request needs a session or the token: no name asked
            // for and no origin lets one in without. With a password the session comes from
            // signing in; without one the page is given one when it opens (`signIn`), and only
            // a program has to bring the token.
            if !access.sessions.holds(Sessions.token(in: request.headers[.cookie])) {
                let password = access.choice == .password
                guard access.knows(request) else {
                    return refusal(.unauthorized, password ? "Sign in first." : "Other programs need this server's token: create one on its page, in Settings under Access.")
                }
                // A program's token is for using the server: who gets in, what the server runs
                // and where it sends things stay with the server's own page.
                guard Access.isForAPerson(path, request.method) == false else {
                    return refusal(.forbidden, "A program's token can't change how the server is set up. Do that on the server's own page" + (password ? ", signed in with the password." : "."))
                }
                guard access.sharesDrive || !Access.isAboutTheDrive(path) else {
                    return refusal(.forbidden, "This server's CD drive isn't shared. Share it on the server's own page, in Settings under Access.")
                }
            }
        }
        return try await next(request, context)
    }
}
