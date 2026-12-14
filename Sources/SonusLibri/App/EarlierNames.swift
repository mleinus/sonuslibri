import Foundation

/// Moves what the app kept under its name from before it was called SonusLibri.
enum EarlierNames {
    /// The app's bundle ID before the rename; its settings live in this domain.
    static let earlierSettingsDomain = "local.audiobookmaker.app"

    /// Runs once at launch, before anything reads a setting.
    static func moveAll() {
        guard let current = Bundle.main.bundleIdentifier, current != earlierSettingsDomain else { return }
        moveSettings(from: earlierSettingsDomain, to: current)
    }

    /// Copies each earlier setting not already set under `new`, then removes the earlier
    /// domain. Returns how many settings were copied.
    @discardableResult
    static func moveSettings(from old: String, to new: String) -> Int {
        let defaults = UserDefaults.standard
        guard let earlier = defaults.persistentDomain(forName: old), !earlier.isEmpty else { return 0 }
        var current = defaults.persistentDomain(forName: new) ?? [:]
        let missing = earlier.filter { current[$0.key] == nil }
        current.merge(missing) { kept, _ in kept }
        defaults.setPersistentDomain(current, forName: new)
        defaults.removePersistentDomain(forName: old)
        return missing.count
    }
}
