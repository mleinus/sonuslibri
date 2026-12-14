import Foundation

/// Putting a file away where it can still be got back.
package enum Trash {
    /// The folder files go into where the system has no Trash Foundation can reach.
    package static let folderName = ".sonuslibri-removed"

    /// Moves a file or folder to the Trash. Where the system has none Foundation can reach
    /// (Linux, Windows), it goes into a `.sonuslibri-removed` folder beside it instead (the
    /// same disk, so nothing is copied), the time added to its name when one of that name is
    /// there already: never deleted outright.
    package static func move(_ url: URL) throws {
        #if canImport(Darwin)
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        #else
        let fm = FileManager.default
        let removed = url.deletingLastPathComponent().appendingPathComponent(folderName, isDirectory: true)
        try fm.createDirectory(at: removed, withIntermediateDirectories: true)
        var target = removed.appendingPathComponent(url.lastPathComponent)
        if fm.fileExists(atPath: target.path) {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let ext = url.pathExtension
            let name = url.deletingPathExtension().lastPathComponent + " " + stamp + "-" + String(UUID().uuidString.prefix(4))
            target = removed.appendingPathComponent(ext.isEmpty ? name : name + "." + ext)
        }
        try fm.moveItem(at: url, to: target)
        #endif
    }
}

/// How much room a disk has.
package enum DiskSpace {
    /// The bytes free for new files on the disk a file or folder is on; nil when the disk
    /// doesn't say. On the Mac this is what the Finder shows (space the system can clear
    /// counts as free).
    package static func available(at url: URL) -> Int64? {
        #if canImport(Darwin)
        return (try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
        #else
        let attributes = try? FileManager.default.attributesOfFileSystem(forPath: url.path)
        return (attributes?[.systemFreeSize] as? NSNumber)?.int64Value
        #endif
    }
}
