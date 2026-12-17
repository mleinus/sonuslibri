import Foundation
import Hummingbird
import HTTPTypes
import AudiobookCore
import AudiobookEngine
import PlatformTools
import CDPlugins
import ServerPlugins

/// One of the program's own settings, as a page shows and changes it.
@MainActor
struct AppSetting {
    var key: String
    /// "toggle", "choice", "set" (several of the choices), "colour", "pattern" (tags, the choices).
    var kind: String
    var label: String
    var help = ""
    /// What an empty text field stands for.
    var prompt = ""
    var choices: [(value: Any, label: String)] = []
    var value: () -> Any
    /// Takes what a page sent; throws (400) when that can't be meant.
    var set: (Any) throws -> Void

    var shown: [String: Any] {
        var shown: [String: Any] = ["key": key, "kind": kind, "label": label, "help": help, "value": value()]
        if !choices.isEmpty { shown["choices"] = choices.map { ["value": $0.value, "label": $0.label] as [String: Any] } }
        if !prompt.isEmpty { shown["prompt"] = prompt }
        return shown
    }

    /// A folder or file name pattern (#213), checked before it is kept; empty for the standard one.
    static func pattern(_ key: String, _ label: String, _ path: ReferenceWritableKeyPath<AppSettings, String>,
                        standard: String, forFiles: Bool) -> AppSetting {
        var setting = AppSetting(key: key, kind: "pattern", label: label, choices: NamePattern.tags.map { ($0.tag, $0.name) },
                                 value: { AppSettings.shared[keyPath: path] }, set: { sent in
            guard let text = sent as? String else { throw Asked.wrong("“value” has to be text.") }
            let pattern = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let problem = NamePattern.problem(in: pattern, forFiles: forFiles) { throw Asked.wrong(problem) }
            AppSettings.shared[keyPath: path] = pattern
        })
        setting.prompt = standard
        return setting
    }

    static func toggle(_ key: String, _ label: String, _ help: String = "", _ path: ReferenceWritableKeyPath<AppSettings, Bool>) -> AppSetting {
        AppSetting(key: key, kind: "toggle", label: label, help: help, value: { AppSettings.shared[keyPath: path] }, set: { sent in
            guard let number = sent as? NSNumber, Asked.isSwitch(number) else { throw Asked.wrong("“value” has to be true or false.") }
            AppSettings.shared[keyPath: path] = number.boolValue
        })
    }

    static func choice<Choice: RawRepresentable & CaseIterable>(_ key: String, _ label: String, _ help: String = "",
                                                                 _ path: ReferenceWritableKeyPath<AppSettings, Choice>,
                                                                 title: @escaping (Choice) -> String) -> AppSetting where Choice.RawValue == String {
        AppSetting(key: key, kind: "choice", label: label, help: help, choices: Choice.allCases.map { ($0.rawValue, title($0)) },
                   value: { AppSettings.shared[keyPath: path].rawValue }, set: { sent in
            guard let chosen = (sent as? String).flatMap(Choice.init(rawValue:)) else {
                throw Asked.wrong("“value” has to be one of: \(Choice.allCases.map(\.rawValue).joined(separator: ", ")).")
            }
            AppSettings.shared[keyPath: path] = chosen
        })
    }

    /// One of a few texts or numbers that aren't an enumeration.
    static func among<Value: Equatable>(_ key: String, _ label: String, _ help: String = "", _ options: [(Value, String)],
                                         get: @escaping () -> Value, set: @escaping (Value) -> Void) -> AppSetting {
        AppSetting(key: key, kind: "choice", label: label, help: help, choices: options.map { ($0.0, $0.1) }, value: { get() }, set: { sent in
            var chosen = sent as? Value
            if Value.self == Int.self, let number = sent as? NSNumber, !Asked.isSwitch(number), number.doubleValue == Double(number.intValue) {
                chosen = number.intValue as? Value
            }
            guard let chosen, options.contains(where: { $0.0 == chosen }) else {
                throw Asked.wrong("“value” has to be one of: \(options.map { "\($0.0)" }.joined(separator: ", ")).")
            }
            set(chosen)
        })
    }
}

