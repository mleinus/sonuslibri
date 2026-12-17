import Foundation
import Observation
import AudiobookCore
import CDPlugins

package enum FileNameStyle: String, CaseIterable, Identifiable {
    case fileName, titleInFile
    package var id: String { rawValue }
    package var title: String { self == .fileName ? "Their File Names" : "Their Title Tags" }
}

package enum OutputLocation: String, CaseIterable, Identifiable {
    case ask, path, musicMedia
    package var id: String { rawValue }
    package var title: String {
        switch self {
        case .ask: return "Ask Each Time"
        case .path: return "A Folder…"
        case .musicMedia: return "Music's Own Folder"
        }
    }
}

/// What CDs are ripped as (the Import CD window's Audiobook / Music switch). Each keeps its own
/// quality and lossless choice; an audiobook disc is also looked for in the CD set catalogues,
/// numbered in its set and tagged as an audiobook, and a new music album is made into one M4A
/// per track.
package enum RipMode: String, CaseIterable, Identifiable {
    case audiobook, music
    package var id: String { rawValue }
    package var title: String { self == .audiobook ? "Audiobook" : "Music" }
}

/// What happens to the files an audiobook was made from once it is made: the book's audio in
/// the library (ripped CD tracks, copies of added files) and the files it was added from.
package enum SourceCleanup: String, CaseIterable, Identifiable {
    case ask, keep, removeFromLibrary, removeAndTrashOriginals
    package var id: String { rawValue }
    package var title: String {
        switch self {
        case .ask: return "Ask Each Time"
        case .keep: return "Keep Them"
        case .removeFromLibrary: return "Clear the Working Audio"
        case .removeAndTrashOriginals: return "Clear It and Trash the Added Files Too"
        }
    }
}

/// What happens to a book once its new audiobook has reached the servers it is sent to.
package enum AfterSending: String, CaseIterable, Identifiable {
    case keep, remove
    package var id: String { rawValue }
    package var title: String {
        switch self {
        case .keep: return "Keep the Book on This Mac"
        case .remove: return "Remove the Book and Its Files"
        }
    }
}

