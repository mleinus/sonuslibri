import Foundation

// The plugin API: what a plugin is, its settings, and the registry that holds them.
// The kinds (what a plugin can do) are in PluginKinds.swift; docs/plugins/ explains it all.

/// A plugin: one feature the app can use or leave out. Conform to this and to one or more kinds
/// (`DiscInfoProvider`, `BookInfoProvider`, `OutputTarget`, …), then add the plugin to the
/// app's list (`BuiltInPlugins.all`).
///
/// Plugins are values that can be used from any thread (`Sendable`); their work is `async` and
/// runs off the main thread. They never touch windows: the app shows their settings and results.
package protocol AudiobookPlugin: Sendable {
    /// Stable identifier, used to store the plugin's settings and whether it is on. Built-ins
    /// use short names ("disc-databases"); others a reverse domain name ("com.example.feeds").
    var id: String { get }
    /// Shown in Settings ("Disc Databases").
    var name: String { get }
    /// One line on what it does, shown under its name.
    var summary: String { get }
    /// Its version, as major.minor.patch ("1.2.0"): raise it with each release, so whoever
    /// has the plugin can tell which one it is.
    var version: String { get }
    /// A longer description: what it does, what it needs, anything to know before using it.
    /// (Not `description`: in Swift that is what a value prints as.) Defaults to the summary.
    var about: String { get }
    /// Who made it: a person, a group, or "SonusLibri" for the app's own.
    var author: String { get }
    /// Where its source is kept (a GitHub repository, a web page), when it is shared.
    var sourceURL: URL? { get }
    /// The Settings tab its settings appear in, under its name.
    var section: SettingsSection { get }
    /// What the person can set. The plugin reads the values with `stored`.
    var settings: [PluginSetting] { get }
    /// Whether it is on before the person has turned it on or off.
    var onByDefault: Bool { get }
}

extension AudiobookPlugin {
    package var about: String { summary }
    package var sourceURL: URL? { nil }
    /// Whether `version` is major.minor.patch, as the plugin list expects.
    package var hasValidVersion: Bool {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 3 && parts.allSatisfy { !$0.isEmpty && $0.allSatisfy(\.isNumber) }
    }
    /// Made with the app rather than added to it.
    package var isAppsOwn: Bool { author == PluginAuthor.app }
    package var settings: [PluginSetting] { [] }
    package var onByDefault: Bool { true }
    /// The plugin's setting values, as the person set them (or their defaults).
    package var stored: PluginSettings { PluginSettings(pluginID: id, declared: settings) }
}

package enum PluginAuthor {
    /// The author of the plugins made with the app.
    package static let app = "SonusLibri"
}

/// The Settings tabs plugin settings can go in.
package enum SettingsSection: String, CaseIterable, Sendable {
    case general = "General"
    case output = "Output"
    /// Servers and other services finished audiobooks are sent to (a home server), each
    /// switched on here as needed.
    case services = "Services"
    case bookInfo = "Metadata"
    case cds = "CDs"
}

/// One thing the person can set for a plugin. The front end draws the control; a `.custom`
/// setting is drawn by a view the front end registers for it (for lists and the like).
package struct PluginSetting: Sendable, Identifiable {
    package enum Kind: Sendable {
        case toggle(default: Bool)
        /// One of several values; each option is (stored value, label).
        case choice(options: [(value: String, label: String)], default: String)
        case number(range: ClosedRange<Double>, step: Double, default: Double, unit: String)
        case text(default: String, prompt: String)
        /// Drawn by a view the front end supplies; the value is the plugin's own (often JSON).
        case custom
    }

    package var key: String
    package var title: String
    package var help: String
    package var kind: Kind
    /// A key the value was stored under before this was a plugin setting, so nothing set before
    /// is lost. The value stays under that key.
    package var storageKey: String?

    package var id: String { key }

    package init(key: String, title: String, help: String = "", kind: Kind, storageKey: String? = nil) {
        self.key = key
        self.title = title
        self.help = help
        self.kind = kind
        self.storageKey = storageKey
    }
}

