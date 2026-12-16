import Foundation
import Synchronization

/// Where keys and passwords are kept (a server's API key): the Mac's keychain
/// (`MacSecretsStore` in PlatformMac), or a file only the program's user can read on systems
/// without one. Installed once at start, like the audio engine.
package protocol SecretsStore: Sendable {
    /// Whether a secret is kept, without reading it (reading can ask the person to allow it).
    func hasSecret(for service: String) -> Bool
    func secret(for service: String) -> String?
    /// The secret if it can be had without asking the person anything; nil when it can't.
    func secretWithoutAsking(for service: String) -> String?
    /// Keeps a secret; nil removes it. False when it couldn't be kept.
    @discardableResult func setSecret(_ value: String?, for service: String) -> Bool
    /// Whether the store was read and keeps no secret for `service`: false when it couldn't be
    /// read, so that what a secret locks stays locked then.
    func surelyLacks(_ service: String) -> Bool
}

extension SecretsStore {
    package func surelyLacks(_ service: String) -> Bool { !hasSecret(for: service) }
    package func secretWithoutAsking(for service: String) -> String? { secret(for: service) }
}

/// Secrets kept only while the program runs: for tests, and until a store is installed.
package final class MemorySecretsStore: SecretsStore {
    private let values = Mutex<[String: String]>([:])
    package init() {}
    package func hasSecret(for service: String) -> Bool { values.withLock { $0[service] != nil } }
    package func secret(for service: String) -> String? { values.withLock { $0[service] } }
    @discardableResult
    package func setSecret(_ value: String?, for service: String) -> Bool {
        values.withLock { $0[service] = value }
        return true
    }
}
