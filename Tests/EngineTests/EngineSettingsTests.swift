import Foundation
import Testing
import AudiobookCore
import AudiobookEngine
import CataloguePlugins

/// The settings the engine and every front end share.
@MainActor @Suite struct SharedSettings {
    private let registry = PluginRegistry([OpenLibraryPlugin(), AudiblePlugin()])

    @Test func defaultsAreTheMacApps() {
        let s = AppSettings(store: MemorySettingsStore(), registry: registry)
        #expect(s.fileNameStyle == .titleInFile && s.authorSlot == .artist && s.narratorSlot == .albumArtist)
        #expect(s.audiobookLocation == .path && s.musicLocation == .path)
        #expect(s.chapterArtBackgroundHex == "#FFFFFF")
        #expect(s.createdSound == "Two-Tone Chime" && s.addedSound == "Short Chime")
        #expect(s.organizeFolders && s.folderPattern.isEmpty && s.fileNamePattern.isEmpty && s.useFileChapters && !s.levelVolume)
        #expect(AppSettings.folders(in: MemorySettingsStore()) == NamePattern.standardFolders && s.fileNames == NamePattern.standardFile)
        #expect(s.fillFromFileTags && s.detectBookDetails && s.listenAfterPauses && s.checkHeardNames && s.prepareAddedBooks)
        #expect(s.perChapterPartNames == .chapterName)
        #expect(s.discReader == "" && s.largestPicture == 1500 && s.cdRipFolder == "")
        #expect(s.ejectAfterCD && !s.cdLossless && s.continueDiscs && s.notifyAfterCD && s.notifyCreated && s.listenWhileRipping && s.checkForUpdates)
        #expect(s.sourceCleanup == .ask && s.afterSending == .keep && s.ripMode == .audiobook && !s.musicLossless)
        #expect(s.preferredSources.isEmpty)
        #expect(s.searchCatalogues == registry.plugins((any BookInfoProvider).self).map(\.catalogue.rawValue))
        #expect(s.addingRules.nameFromTitleTag && s.addingRules.splitAtFileChapters)
    }

    @Test func changesReachTheStoreUnderTheMacAppsKeys() {
        let store = MemorySettingsStore()
        let s = AppSettings(store: store, registry: registry)
        s.fileNameStyle = .fileName
        s.authorSlot = .composer
        s.createdSound = "No Sound"
        s.levelVolume = true
        s.sourceCleanup = .removeFromLibrary
        s.largestPicture = 2000
        s.preferredSources = ["title": "Audible"]
        #expect(store.string(forKey: "fileNameStyle") == "fileName")
        #expect(store.string(forKey: "authorTag") == TagSlot.composer.rawValue)
        #expect(store.string(forKey: "buildCompleteSound") == "No Sound")
        #expect(store.bool(forKey: "levelVolume"))
        #expect(store.string(forKey: "sourceCleanup") == "removeFromLibrary")
        #expect(store.integer(forKey: "largestPicture") == 2000)
        #expect(store.object(forKey: "preferredDetailSources") as? [String: String] == ["title": "Audible"])

        let again = AppSettings(store: store, registry: registry)
        #expect(again.fileNameStyle == .fileName && again.authorSlot == .composer && again.levelVolume)
        #expect(again.sourceCleanup == .removeFromLibrary && again.largestPicture == 2000 && again.preferredSources == ["title": "Audible"])
    }

    @Test func aCatalogueNewToTheProgramIsSearchedOnceAndUntickingSticks() {
        let store = MemorySettingsStore()
        let first = AppSettings(store: store, registry: PluginRegistry([OpenLibraryPlugin()]))
        let open = first.searchCatalogues
        #expect(open.count == 1)
        first.searchCatalogues = []
        // Another catalogue arrives with an update: it is searched; the one unticked stays unticked.
        let second = AppSettings(store: store, registry: registry)
        #expect(second.searchCatalogues.count == 1 && second.searchCatalogues != open)
        let third = AppSettings(store: store, registry: registry)
        #expect(third.searchCatalogues == second.searchCatalogues)
    }

    @Test func seriesFoldersSwitchedOffEarlierKeepAuthorAndTitle() {
        let store = MemorySettingsStore()
        store.set(false, forKey: "seriesFolders")
        let s = AppSettings(store: store, registry: registry)
        #expect(s.folderPattern == NamePattern.authorAndTitle && AppSettings.folders(in: store) == NamePattern.authorAndTitle)
        s.folderPattern = "<author>/<year> <title>"
        #expect(AppSettings.folders(in: store) == "<author>/<year> <title>" && s.folders == "<author>/<year> <title>", "a written pattern wins")
        s.folderPattern = ""
        #expect(AppSettings.folders(in: store) == NamePattern.standardFolders && s.folders == NamePattern.standardFolders, "an emptied one is the standard")
    }

    @Test func soundNamesOfEarlierVersionsAreRead() {
        let s = AppSettings(store: MemorySettingsStore(["buildCompleteSound": "Audiobook Maker", "actionCompleteSound": "Action Complete"]),
                            registry: registry)
        #expect(s.createdSound == "Two-Tone Chime" && s.addedSound == "Short Chime")
    }
}
