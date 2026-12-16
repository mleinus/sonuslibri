import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import AudiobookCore

/// What carries a request to the server and brings back its answer and status. The network
/// in the program; a test server in the tests.
package protocol RemoteCarrier: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, Int)
    /// Brings what is asked for into a file; with an error status, gives what the server said.
    func download(_ request: URLRequest, to url: URL) async throws -> (Data, Int)
}

extension RemoteCarrier {
    package func download(_ request: URLRequest, to url: URL) async throws -> (Data, Int) {
        let (data, status) = try await send(request)
        guard (200..<300).contains(status) else { return (data, status) }
        try data.write(to: url, options: .atomic)
        return (Data(), status)
    }
}

/// The network, with a short patience: a server that is off should be said so soon.
package struct NetworkCarrier: RemoteCarrier {
    package init() {}

    package func send(_ request: URLRequest) async throws -> (Data, Int) {
        var request = request
        request.timeoutInterval = 15
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            throw RemoteProblem(status: 0, words: "The server at \(request.url?.host ?? "that address") can't be reached. Is it running, and is the address right?")
        }
    }
}

#if !canImport(FoundationNetworking)
extension NetworkCarrier {
    /// A book in one file is hundreds of megabytes: it goes to the disk as it comes.
    package func download(_ request: URLRequest, to url: URL) async throws -> (Data, Int) {
        var request = request
        request.timeoutInterval = 30
        let (file, response): (URL, URLResponse)
        do {
            (file, response) = try await URLSession.shared.download(for: request)
        } catch {
            throw RemoteProblem(status: 0, words: "The server at \(request.url?.host ?? "that address") can't be reached. Is it running, and is the address right?")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            defer { try? FileManager.default.removeItem(at: file) }
            return ((try? Data(contentsOf: file)) ?? Data(), status)
        }
        _ = try? FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: file, to: url)
        return (Data(), status)
    }
}
#endif

/// What went wrong with the server, in words for the person.
package struct RemoteProblem: Error, Equatable, Sendable {
    /// The HTTP status; 0 when the server couldn't be reached at all.
    package var status: Int
    package var words: String

    package init(status: Int, words: String) {
        self.status = status
        self.words = words
    }
}

