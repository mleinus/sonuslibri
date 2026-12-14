import Foundation
import Synchronization

/// Where the program's settings are kept: the engine, Core and the plugins read and write
/// them here and never name a system's own store. The Mac keeps them in `UserDefaults`
/// (`UserDefaultsStore`, the default, so the Mac app's settings stay where they always
/// were); a program on Linux or Windows installs a `JSONSettingsStore` (PlatformTools) in its config folder.
///
/// Values are text, switches, whole and decimal numbers, bytes, lists of text and
/// text-to-text tables.
package protocol SettingsStore: Sendable {
    func object(forKey key: String) -> Any?
    /// Stores a value; nil removes it.
    func set(_ value: Any?, forKey key: String)
    func string(forKey key: String) -> String?
    /// False when unset.
    func bool(forKey key: String) -> Bool
    /// 0 when unset.
    func integer(forKey key: String) -> Int
    /// 0 when unset.
    func double(forKey key: String) -> Double
    func data(forKey key: String) -> Data?
    func stringArray(forKey key: String) -> [String]?
}

extension SettingsStore {
    package func string(forKey key: String) -> String? { object(forKey: key) as? String }
    package func bool(forKey key: String) -> Bool { object(forKey: key) as? Bool ?? false }
    package func integer(forKey key: String) -> Int {
        let value = object(forKey: key)
        return value as? Int ?? (value as? Double).map { Int($0) } ?? 0
    }
    package func double(forKey key: String) -> Double { number(forKey: key) ?? 0 }
    package func data(forKey key: String) -> Data? { object(forKey: key) as? Data }
    package func stringArray(forKey key: String) -> [String]? { object(forKey: key) as? [String] }

    /// A number as it was stored, whole or decimal; nil when unset or not a number.
    package func number(forKey key: String) -> Double? {
        let value = object(forKey: key)
        return value as? Double ?? (value as? Int).map(Double.init)
    }
}

/// The system's preferences (`UserDefaults`): the Mac's store, and the one in use until a
/// program installs another.
package struct UserDefaultsStore: SettingsStore, @unchecked Sendable {
    private let defaults: UserDefaults
    package init(_ defaults: UserDefaults = .standard) { self.defaults = defaults }

    package func object(forKey key: String) -> Any? { defaults.object(forKey: key) }
    package func set(_ value: Any?, forKey key: String) {
        if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
    }
    package func string(forKey key: String) -> String? { defaults.string(forKey: key) }
    package func bool(forKey key: String) -> Bool { defaults.bool(forKey: key) }
    package func integer(forKey key: String) -> Int { defaults.integer(forKey: key) }
    package func double(forKey key: String) -> Double { defaults.double(forKey: key) }
    package func data(forKey key: String) -> Data? { defaults.data(forKey: key) }
    package func stringArray(forKey key: String) -> [String]? { defaults.stringArray(forKey: key) }
}

/// Settings kept only while the program runs: for tests.
package final class MemorySettingsStore: SettingsStore, @unchecked Sendable {
    private let values: Mutex<[String: any Sendable]>

    package init(_ values: [String: any Sendable] = [:]) {
        self.values = Mutex(values)
    }

    package func object(forKey key: String) -> Any? {
        let value: (any Sendable)? = values.withLock { $0[key] }
        return value
    }

    package func set(_ value: Any?, forKey key: String) {
        // Settings hold only values that are safe to share: text, numbers, switches, bytes, lists and tables of text.
        let kept: (any Sendable)? = switch value {
        case let v as String: v
        case let v as Bool: v
        case let v as Int: v
        case let v as Double: v
        case let v as Data: v
        case let v as [String]: v
        case let v as [String: String]: v
        default: nil
        }
        values.withLock { $0[key] = kept }
    }
}
