import Foundation
import AudiobookCore

/// Arithmetic in GF(2^16) with the polynomial x^16 + x^12 + x^3 + x + 1 (0x1100B), the field
/// CTDB's parity is computed in.
package enum GF16 {
    package static let order = 65_535
    /// α^i for i in 0..<2·order, so a sum of two logarithms needs no reduction.
    package static let exp: [UInt16] = tables.exp
    package static let log: [Int] = tables.log

    private static let tables: (exp: [UInt16], log: [Int]) = {
        var exp = [UInt16](repeating: 0, count: 2 * order)
        var log = [Int](repeating: 0, count: order + 1)
        var d = 1
        for i in 0..<order {
            exp[i] = UInt16(d)
            exp[order + i] = UInt16(d)
            log[d] = i
            d <<= 1
            if d & 0x1_0000 != 0 { d = (d ^ 0x1100B) & 0xFFFF }
        }
        return (exp, log)
    }()

    package static func mul(_ a: UInt16, _ b: UInt16) -> UInt16 {
        a == 0 || b == 0 ? 0 : exp[log[Int(a)] + log[Int(b)]]
    }

    package static func div(_ a: UInt16, _ b: UInt16) -> UInt16 {
        a == 0 ? 0 : exp[log[Int(a)] - log[Int(b)] + order]
    }

    /// a · α^e, for any whole e.
    package static func mulExp(_ a: UInt16, _ e: Int) -> UInt16 {
        a == 0 ? 0 : exp[(log[Int(a)] + ((e % order) + order) % order) % order]
    }
}

