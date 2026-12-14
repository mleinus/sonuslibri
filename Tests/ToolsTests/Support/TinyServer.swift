import Foundation
import Synchronization

/// A web server for tests, on this machine only: it answers each request as the test says and
/// keeps what it was asked. One connection, one request.
final class TinyServer: Sendable {
    struct Request: Sendable {
        var method = "", path = ""
        var headers: [String: String] = [:]
        var body = Data()
    }

    struct Response: Sendable {
        var status = 200
        var type = "application/json"
        var body = Data()
        /// Send only this much of the body, then wait `pause` seconds before the rest.
        var firstBytes: Int?
        var pause = 0.0
    }

    let port: Int
    private let listening: Int32
    private let asked = Mutex<[Request]>([])
    private let stopped = Mutex(false)

    var address: String { "http://127.0.0.1:\(port)" }
    var requests: [Request] { asked.withLock { $0 } }

    init(_ answer: @escaping @Sendable (Request) -> Response) throws {
        #if os(Linux)
        let stream = Int32(SOCK_STREAM.rawValue)
        #else
        let stream = SOCK_STREAM
        #endif
        let fd = socket(AF_INET, stream, 0)
        guard fd >= 0 else { throw CocoaError(.fileNoSuchFile) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = UInt32(0x7F00_0001).bigEndian
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { raw in
                bind(fd, raw, length) == 0 && getsockname(fd, raw, &length) == 0
            }
        }
        guard bound, listen(fd, 16) == 0 else { close(fd); throw CocoaError(.fileNoSuchFile) }
        listening = fd
        port = Int(UInt16(bigEndian: address.sin_port))
        Thread.detachNewThread { [self] in
            while true {
                let connection = accept(fd, nil, nil)
                guard connection >= 0 else { return }
                Thread.detachNewThread { self.serve(connection, answer) }
            }
        }
    }

    func stop() {
        guard stopped.withLock({ was in defer { was = true }; return !was }) else { return }
        shutdown(listening, Int32(2))
        close(listening)
    }

    deinit { stop() }

    private func serve(_ connection: Int32, _ answer: @Sendable (Request) -> Response) {
        defer { close(connection) }
        var received = Data()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        func more() -> Bool {
            let count = recv(connection, &buffer, buffer.count, 0)
            guard count > 0 else { return false }
            received.append(contentsOf: buffer[0..<count])
            return true
        }
        let blank = Data("\r\n\r\n".utf8)
        while received.range(of: blank) == nil { guard more() else { return } }
        guard let head = received.range(of: blank) else { return }
        var request = Request()
        let lines = String(decoding: received[..<head.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let first = lines.first?.split(separator: " ") ?? []
        if first.count >= 2 { (request.method, request.path) = (String(first[0]), String(first[1])) }
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            request.headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let length = Int(request.headers["content-length"] ?? "") ?? 0
        while received.count - head.upperBound < length { guard more() else { return } }
        request.body = Data(received[head.upperBound...].prefix(length))
        asked.withLock { $0.append(request) }

        let response = answer(request)
        let words = [200: "OK", 404: "Not Found", 500: "Internal Server Error"][response.status] ?? "Status"
        let header = "HTTP/1.1 \(response.status) \(words)\r\nContent-Type: \(response.type)\r\nContent-Length: \(response.body.count)\r\nConnection: close\r\n\r\n"
        func write(_ data: Data) -> Bool {
            #if os(Linux)
            let flags = Int32(MSG_NOSIGNAL)
            #else
            let flags: Int32 = 0
            #endif
            var sent = 0
            let bytes = [UInt8](data)
            while sent < bytes.count {
                let count = bytes[sent...].withUnsafeBytes { send(connection, $0.baseAddress, $0.count, flags) }
                guard count > 0 else { return false }
                sent += count
            }
            return true
        }
        guard write(Data(header.utf8)) else { return }
        guard let firstBytes = response.firstBytes, firstBytes < response.body.count else { _ = write(response.body); return }
        guard write(response.body.prefix(firstBytes)) else { return }
        // Waiting in short steps, so a test that has gone away doesn't hold the thread for long.
        var waited = 0.0
        while waited < response.pause, !stopped.withLock({ $0 }) { Thread.sleep(forTimeInterval: 0.05); waited += 0.05 }
        _ = write(Data(response.body.dropFirst(firstBytes)))
    }
}