/// Another computer's SonusLibri server, as this program uses it: its address, and the
/// token created in the server's Settings, under Access.
package struct RemoteServer: Equatable, Sendable {
    package let base: URL
    package let token: String

    /// Whether a host is on the home network or this computer: a single name, a home name
    /// (.local, .lan, …), or an address no other network can have.
    package static func isAtHome(_ host: String) -> Bool {
        let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if host.contains(":") {
            return host == "::1" || host.hasPrefix("fc") || host.hasPrefix("fd") || host.hasPrefix("fe80")
        }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        if parts.count == 4, let a = Int(parts[0]), let b = Int(parts[1]), parts.allSatisfy({ Int($0).map { (0...255).contains($0) } ?? false }) {
            return a == 10 || a == 127 || (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168) || (a == 169 && b == 254)
        }
        return parts.count == 1 || [".local", ".lan", ".home", ".home.arpa", ".internal", ".localhost"].contains { host.hasSuffix($0) }
    }

    private enum Taken {
        case server(URL)
        case not(String)
    }

    /// An address as people write it: "mediaserver:8080", "192.168.1.30:9090/",
    /// "https://books.example". Without "http://" or "https://", a server at home is asked
    /// plainly and one out on the internet over https. A token is never sent in the clear
    /// to a server that isn't at home.
    private static func take(_ address: String, hasToken: Bool) -> Taken? {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }
        guard !text.isEmpty else { return nil }
        let unusable = Taken.not("That isn't an address a server can have. Write it as “name:8080” or “https://name”.")
        guard !text.contains(" ") else { return unusable }
        let written = text.contains("://")
        guard let url = URL(string: written ? text : "http://" + text), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host, !host.isEmpty, url.path.isEmpty, url.query == nil, url.user == nil else { return unusable }
        if isAtHome(host) || url.scheme?.lowercased() == "https" { return .server(url) }
        guard written else { return URL(string: "https://" + text).map(Taken.server) ?? unusable }
        return hasToken ? .not("A token isn't sent to \(host) over plain http, where anyone on the way could read it. Use an address that begins with https://.") : .server(url)
    }

    /// Nil for what can't be a server's address, or can't be given the token safely.
    package init?(address: String, token: String) {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard case .server(let url)? = Self.take(address, hasToken: !token.isEmpty) else { return nil }
        base = url
        self.token = token
    }

    /// Why an address can't be used, in words; nil when it can, or when nothing is written.
    package static func whyNot(address: String, token: String) -> String? {
        guard case .not(let words)? = take(address, hasToken: !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) else { return nil }
        return words
    }

    /// A request for one of the server's paths ("/api/state"), with what is sent as JSON.
    package func request(_ method: String, _ path: String, body: [String: any Sendable]? = nil) -> URLRequest {
        var request = URLRequest(url: URL(string: base.absoluteString + path) ?? base)
        request.httpMethod = method
        if !token.isEmpty { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        return request
    }

    private func answer(_ request: URLRequest, _ carrier: any RemoteCarrier) async throws -> Data {
        try taken(try await carrier.send(request))
    }

    private func taken(_ answer: (Data, Int)) throws -> Data {
        let (data, status) = answer
        guard (200..<300).contains(status) else {
            let said = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["error"] as? String
            if status == 401 {
                throw RemoteProblem(status: status, words: token.isEmpty
                    ? "The server asks for a token. Create one in the server's Settings, under Access, and enter it here."
                    : "The server doesn't know this token. Create a new one in the server's Settings, under Access, and enter it here.")
            }
            throw RemoteProblem(status: status, words: said ?? "The server answered with an error (\(status)).")
        }
        return data
    }

    /// What the server knows now: the disc in its drive, what is being imported, its books.
    package func state(_ carrier: any RemoteCarrier = NetworkCarrier()) async throws -> RemoteState {
        let data = try await answer(request("GET", "/api/state"), carrier)
        do {
            return try JSONDecoder().decode(RemoteState.self, from: data)
        } catch {
            throw RemoteProblem(status: 200, words: "What is at that address doesn't answer as a SonusLibri server does. Is the address right, and the server up to date?")
        }
    }

    /// What a server says of itself to anyone who asks.
    private struct About: Decodable {
        var access: String
        var signedIn: Bool
    }

    /// How the server is doing, for its icon: there, away (its computer may be off), or there
    /// but not letting this program in. `before` is how it was doing the last time.
    package func standing(after before: ServiceStatus?, now: Date = Date(), _ carrier: any RemoteCarrier = NetworkCarrier()) async -> ServiceStatus {
        var status = ServiceStatus(id: "sonuslibri", name: "SonusLibri Server", lastSeen: before?.lastSeen)
        do {
            let data = try await answer(request("GET", "/api/about"), carrier)
            status.lastSeen = now
            guard let about = try? JSONDecoder().decode(About.self, from: data) else {
                throw RemoteProblem(status: 200, words: "What is at that address doesn't answer as a SonusLibri server does")
            }
            if about.access == "undecided" { throw RemoteProblem(status: 200, words: "Its setup isn't finished: open its page in a browser") }
            // A server that only its own computer reaches asks for no token.
            guard about.signedIn || about.access == "local" else {
                throw RemoteProblem(status: 401, words: token.isEmpty ? "It asks for a token: create one in its Settings, under Access"
                                                                     : "It doesn't know this token: create a new one in its Settings, under Access")
            }
            (status.standing, status.words) = (.up, "Connected")
        } catch let wrong as RemoteProblem where wrong.status == 0 {
            (status.standing, status.words, status.answering) = (.away, "Not answering", false)
        } catch let wrong as RemoteProblem {
            (status.standing, status.words, status.detail) = (.trouble, "Needs a look", ServiceStatus.line(wrong.words))
        } catch {
            (status.standing, status.words, status.detail) = (.trouble, "Needs a look", error.localizedDescription)
        }
        return status
    }

    /// Does one thing on the server ("discs/rip", "rips/<key>/stop"), with what it needs.
    @discardableResult
    package func act(_ what: String, _ body: [String: any Sendable] = [:], _ carrier: any RemoteCarrier = NetworkCarrier()) async throws -> [String: Any] {
        let data = try await answer(request("POST", "/api/" + what, body: body), carrier)
        return ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]) ?? [:]
    }

    /// One of the server's books, all of it: its details, chapters, files and discs.
    package func book(_ id: UUID, _ carrier: any RemoteCarrier = NetworkCarrier()) async throws -> Book {
        struct Shown: Decodable { var book: Book }
        let data = try await answer(request("GET", "/api/books/\(id.uuidString)"), carrier)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(Shown.self, from: data).book
        } catch {
            throw RemoteProblem(status: 200, words: "The server's book couldn't be read. Are this Mac and the server the same version?")
        }
    }

    /// Brings one of the server's files (a path such as "/api/files/<id>/original") here, to
    /// `url`, written whole or not at all.
    package func download(_ path: String, to url: URL, _ carrier: any RemoteCarrier = NetworkCarrier()) async throws {
        _ = try taken(try await carrier.download(request("GET", path), to: url))
    }

    /// Says or asks something as a Mac that shares with the server (`Sharing`).
    package func tell<Said: Encodable, Answer: Decodable>(_ what: String, _ said: Said, _ carrier: any RemoteCarrier = NetworkCarrier()) async throws -> Answer {
        var request = request("POST", "/api/mac/" + what)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(said)
        let data = try await answer(request, carrier)
        do {
            return try JSONDecoder().decode(Answer.self, from: data)
        } catch {
            throw RemoteProblem(status: 200, words: "The server didn't answer as expected. Are this Mac and the server the same version?")
        }
    }

    /// Imports the disc in the drive. When the server first wants to ask (the disc is already
    /// in the book), nothing is imported and its question comes back: `act("discs/rip")`
    /// then imports it all the same.
    /// `mac` is this Mac's id, so that the server can say whom the disc is ripped for.
    package func confirm(mac: String, _ carrier: any RemoteCarrier = NetworkCarrier()) async throws -> String? {
        let said = try await act("discs/confirm", ["mac": mac], carrier)
        guard said["askAgain"] as? Bool == true else { return nil }
        return said["askAgainText"] as? String ?? "This disc is already in the book. Import it again?"
    }
}

