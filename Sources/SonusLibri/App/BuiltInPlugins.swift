import Foundation
import Observation
import AudiobookCore
import PlatformMac
import CDPlugins
import CataloguePlugins
import FinnishPlugins
import ServerPlugins
import MacPlugins

/// The plugins this app is built with (docs/plugins/README.md). A new plugin is added here.
/// The example plugins of docs/plugins/ aren't: they show how to write one, and are built and
/// tested with the package, not shipped in the app.
/// Within a kind the order counts: disc information is asked in this order, and catalogues
/// are listed and searched in it.
enum BuiltInPlugins {
    nonisolated static let all: [any AudiobookPlugin] = [
        // CDs
        MacDiscReader(),
        CarefulDiscReader(),
        DiscDatabasesPlugin(),
        TrackLengthCheck(),
        AccurateRipCheck(),
        CTDBCheck(),
        // Book information
        AudioSiloPlugin(),
        AudiblePlugin(),
        AppleBooksPlugin(),
        OpenLibraryPlugin(),
        FinnaPlugin(),
        SuomalainenPlugin(),
        // Audio in and out
        // Off for now (owner, December 2026): Add Music comes back with this one line when
        // music is wanted again.
        // MusicSelectionSource(),
        BooksAppTarget(),
        // Off for now (owner, December 2026): only audiobooks are made, so Send to Music comes
        // back with music.
        // MusicAppTarget(),
        // Listening: Apple's speech recognition (no settings, so it isn't listed in Settings)
        MacSpeech(),
        // Services
        HomeServerTarget(.audiobookshelf),
        // Off for now (owner, December 2026): sending to Plex and Jellyfin isn't tested yet.
        // A saved Plex or Jellyfin service is then neither offered nor sent to; its settings
        // are kept for when these lines come back.
        // HomeServerTarget(.plex),
        // HomeServerTarget(.jellyfin),
    ]

    nonisolated static let registry: PluginRegistry = {
        // The single Copy to Home Server of earlier versions is now a service for each server.
        HomeServerTarget.moveEarlierSettings()
        return PluginRegistry(all)
    }()
}
