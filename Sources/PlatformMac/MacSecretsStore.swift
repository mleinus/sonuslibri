import Foundation
import Security
import Synchronization
import AudiobookCore

/// The Mac's keychain as the program's secrets store: generic passwords, one per service,
/// under the account the app has always used, so keys saved by earlier versions are found.
package struct MacSecretsStore: SecretsStore {
    private static let account = "api-token"

    package init() {}

    private func query(_ service: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: Self.account]
    }

    package func hasSecret(for service: String) -> Bool {
        SecItemCopyMatching(query(service) as CFDictionary, nil) == errSecSuccess
    }

    package func secret(for service: String) -> String? {
        var q = query(service)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static let quiet = Mutex(())

    /// macOS asks about a secret saved by another build of the app (each update is one). Here
    /// the question is turned off for the moment of reading, so such a secret isn't had.
    package func secretWithoutAsking(for service: String) -> String? {
        Self.quiet.withLock { _ in
            guard Self.allowQuestions(false) else { return nil }
            defer { _ = Self.allowQuestions(true) }
            return secret(for: service)
        }
    }

    /// The one switch for this that the login keychain heeds (`kSecUseAuthenticationUI` is for
    /// the other keychain only). Looked up by name, as it is marked deprecated with no successor.
    private static func allowQuestions(_ allowed: Bool) -> Bool {
        typealias Switch = @convention(c) (DarwinBoolean) -> OSStatus
        guard let found = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SecKeychainSetUserInteractionAllowed") else { return false }
        return unsafeBitCast(found, to: Switch.self)(DarwinBoolean(allowed)) == errSecSuccess
    }

    @discardableResult
    package func setSecret(_ value: String?, for service: String) -> Bool {
        SecItemDelete(query(service) as CFDictionary)
        guard let value else { return true }
        var q = query(service)
        q[kSecValueData as String] = Data(value.utf8)
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}
