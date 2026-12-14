import Foundation
import AudiobookCore

/// SHA-256 (FIPS 180-4), with HMAC (RFC 2104) and PBKDF2 (RFC 8018) over it: what keeping a
/// password takes. Written out because the portable Foundation has no hashing; checked against
/// the standards' own examples in the tests.
package enum SHA256 {
    private static let k: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]

    private static let start: [UInt32] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]

    @inline(__always) private static func rotated(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }

    /// One block of sixteen words into the state of eight; `w` is room for the 64-word schedule.
    private static func compress(_ state: UnsafeMutablePointer<UInt32>, _ block: UnsafePointer<UInt32>, _ w: UnsafeMutablePointer<UInt32>) {
        for i in 0..<16 { w[i] = block[i] }
        for i in 16..<64 {
            let s0 = rotated(w[i - 15], 7) ^ rotated(w[i - 15], 18) ^ (w[i - 15] >> 3)
            let s1 = rotated(w[i - 2], 17) ^ rotated(w[i - 2], 19) ^ (w[i - 2] >> 10)
            w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
        }
        var a = state[0], b = state[1], c = state[2], d = state[3], e = state[4], f = state[5], g = state[6], h = state[7]
        k.withUnsafeBufferPointer { k in
            for i in 0..<64 {
                let s1 = rotated(e, 6) ^ rotated(e, 11) ^ rotated(e, 25)
                let t1 = h &+ s1 &+ ((e & f) ^ (~e & g)) &+ k[i] &+ w[i]
                let s0 = rotated(a, 2) ^ rotated(a, 13) ^ rotated(a, 22)
                let t2 = s0 &+ ((a & b) ^ (a & c) ^ (b & c))
                h = g; g = f; f = e; e = d &+ t1; d = c; c = b; b = a; a = t1 &+ t2
            }
        }
        state[0] &+= a; state[1] &+= b; state[2] &+= c; state[3] &+= d
        state[4] &+= e; state[5] &+= f; state[6] &+= g; state[7] &+= h
    }

    /// The state after `bytes` (whole blocks only) from `state`.
    private static func absorb(_ state: inout [UInt32], _ bytes: [UInt8]) {
        precondition(bytes.count % 64 == 0)
        var block = [UInt32](repeating: 0, count: 16), w = [UInt32](repeating: 0, count: 64)
        var at = 0
        while at < bytes.count {
            for i in 0..<16 {
                let j = at + i * 4
                block[i] = UInt32(bytes[j]) << 24 | UInt32(bytes[j + 1]) << 16 | UInt32(bytes[j + 2]) << 8 | UInt32(bytes[j + 3])
            }
            state.withUnsafeMutableBufferPointer { s in
                block.withUnsafeBufferPointer { b in w.withUnsafeMutableBufferPointer { compress(s.baseAddress!, b.baseAddress!, $0.baseAddress!) } }
            }
            at += 64
        }
    }

    /// The message with its padding: a one bit, zeros, and its length in bits; `before` bytes
    /// came ahead of it (whole blocks already absorbed).
    private static func padded(_ message: [UInt8], before: Int = 0) -> [UInt8] {
        var bytes = message
        bytes.append(0x80)
        while bytes.count % 64 != 56 { bytes.append(0) }
        let bits = UInt64(before + message.count) * 8
        for shift in stride(from: 56, through: 0, by: -8) { bytes.append(UInt8(truncatingIfNeeded: bits >> UInt64(shift))) }
        return bytes
    }

    private static func bytes(_ state: [UInt32]) -> [UInt8] {
        state.flatMap { [UInt8(truncatingIfNeeded: $0 >> 24), UInt8(truncatingIfNeeded: $0 >> 16), UInt8(truncatingIfNeeded: $0 >> 8), UInt8(truncatingIfNeeded: $0)] }
    }

    package static func hash(_ message: [UInt8]) -> [UInt8] {
        var state = start
        absorb(&state, padded(message))
        return bytes(state)
    }

    /// The states after the key's inner and outer pads: every HMAC with the key starts from these.
    private static func keyed(_ key: [UInt8]) -> (inner: [UInt32], outer: [UInt32]) {
        var key = key.count > 64 ? hash(key) : key
        key += [UInt8](repeating: 0, count: 64 - key.count)
        var inner = start, outer = start
        absorb(&inner, key.map { $0 ^ 0x36 })
        absorb(&outer, key.map { $0 ^ 0x5c })
        return (inner, outer)
    }

    package static func hmac(key: [UInt8], _ message: [UInt8]) -> [UInt8] {
        let (inner, outer) = keyed(key)
        var first = inner
        absorb(&first, padded(message, before: 64))
        var second = outer
        absorb(&second, padded(bytes(first), before: 64))
        return bytes(second)
    }

    /// PBKDF2 with HMAC-SHA256. Each round is two blocks: the pads are absorbed once, and a
    /// round's message (the 32 bytes of the round before) is one block with its padding.
    package static func pbkdf2(password: [UInt8], salt: [UInt8], rounds: Int, bytes count: Int) -> [UInt8] {
        precondition(rounds > 0 && count > 0)
        let (inner, outer) = keyed(password)
        var output: [UInt8] = []
        var index: UInt32 = 1
        var w = [UInt32](repeating: 0, count: 64)
        // Eight words of digest, the one bit, zeros, and the length: 64 bytes of pad + 32 of digest, in bits.
        var block = [UInt32](repeating: 0, count: 16)
        block[8] = 0x8000_0000
        block[15] = (64 + 32) * 8
        while output.count < count {
            var first = inner
            absorb(&first, padded(salt + [UInt8(truncatingIfNeeded: index >> 24), UInt8(truncatingIfNeeded: index >> 16), UInt8(truncatingIfNeeded: index >> 8), UInt8(truncatingIfNeeded: index)], before: 64))
            var u = outer
            absorb(&u, padded(Self.bytes(first), before: 64))
            var total = u
            var state = [UInt32](repeating: 0, count: 8)
            for _ in 1..<rounds {
                for i in 0..<8 { block[i] = u[i]; state[i] = inner[i] }
                state.withUnsafeMutableBufferPointer { s in
                    block.withUnsafeBufferPointer { b in w.withUnsafeMutableBufferPointer { compress(s.baseAddress!, b.baseAddress!, $0.baseAddress!) } }
                }
                for i in 0..<8 { block[i] = state[i]; u[i] = outer[i] }
                u.withUnsafeMutableBufferPointer { s in
                    block.withUnsafeBufferPointer { b in w.withUnsafeMutableBufferPointer { compress(s.baseAddress!, b.baseAddress!, $0.baseAddress!) } }
                }
                for i in 0..<8 { total[i] ^= u[i] }
            }
            output += Self.bytes(total)
            index += 1
        }
        return Array(output.prefix(count))
    }
}