/// The program's preferences, shared by the engine and every front end, kept in the settings
/// store (`Platform.settings`: the Mac's preferences, a JSON file elsewhere) under the keys
/// the Mac app has always used.
@Observable
package final class AppSettings {
    package static let shared = AppSettings()
    private let defaults: any SettingsStore

    package var fileNameStyle: FileNameStyle { didSet { defaults.set(fileNameStyle.rawValue, forKey: "fileNameStyle") } }
    package var authorSlot: TagSlot { didSet { defaults.set(authorSlot.rawValue, forKey: "authorTag") } }
    package var narratorSlot: TagSlot { didSet { defaults.set(narratorSlot.rawValue, forKey: "narratorTag") } }
    package var audiobookLocation: OutputLocation { didSet { defaults.set(audiobookLocation.rawValue, forKey: "audiobookLocation") } }
    package var audiobookPath: String { didSet { defaults.set(audiobookPath, forKey: "audiobookPath") } }
    package var musicLocation: OutputLocation { didSet { defaults.set(musicLocation.rawValue, forKey: "musicLocation") } }
    package var musicPath: String { didSet { defaults.set(musicPath, forKey: "musicPath") } }
    package var chapterArtBackgroundHex: String { didSet { defaults.set(chapterArtBackgroundHex, forKey: "chapterArtBackground") } }
    package var createdSound: String { didSet { defaults.set(createdSound, forKey: "buildCompleteSound") } }
    package var addedSound: String { didSet { defaults.set(addedSound, forKey: "actionCompleteSound") } }
    /// Put each built book in folders of its own inside the output folder, named by `folderPattern`.
    package var organizeFolders: Bool { didSet { defaults.set(organizeFolders, forKey: "organizeFolders") } }
    package nonisolated static var organizeInFolders: Bool {
        Platform.settings.object(forKey: "organizeFolders") as? Bool ?? true
    }
    /// The folders a made book goes in, as tags (`NamePattern`); "" for the standard ones.
    package var folderPattern: String { didSet { defaults.set(folderPattern, forKey: "folderPattern") } }
    /// The names of a made book's files, as tags; "" for the standard ones.
    package var fileNamePattern: String { didSet { defaults.set(fileNamePattern, forKey: "fileNamePattern") } }
    /// The folder pattern in use. Before there were patterns, series folders could be switched
    /// off: whoever did keeps Author/Title until they write a pattern.
    package nonisolated static func folders(in store: any SettingsStore = Platform.settings) -> String {
        if let written = store.string(forKey: "folderPattern") {
            let trimmed = written.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty ? NamePattern.standardFolders : trimmed
        }
        return store.object(forKey: "seriesFolders") as? Bool == false ? NamePattern.authorAndTitle : NamePattern.standardFolders
    }
    /// The folder pattern in use, as `folders(in:)` reads it from the store.
    package var folders: String {
        let written = folderPattern.trimmingCharacters(in: .whitespaces)
        return written.isEmpty ? NamePattern.standardFolders : written
    }
    /// The file name pattern in use.
    package var fileNames: String {
        let written = fileNamePattern.trimmingCharacters(in: .whitespaces)
        return written.isEmpty ? NamePattern.standardFile : written
    }
    /// Split added files at the chapter marks they carry (M4B/M4A chapters), one chapter each.
    package var useFileChapters: Bool { didSet { defaults.set(useFileChapters, forKey: "useFileChapters") } }
    /// Level the volume of books that don't choose for themselves (#11).
    package var levelVolume: Bool { didSet { defaults.set(levelVolume, forKey: AudiobookOptions.levelByDefaultKey) } }
    /// How added files are named and split, wherever they come in.
    package var addingRules: AddingRules { AddingRules(nameFromTitleTag: fileNameStyle == .titleInFile, splitAtFileChapters: useFileChapters) }
    /// Catalogues Find Book Info searches (their names). Which catalogues exist is up to the
    /// catalogue plugins that are on.
    package var searchCatalogues: [String] { didSet { defaults.set(searchCatalogues, forKey: "lookupCatalogues") } }
    /// Preferred catalogue per detail (BookField raw value → catalogue name); a detail
    /// without one takes the built-in default.
    package var preferredSources: [String: String] { didSet { defaults.set(preferredSources, forKey: "preferredDetailSources") } }
    /// Fill empty details from the first added file's own tags.
    package var fillFromFileTags: Bool { didSet { defaults.set(fillFromFileTags, forKey: "fillFromFileTags") } }
    /// Offer the title, author and reader said at the start of a book, with the book and chapter
    /// names the catalogues give for it. Off, listening doesn't look for them, and nothing
    /// detected before is shown, looked up or filled in.
    package var detectBookDetails: Bool { didSet { defaults.set(detectBookDetails, forKey: "detectBookDetails") } }
    /// Finding chapters by listening hears only each file's start and a while after its long
    /// pauses (`ListeningPlan`); off, every file is heard whole.
    package var listenAfterPauses: Bool { didSet { defaults.set(listenAfterPauses, forKey: "listenAfterPauses") } }
    /// Ask the catalogues for the spelling of names heard at the start of a book.
    package var checkHeardNames: Bool { didSet { defaults.set(checkHeardNames, forKey: "checkHeardNames") } }
    /// Books added from files are analysed for their details and chapters, and looked up in
    /// the catalogues, by themselves, to be reviewed when ready.
    package var prepareAddedBooks: Bool { didSet { defaults.set(prepareAddedBooks, forKey: "prepareAddedBooks") } }
    package var perChapterPartNames: PerChapterPartNames { didSet { defaults.set(perChapterPartNames.rawValue, forKey: "perChapterPartNames") } }
    /// CD lookup services, tried in this order until one knows the disc.
    /// The longest side, in pixels, a cover or chapter picture is kept at (larger ones are scaled
    /// down as they come in); 0 keeps them as they are.
    package var largestPicture: Int { didSet { defaults.set(largestPicture, forKey: "largestPicture") } }
    /// The disc reader plugin chosen in Settings → CDs, when more than one is on.
    package var discReader: String { didSet { defaults.set(discReader, forKey: "discReader") } }
    /// Eject each CD once it is imported, ready for the next.
    package var ejectAfterCD: Bool { didSet { defaults.set(ejectAfterCD, forKey: "ejectAfterCD") } }
    /// The library folder (empty: ~/Music/SonusLibri), where each book has an Author /
    /// Title folder with a folder per disc.
    package var cdRipFolder: String { didSet { defaults.set(cdRipFolder, forKey: "cdRipFolder") } }
    /// Rip CDs as Apple Lossless (an exact copy) instead of AAC.
    package var cdLossless: Bool { didSet { defaults.set(cdLossless, forKey: "cdLossless") } }
    /// After a disc of a set is imported, import the next one as soon as it is inserted.
    package var continueDiscs: Bool { didSet { defaults.set(continueDiscs, forKey: "continueDiscs") } }
    /// Post a macOS notification when a disc is done, so the next one can go in.
    package var notifyAfterCD: Bool { didSet { defaults.set(notifyAfterCD, forKey: "notifyAfterCD") } }
    /// Post a macOS notification when audiobooks are made.
    package var notifyCreated: Bool { didSet { defaults.set(notifyCreated, forKey: "notifyCreated") } }
    /// Notifications for the other long work (#202): chapters found by listening, added books
    /// prepared, books sent to a server.
    package var notifyHeard: Bool { didSet { defaults.set(notifyHeard, forKey: "notifyHeard") } }
    package var notifyPrepared: Bool { didSet { defaults.set(notifyPrepared, forKey: "notifyPrepared") } }
    package var notifySent: Bool { didSet { defaults.set(notifySent, forKey: "notifySent") } }
    /// Whether any notification is wanted (the Mac asks for permission then).
    package var notifiesAnything: Bool { notifyCreated || notifyAfterCD || notifyHeard || notifyPrepared || notifySent }
    /// What becomes of a made book's source files (SourceCleanup).
    package var sourceCleanup: SourceCleanup { didSet { defaults.set(sourceCleanup.rawValue, forKey: "sourceCleanup") } }
    /// What becomes of a book once its audiobook is on the servers it is sent to (AfterSending).
    package var afterSending: AfterSending { didSet { defaults.set(afterSending.rawValue, forKey: "afterSending") } }
    /// Listen to each audiobook disc for chapter headings once it is ripped (ChapterHearing), so
    /// Find Chapters has them when the set is in.
    package var listenWhileRipping: Bool { didSet { defaults.set(listenWhileRipping, forKey: "listenWhileRipping") } }
    /// Audiobook or Music, as last chosen in the Import CD window or Settings → CDs.
    package var ripMode: RipMode { didSet { defaults.set(ripMode.rawValue, forKey: "ripMode") } }
    /// The quality music CDs are ripped at (audiobook discs keep theirs in the library).
    package var musicImportAudio: AudioSettings {
        didSet { if let data = try? JSONEncoder().encode(musicImportAudio) { defaults.set(data, forKey: "musicImportAudio") } }
    }
    /// Rip music CDs as Apple Lossless.
    package var musicLossless: Bool { didSet { defaults.set(musicLossless, forKey: "musicLossless") } }
    /// Ask GitHub once a day whether there is a newer version (`UpdateWatch`).
    package var checkForUpdates: Bool { didSet { defaults.set(checkForUpdates, forKey: "checkForUpdates") } }
    /// macOS answered that notifications are off for the app (System Settings → Notifications),
    /// so Settings can say why none arrive. Asked again at each start.
    package var notificationsDenied = false
    /// The optical drives connected, as seen at start and when a disc goes in (DriveCheck).
    package var drives: [ConnectedDrive] = []

    package static let noSound = "No Sound"
    /// The app's own two sounds, first in the sound menus.
    package static let twoToneChime = "Two-Tone Chime"
    package static let shortChime = "Short Chime"
    /// What earlier versions called them.
    private static let earlierSoundNames = ["Audiobook Maker": twoToneChime, "Action Complete": shortChime]

    /// `registry` says which catalogues there are (a new one is searched from the start).
    package init(store: any SettingsStore = Platform.settings, registry: PluginRegistry = EnginePlugins.registry) {
        defaults = store
        fileNameStyle = FileNameStyle(rawValue: defaults.string(forKey: "fileNameStyle") ?? "") ?? .titleInFile
        // Defaults: author in Artist, narrator in
        // Album Artist, audiobooks saved to the Desktop and music to the Music folder, both
        // added to their apps (now the Books and Music plugins), white chapter picture background.
        // Earlier versions kept these three under other names, as numbers.
        authorSlot = TagSlot.read(stored: defaults.object(forKey: "authorTag") ?? defaults.object(forKey: "authorMetadataTag")) ?? .artist
        narratorSlot = TagSlot.read(stored: defaults.object(forKey: "narratorTag") ?? defaults.object(forKey: "narratedByMetadataTag")) ?? .albumArtist
        let home = FileManager.default.homeDirectoryForCurrentUser
        audiobookLocation = OutputLocation(rawValue: defaults.string(forKey: "audiobookLocation") ?? "") ?? .path
        audiobookPath = defaults.string(forKey: "audiobookPath") ?? home.appendingPathComponent("Desktop").path
        musicLocation = OutputLocation(rawValue: defaults.string(forKey: "musicLocation") ?? "") ?? .path
        musicPath = defaults.string(forKey: "musicPath") ?? home.appendingPathComponent("Music").path
        chapterArtBackgroundHex = defaults.string(forKey: "chapterArtBackground") ?? "#FFFFFF"
        createdSound = defaults.string(forKey: "buildCompleteSound").map { Self.earlierSoundNames[$0] ?? $0 } ?? Self.twoToneChime
        addedSound = defaults.string(forKey: "actionCompleteSound").map { Self.earlierSoundNames[$0] ?? $0 } ?? Self.shortChime
        organizeFolders = defaults.object(forKey: "organizeFolders") as? Bool ?? true
        useFileChapters = defaults.object(forKey: "useFileChapters") as? Bool ?? true
        levelVolume = defaults.bool(forKey: AudiobookOptions.levelByDefaultKey)
        folderPattern = defaults.string(forKey: "folderPattern") ?? (defaults.object(forKey: "seriesFolders") as? Bool == false ? NamePattern.authorAndTitle : "")
        fileNamePattern = defaults.string(forKey: "fileNamePattern") ?? ""
        searchCatalogues = defaults.stringArray(forKey: "lookupCatalogues")
            ?? registry.plugins((any BookInfoProvider).self).map(\.catalogue.rawValue)
        preferredSources = defaults.object(forKey: "preferredDetailSources") as? [String: String] ?? [:]
        fillFromFileTags = defaults.object(forKey: "fillFromFileTags") as? Bool ?? true
        detectBookDetails = defaults.object(forKey: "detectBookDetails") as? Bool ?? true
        listenAfterPauses = defaults.object(forKey: "listenAfterPauses") as? Bool ?? true
        checkHeardNames = defaults.object(forKey: "checkHeardNames") as? Bool ?? true
        prepareAddedBooks = defaults.object(forKey: "prepareAddedBooks") as? Bool ?? true
        perChapterPartNames = PerChapterPartNames.read(stored: defaults.object(forKey: "perChapterPartNames")
                                                           ?? defaults.object(forKey: "perChapterPartNameStyle")) ?? .chapterName
        discReader = defaults.string(forKey: "discReader") ?? ""
        largestPicture = defaults.object(forKey: "largestPicture") as? Int ?? PictureSize.standard
        ejectAfterCD = defaults.object(forKey: "ejectAfterCD") as? Bool ?? true
        cdRipFolder = defaults.string(forKey: "cdRipFolder") ?? ""
        cdLossless = defaults.object(forKey: "cdLossless") as? Bool ?? false
        continueDiscs = defaults.object(forKey: "continueDiscs") as? Bool ?? true
        notifyAfterCD = defaults.object(forKey: "notifyAfterCD") as? Bool ?? true
        notifyCreated = defaults.object(forKey: "notifyCreated") as? Bool ?? true
        notifyHeard = defaults.object(forKey: "notifyHeard") as? Bool ?? true
        notifyPrepared = defaults.object(forKey: "notifyPrepared") as? Bool ?? true
        notifySent = defaults.object(forKey: "notifySent") as? Bool ?? true
        sourceCleanup = SourceCleanup(rawValue: defaults.string(forKey: "sourceCleanup") ?? "") ?? .ask
        afterSending = AfterSending(rawValue: defaults.string(forKey: "afterSending") ?? "") ?? .keep
        listenWhileRipping = defaults.object(forKey: "listenWhileRipping") as? Bool ?? true
        checkForUpdates = defaults.object(forKey: "checkForUpdates") as? Bool ?? true
        // Discs are only ripped as audiobooks for now (owner, December 2026): a saved choice of
        // music is read as audiobook. Music comes back by reading "ripMode" here again.
        ripMode = .audiobook
        musicImportAudio = defaults.data(forKey: "musicImportAudio").flatMap { try? JSONDecoder().decode(AudioSettings.self, from: $0) }
            ?? { var music = AudioSettings(passthrough: false); music.applyPreset(.music); return music }()
        musicLossless = defaults.object(forKey: "musicLossless") as? Bool ?? false
        // Catalogues new to the app are searched by Find Book Info (once: unticking one sticks).
        // The first time, everything there is counts as known, so earlier choices stay.
        let catalogues = registry.plugins((any BookInfoProvider).self).map(\.catalogue.rawValue)
        let known = defaults.stringArray(forKey: "knownCatalogues") ?? (defaults.stringArray(forKey: "lookupCatalogues") == nil ? [] : catalogues)
        for name in catalogues where !known.contains(name) && !searchCatalogues.contains(name) { searchCatalogues.append(name) }
        defaults.set(catalogues, forKey: "knownCatalogues")
        // Lists saved before freedb (dBpoweramp) became a default get it once, before gnudb.
        if !defaults.bool(forKey: "discServicesHaveFreedb") {
            let databases = DiscDatabasesPlugin()
            var list = databases.services
            if !list.contains(where: { $0.address.contains("freedb.dbpoweramp.com") }) {
                list.insert(DiscService.freedb, at: list.firstIndex { $0.kind == .cddb } ?? list.count)
                databases.setServices(list)
            }
            defaults.set(true, forKey: "discServicesHaveFreedb")
        }
    }
}

