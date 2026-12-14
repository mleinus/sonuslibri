import Foundation
import Observation
import Synchronization
import AudiobookCore
import ServerPlugins

/// The plugins the program was built with, for the engine: each program (the Mac app, the
/// Linux server) has its own list and hands its registry over once when it starts, before
/// anything else of the engine is used.
nonisolated package enum EnginePlugins {
    private static let installed = Mutex<PluginRegistry?>(nil)
    private static let ownReader = Mutex<(any DiscReader)?>(nil)

    /// `discReader` is the platform's own way of reading discs, used when no disc reader
    /// plugin is chosen or on.
    package static func install(_ registry: PluginRegistry, discReader: (any DiscReader)? = nil) {
        installed.withLock { $0 = registry }
        ownReader.withLock { $0 = discReader }
    }

    static var platformDiscReader: (any DiscReader)? { ownReader.withLock { $0 } }

    package static var registry: PluginRegistry {
        guard let registry = installed.withLock({ $0 }) else {
            fatalError("No plugins: the program must call EnginePlugins.install(_:) when it starts")
        }
        return registry
    }
}

/// The plugins as the app's features use them, and a change counter the Settings window and
/// menus watch, so switching a plugin on or off shows at once.
@Observable
package final class Plugins {
    package static let shared = Plugins()
    package private(set) var revision = 0
    private init() {}

    package nonisolated static var registry: PluginRegistry { EnginePlugins.registry }

    package func isOn(_ plugin: any AudiobookPlugin) -> Bool {
        _ = revision
        return Self.registry.isOn(plugin)
    }

    package func setOn(_ plugin: any AudiobookPlugin, _ on: Bool) {
        Self.registry.setOn(plugin, on)
        // A disc reader switched on is the one used from now on (Settings → CDs can change it).
        if on, plugin is any DiscReader { AppSettings.shared.discReader = plugin.id }
        // A catalogue switched on is searched by Find Book Info straight away.
        if on, let catalogue = plugin as? any BookInfoProvider {
            AppSettings.shared.setSearches(catalogue, true)
        }
        revision += 1
    }

    /// Tells watchers a plugin's settings changed.
    package func changed() { revision += 1 }

    // MARK: Services

    private nonisolated static let addedKey = "services.added"

    /// The services made audiobooks can be sent to (home servers), in the registry's order.
    /// Other plugins in Settings → Services (a speech program, on the server) aren't added or
    /// removed: they are always listed.
    package nonisolated static var services: [any AudiobookPlugin] {
        registry.all.filter { $0.section == .services && $0 is any OutputTarget }
    }

    /// The services added in Settings → Services, in the registry's order. Until one is added
    /// or removed there, those switched on or set up count as added.
    package var addedServices: [any AudiobookPlugin] {
        _ = revision
        return Self.addedServices
    }

    package nonisolated static var addedServices: [any AudiobookPlugin] {
        let ids = Platform.settings.stringArray(forKey: addedKey)
            ?? services.filter { registry.isOn($0) || ($0 as? HomeServerTarget)?.isReady == true }.map(\.id)
        return services.filter { ids.contains($0.id) }
    }

    /// Adds a service and switches it on: each new audiobook goes there once it is set up.
    package func addService(_ service: any AudiobookPlugin) {
        store(Self.addedServices.map(\.id) + [service.id])
        setOn(service, true)
    }

    /// Takes a service out of Settings and stops sending there. Its settings (an address, a
    /// token in the Keychain) are kept for when it is added again.
    package func removeService(_ service: any AudiobookPlugin) {
        store(Self.addedServices.map(\.id).filter { $0 != service.id })
        setOn(service, false)
    }

    private func store(_ ids: [String]) {
        Platform.settings.set(Self.registry.all.map(\.id).filter(ids.contains), forKey: Self.addedKey)
        revision += 1
    }

    package func enabled<Kind>(_ kind: Kind.Type) -> [Kind] {
        _ = revision
        return Self.registry.enabled(kind)
    }

    /// The disc reader chosen in Settings → CDs, else the first that is on, else the platform's.
    package nonisolated static var discReader: any DiscReader {
        let readers = registry.enabled((any DiscReader).self)
        let chosen = Platform.settings.string(forKey: "discReader")
        guard let reader = readers.first(where: { $0.id == chosen }) ?? readers.first ?? EnginePlugins.platformDiscReader else {
            fatalError("No disc reader: the program must hand one to EnginePlugins.install(_:discReader:) when it starts")
        }
        return reader
    }

    /// The catalogues that are on, in order.
    package nonisolated static var catalogues: [any BookInfoProvider] { registry.enabled((any BookInfoProvider).self) }

    /// The catalogue a result came from, to fill in its details.
    package nonisolated static func catalogue(named name: String) -> (any BookInfoProvider)? {
        registry.plugins((any BookInfoProvider).self).first { $0.catalogue.rawValue == name }
    }
}