/// A group of settings under one heading.
@MainActor
struct SettingsGroup {
    var title: String
    var note = ""
    var settings: [AppSetting]
}

extension Access {
    /// Why a setting that makes the server run a program, use a folder, contact an address of a
    /// page's choosing or let in other networks can't be changed now; nil when it can: from this
    /// computer only, or with a password (then whoever asks is signed in).
    var whyLocked: String? {
        if options.isLocalOnly || choice == .password { return nil }
        return "Protect the page with a password first (Settings, Access). Without one, anyone on your network could make this computer run a program, send what it keeps to an address of their choosing, or let other networks in."
    }
}

extension EngineServer {
    private var settings: AppSettings { AppSettings.shared }

    /// Whether a plugin's setting names a program the server runs, a folder it uses, or an
    /// address it sends a kept key or the audio it hears to: those are locked (`whyLocked`).
    static func sends(_ plugin: String, _ key: String) -> Bool {
        switch plugin {
        case "speech-command": return key == "command"
        case "speech-server": return key == "address"
        case "whisper-local": return key == "folder"
        case "disc-databases": return key == "services"
        case HomeServer.audiobookshelf.rawValue, HomeServer.plex.rawValue, HomeServer.jellyfin.rawValue:
            return ["address", "token", "library", "folder"].contains(key)
        default: return false
        }
    }
    static let toolNames = ["ffmpeg", "ffprobe", "whisper-cli"]

    private static func sectionID(_ section: SettingsSection) -> String {
        switch section {
        case .general: return "general"
        case .output: return "output"
        case .services: return "services"
        case .bookInfo: return "bookInfo"
        case .cds: return "cds"
        }
    }

    // MARK: The program's own settings

