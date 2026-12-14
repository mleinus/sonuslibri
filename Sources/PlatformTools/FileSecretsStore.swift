import Foundation
import Synchronization
import AudiobookCore

/// Secrets in one JSON file readable and writable by its owner only (mode 600), written
/// whole in one step.
package final class FileSecretsStore: SecretsStore {
    private let file: URL
    private let lock = Mutex(())

    package init(file: URL) { self.file = file }

    private var earlier: URL { file.appendingPathExtension("earlier") }

    private func read() -> [String: String] {
        guard let data = (try? Data(contentsOf: file)) ?? (try? Data(contentsOf: earlier)) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    package func hasSecret(for service: String) -> Bool { secret(for: service) != nil }
    /// Only a file read and understood says a secret isn't kept: one missing, unreadable or
    /// damaged says nothing either way.
    package func surelyLacks(_ service: String) -> Bool {
        lock.withLock { _ in
            let fm = FileManager.default
            guard let url = [file, earlier].first(where: { fm.fileExists(atPath: $0.path) }),
                  let data = try? Data(contentsOf: url),
                  let all = try? JSONDecoder().decode([String: String].self, from: data) else { return false }
            return all[service] == nil
        }
    }

    package func secret(for service: String) -> String? { lock.withLock { _ in read()[service] } }

    @discardableResult
    package func setSecret(_ value: String?, for service: String) -> Bool {
        lock.withLock { _ in
            var all = read()
            all[service] = value
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let fm = FileManager.default
            do {
                try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                // Written beside the file, closed to others from the start, then swapped in: the
                // secrets are never in a file others can read, and never half-written.
                let fresh = file.deletingLastPathComponent().appendingPathComponent(".\(file.lastPathComponent).\(UUID().uuidString)")
                guard fm.createFile(atPath: fresh.path, contents: try encoder.encode(all), attributes: [.posixPermissions: 0o600]) else { return false }
                // The file before this change is kept aside until the new one is in place, and
                // read if the program stopped between the two moves.
                try? fm.removeItem(at: earlier)
                if fm.fileExists(atPath: file.path) { try fm.moveItem(at: file, to: earlier) }
                try fm.moveItem(at: fresh, to: file)
                try? fm.removeItem(at: earlier)
                return true
            } catch {
                return false
            }
        }
    }
}
