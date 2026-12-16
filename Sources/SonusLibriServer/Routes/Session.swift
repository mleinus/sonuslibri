import Foundation
import Hummingbird
import HTTPTypes
import NIOCore
import Synchronization
import AudiobookCore

/// Passwords are checked one at a time: each check is a second of one processor core, and a
/// crowd of them at once would leave none for the work.
actor OneAtATime {
    func run<T: Sendable>(_ work: @Sendable () -> T) -> T { work() }
}

/// What a request carries along: where it came from, for counting wrong passwords.
struct ServerContext: RequestContext, RemoteAddressRequestContext {
    var coreContext: CoreRequestContextStorage
    let remoteAddress: SocketAddress?

    init(source: ApplicationRequestContextSource) {
        coreContext = .init(source: source)
        remoteAddress = source.channel.remoteAddress
    }
}

/// Tries at the password, counted by where they come from: five from one address (one /64
/// network, for IPv6) are let in, then that address waits a minute, right password or not.
/// A try is counted when it is let in, before the slow check of the password, so tries sent
/// at once can't all be checked first. Nobody waits for what others did: tries from many
/// addresses are slowed only by passwords being checked one at a time (`OneAtATime`), since a
/// wait for everyone would let anyone on the network keep the owner out.
final class Tries: Sendable {
    static let allowed = 5
    static let wait = 60.0
    /// Tries older than this are forgotten.
    private static let remembered = 600.0
    private struct Entry {
        var tries = 0
        var until: Date?
        var last: Date
    }

    private struct State {
        var entries: [String: Entry] = [:]
    }

    private let state = Mutex(State())

    /// What an address is counted under: an IPv6 address by its network (the first 64 bits),
    /// since whoever has one address there has all of them; an IPv4 address written as an
    /// IPv6 one (::ffff:192.168.1.7) as that IPv4 address. A zone ("%eth0") is no part of it.
    static func group(_ address: String) -> String {
        guard let bytes = Networks.bytes(address) else {
            return String(address.split(separator: "%", maxSplits: 1, omittingEmptySubsequences: false).first ?? "").lowercased()
        }
        if bytes.count == 4 { return Networks.written(bytes) }
        return stride(from: 0, to: 8, by: 2).map { String(UInt16(bytes[$0]) << 8 | UInt16(bytes[$0 + 1]), radix: 16) }.joined(separator: ":") + "::/64"
    }

    private static func seconds(_ until: Date, _ now: Date) -> Int { max(1, Int(until.timeIntervalSince(now).rounded(.up))) }

    /// Lets a try in and counts it, or says how many seconds this address still has to wait.
    func begin(_ address: String, now: Date) -> Int? {
        let key = Self.group(address)
        return state.withLock { state in
            var entry = state.entries[key] ?? Entry(last: now)
            if let until = entry.until {
                if now < until { return Self.seconds(until, now) }
                entry = Entry(last: now)
            }
            if state.entries.count > 10_000 {
                state.entries = state.entries.filter { now.timeIntervalSince($0.value.last) < Self.remembered || ($0.value.until.map { $0 > now } ?? false) }
            }
            entry.last = now
            // Five are let in; the one after them starts the minute.
            if entry.tries >= Self.allowed {
                entry.tries = 0
                entry.until = now.addingTimeInterval(Self.wait)
                state.entries[key] = entry
                return Int(Self.wait)
            }
            entry.tries += 1
            state.entries[key] = entry
            return nil
        }
    }

    /// The password was right: the tries before it are forgotten, unless they already earned a wait.
    func right(_ address: String) {
        let key = Self.group(address)
        state.withLock { state in
            if state.entries[key]?.until == nil { state.entries[key] = nil }
        }
    }
}

extension EngineServer {
    private nonisolated static func cookie(_ token: String, secure: Bool, age: Int) -> String {
        "\(Sessions.cookie)=\(token); Path=/; HttpOnly; SameSite=Strict; Max-Age=\(age)" + (secure ? "; Secure" : "")
    }

    /// Thirty days: a browser left open stays signed in. The session itself ends with the program.
    private static let cookieAge = 30 * 24 * 3600

    private nonisolated static func isSecure(_ request: Request) -> Bool {
        request.headers[HTTPField.Name("X-Forwarded-Proto")!]?.lowercased() == "https"
    }