    private func groups() -> [(id: String, title: String, groups: [SettingsGroup])] {
        let s = settings
        let catalogues = Plugins.catalogues
        let sounds = [AppSettings.twoToneChime, AppSettings.shortChime, AppSettings.noSound].map { ($0, $0) }
        let details = BookField.allCases.map { field in
            AppSetting.among("preferredSources.\(field.rawValue)", field.rawValue, "",
                             [("", "Automatic")] + catalogues.filter { $0.offers.contains(field) }.map { ($0.catalogue.rawValue, $0.catalogue.rawValue) },
                             get: { s.preferredSources[field.rawValue] ?? "" },
                             set: { chosen in
                                 var map = s.preferredSources
                                 map[field.rawValue] = chosen.isEmpty ? nil : chosen
                                 s.preferredSources = map
                             })
        }
        let colour = AppSetting(key: "chapterArtBackground", kind: "colour", label: "Behind chapter pictures", value: { s.chapterArtBackgroundHex }, set: { sent in
            guard let text = sent as? String, text.count == 7, text.hasPrefix("#"), text.dropFirst().allSatisfy(\.isHexDigit) else {
                throw Asked.wrong("“value” has to be a colour like #FFFFFF.")
            }
            s.chapterArtBackgroundHex = text.uppercased()
        })
        var discs: [AppSetting] = [
            .toggle("cdLossless", "Rip as Apple Lossless (an exact copy of the disc)", "", \.cdLossless),
            .toggle("ejectAfterCD", "Eject each CD when it's imported", "", \.ejectAfterCD),
            .toggle("continueDiscs", "Import the next disc of a set as soon as it's inserted", "", \.continueDiscs),
            .toggle("listenWhileRipping", "Analyse each audiobook disc for chapters once it's ripped", "", \.listenWhileRipping),
        ]
        let readers = Plugins.registry.enabled((any DiscReader).self)
        if readers.count > 1 {
            discs.append(.among("discReader", "Read discs with", "", readers.map { ($0.id, $0.name) },
                                get: { readers.contains { $0.id == s.discReader } ? s.discReader : readers[0].id }, set: { s.discReader = $0 }))
        }
        return [
            ("general", "General", [
                SettingsGroup(title: "Added files", settings: [
                    .choice("fileNameStyle", "Name added files by", "", \.fileNameStyle) { $0.title },
                    .toggle("useFileChapters", "Split added files at their own chapter marks",
                            "A file that already has chapters (like an M4B) becomes one chapter per mark, named as in the file.", \.useFileChapters),
                ]),
                SettingsGroup(title: "Tags and file names", settings: [
                    .choice("authorSlot", "Write the author as", "", \.authorSlot) { $0.title },
                    .choice("narratorSlot", "Write the narrator as", "", \.narratorSlot) { $0.title },
                    .choice("perChapterPartNames", "Name one-file-per-chapter files by", "", \.perChapterPartNames) { $0.title },
                ]),
                SettingsGroup(title: "Pictures", settings: [
                    .among("largestPicture", "Scale covers and chapter pictures down to",
                           "Larger pictures are scaled down, keeping their shape, when they are added; 1500 is plenty for players and phones.",
                           PictureSize.choices.map { ($0, $0 == 0 ? "Keep Them as They Are" : "\($0) × \($0) at Most") },
                           get: { s.largestPicture }, set: { s.largestPicture = $0 }),
                    colour,
                ]),
                SettingsGroup(title: "Once an audiobook is made", settings: [
                    .choice("sourceCleanup", "What it was made from", "", \.sourceCleanup) { $0.title },
                    .choice("afterSending", "Once it is sent to a server", "", \.afterSending) {
                        $0 == .keep ? "Keep the Book Here" : AfterSending.remove.title
                    },
                ]),
                SettingsGroup(title: "Updates", settings: [
                    .toggle("checkForUpdates", "Check for a new version once a day",
                            "GitHub is asked for the latest version. Nothing about you or your books is sent.", \.checkForUpdates),
                ]),
            ]),
            ("output", "Output", [
                SettingsGroup(title: "Folders and file names",
                              note: "Inside the audiobooks folder, for example: \(NamePattern.example(folders: s.organizeFolders ? s.folders : nil, files: s.fileNames)). \(NamePattern.howTo)",
                              settings: [
                    .toggle("organizeFolders", "Put each book in folders of its own", "", \.organizeFolders),
                    .pattern("folderPattern", "Folders", \.folderPattern, standard: NamePattern.standardFolders, forFiles: false),
                    .pattern("fileNamePattern", "File names", \.fileNamePattern, standard: NamePattern.standardFile, forFiles: true),
                ]),
                SettingsGroup(title: "Volume",
                              note: "Every disc and file of a book is brought to \(Int(Loudness.target)) LUFS when it is created, so the reader doesn't get louder or quieter between discs.",
                              settings: [.toggle("levelVolume", "Level the volume of new books", "", \.levelVolume)]),
            ]),
            ("notifications", "Notifications", [
                SettingsGroup(title: "Show a notification when",
                              note: "For work that can take a while, so you can be away meanwhile. This browser shows them while SonusLibri is open in a tab or window you aren't looking at.",
                              settings: [
                    .toggle("notifyCreated", "An audiobook is made", "", \.notifyCreated),
                    .toggle("notifyAfterCD", "A CD is imported", "", \.notifyAfterCD),
                    .toggle("notifyHeard", "Chapters are found by listening", "", \.notifyHeard),
                    .toggle("notifyPrepared", "Added books are prepared", "", \.notifyPrepared),
                    .toggle("notifySent", "Books are sent to a server", "", \.notifySent),
                ]),
                SettingsGroup(title: "Sounds", settings: [
                    .among("createdSound", "When an audiobook is made", "", sounds, get: { s.createdSound }, set: { s.createdSound = $0 }),
                    .among("addedSound", "When a disc or files are added", "", sounds, get: { s.addedSound }, set: { s.addedSound = $0 }),
                ]),
            ]),
            // The catalogues, each a feature with its switch, come first on the page.
            ("bookInfo", "Metadata", [
                SettingsGroup(title: "When books are added", settings: [
                    .toggle("fillFromFileTags", "Fill empty details from the files' own tags",
                            "Album becomes the title, artist the author, composer the narrator, plus genre and year. Nothing you typed is replaced.", \.fillFromFileTags),
                    .toggle("prepareAddedBooks", "Prepare added books automatically",
                            "A book added from files is analysed in the background: first its opening, to recognise it, then the whole book for its chapters. Nothing is filled in until you review it.",
                            \.prepareAddedBooks),
                ]),
                SettingsGroup(title: "Finding chapters", note: "Names are always compared with those of your own books and those seen in the catalogues before.", settings: [
                    .toggle("listenAfterPauses", "Listen only after long pauses",
                            "A chapter heading is said after a pause, so only the start of each file and a short while after each pause of 2 seconds or more is heard. This takes a fraction of the time. Turn it off to hear every file whole, should a book's headings be missed.",
                            \.listenAfterPauses),
                    .toggle("detectBookDetails", "Detect the title, author and reader from the start of a book",
                            "What the reader says at the start is offered in the book's review.", \.detectBookDetails),
                    .toggle("checkHeardNames", "Also look the book up in the catalogues",
                            "Only the title is sent, so the book, the names' spelling and its chapter names can be offered as they are written there.", \.checkHeardNames),
                ]),
                SettingsGroup(title: "Take each detail from",
                              note: "Used when the chosen catalogue is among the books you select; otherwise the next one that has the detail is used. You can still change any detail in Fetch Metadata.",
                              settings: details),
            ]),
            ("cds", "CDs", [
                SettingsGroup(title: "Importing",
                              note: "Discs are ripped as audiobooks, in the audiobook quality unless Apple Lossless is on, and sets of discs are looked up in the catalogues.",
                              settings: discs),
            ]),
            ("services", "Services", []),
            ("tools", "Tools", []),
            ("access", "Access", []),
        ]
    }