/// The part of the server's state a program importing CDs needs.
package struct RemoteState: Decodable, Equatable, Sendable {
    package struct Book: Decodable, Equatable, Sendable, Identifiable {
        package var id: UUID
        package var title: String
    }

    /// A disc being read.
    package struct Rip: Decodable, Equatable, Sendable {
        package var title: String
        package var step: String
        package var fraction: Double?
        package var timeLeft: String?
        package var canceled: Bool
        package var discKey: String?
        package var disc: Int?
        package var bookID: UUID?
    }

    package struct Track: Decodable, Equatable, Sendable {
        package var number: Int
        package var name: String
        package var include: Bool
    }

    package struct Match: Decodable, Equatable, Sendable, Identifiable {
        package var id: String
        package var service: String
        package var album: String
        package var artist: String
        /// As text, whichever way the server sent it (it sends a number).
        package var year: String?

        private enum Keys: String, CodingKey { case id, service, album, artist, year }

        package init(from decoder: any Decoder) throws {
            let all = try decoder.container(keyedBy: Keys.self)
            id = try all.decode(String.self, forKey: .id)
            service = try all.decode(String.self, forKey: .service)
            album = try all.decode(String.self, forKey: .album)
            artist = try all.decode(String.self, forKey: .artist)
            year = (try? all.decode(Int.self, forKey: .year)).map(String.init) ?? (try? all.decode(String.self, forKey: .year))
        }
    }

    /// The disc in the drive and how it is going to be imported.
    package struct Session: Decodable, Equatable, Sendable {
        package var disc: String
        package var tracks: [Track]
        package var working: Bool
        package var matches: [Match]
        package var chosen: String?
        /// "new", or the book the disc goes into.
        package var target: String
        package var title: String
        package var author: String
        package var narrator: String
        package var number: Int
        /// The discs the book it goes into has already, and those being read for it now. An
        /// earlier server doesn't say.
        package var done: [Int]?
        package var ripping: [Int]?
        package var discCount: String
        package var discLabel: String
        package var importing: Bool
        package var canImport: Bool
        package var error: String?
    }

    /// A set of discs being imported one after another.
    package struct DiscSet: Decodable, Equatable, Sendable {
        package var book: UUID
        package var remaining: [Int]
        package var count: Int?
        package var done: [Int]
        package var ripping: [Int]
    }

    package struct Waiting: Decodable, Equatable, Sendable {
        package var key: String
        package var label: String
        package var progress: String
    }

    package struct Discs: Decodable, Equatable, Sendable {
        package var session: Session?
        package var set: DiscSet?
        package var waiting: [Waiting]
        /// What the drive is doing, when no disc is in it: a headline and a line under it.
        package var lines: [String]?

        /// Whether a disc of the row can be chosen as the one in the drive: the row is of the
        /// book the disc goes into, and its import hasn't started.
        package var canChoose: Bool {
            guard let session, !session.working, !session.importing else { return false }
            return set.map { $0.book.uuidString == session.target } ?? true
        }

        /// The row of discs to show: the set's, with the disc in the drive when it is of that
        /// set; without a set, the discs of the book the disc in the drive goes into.
        package var row: [(number: Int, state: DiscDots.State)] {
            if let set {
                let inDrive = session.map { $0.target == set.book.uuidString ? [$0.number] : [] } ?? []
                return DiscDots.row(count: set.count, done: set.done, now: set.ripping + inDrive)
            }
            guard let session else { return [] }
            return DiscDots.row(count: Int(session.discCount), done: session.done ?? [], now: (session.ripping ?? []) + [session.number])
        }
    }

    package var revision: Int
    package var books: [Book]
    package var rips: [Rip]
    package var discs: Discs

    private enum Keys: String, CodingKey { case revision, library, rips, discs }
    private struct Library: Decodable { var books: [Book] }

    package init(from decoder: any Decoder) throws {
        let all = try decoder.container(keyedBy: Keys.self)
        revision = try all.decode(Int.self, forKey: .revision)
        books = try all.decode(Library.self, forKey: .library).books
        rips = try all.decode([Rip].self, forKey: .rips)
        discs = try all.decode(Discs.self, forKey: .discs)
    }
}

/// The row of discs of a set: which are in the book, which is in the drive or being read,
/// which are still to come. No more than a set can have, whatever the numbers say.
package enum DiscDots {
    package enum State: Equatable, Sendable { case done, now, todo }

    package static func row(count: Int?, done: [Int], now: [Int]) -> [(number: Int, state: State)] {
        let real = 1...999
        let done = Set(done.filter(real.contains)), now = Set(now.filter(real.contains))
        let count = count.map { min(max($0, 0), real.upperBound) }
        let last = max(count ?? 0, done.max() ?? 0, now.max() ?? 0)
        guard last > 0 else { return [] }
        return (1...last).compactMap { number in
            let state: State = now.contains(number) ? .now : done.contains(number) ? .done : .todo
            return count != nil && count != 0 || state != .todo ? (number, state) : nil
        }
    }
}