/// A plugin's setting values, read and written in the settings store (`Platform.settings`) as
/// `plugin.<plugin id>.<key>`, or the setting's `storageKey`.
package struct PluginSettings: Sendable {
    package let pluginID: String
    package let declared: [PluginSetting]

    package init(pluginID: String, declared: [PluginSetting]) {
        self.pluginID = pluginID
        self.declared = declared
    }

    package func storageKey(_ key: String) -> String {
        declared.first { $0.key == key }?.storageKey ?? "plugin.\(pluginID).\(key)"
    }

    private var defaults: any SettingsStore { Platform.settings }
    private func setting(_ key: String) -> PluginSetting.Kind? { declared.first { $0.key == key }?.kind }

    package func bool(_ key: String) -> Bool {
        if let value = defaults.object(forKey: storageKey(key)) as? Bool { return value }
        if case .toggle(let d)? = setting(key) { return d }
        return false
    }

    package func string(_ key: String) -> String {
        if let value = defaults.string(forKey: storageKey(key)) { return value }
        switch setting(key) {
        case .choice(_, let d)?: return d
        case .text(let d, _)?: return d
        default: return ""
        }
    }

    package func number(_ key: String) -> Double {
        if let value = defaults.number(forKey: storageKey(key)) { return value }
        if case .number(_, _, let d, _)? = setting(key) { return d }
        return 0
    }

    package func data(_ key: String) -> Data? { defaults.data(forKey: storageKey(key)) }

    /// A Codable value stored as JSON (for `.custom` settings).
    package func decoded<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        data(key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    package func set(_ value: Bool, _ key: String) { defaults.set(value, forKey: storageKey(key)) }
    package func set(_ value: String, _ key: String) { defaults.set(value, forKey: storageKey(key)) }
    package func set(_ value: Double, _ key: String) { defaults.set(value, forKey: storageKey(key)) }
    package func set<T: Encodable>(encoded value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: storageKey(key))
    }
}

/// The plugins the app was built with, and which of them are on. Features ask it for the
/// plugins of the kind they use: `registry.enabled((any DiscInfoProvider).self)`.
package final class PluginRegistry: Sendable {
    package let all: [any AudiobookPlugin]
    private static let offKey = "plugins.off", onKey = "plugins.on"

    package init(_ plugins: [any AudiobookPlugin]) {
        var seen = Set<String>()
        all = plugins.filter { seen.insert($0.id).inserted }
    }

    package func isOn(_ plugin: any AudiobookPlugin) -> Bool {
        let d = Platform.settings
        if (d.stringArray(forKey: Self.offKey) ?? []).contains(plugin.id) { return false }
        if (d.stringArray(forKey: Self.onKey) ?? []).contains(plugin.id) { return true }
        return plugin.onByDefault
    }

    package func setOn(_ plugin: any AudiobookPlugin, _ on: Bool) {
        let d = Platform.settings
        var off = Set(d.stringArray(forKey: Self.offKey) ?? []), onList = Set(d.stringArray(forKey: Self.onKey) ?? [])
        if on { off.remove(plugin.id); onList.insert(plugin.id) } else { off.insert(plugin.id); onList.remove(plugin.id) }
        d.set(off.sorted(), forKey: Self.offKey)
        d.set(onList.sorted(), forKey: Self.onKey)
    }

    /// The plugins of one kind that are on, in the registry's order.
    package func enabled<Kind>(_ kind: Kind.Type) -> [Kind] {
        all.filter(isOn).compactMap { $0 as? Kind }
    }

    /// Every plugin of one kind, on or off.
    package func plugins<Kind>(_ kind: Kind.Type) -> [Kind] {
        all.compactMap { $0 as? Kind }
    }

    package func plugin(id: String) -> (any AudiobookPlugin)? { all.first { $0.id == id } }
}