/// Repairing a rip from the CUETools database's parity (#15), as CUETools does.
///
/// CTDB sees a disc's samples as 16-bit words (left, right, left, …) from the first track's
/// start, in rows of a stride (5,880 frames, 11,760 words). The first row and the last row and
/// a half are left out; each column down the remaining rows is a Reed–Solomon code word, of which
/// the database keeps the syndromes (16 for each column). Comparing the rip's syndromes with the
/// database's tells which words differ and by how much: up to 8 in each column, so a damaged
/// stretch of up to 8 rows (about a second of sound) can be put right wherever it is.
package enum CTDBRepair {
    /// Words in a row: one stride.
    package static let stride = 2 * CTDB.margin
    /// Syndromes kept for each column (CUETools computes and asks for no more).
    package static let maxNpar = 16

    /// The rows (code word length) of a disc of `frames` frames.
    package static func rows(frames: Int) -> Int { frames / CTDB.margin - 2 }

    /// The syndromes of every column: `npar` for each, column by column.
    package struct Syndromes: Sendable, Equatable {
        package var npar: Int
        package var values: [UInt16]

        package init(npar: Int, values: [UInt16]) {
            self.npar = npar
            self.values = values
        }

        package var columns: Int { npar == 0 ? 0 : values.count / npar }
        package subscript(column: Int, i: Int) -> UInt16 { values[column * npar + i] }

        /// The first `npar` of each column's.
        package func first(_ npar: Int) -> Syndromes {
            guard npar < self.npar else { return self }
            var out = [UInt16]()
            out.reserveCapacity(columns * npar)
            for c in 0..<columns { out += values[(c * self.npar)..<(c * self.npar + npar)] }
            return Syndromes(npar: npar, values: out)
        }
    }

    /// The database's syndromes as it sends them: all columns' first, then all columns'
    /// second, and so on, each a little-endian 16-bit word. Nil when there are too few bytes.
    package static func syndromes(from data: Data, npar: Int, columns: Int = stride) -> Syndromes? {
        guard npar > 0, data.count >= npar * columns * 2 else { return nil }
        let bytes = [UInt8](data.prefix(npar * columns * 2))
        var values = [UInt16](repeating: 0, count: columns * npar)
        for i in 0..<npar {
            for c in 0..<columns {
                let at = 2 * (c + i * columns)
                values[c * npar + i] = UInt16(bytes[at]) | UInt16(bytes[at + 1]) << 8
            }
        }
        return Syndromes(npar: npar, values: values)
    }

    // MARK: The rip's syndromes

    /// G(x) = (x + α^0)(x + α^1)…(x + α^15) without its leading term, highest power first, and
    /// the products of each byte with it, as four 64-bit words of four coefficients each, for
    /// the low byte and the high byte of a word.
    private static let encodeTables: (low: [UInt64], high: [UInt64]) = {
        var g = [UInt16](repeating: 0, count: maxNpar)
        g[maxNpar - 1] = 1
        for k in 0..<maxNpar {
            let root = GF16.exp[k]
            for j in 0..<(maxNpar - 1) { g[j] = GF16.mul(g[j], root) ^ g[j + 1] }
            g[maxNpar - 1] = GF16.mul(g[maxNpar - 1], root)
        }
        func table(_ shift: Int) -> [UInt64] {
            var t = [UInt64](repeating: 0, count: 256 * 4)
            for b in 1..<256 {
                let value = UInt16(b << shift)
                for j in 0..<maxNpar {
                    t[b * 4 + j / 4] |= UInt64(GF16.mul(value, g[j])) << (16 * UInt64(j % 4))
                }
            }
            return t
        }
        return (table(0), table(8))
    }()

    /// The syndromes of a disc of `frameCount` frames, read through `read` (frames of the disc
    /// as the database counts them, the drive's offset already put right). Each column's
    /// words go through a shift register dividing by G(x); its remainder gives the syndromes.
    package static func syndromes(frameCount: Int, read: (Range<Int>) throws -> [UInt32]?) throws -> Syndromes? {
        let rows = rows(frames: frameCount)
        guard rows > 0 else { return nil }
        let (low, high) = encodeTables
        var state = [UInt64](repeating: 0, count: stride * 4)
        let rowsAtOnce = 64
        var row = 0
        while row < rows {
            let count = min(rowsAtOnce, rows - row)
            let start = CTDB.margin * (row + 1)
            guard let frames = try read(start ..< start + count * CTDB.margin) else { return nil }
            frames.withUnsafeBufferPointer { f in
                state.withUnsafeMutableBufferPointer { s in
                    low.withUnsafeBufferPointer { lo in
                        high.withUnsafeBufferPointer { hi in
                            var w = 0
                            for _ in 0..<count {
                                for column in 0..<stride {
                                    let frame = f[w >> 1]
                                    let word = UInt16(truncatingIfNeeded: w & 1 == 0 ? frame : frame >> 16)
                                    w += 1
                                    let base = column * 4
                                    let a = s[base], b = s[base + 1], c = s[base + 2], d = s[base + 3]
                                    let feedback = Int(UInt16(truncatingIfNeeded: a) ^ word)
                                    let l = (feedback & 0xFF) * 4, h = (feedback >> 8) * 4
                                    s[base] = (a >> 16 | b << 48) ^ lo[l] ^ hi[h]
                                    s[base + 1] = (b >> 16 | c << 48) ^ lo[l + 1] ^ hi[h + 1]
                                    s[base + 2] = (c >> 16 | d << 48) ^ lo[l + 2] ^ hi[h + 2]
                                    s[base + 3] = (d >> 16) ^ lo[l + 3] ^ hi[h + 3]
                                }
                            }
                        }
                    }
                }
            }
            row += count
        }
        // Remainder coefficient j (of x^(15-j)) counts α^(-i·(j+1)) towards syndrome i.
        var values = [UInt16](repeating: 0, count: stride * maxNpar)
        for column in 0..<stride {
            for j in 0..<maxNpar {
                let coefficient = UInt16(truncatingIfNeeded: state[column * 4 + j / 4] >> (16 * UInt64(j % 4)))
                guard coefficient != 0 else { continue }
                for i in 0..<maxNpar { values[column * maxNpar + i] ^= GF16.mulExp(coefficient, -i * (j + 1)) }
            }
        }
        return Syndromes(npar: maxNpar, values: values)
    }

    // MARK: Finding and mending the differences

    /// One word to change: where it is (words from the first track's start, as the database
    /// counts them) and what it is XORed with.
    package struct Fix: Hashable, Sendable {
        package var word: Int
        package var xor: UInt16

        package init(word: Int, xor: UInt16) {
            self.word = word
            self.xor = xor
        }

        /// The frame it is in, and the bits it changes there (the left sample is the low half).
        package var frame: Int { word >> 1 }
        package var frameXOR: UInt32 { word & 1 == 0 ? UInt32(xor) : UInt32(xor) << 16 }
    }

    /// The words that make the rip's syndromes the database's, column by column; nil when a
    /// column differs in more words than its syndromes can find. Empty when nothing differs.
    package static func fixes(ours: Syndromes, theirs: Syndromes, rows: Int) -> [Fix]? {
        let npar = min(ours.npar, theirs.npar)
        guard npar >= 2, ours.columns == theirs.columns else { return nil }
        var out: [Fix] = []
        var difference = [UInt16](repeating: 0, count: npar)
        for column in 0..<ours.columns {
            var any: UInt16 = 0
            for i in 0..<npar {
                difference[i] = ours[column, i] ^ theirs[column, i]
                any |= difference[i]
            }
            guard any != 0 else { continue }
            guard let errors = decode(difference, rows: rows) else { return nil }
            for error in errors { out.append(Fix(word: stride * (error.row + 1) + column, xor: error.value)) }
        }
        return out.sorted { $0.word < $1.word }
    }

    /// The rows and values of the errors a column's syndromes (of the difference) point to:
    /// Berlekamp–Massey for the error locator, a search for its roots among the rows, and
    /// Forney's formula for the values. Nil when there are more errors than can be found.
    static func decode(_ s: [UInt16], rows: Int) -> [(row: Int, value: UInt16)]? {
        let n = s.count
        var c: [UInt16] = [1], b: [UInt16] = [1]
        var l = 0, m = 1
        var lastD: UInt16 = 1
        for k in 0..<n {
            var d = s[k]
            if l > 0 { for i in 1...l where i < c.count { d ^= GF16.mul(c[i], s[k - i]) } }
            if d == 0 {
                m += 1
                continue
            }
            let scale = GF16.div(d, lastD)
            var next = c
            if next.count < b.count + m { next += [UInt16](repeating: 0, count: b.count + m - next.count) }
            for (i, bi) in b.enumerated() { next[i + m] ^= GF16.mul(scale, bi) }
            if 2 * l <= k {
                b = c
                l = k + 1 - l
                lastD = d
                m = 1
            } else {
                m += 1
            }
            c = next
        }
        while c.count > 1, c.last == 0 { c.removeLast() }
        let degree = c.count - 1
        guard degree == l, l >= 1, 2 * l <= n else { return nil }

        // Roots: Λ(α^-e) = 0 puts an error at exponent e, row rows-1-e.
        var exponents: [Int] = []
        if l == 1 {
            let e = GF16.log[Int(c[1])]
            if e < rows { exponents = [e] }
        } else {
            for e in 0..<rows {
                var sum: UInt16 = c[0]
                for i in 1...l { sum ^= GF16.mulExp(c[i], -e * i) }
                if sum == 0 {
                    exponents.append(e)
                    if exponents.count == l { break }
                }
            }
        }
        guard exponents.count == l else { return nil }

        // Ω = S·Λ mod x^n; the value at X = α^e is X·Ω(1/X) / Λ'(1/X).
        var omega = [UInt16](repeating: 0, count: n)
        for (i, ci) in c.enumerated() where ci != 0 {
            for j in 0..<(n - i) { omega[i + j] ^= GF16.mul(ci, s[j]) }
        }
        var errors: [(row: Int, value: UInt16)] = []
        for e in exponents {
            var top: UInt16 = 0
            for (j, o) in omega.enumerated() where o != 0 { top ^= GF16.mulExp(o, -e * j) }
            var bottom: UInt16 = 0
            for i in Swift.stride(from: 1, through: l, by: 2) { bottom ^= GF16.mulExp(c[i], -e * (i - 1)) }
            guard bottom != 0 else { return nil }
            let value = GF16.mulExp(GF16.div(top, bottom), e)
            guard value != 0 else { return nil }
            errors.append((rows - 1 - e, value))
        }
        return errors
    }
}
