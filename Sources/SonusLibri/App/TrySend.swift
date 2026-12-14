import Foundation
import AudiobookCore
import ServerPlugins

/// `--try-send <audiobookshelf|plex|jellyfin> <address> <key> [--folder <library folder>] [files…]`:
/// checks the connection as Settings → Services does and prints what the server answered;
/// with files, sends them as one book (Audiobookshelf uploads them to its first book library;
/// Plex and Jellyfin get them copied into `--folder`) and asks it to scan. Leaves Settings as
/// they are, so a server can be tried before it is set up.
@MainActor
enum TrySend {
    static func run(_ args: [String]) -> Int32 {
        guard let i = args.firstIndex(of: "--try-send"), i + 3 < args.count, let server = HomeServer(rawValue: args[i + 1]) else {
            print("usage: --try-send audiobookshelf|plex|jellyfin <address> <key> [--folder <library folder>] [files…]")
            return 2
        }
        let address = args[i + 2], token = args[i + 3]
        var rest = Array(args[(i + 4)...])
        var folder = ""
        if let f = rest.firstIndex(of: "--folder"), f + 1 < rest.count {
            folder = rest[f + 1]
            rest.removeSubrange(f...(f + 1))
        }
        let files = rest.map { URL(fileURLWithPath: $0) }
        return waitForWork {
            do {
                let found = try await HomeServerAPI.check(server, address: address, token: token)
                print("check: \(found.summary)\(found.ok ? "" : " (a problem)")")
                for f in found.folders { print("  library \(f.libraryID) folder \(f.folderID): \(f.label)") }
                guard !files.isEmpty else { return 0 }
                var metadata = Metadata()
                if let tags = try? await AudioProbe.probe(files[0]).tags { metadata.fillEmpty(from: tags) }
                if metadata.title.isEmpty { metadata.title = files[0].deletingPathExtension().lastPathComponent }
                let layout = HomeServerTarget.subfolder(for: metadata, server: server).components(separatedBy: "/")
                print("sending as \(layout.joined(separator: "/"))")
                if server == .audiobookshelf {
                    guard let target = found.folders.first else { print("no book library to upload to"); return 1 }
                    try await HomeServerAPI.upload(files, cover: nil, metadata: HomeServerTarget.metadataJSON(metadata), layout: layout,
                                                   to: target, address: address, token: token) { _ in }
                    try await HomeServerAPI.scanShelf(address: address, token: token, library: target.libraryID)
                } else {
                    guard !folder.isEmpty else { print("--folder is needed for \(server.name)"); return 2 }
                    let destination = layout.reduce(URL(fileURLWithPath: folder, isDirectory: true)) { $0.appendingPathComponent($1, isDirectory: true) }
                    try HomeServerTarget.copy(files, cover: nil, metadata: nil, into: destination)
                    try await HomeServerAPI.scan(server, address: address, token: token, folder: folder)
                }
                print("sent and asked to scan")
                return 0
            } catch {
                print("failed: \(error.localizedDescription)")
                return 1
            }
        }
    }
}
