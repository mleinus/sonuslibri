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
        let address = String(address.split(separator: "%", maxSplits: 1, omittingEmptySubsequences: false).first ?? "").lowercased()
        guard address.contains(":") else { return address }
        // The sixteen-bit fields, with "::" written out and a dotted ending as its two fields.
        var text = address
        var dotted: [UInt16] = []
        if address.contains("."), let colon = address.lastIndex(of: ":") {
            let parts = address[address.index(after: colon)...].split(separator: ".", omittingEmptySubsequences: false).map { UInt8($0) }
            guard parts.count == 4, let a = parts[0], let b = parts[1], let c = parts[2], let d = parts[3] else { return address }
            dotted = [UInt16(a) << 8 | UInt16(b), UInt16(c) << 8 | UInt16(d)]
            text = String(address[...colon]) + "0:0"
        }
        let halves = text.components(separatedBy: "::")
        guard halves.count <= 2 else { return address }
        let head = halves[0].split(separator: ":").map { UInt16($0, radix: 16) }
        let tail = halves.count > 1 ? halves[1].split(separator: ":").map { UInt16($0, radix: 16) } : []
        guard !head.contains(nil), !tail.contains(nil), head.count + tail.count <= 8, halves.count == 2 || head.count == 8 else { return address }
        var fields = head.compactMap { $0 } + [UInt16](repeating: 0, count: 8 - head.count - tail.count) + tail.compactMap { $0 }
        if !dotted.isEmpty { fields.replaceSubrange(6..<8, with: dotted) }
        if fields[0..<5].allSatisfy({ $0 == 0 }), fields[5] == 0xffff {
            return "\(fields[6] >> 8).\(fields[6] & 0xff).\(fields[7] >> 8).\(fields[7] & 0xff)"
        }
        return fields.prefix(4).map { String($0, radix: 16) }.joined(separator: ":") + "::/64"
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
            try endToken()
            access.sessions.endAll()
            return try done()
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
            return try await signIn(body, from: context.remoteAddress?.ipAddress ?? "unknown", secure: Self.isSecure(request))
        }
        addTokenRoutes(to: router)
        let sessions = access.sessions
        router.delete("/api/session") { request, _ in
            if let token = Sessions.token(in: request.headers[.cookie]) { sessions.end(token) }
            var response = try json([String: String]())
            response.headers[.setCookie] = Self.cookie("", secure: Self.isSecure(request), age: 0)
            return response
        }
    }

    /// Why no token can be made here, when none can.
    private nonisolated var tokenLocked: String? {
        if options.isLocalOnly { return "This server answers only this computer, where no token is needed." }
        if access.choice != .password { return "This page is open to everyone on the network, so other programs need no token. Protect the page with a password to use one." }
        return nil
    }

    /// The token another program uses the server with: made, replaced and taken away by a
    /// person signed in with the password, never by a program holding the token.
    private nonisolated func addTokenRoutes(to router: Router<ServerContext>) {
        let (secrets, sessions) = (options.secrets, access.sessions)
        struct Kept: Encodable {
            var exists: Bool
            var why: String?
        }
        struct Made: Encodable { var token: String }
        @Sendable func person(_ request: Request) -> Bool { sessions.holds(Sessions.token(in: request.headers[.cookie])) }

        router.get("/api/access/token") { [self] _, _ in
            try json(Kept(exists: tokenLocked == nil && secrets.hasSecret(for: ProgramToken.service), why: tokenLocked))
        }
        // Checked and kept in one step on the main actor, where the password is changed too:
        // a session being ended can't make a token on its way out.
        router.post("/api/access/token") { [self] request, _ in
            if let tokenLocked { throw HTTPError(.conflict, message: tokenLocked) }
            let made: String?? = await MainActor.run { person(request) ? .some(ProgramToken.make(secrets: secrets)) : nil }
            guard let made else { return refusal(.unauthorized, "Sign in with the password to make a token.") }
            guard let token = made else {
                throw HTTPError(.internalServerError, message: "The token couldn't be kept: the config folder can't be written.")
            }
            return try json(Made(token: token))
        }
        router.delete("/api/access/token") { [self] request, _ in
            if let tokenLocked { throw HTTPError(.conflict, message: tokenLocked) }
            guard person(request) else { return refusal(.unauthorized, "Sign in with the password to take the token away.") }
            guard secrets.setSecret(nil, for: ProgramToken.service) || !secrets.hasSecret(for: ProgramToken.service) else {
                throw HTTPError(.internalServerError, message: "The token couldn't be taken away: the config folder can't be written. It still lets a program in.")
            }
            return try json([String: String]())
        }
    }
}
