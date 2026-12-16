import Foundation
import AudiobookCore
import AudiobookEngine
import PlatformTools
import CDPlugins
import CataloguePlugins
import FinnishPlugins
import ServerPlugins

/// Everything the engine asks of the system, on a computer without Apple's frameworks:
/// settings and keys in files, FFmpeg for sound and pictures, the drive's own commands for
/// CDs, and the speech plugins. Installed once, before anything of the engine is used.
enum LinuxPlatform {
    /// The plugins this program is built with. Within a kind the order counts, as in the Mac app.
    nonisolated static let discs = LinuxDiscReader()
    nonisolated static let speech: [any LocalSpeech] = SpeechPlugins.all
    nonisolated static let plugins: [any AudiobookPlugin] = [
        // CDs
        discs,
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
        // Services
        HomeServerTarget(.audiobookshelf),
        // Off for now (owner, December 2026), as in the Mac app's BuiltInPlugins: sending to
        // Plex and Jellyfin isn't tested yet.
        // HomeServerTarget(.plex),
        // HomeServerTarget(.jellyfin),
    ] + speech

    nonisolated static let registry = PluginRegistry(plugins)

    /// `dataFolder` holds what the program keeps for itself: `settings.json` and `secrets.json`
    /// (the latter readable by the program's user only). `/config` in Docker.
    ///
    /// `settingsCopy`: a command that sets things for its one job (where this book goes) works
    /// on a copy of the settings, so what the person and the server keep is left as it is.
    static func install(dataFolder: URL, settingsCopy: URL? = nil) {
        try? FileManager.default.createDirectory(at: dataFolder, withIntermediateDirectories: true)
        let kept = dataFolder.appendingPathComponent("settings.json")
        if let settingsCopy {
            try? FileManager.default.removeItem(at: settingsCopy)
            try? FileManager.default.copyItem(at: kept, to: settingsCopy)
        }
        Platform.install(settings: JSONSettingsStore(file: settingsCopy ?? kept))
        Platform.install(secrets: FileSecretsStore(file: dataFolder.appendingPathComponent("secrets.json")))
        Platform.install(audio: FFmpegAudioEngine(discs: discs))
        Platform.install(pictures: FFmpegPictures(), sound: FFmpegSound())
        Platform.install(textLanguage: PlainTextLanguage())
        EnginePlugins.install(registry, discReader: discs)
        // Whatever listens uses the first speech plugin that is on and has what it needs.
        ChapterListener.install(recogniser: listensHere)
    }

    /// The speech plugin that listens on this computer, when one is on and ready.
    nonisolated static let listensHere: @Sendable () -> (any SpeechRecogniser)? = { SpeechPlugins.ready(among: speech, isOn: registry.isOn) }
}