/// An optical drive connected to this computer, with its read offset when known (DriveCheck).
package struct ConnectedDrive: Hashable, Identifiable {
    package enum State: Hashable { case remembered, lookingUp, found, notListed, unreachable, lookupOff }
    package var name: String
    package var offset: Int?
    package var state: State
    package var id: String { name }

    package init(name: String, offset: Int?, state: State) {
        self.name = name
        self.offset = offset
        self.state = state
    }

    /// What Settings says about it.
    package var note: String {
        switch state {
        case .remembered: return "remembered"
        case .lookingUp: return "looking it up on accuraterip.com…"
        case .found: return "found on accuraterip.com"
        case .notListed: return "not in AccurateRip's list: worked out from the first disc AccurateRip knows"
        case .unreachable: return "accuraterip.com couldn't be reached: asked again at the next start"
        case .lookupOff: return "looking offsets up is off"
        }
    }
}

extension AppSettings {
    /// The catalogues Find Book Info searches: those that are on and ticked.
    package var searchedCatalogues: [any BookInfoProvider] {
        Plugins.shared.enabled((any BookInfoProvider).self).filter { searchCatalogues.contains($0.catalogue.rawValue) }
    }

    /// Whether Find Book Info searches a catalogue; the ticked ones stay in the catalogues' order.
    package func setSearches(_ provider: any BookInfoProvider, _ on: Bool) {
        let name = provider.catalogue.rawValue
        var names = searchCatalogues.filter { $0 != name }
        if on { names.append(name) }
        let order = Plugins.registry.plugins((any BookInfoProvider).self).map(\.catalogue.rawValue)
        searchCatalogues = names.sorted { (order.firstIndex(of: $0) ?? .max) < (order.firstIndex(of: $1) ?? .max) }
    }
}