    private nonisolated static func body(_ request: Request) async throws -> [String: Any] {
        var request = request
        let bytes = try await request.collectBody(upTo: 1 << 16)
        guard let object = (try? JSONSerialization.jsonObject(with: Data(buffer: bytes))) as? [String: Any] else {
            throw HTTPError(.badRequest, message: "What was sent isn't a JSON object.")
        }
        return object
    }

    private func chooseAccess(_ body: [String: Any], token: String?, secure: Bool) async throws -> Response {
        guard let choice = (body["choice"] as? String).flatMap(Access.Choice.init) else {
            throw Asked.wrong("“choice” has to be “password” or “open”.")
        }
        switch choice {
        case .open:
            options.secrets.setSecret(nil, for: Password.service)
            options.settings.set(choice.rawValue, forKey: Access.choiceKey)
            // The page that chose stays in; the others open theirs again, and a program needs a
            // token created anew. Sessions end before the token does, as with a password.
            access.sessions.endAll()
            try endToken()
            var response = try done()
            if !options.isLocalOnly { response.headers[.setCookie] = Self.cookie(access.sessions.start(), secure: secure, age: Self.cookieAge) }
            return response
        case .password:
            // Open to all, anyone on the network reaches this page: a password set from it
            // would hand whoever came first everything the lock keeps shut, and shut the owner out.
            guard options.isLocalOnly || access.choice != .open else {
                throw Asked.cannot("This page is open to everyone on the network, so a password can't be set from it. Run “sonuslibri reset-password” on the server (in Docker: start the container once with RESET_PASSWORD=1), then choose a password in setup.")
            }
            guard let password = body["password"] as? String else { throw Asked.wrong("“password” is needed.") }
            guard password.count >= Password.shortest else { throw Asked.wrong("A password needs at least \(Password.shortest) characters.") }
            guard password.utf8.count <= Password.longest else { throw Asked.wrong("That password is too long to keep.") }
            let rounds = options.passwordRounds
            let hashed = await Task.detached { Password.hashed(password, rounds: rounds) }.value
            guard options.secrets.setSecret(hashed, for: Password.service) else {
                throw HTTPError(.internalServerError, message: "The password couldn't be kept: the config folder can't be written.")
            }
            options.settings.set(choice.rawValue, forKey: Access.choiceKey)
            // Everyone else signs in again with the new password; whoever set it stays in.
            // Sessions end before the token does, so that none of them makes a new one in between.
            let mine = token.flatMap { access.sessions.holds($0) ? $0 : nil }
            access.sessions.endAll(except: mine)
            try endToken()
            var response = try done()
            if mine == nil { response.headers[.setCookie] = Self.cookie(access.sessions.start(), secure: secure, age: Self.cookieAge) }
            return response
        }
    }

    /// Takes the program's token away, and says so when it couldn't be: a token left behind
    /// would keep letting a program in after the person meant to shut everyone out.
    private func endToken() throws {
        guard options.secrets.setSecret(nil, for: ProgramToken.service) || !options.secrets.hasSecret(for: ProgramToken.service) else {
            throw HTTPError(.internalServerError, message: "The token other programs use couldn't be taken away: the config folder can't be written. It still lets a program in.")
        }
    }

    private func signIn(_ body: [String: Any], from address: String, secure: Bool) async throws -> Response {
        // Without a password the page gets in by being opened: its network was checked on the
        // way in. The session is what tells the page from another program, which needs the token.
        if access.choice == .open, !options.isLocalOnly {
            var response = try json([String: String]())
            response.headers[.setCookie] = Self.cookie(access.sessions.start(), secure: secure, age: Self.cookieAge)
            return response
        }
        guard access.choice == .password, let kept = options.secrets.secret(for: Password.service) else {
            throw Asked.cannot("This page isn't protected by a password, so there is nothing to sign in with.")
        }
        guard let password = body["password"] as? String else { throw Asked.wrong("“password” is needed.") }
        // Counted before it is checked: see `Tries`.
        if let seconds = access.tries.begin(address, now: options.now()) {
            var response = refusal(.tooManyRequests, "Too many wrong passwords. Wait a minute, then try again.")
            response.headers[.retryAfter] = String(seconds)
            return response
        }
        let matches = password.utf8.count <= Password.longest ? await access.checking.run { Password.matches(password, kept) } : false
        guard matches else { return refusal(.unauthorized, "That isn't the password.") }
        access.tries.right(address)
        var response = try json([String: String]())
        response.headers[.setCookie] = Self.cookie(access.sessions.start(), secure: secure, age: Self.cookieAge)
        return response
    }

