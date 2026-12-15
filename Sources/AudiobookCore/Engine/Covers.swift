import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking // URLSession on Linux and Windows
#endif

/// Finding a book's covers with the cover plugins, and choosing among them.
package enum CoverSearch {
    /// Every cover plugin asked at once; covers in the plugins' order, each picture once. A
    /// plugin that fails is left out.
    package static func find(_ query: CoverQuery, with providers: [any CoverProvider]) async -> [CoverCandidate] {
        let answers = await withTaskGroup(of: (Int, [CoverCandidate]).self) { group in
            for (i, provider) in providers.enumerated() {
                group.addTask { (i, (try? await provider.covers(for: query)) ?? []) }
            }
            var all: [Int: [CoverCandidate]] = [:]
            for await (i, found) in group { all[i] = found }
            return all
        }
        var seen = Set<URL>()
        return providers.indices.flatMap { answers[$0] ?? [] }.filter { seen.insert($0.imageURL).inserted }
    }

    /// The covers of a catalogue's search results that are the book asked for.
    package static func covers(in results: [BookResult], for query: CoverQuery, source: String,
                               note: (BookResult) -> String = { _ in "" }) -> [CoverCandidate] {
        results.filter(query.fits).compactMap { r in
            r.coverURL.map { CoverCandidate(imageURL: $0, thumbnailURL: r.thumbnailURL, size: r.coverSize, source: source, note: note(r)) }
        }
    }

    /// "Title Author", the words a catalogue is searched with for covers.
    package static func words(_ query: CoverQuery) -> String { "\(query.title) \(query.author)" }

    /// A cover with its picture fetched and measured.
    package struct Fetched: Sendable {
        package var candidate: CoverCandidate
        package var data: Data
        package var size: PixelSize?

        package init(candidate: CoverCandidate, data: Data, size: PixelSize?) {
            self.candidate = candidate
            self.data = data
            self.size = size
        }
    }

    /// Fetches covers (all at once) and measures them; ones that can't be fetched are left out.
    package static func fetch(_ candidates: [CoverCandidate]) async -> [Fetched] {
        await withTaskGroup(of: (Int, Fetched?).self) { group in
            for (i, c) in candidates.enumerated() {
                group.addTask {
                    guard let data = try? await Web.picture(from: c.imageURL), !data.isEmpty else { return (i, nil) }
                    return (i, Fetched(candidate: c, data: data, size: ImageSize.of(data) ?? c.size))
                }
            }
            var all: [Int: Fetched] = [:]
            for await (i, f) in group { if let f { all[i] = f } }
            return candidates.indices.compactMap { all[$0] }
        }
    }

    /// The best cover for an audiobook: at least 500 pixels on its short side, then nearest to
    /// square (audiobook covers are), then the largest.
    package static func best(_ covers: [Fetched]) -> Fetched? { ranked(covers).first }

    /// Covers best first (as `best` judges), otherwise in the order found.
    package static func ranked(_ covers: [Fetched]) -> [Fetched] {
        func score(_ f: Fetched) -> (Int, Double, Int) {
            guard let s = f.size, s.width > 0, s.height > 0 else { return (0, 0, 0) }
            let short = min(s.width, s.height), ratio = Double(short) / Double(max(s.width, s.height))
            return (short >= 500 ? 1 : 0, ratio >= 0.85 ? 1 : ratio, short)
        }
        return covers.enumerated().sorted { a, b in
            let (sa, sb) = (score(a.element), score(b.element))
            return sa != sb ? sa > sb : a.offset < b.offset
        }.map(\.element)
    }
}

/// A picture's size from its first bytes (PNG, JPEG, GIF), without decoding it.
package enum ImageSize {
    package static func of(_ data: Data) -> PixelSize? {
        let b = [UInt8](data.prefix(1 << 16))
        func be16(_ i: Int) -> Int { b.bigEndian(at: i, count: 2) }
        func be32(_ i: Int) -> Int { b.bigEndian(at: i, count: 4) }
        if b.count >= 24, b.starts(with: [0x89, 0x50, 0x4E, 0x47]) {
            return PixelSize(width: be32(16), height: be32(20))
        }
        if b.count >= 10, b.starts(with: Array("GIF8".utf8)) {
            return PixelSize(width: b.littleEndian(at: 6, count: 2), height: b.littleEndian(at: 8, count: 2))
        }
        if b.count >= 4, b[0] == 0xFF, b[1] == 0xD8 {
            // Markers until a start-of-frame (C0–CF, not C4 C8 CC): height, then width.
            var i = 2
            while i + 9 < b.count {
                guard b[i] == 0xFF else { i += 1; continue }
                let marker = b[i + 1]
                if marker == 0xD8 || marker == 0x01 || (0xD0...0xD7).contains(marker) { i += 2; continue }
                let length = be16(i + 2)
                if (0xC0...0xCF).contains(marker), ![0xC4, 0xC8, 0xCC].contains(marker) {
                    return PixelSize(width: be16(i + 7), height: be16(i + 5))
                }
                i += 2 + length
            }
        }
        return nil
    }
}