    /// Which of the catalogues that are on Fetch Metadata searches: its catalogue menu, not a
    /// row of Settings (a catalogue that is off is switched on in Metadata).
    private func searchedCatalogues() -> AppSetting {
        let s = settings
        let catalogues = Plugins.catalogues
        return AppSetting(key: "searchCatalogues", kind: "set", label: "Catalogues searched", help: "",
                          choices: catalogues.map { ($0.catalogue.rawValue, $0.name) },
                          value: { s.searchCatalogues.filter { name in catalogues.contains { $0.catalogue.rawValue == name } } },
                          set: { sent in
            guard let names = sent as? [String], names.allSatisfy({ name in catalogues.contains { $0.catalogue.rawValue == name } }) else {
                throw Asked.wrong("“value” has to be a list of the catalogues' names.")
            }
            // Those of catalogues that are off now are kept for when they are on again.
            let others = s.searchCatalogues.filter { name in !catalogues.contains { $0.catalogue.rawValue == name } }
            s.searchCatalogues = catalogues.map(\.catalogue.rawValue).filter(names.contains) + others
        })
    }

    // MARK: Tools and access, kept by the server

    private func toolSetting(_ name: String) -> [String: Any] {
        let shown: [String: Any] = [
            "key": Tools.settingKey(name), "kind": "path", "label": name,
            "help": "Leave empty to use the \(name) that came with the program.",
            "value": Platform.settings.string(forKey: Tools.settingKey(name)) ?? "",
        ]
        return lockedWithoutPassword(shown)
    }

    /// A setting as it is shown while there is no password to protect it: locked, saying why.
    private func lockedWithoutPassword(_ setting: [String: Any]) -> [String: Any] {
        guard let why = access.whyLocked else { return setting }
        return setting.merging(["locked": true, "why": why]) { $1 }
    }