    /// How the page is protected, signing in and signing out.
    func addAccessRoutes(to router: Router<ServerContext>) {
        router.post("/api/setup/access") { [self] request, _ in
            let body = try await Self.body(request)
            return try await chooseAccess(body, token: Sessions.token(in: request.headers[.cookie]), secure: Self.isSecure(request))
        }
        router.post("/api/session") { [self] request, context in
            let body = try await Self.body(request)
            return try await signIn(body, from: options.peer(context.remoteAddress?.ipAddress) ?? "unknown", secure: Self.isSecure(request))
        }
        addTokenRoutes(to: router)
        // Who was turned away lately, for approving a network in Settings.
        router.get("/api/access/turned-away") { [self] _, _ in
            struct Listed: Encodable { var turnedAway: [TurnedAway.Entry] }
            return try json(Listed(turnedAway: access.turnedAway.listed { access.admits($0) }))
        }
        let sessions = access.sessions
        router.delete("/api/session") { request, _ in
            if let token = Sessions.token(in: request.headers[.cookie]) { sessions.end(token) }
            var response = try json([String: String]())
            response.headers[.setCookie] = Self.cookie("", secure: Self.isSecure(request), age: 0)
            return response
        }
    }

    /// Why no token can be created here, when none can.
    private nonisolated var tokenLocked: String? {
        options.isLocalOnly ? "This server answers only this computer, where no token is needed." : nil
    }

    /// The token another program uses the server with: created, replaced and taken away on the
    /// server's own page (signed in, when it has a password), never by a program holding the token.
    private nonisolated func addTokenRoutes(to router: Router<ServerContext>) {
        let (secrets, settings, sessions) = (options.secrets, options.settings, access.sessions)
        struct Kept: Encodable {
            var exists: Bool
            var why: String?
        }
        struct Made: Encodable { var token: String }
        @Sendable func person(_ request: Request) -> Bool { sessions.holds(Sessions.token(in: request.headers[.cookie])) }
        let access = access
        @Sendable func signInFirst(_ what: String) -> String {
            access.choice == .password ? "Sign in with the password to \(what)." : "Only the server's own page can \(what)."
        }

        router.get("/api/access/token") { [self] _, _ in
            try json(Kept(exists: tokenLocked == nil && secrets.hasSecret(for: ProgramToken.service), why: tokenLocked))
        }
        // Checked and kept in one step on the main actor, where the password is changed too:
        // a session being ended can't make a token on its way out.
        router.post("/api/access/token") { [self] request, _ in
            if let tokenLocked { throw HTTPError(.conflict, message: tokenLocked) }
            let made: String?? = await MainActor.run {
                guard person(request) else { return nil }
                // The first token shares nothing until it is ticked; one that replaces another
                // is for the same programs.
                if !secrets.hasSecret(for: ProgramToken.service), settings.object(forKey: BorrowedMac.driveKey) == nil {
                    settings.set(false, forKey: BorrowedMac.driveKey)
                }
                return .some(ProgramToken.make(secrets: secrets))
            }
            guard let made else { return refusal(.unauthorized, signInFirst("create a token")) }
            guard let token = made else {
                throw HTTPError(.internalServerError, message: "The token couldn't be kept: the config folder can't be written.")
            }
            return try json(Made(token: token))
        }
        router.delete("/api/access/token") { [self] request, _ in
            if let tokenLocked { throw HTTPError(.conflict, message: tokenLocked) }
            guard person(request) else { return refusal(.unauthorized, signInFirst("take the token away")) }
            guard secrets.setSecret(nil, for: ProgramToken.service) || !secrets.hasSecret(for: ProgramToken.service) else {
                throw HTTPError(.internalServerError, message: "The token couldn't be taken away: the config folder can't be written. It still lets a program in.")
            }
            return try json([String: String]())
        }
    }
}
