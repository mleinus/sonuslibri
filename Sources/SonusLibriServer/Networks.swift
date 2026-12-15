import Foundation
import Synchronization

/// Addresses read the way the server judges them: as bytes, four for IPv4 and sixteen for IPv6.
enum Networks {
    /// An address's bytes, or nil when it isn't one. An IPv4 address written as an IPv6 one
    /// (::ffff:192.168.1.7) is that IPv4 address, and a zone ("%eth0") is no part of an address.
    static func bytes(_ address: String) -> [UInt8]? {
        let address = String(address.split(separator: "%", maxSplits: 1, omittingEmptySubsequences: false).first ?? "").lowercased()
        guard address.contains(":") else { return ipv4(address) }
        // A dotted ending stands for the last two sixteen-bit fields.
        var text = address
        var dotted: [UInt8] = []
        if address.contains("."), let colon = address.lastIndex(of: ":") {
            guard let four = ipv4(String(address[address.index(after: colon)...])) else { return nil }
            dotted = four
            text = String(address[...colon]) + "0:0"
        }
        let halves = text.components(separatedBy: "::")
        guard halves.count <= 2, let head = fields(halves[0]), let tail = halves.count == 2 ? fields(halves[1]) : [] else { return nil }
        guard halves.count == 2 ? head.count + tail.count <= 7 : head.count == 8 else { return nil }
        let all = head + [UInt16](repeating: 0, count: 8 - head.count - tail.count) + tail
        var bytes = all.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xff)] }
        if !dotted.isEmpty { bytes.replaceSubrange(12..<16, with: dotted) }
        if bytes[0..<10].allSatisfy({ $0 == 0 }), bytes[10] == 0xff, bytes[11] == 0xff { return Array(bytes[12..<16]) }
        return bytes
    }

    private static func ipv4(_ text: String) -> [UInt8]? {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        let bytes = parts.compactMap { part in (1...3).contains(part.count) && part.allSatisfy { $0.isASCII && $0.isNumber } ? UInt8(part) : nil }
        return bytes.count == 4 ? bytes : nil
    }

    private static func fields(_ half: String) -> [UInt16]? {
        if half.isEmpty { return [] }
        let parts = half.split(separator: ":", omittingEmptySubsequences: false)
        let fields = parts.compactMap { part in (1...4).contains(part.count) ? UInt16(part, radix: 16) : nil }
        return fields.count == parts.count ? fields : nil
    }

    /// An address as the server writes it: IPv4 dotted, IPv6 in small letters with its longest
    /// run of zero fields shortened to "::".
    static func written(_ bytes: [UInt8]) -> String {
        if bytes.count == 4 { return bytes.map(String.init).joined(separator: ".") }
        let fields = stride(from: 0, to: 16, by: 2).map { UInt16(bytes[$0]) << 8 | UInt16(bytes[$0 + 1]) }
        var best = (start: -1, count: 0), run = (start: -1, count: 0)
        for (index, field) in fields.enumerated() {
            if field == 0 {
                run = run.start < 0 ? (index, 1) : (run.start, run.count + 1)
                if run.count > best.count { best = run }
            } else {
                run = (-1, 0)
            }
        }
        let hex = fields.map { String($0, radix: 16) }
        guard best.count > 1 else { return hex.joined(separator: ":") }
        return hex[..<best.start].joined(separator: ":") + "::" + hex[(best.start + best.count)...].joined(separator: ":")
    }

    /// Whether an address is on the home network: this computer, the private IPv4 ranges
    /// (10/8, 172.16/12, 192.168/16), link-local addresses, and IPv6's own local ranges.
    static func isHome(_ address: String) -> Bool {
        guard let bytes = bytes(address) else { return false }
        if bytes.count == 4 {
            return bytes[0] == 127 || bytes[0] == 10 || (bytes[0] == 172 && bytes[1] & 0xf0 == 16)
                || (bytes[0] == 192 && bytes[1] == 168) || (bytes[0] == 169 && bytes[1] == 254)
        }
        return bytes == [UInt8](repeating: 0, count: 15) + [1] || bytes[0] & 0xfe == 0xfc || (bytes[0] == 0xfe && bytes[1] & 0xc0 == 0x80)
    }
}

/// A network let in beside the home network: one address, or a range written as an address
/// and the count of its leading bits (100.64.0.0/10).
package struct NetworkRange: Sendable, Equatable {
    private let bytes: [UInt8]
    private let bits: Int

    package init?(_ text: String) {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        guard !parts[0].contains("%"), let bytes = Networks.bytes(String(parts[0])) else { return nil }
        var bits = bytes.count * 8
        if parts.count == 2 {
            guard (1...3).contains(parts[1].count), parts[1].allSatisfy({ $0.isASCII && $0.isNumber }), let count = Int(parts[1]), count <= bits else { return nil }
            bits = count
        }
        self.bytes = Self.masked(bytes, bits)
        self.bits = bits
    }

    /// The network as kept and shown, its address cut to the range: 100.101.4.7/10 is 100.64.0.0/10.
    package var written: String {
        Networks.written(bytes) + (bits == bytes.count * 8 ? "" : "/\(bits)")
    }

    package func contains(_ address: String) -> Bool {
        guard let other = Networks.bytes(address), other.count == bytes.count else { return false }
        return Self.masked(other, bits) == bytes
    }

    private static func masked(_ bytes: [UInt8], _ bits: Int) -> [UInt8] {
        bytes.enumerated().map { index, byte in
            let kept = min(8, max(0, bits - index * 8))
            return kept == 8 ? byte : byte & ~(0xff >> kept)
        }
    }
}

/// Who the server turned away lately, for Settings to offer approving the networks the person
/// knows. Kept in memory, only the most recent few.
package final class TurnedAway: Sendable {
    static let kept = 20
    /// A refusal this soon after the last one from the same address is the same visit: a page
    /// asks for several things at once, and a program asks again every few seconds.
    static let visit = 60.0

    struct Entry: Sendable, Encodable {
        var address: String
        var last: Date
        var times: Int
    }

    private let entries = Mutex<[String: Entry]>([:])

    func note(_ address: String?, at now: Date) {
        guard let address, let bytes = Networks.bytes(address) else { return }
        let key = Networks.written(bytes)
        entries.withLock { entries in
            if var known = entries[key] {
                if now.timeIntervalSince(known.last) >= Self.visit { known.times += 1 }
                known.last = now
                entries[key] = known
                return
            }
            if entries.count >= Self.kept, let oldest = entries.values.min(by: { $0.last < $1.last }) { entries[oldest.address] = nil }
            entries[key] = Entry(address: key, last: now, times: 1)
        }
    }

    /// The newest first, leaving out those now let in.
    func listed(leaving allowed: (String) -> Bool) -> [Entry] {
        entries.withLock { Array($0.values) }.filter { !allowed($0.address) }.sorted { $0.last > $1.last }
    }
}