    func setTool(_ name: String, _ sent: Any?) throws {
        if let why = access.whyLocked { throw HTTPError(.forbidden, message: why) }
        guard let path = (sent as? String)?.trimmingCharacters(in: .whitespaces) else { throw Asked.wrong("The path of \(name) is needed, as text; empty for the program's own.") }
        if path.isEmpty {
            Platform.settings.set(nil, forKey: Tools.settingKey(name))
            return
        }
        var isFolder: ObjCBool = false
        guard path.hasPrefix("/"), FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), !isFolder.boolValue,
              FileManager.default.isExecutableFile(atPath: path) else {
            throw Asked.wrong("There is no program at \(path) that SonusLibri may run.")
        }
        Platform.settings.set(path, forKey: Tools.settingKey(name))
    }

    private var hostNames: [String] { options.settings.stringArray(forKey: Access.hostNamesKey) ?? [] }
    private var networks: [String] { options.settings.stringArray(forKey: Access.networksKey) ?? [] }

    private func setNetworks(_ sent: Any?) throws {
        if let why = access.whyLocked { throw HTTPError(.forbidden, message: why) }
        guard let written = sent as? [String], written.count <= 50 else { throw Asked.wrong("“value” has to be a list of addresses and ranges, fifty at most.") }
        var kept: [String] = []
        for entry in written {
            guard let network = NetworkRange(entry) else {
                throw Asked.wrong("“\(entry.trimmingCharacters(in: .whitespaces))” isn't an address or a range. Write an address, like 100.101.4.7, or a range, like 100.64.0.0/10.")
            }
            if !kept.contains(network.written) { kept.append(network.written) }
        }
        options.settings.set(kept.isEmpty ? nil : kept, forKey: Access.networksKey)
    }

    private func setHostNames(_ sent: Any?) throws {
        guard let names = sent as? [String], names.count <= 20 else { throw Asked.wrong("“value” has to be a list of names, twenty at most.") }
        let cleaned = names.map { Access.hostName($0.trimmingCharacters(in: .whitespaces)) }
        guard cleaned.allSatisfy({ name in !name.isEmpty && name.count <= 253 && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") } }) else {
            throw Asked.wrong("A name is letters, digits, dots and hyphens, like books.example.org.")
        }
        options.settings.set(cleaned.isEmpty ? nil : cleaned, forKey: Access.hostNamesKey)
    }

    // MARK: Plugins

    private func shown(_ setting: PluginSetting, of plugin: any AudiobookPlugin) -> [String: Any] {
        let stored = plugin.stored
        var shown: [String: Any] = ["key": setting.key, "label": setting.title, "help": setting.help]
        switch setting.kind {
        case .toggle:
            shown["kind"] = "toggle"
            shown["value"] = stored.bool(setting.key)
        case .choice(let options, _):
            shown["kind"] = "choice"
            shown["value"] = stored.string(setting.key)
            shown["choices"] = options.map { ["value": $0.value, "label": $0.label] }
        case .number(let range, let step, _, let unit):
            shown["kind"] = "number"
            shown["value"] = stored.number(setting.key)
            (shown["min"], shown["max"], shown["step"], shown["unit"]) = (range.lowerBound, range.upperBound, step, unit)
        case .text(_, let prompt):
            shown["kind"] = "text"
            shown["value"] = stored.string(setting.key)
            shown["prompt"] = prompt
        case .custom:
            switch (plugin, setting.key) {
            case (let target as HomeServerTarget, "token"):
                // Whether one is kept; the key itself never leaves the server.
                shown["kind"] = "secret"
                shown["value"] = target.hasToken
            case (let target as HomeServerTarget, "library"):
                shown["kind"] = "library"
                shown["value"] = target.shelfFolder.flatMap { try? Wire.object($0) } ?? NSNull()
            case (let target as HomeServerTarget, "folder"):
                shown["kind"] = "text"
                shown["value"] = target.folder
                shown["prompt"] = "/audiobooks"
            case (let check as AccurateRipCheck, "offsets"):
                shown["kind"] = "offsets"
                shown["value"] = check.offsets
            case (let databases as DiscDatabasesPlugin, "services"):
                shown["kind"] = "services"
                shown["value"] = (try? Wire.object(databases.services)) ?? []
            default:
                shown["kind"] = "custom"
                shown["value"] = NSNull()
                shown["locked"] = true
                shown["why"] = "This one is set in the Mac app."
            }
        }
        if Self.sends(plugin.id, setting.key), let why = access.whyLocked {
            shown["locked"] = true
            shown["why"] = why
        }
        return shown
    }

    private func shown(_ plugin: any AudiobookPlugin) -> [String: Any] {
        var shown: [String: Any] = [
            "id": plugin.id, "name": plugin.name, "summary": plugin.summary, "about": plugin.about, "version": plugin.version,
            "author": plugin.author, "section": Self.sectionID(plugin.section), "on": Plugins.registry.isOn(plugin),
            "settings": plugin.settings.map { self.shown($0, of: plugin) },
        ]
        if let target = plugin as? HomeServerTarget { shown["missing"] = target.missing ?? NSNull() }
        if Plugins.services.contains(where: { $0.id == plugin.id }) {
            shown["added"] = Plugins.addedServices.contains { $0.id == plugin.id }
        }
        return shown
    }

    private static func decoded<T: Decodable>(_ sent: Any?, as type: T.Type) -> T? {
        guard let sent, JSONSerialization.isValidJSONObject(sent), let data = try? JSONSerialization.data(withJSONObject: sent) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func set(_ setting: PluginSetting, of plugin: any AudiobookPlugin, to sent: Any?) throws {
        if Self.sends(plugin.id, setting.key), let why = access.whyLocked { throw HTTPError(.forbidden, message: why) }
        let stored = plugin.stored
        func text() throws -> String {
            guard let text = sent as? String, text.count <= 4000 else { throw Asked.wrong("“value” has to be text.") }
            return text
        }
        func folder() throws -> String {
            let path = try text().trimmingCharacters(in: .whitespaces)
            guard path.isEmpty || (path.hasPrefix("/") && !path.contains("\0")) else { throw Asked.wrong("A folder is given by its whole path, from the root.") }
            return path
        }
        switch setting.kind {
        case .toggle:
            guard let number = sent as? NSNumber, Asked.isSwitch(number) else { throw Asked.wrong("“value” has to be true or false.") }
            stored.set(number.boolValue, setting.key)
        case .choice(let options, _):
            guard let chosen = sent as? String, options.contains(where: { $0.value == chosen }) else {
                throw Asked.wrong("“value” has to be one of: \(options.map(\.value).joined(separator: ", ")).")
            }
            stored.set(chosen, setting.key)
        case .number(let range, _, _, _):
            guard let number = sent as? NSNumber, !Asked.isSwitch(number), range.contains(number.doubleValue) else {
                throw Asked.wrong("“value” has to be a number from \(range.lowerBound.formatted()) to \(range.upperBound.formatted()).")
            }
            stored.set(number.doubleValue, setting.key)
        case .text:
            stored.set(plugin.id == "whisper-local" && setting.key == "folder" ? try folder() : try text(), setting.key)
        case .custom:
            switch (plugin, setting.key) {
            case (let target as HomeServerTarget, "token"):
                guard HomeServerToken.save(try text(), for: target.server) else {
                    throw HTTPError(.internalServerError, message: "The \(target.server.tokenName) couldn't be kept: the config folder can't be written.")
                }
            case (let target as HomeServerTarget, "library"):
                if sent == nil || sent is NSNull {
                    target.setShelfFolder(nil)
                } else {
                    guard let folder = Self.decoded(sent, as: ShelfFolder.self) else { throw Asked.wrong("“value” has to be one of the libraries Check Connection lists.") }
                    target.setShelfFolder(folder)
                }
            case (let target as HomeServerTarget, "folder"):
                target.setFolder(try folder())
            case (let check as AccurateRipCheck, "offsets"):
                guard let offsets = Self.decoded(sent, as: [String: Int].self), offsets.values.allSatisfy({ abs($0) <= Self.largestOffset }) else {
                    throw Asked.wrong("“value” has to give each drive's read offset in samples.")
                }
                check.stored.set(encoded: offsets, "offsets")
            case (let databases as DiscDatabasesPlugin, "services"):
                guard let services = Self.decoded(sent, as: [DiscService].self), services.count <= 20,
                      services.allSatisfy({ ["http", "https"].contains(URL(string: $0.address)?.scheme?.lowercased() ?? "") }) else {
                    throw Asked.wrong("“value” has to be the list of lookup services, each with an http or https address.")
                }
                databases.setServices(services)
            default:
                throw Asked.cannot("This one is set in the Mac app.")
            }
        }
    }

    /// No drive reads further off than this (the list's largest are under two thousand samples).
    private static let largestOffset = 5000

    private func plugin(_ asked: Asked) throws -> any AudiobookPlugin {
        guard let id = asked.parameters.get("id"), let plugin = Plugins.registry.plugin(id: id) else { throw Asked.missing("There is no such feature.") }
        return plugin
    }

    // MARK: What a page reads

    func settingsView() -> [String: Any] {
        var sections: [[String: Any]] = groups().map { section in
            ["id": section.id, "title": section.title,
             "groups": section.groups.map { ["title": $0.title, "note": $0.note, "settings": $0.settings.map(\.shown)] as [String: Any] }]
        }
        func add(_ group: [String: Any], to id: String) {
            guard let index = sections.firstIndex(where: { $0["id"] as? String == id }) else { return }
            sections[index]["groups"] = (sections[index]["groups"] as? [[String: Any]] ?? []) + [group]
        }
        add(["title": "Where the programs are", "note": "Give a program's whole path to use another copy of it than the one found.",
             "settings": Self.toolNames.map(toolSetting)], to: "tools")
        if !options.isLocalOnly {
            add(["title": "Who can reach this server",
                 "note": "Computers on the home network always get in: addresses that begin 192.168, 10, or 172.16 to 172.31, and the server's own computer. Anyone else is turned away, unless their network is added here, like a VPN's.",
                 "settings": [lockedWithoutPassword(["key": "access.networks", "kind": "list", "label": "Other networks", "help": "An address, like 100.101.4.7, or a range, like 100.64.0.0/10.",
                               "prompt": "Add an address or range", "value": networks])]], to: "access")
        }
        add(["title": "Names this page is opened by",
             "note": "Without a password the page answers only to addresses and to names that can't be public ones (books.local, nas). A name of your own, like books.example.org, is added here.",
             "settings": [["key": "access.hostNames", "kind": "list", "label": "Other names", "help": "", "value": hostNames] as [String: Any]]], to: "access")
        return [
            "sections": sections,
            "plugins": Plugins.registry.all.map { shown($0) },
            "searchCatalogues": searchedCatalogues().shown,
            // Those Fetch Chapters offers in its catalogue menu.
            "chapterCatalogues": Plugins.catalogues.filter { $0.offers.contains(.chapters) }.map(\.catalogue.rawValue),
            "access": ["name": access.name, "locked": access.whyLocked ?? NSNull()] as [String: Any],
        ]
    }

    func toolsView() async -> [String: Any] {
        let needs = ["ffmpeg": "Reads and writes all audio.", "ffprobe": "Reads what an audio file holds.",
                     "whisper-cli": "Hears chapter headings with a Whisper model on this computer."]
        var tools: [[String: Any]] = []
        for name in Self.toolNames {
            var entry: [String: Any] = ["name": name, "needed": name != "whisper-cli", "for": needs[name] ?? "",
                                        "set": Platform.settings.string(forKey: Tools.settingKey(name)) ?? "",
                                        "path": NSNull(), "version": NSNull()]
            if let tool = Tools.find(name) {
                entry["path"] = tool.path
                if name != "whisper-cli" { entry["version"] = await Tools.version(of: tool) ?? NSNull() }
                if name == "ffmpeg" {
                    let encoders = await Tools.encoders(of: tool)
                    entry["encoders"] = ["aac": encoders.contains("aac"), "libfdk_aac": encoders.contains("libfdk_aac"), "alac": encoders.contains("alac")]
                }
            }
            tools.append(entry)
        }
        let speech = Plugins.registry.plugins((any LocalSpeech).self)
        let folder = options.modelsFolder()
        return [
            "tools": tools,
            "locked": access.whyLocked ?? NSNull(),
            "makesHEAAC": MadeSound.makesHEAAC,
            "drives": await drivesShown(),
            "speech": ["plugins": speech.map { ["id": $0.id, "name": $0.name, "on": Plugins.registry.isOn($0)] as [String: Any] },
                       "ready": SpeechPlugins.ready(among: speech, isOn: Plugins.registry.isOn)?.id ?? NSNull(),
                       "modelsFolder": folder.path, "models": Self.modelFiles(in: folder)] as [String: Any],
        ]
    }

    /// The drives there are, each with whether it is used and why it can't be when it can't.
    func drivesShown() async -> [[String: Any]] {
        let ask = options.drives
        let states = await Task.detached { ask() }.value
        let off = DriveChoices.off(), added = DriveChoices.added()
        let offsets = AccurateRipCheck().offsets
        return states.map { drive in
            ["device": drive.device, "name": drive.name ?? NSNull(), "canOpen": drive.canOpen, "why": drive.why ?? NSNull(),
             "on": !off.contains(drive.device), "added": added.contains(drive.device),
             "offset": drive.name.flatMap { offsets[$0] } ?? NSNull()]
        }
    }

    static func modelFiles(in folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasPrefix("ggml-") && $0.hasSuffix(".bin") }.sorted()
    }

    // MARK: Routes

    /// Settings: the program's own by section, each plugin's, and the tools.
    func addSettingsRoutes(to router: Router<ServerContext>) {
        reading(router, "/api/settings") { $0.settingsView() }
        reading(router, "/api/tools") { await $0.toolsView() }

        action(router, "/api/settings/{key}", method: .put) { asked in
            let server = asked.server
            guard let key = asked.parameters.get("key") else { throw Asked.missing("There is no such setting.") }
            guard asked.body["value"] != nil else { throw Asked.wrong("“value” is needed.") }
            let sent = asked.body["value"]
            if let name = Self.toolNames.first(where: { Tools.settingKey($0) == key }) {
                try server.setTool(name, sent)
            } else if key == "access.hostNames" {
                try server.setHostNames(sent)
            } else if key == "access.networks" {
                try server.setNetworks(sent)
            } else if key == "searchCatalogues" {
                try server.searchedCatalogues().set(sent ?? NSNull())
            } else if let setting = server.groups().flatMap(\.groups).flatMap(\.settings).first(where: { $0.key == key }) {
                try setting.set(sent ?? NSNull())
            } else {
                throw Asked.missing("There is no setting called “\(key)”.")
            }
            return [:]
        }

        action(router, "/api/plugins/{id}/on", method: .put) { asked in
            let plugin = try asked.server.plugin(asked)
            Plugins.shared.setOn(plugin, try asked.bool("on"))
            return ["on": Plugins.registry.isOn(plugin)]
        }

        // A service is added to Settings → Services (and switched on), or taken out of it.
        action(router, "/api/plugins/{id}/added", method: .put) { asked in
            let plugin = try asked.server.plugin(asked)
            guard Plugins.services.contains(where: { $0.id == plugin.id }) else { throw Asked.cannot("Only a service is added or removed.") }
            if try asked.bool("added") { Plugins.shared.addService(plugin) } else { Plugins.shared.removeService(plugin) }
            return ["added": Plugins.addedServices.contains { $0.id == plugin.id }, "on": Plugins.registry.isOn(plugin)]
        }

        action(router, "/api/plugins/{id}/settings/{key}", method: .put) { asked in
            let server = asked.server
            let plugin = try server.plugin(asked)
            guard let setting = plugin.settings.first(where: { $0.key == asked.parameters.get("key") }) else {
                throw Asked.missing("\(plugin.name) has no such setting.")
            }
            guard asked.body.keys.contains("value") else { throw Asked.wrong("“value” is needed.") }
            try server.set(setting, of: plugin, to: asked.body["value"])
            return [:]
        }

        // A home server is asked whether the address and key work, and which libraries it has.
        action(router, "/api/plugins/{id}/check") { asked in
            let server = asked.server
            guard let target = try server.plugin(asked) as? HomeServerTarget else { throw Asked.cannot("This feature has no connection to check.") }
            // It sends the kept key to the address set.
            if let why = server.access.whyLocked { throw HTTPError(.forbidden, message: why) }
            do {
                let found = try await target.checkConnection(token: HomeServerToken.read(target.server))
                return ["ok": found.ok, "summary": found.summary, "libraries": try found.folders.map { try Wire.object($0) }]
            } catch {
                throw Asked.cannot(error.localizedDescription)
            }
        }
    }
}
