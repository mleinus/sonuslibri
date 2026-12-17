import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking // URLSession on Linux and Windows
#endif

/// The one way the app and its plugins ask web services (catalogues, disc databases,
/// AccurateRip, covers): one session that keeps no cookies, one User-Agent naming the app and
/// its version (MusicBrainz and others ask clients for one), and a timeout per request.
package enum Web {
    package static var userAgent: String { "\(DiscLookup.clientName)/\(DiscLookup.clientVersion)" }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpAdditionalHeaders = ["User-Agent": userAgent]
        return URLSession(configuration: config)
    }()

    /// Why a request failed, to end a sentence such as "AccurateRip couldn't be reached: ".
    /// Foundation's own words differ by system, and on Linux say only an error number.
    package static func why(_ error: any Error) -> String {
        let known = error as NSError
        guard known.domain == NSURLErrorDomain else { return error.localizedDescription }
        switch known.code {
        case NSURLErrorTimedOut: return "it didn't answer in time"
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed: return "its address wasn't found"
        case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost: return "this computer isn't connected to the internet"
        case NSURLErrorCannotConnectToHost: return "it refused the connection"
        default: return error.localizedDescription
        }
    }

    /// What a service answered, whatever its status (0 when the answer isn't HTTP, as for a
    /// file URL, which counts as answered).
    package struct Answer: Sendable {
        package var data: Data
        package var status: Int
        package var ok: Bool { status == 0 || (200..<300).contains(status) }

        package init(data: Data, status: Int) {
            self.data = data
            self.status = status
        }
    }

    /// Asks for `url`; throws only when the service can't be reached. With `retryWhenBusy`, a
    /// 503 answer is asked again once after a moment: services such as MusicBrainz allow about
    /// one request a second and ask clients to do that.
    package static func get(_ url: URL, accept: String? = nil, timeout: TimeInterval = 20,
                            retryWhenBusy: Bool = false) async throws -> Answer {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        if let accept { request.setValue(accept, forHTTPHeaderField: "Accept") }
        var answer = try await answer(to: request)
        if retryWhenBusy, answer.status == 503 {
            try await Task.sleep(nanoseconds: 1_500_000_000)
            answer = try await self.answer(to: request)
        }
        return answer
    }

    /// The data of a successful answer. Other answers throw, naming `service` ("The shop
    /// answered with error 500."); a 429 says to slow down instead.
    package static func data(from url: URL, service: String = "The catalogue", accept: String? = nil,
                             timeout: TimeInterval = 20) async throws -> Data {
        let answer = try await get(url, accept: accept, timeout: timeout)
        if answer.status == 429 { throw MessageError(message: "\(service) asked to slow down; try again in a minute.") }
        guard answer.ok else { throw MessageError(message: "\(service) answered with error \(answer.status).") }
        return answer.data
    }

    /// A picture, from where a catalogue's answer said it is: from the web only. An answer
    /// naming a file of this computer, or anything else, is refused.
    package static func picture(from url: URL, service: String = "The catalogue") async throws -> Data {
        guard ["http", "https"].contains(url.scheme?.lowercased()) else {
            throw MessageError(message: "\(service)'s picture isn't on the web.")
        }
        return try await data(from: url, service: service)
    }

    /// A successful answer read as a JSON object.
    package static func json(from url: URL, service: String = "The catalogue", timeout: TimeInterval = 20) async throws -> [String: Any] {
        let data = try await data(from: url, service: service, accept: "application/json", timeout: timeout)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw MessageError(message: "\(service)'s answer wasn't in the expected form.")
        }
        return json
    }

    /// Sends a request as it is (a POST, a header of its own), with the app's User-Agent; throws
    /// only when the service can't be reached.
    package static func send(_ request: URLRequest) async throws -> Answer {
        try await answer(to: request)
    }

    private static func answer(to request: URLRequest) async throws -> Answer {
        let (data, response) = try await session.data(for: request)
        return Answer(data: data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}