/// The page's password, kept as "pbkdf2-sha256$rounds$salt$hash" (salt and hash in hex): never
/// the password itself.
package enum Password {
    /// Where the hash is kept among the secrets.
    package static let service = "server.password"
    /// As many rounds as is advised for PBKDF2 with SHA-256.
    package static let rounds = 600_000
    static let shortest = 8, longest = 1024
    private static let scheme = "pbkdf2-sha256"

    private static func hex(_ bytes: [UInt8]) -> String { bytes.map { String(UInt($0), radix: 16).leftPadded(to: 2) }.joined() }

    private static func bytes(hex: String) -> [UInt8]? {
        guard hex.count % 2 == 0, !hex.isEmpty else { return nil }
        var bytes: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        return bytes
    }

    package static func hashed(_ password: String, rounds: Int = Password.rounds) -> String {
        var random = SystemRandomNumberGenerator()
        let salt = (0..<16).map { _ in UInt8.random(in: .min ... .max, using: &random) }
        let hash = SHA256.pbkdf2(password: Array(password.utf8), salt: salt, rounds: rounds, bytes: 32)
        return "\(scheme)$\(rounds)$\(hex(salt))$\(hex(hash))"
    }

    /// Whether `password` is the one kept. The hashes are compared whole, so how long it takes
    /// says nothing about where they differ.
    package static func matches(_ password: String, _ kept: String) -> Bool {
        let parts = kept.split(separator: "$", omittingEmptySubsequences: false)
        guard parts.count == 4, parts[0] == scheme, let rounds = Int(parts[1]), (1...10_000_000).contains(rounds),
              let salt = bytes(hex: String(parts[2])), let hash = bytes(hex: String(parts[3])), hash.count == 32 else { return false }
        let tried = SHA256.pbkdf2(password: Array(password.utf8), salt: salt, rounds: rounds, bytes: 32)
        var difference: UInt8 = 0
        for (a, b) in zip(tried, hash) { difference |= a ^ b }
        return difference == 0
    }

    /// A forgotten password is cleared, with the choice it was made under: setup asks again how
    /// the page is protected. False when there was none.
    @discardableResult
    package static func reset(settings: any SettingsStore, secrets: any SecretsStore) -> Bool {
        let had = secrets.hasSecret(for: service) || settings.string(forKey: Access.choiceKey) == Access.Choice.password.rawValue
        secrets.setSecret(nil, for: service)
        secrets.setSecret(nil, for: ProgramToken.service)
        if settings.string(forKey: Access.choiceKey) == Access.Choice.password.rawValue { settings.set(nil, forKey: Access.choiceKey) }
        return had
    }
}

/// The token another program (the Mac app) uses the server with, in place of a person's
/// password and session. It is long and random, so one plain hash of it is kept: there is
/// nothing to guess as there is with a password.
package enum ProgramToken {
    /// The secrets store's name for the kept hash.
    package static let service = "server.token"

    private static func kept(_ token: String) -> String {
        SHA256.hash(Array(token.utf8)).map { String(UInt($0), radix: 16).leftPadded(to: 2) }.joined()
    }

    /// A new token, replacing any before it: 32 bytes from the system's random source, in
    /// hex. Nil when it couldn't be kept.
    static func make(secrets: any SecretsStore) -> String? {
        var random = SystemRandomNumberGenerator()
        let token = (0..<4).map { _ in String(random.next() as UInt64, radix: 16).leftPadded(to: 16) }.joined()
        return secrets.setSecret(kept(token), for: service) ? token : nil
    }

    static func matches(_ token: String, secrets: any SecretsStore) -> Bool {
        guard !token.isEmpty, token.utf8.count <= 128, let hash = secrets.secret(for: service) else { return false }
        let sent = Array(kept(token).utf8), held = Array(hash.utf8)
        guard sent.count == held.count else { return false }
        // Every byte is compared, whatever the first difference: how long a wrong token took says nothing.
        return zip(sent, held).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }
}

extension String {
    func leftPadded(to length: Int) -> String { String(repeating: "0", count: max(0, length - count)) + self }
}
