import Foundation
import Hummingbird
import AudiobookCore

/// A folder the person named for adding audio from (`--source`; `/input` in Docker).
struct Source {
    var index: Int
    var url: URL
    var writable: Bool

    var name: String { url.lastPathComponent }
}

/// Where a page may point: every path it sends is relative to a named source and has to stay
/// inside it. `..`, a path from the root, and a link that leads out are refused (403), so a
/// page can never read or write the rest of the disk.
struct Places {
    let options: ServerOptions

    var sources: [Source] {
        options.sources.enumerated().map { index, url in
            Source(index: index, url: url,
                   writable: !options.readOnlySources.contains(url.path) && FileManager.default.isWritableFile(atPath: url.path))
        }
    }

    func source(_ index: Int) throws -> Source {
        let all = sources
        guard all.indices.contains(index) else { throw HTTPError(.notFound, message: "There is no such source folder.") }
        return all[index]
    }

    static let outside = "That is outside the source folder."

    /// The file or folder at `path` in the source. Throws 403 for a path that leaves it and 404
    /// for one that isn't there.
    func resolve(_ path: String, in source: Source) throws -> URL {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard !path.hasPrefix("/"), !parts.contains(".."), !parts.contains("."), !path.contains("\0") else {
            throw HTTPError(.forbidden, message: Self.outside)
        }
        let url = parts.reduce(source.url) { $0.appendingPathComponent($1) }
        guard Self.isInside(url, source.url) else { throw HTTPError(.forbidden, message: Self.outside) }
        guard FileManager.default.fileExists(atPath: url.path) else { throw HTTPError(.notFound, message: "“\(path)” isn't in the source folder.") }
        return url
    }

    /// Whether the place `url` really is (its links followed) lies in `folder`.
    static func isInside(_ url: URL, _ folder: URL) -> Bool {
        let real = url.resolvingSymlinksInPath().standardizedFileURL.path
        let root = folder.resolvingSymlinksInPath().standardizedFileURL.path
        return real == root || real.hasPrefix(root.hasSuffix("/") ? root : root + "/")
    }

    /// Every source a file on disk lies in: sources may lie inside one another, and a file is
    /// only to be written when none of them is read-only.
    func sources(holding path: String) -> [Source] {
        sources.filter { Self.isInside(URL(fileURLWithPath: path), $0.url) }
    }

    /// Refuses (403) what was picked for adding when any audio it would bring in lies outside
    /// the source: behind a link in a picked folder, or named by a playlist. `found` is the
    /// engine's own reading of what was picked, so this sees exactly what adding would.
    func checkStaysInside(_ found: [URL], of source: Source) throws {
        if let stray = found.first(where: { !Self.isInside($0, source.url) }) {
            throw HTTPError(.forbidden, message: "“\(stray.lastPathComponent)” is outside the source folder, so nothing was added.")
        }
    }
}
