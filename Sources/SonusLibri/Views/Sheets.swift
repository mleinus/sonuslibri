import SwiftUI
import AudiobookCore
import PlatformMac
import ServerPlugins

struct RenameSheet: View {
    let doc: LibraryDocument
    @Environment(\.dismiss) private var dismiss
    @ViewState private var options = RenameOptions()

    private var targets: [Chapter] {
        doc.selectedChapters.isEmpty ? doc.data.chapters : doc.selectedChapters
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Rename Chapters").font(.headline)
            Text(doc.selectedChapters.isEmpty ? "All \(targets.count) chapters will be renamed."
                                              : "\(Format.counted(targets.count, "selected chapter")) will be renamed.")
                .font(.caption)
                .foregroundStyle(.secondaryText)
            HStack {
                TextField("Pattern", text: $options.format)
                    .accessibilityLabel("Pattern")
                    .textFieldStyle(.roundedBorder)
                    .font(.body.monospaced())
                Menu("Patterns") {
                    ForEach(ChapterRenamer.presets, id: \.self) { p in
                        Button(p) { options.format = p }
                    }
                }
                .fixedSize()
            }
            HStack(alignment: .top, spacing: 14) {
                GroupBox("Placeholders") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(ChapterRenamer.placeholders, id: \.placeholder) { e in
                            Button {
                                options.format += e.placeholder
                            } label: {
                                HStack {
                                    Text(e.label)
                                    Spacer()
                                    Text(e.placeholder).font(.caption.monospaced()).foregroundStyle(.secondaryText)
                                }
                            }
                            .buttonStyle(.bordered)
                            .help("Add \(e.label) to the pattern")
                        }
                    }
                    .padding(4)
                }
                GroupBox("Options") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Start Chapter numbers at")
                            TextField("", value: $options.startNumber, format: .number)
                                .accessibilityLabel("Start Chapter numbers at")
                                .frame(width: 48)
                        }
                        Toggle(isOn: $options.padNumbers) {
                            HStack {
                                Text("Pad numbers to").fixedSize()
                                TextField("", value: $options.digits, format: .number)
                                    .accessibilityLabel("Digits")
                                    .frame(width: 32)
                                    .disabled(!options.padNumbers)
                                Text("digits").fixedSize()
                            }
                        }
                    }
                    .padding(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            GroupBox("Examples") {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(examples.enumerated()), id: \.offset) { _, line in
                        Text(line).lineLimit(1).truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }
            HStack {
                HelpButton(topic: HelpTopic.sheet(.rename))
                Button("Reset") { options = RenameOptions() }
                Button("Remove Subtitles") {
                    let changed = doc.removeChapterSubtitles()
                    doc.status = StatusNote(text: "Subtitles removed from \(Format.counted(changed, "chapter name"))")
                    dismiss()
                }
                .disabled(subtitled == 0)
                .help(subtitled == 0
                      ? "No chapter name here has a subtitle after a colon"
                      : "Keep only the heading of \(Format.counted(subtitled, "chapter name")), numbers unchanged: “Chapter 2: It was a cold morning” becomes “Chapter 2”")
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Rename") {
                    options.digits = min(max(options.digits, 1), 6)
                    doc.renameChapters(options)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(options.format.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 520)
        .onAppear { options = doc.data.renameOptions }
    }

    /// How many of the chapters to rename have a subtitle after the heading.
    private var subtitled: Int {
        targets.filter { ChapterRenamer.withoutSubtitle($0.name) != $0.name }.count
    }

    private var examples: [String] {
        let t = targets
        let count = t.count + options.startNumber - 1
        return t.prefix(3).enumerated().map { i, ch in
            ChapterRenamer.name(format: options.format, number: options.startNumber + i, count: count,
                                name: ch.name, title: doc.data.metadata.title, options: options)
        }
    }
}

/// A switch that is green when on and grey when off, for every switch in Settings.
struct GreenSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration).toggleStyle(.switch).tint(.green)
    }
}

/// Settings → Services: the servers made audiobooks are sent to (Audiobookshelf). Only those
/// added are shown, each with its settings and a switch that sends each new audiobook there;
/// with none added, there is only the way to add one.
struct ServicesSettings: View {
    private var plugins: Plugins { .shared }

    var body: some View {
        let added = plugins.addedServices
        let addable = Plugins.services.filter { service in !added.contains { $0.id == service.id } }
        Form {
            ForEach(added, id: \.id) { service in
                if let server = service as? HomeServerTarget {
                    HomeServerSettings(target: server)
                } else {
                    Section {
                        ForEach(service.settings) { PluginSettingRow(plugin: service, setting: $0, grouped: true) }
                        Toggle("Send each new audiobook here", isOn: Binding(get: { plugins.isOn(service) }, set: { plugins.setOn(service, $0) }))
                    } header: {
                        ServiceHeader(service: service)
                    } footer: {
                        Text(service.summary).font(.caption).foregroundStyle(.secondaryText)
                    }
                }
            }
            if !addable.isEmpty {
                Section {
                    LabeledContent {
                        AddServiceMenu(services: addable)
                    } label: {
                        Text(added.isEmpty ? "Send the audiobooks you make to \(ListFormatter.localizedString(byJoining: addable.map(\.name)))."
                             : "Removing a service stops sending to it; its address and token are kept should you add it again.")
                            .font(.caption).foregroundStyle(.secondaryText)
                    }
                }
            }
            ServerConnectionSettings()
        }
        .formStyle(.grouped)
    }
}

/// A pull-down of the services not added yet.
struct AddServiceMenu: View {
    let services: [any AudiobookPlugin]

    var body: some View {
        Menu("Add Service") {
            ForEach(services, id: \.id) { service in
                Button(service.name) { Plugins.shared.addService(service) }
            }
        }
        .fixedSize()
    }
}

/// An added service's heading, with the button that takes it out of Settings.
struct ServiceHeader: View {
    let service: any AudiobookPlugin

    var body: some View {
        HStack {
            Text(service.name)
            Spacer()
            Button("Remove Service") { Plugins.shared.removeService(service) }
                .controlSize(.small)
                .help("Stop sending to \(service.name) and take it out of Settings; its settings are kept")
        }
    }
}

/// Settings → General → Library: the folder the library is kept in. First in General, as it
/// is where every book is, however it was added.
struct LibraryFolderSection: View {
    @Bindable private var s = AppSettings.shared

    var body: some View {
        Section {
            Picker("Library folder", selection: Binding(get: { s.cdRipFolder }, set: { value in
                // Another folder is another library: the window opens it.
                if value == Self.choose {
                    FolderPanel.choose(message: "Choose or make the folder your audiobook library is kept in.") {
                        s.cdRipFolder = $0.path
                        DocumentRegistry.shared.reopenLibrary()
                    }
                } else if value != s.cdRipFolder {
                    s.cdRipFolder = value
                    DocumentRegistry.shared.reopenLibrary()
                }
            })) {
                Text((Library.defaultRoot.path as NSString).abbreviatingWithTildeInPath).tag("")
                if !s.cdRipFolder.isEmpty {
                    Text((s.cdRipFolder as NSString).abbreviatingWithTildeInPath).tag(s.cdRipFolder)
                }
                Divider()
                Text("Choose a Folder…").tag(Self.choose)
            }
        } header: {
            Text("Library")
        } footer: {
            Text("Every book has an Author / Title folder here. Folders of audio put here by hand become books too. Removing a book moves its folder to the Trash.")
                .font(.caption)
                .foregroundStyle(.secondaryText)
        }
    }

    private static let choose = "\u{1}choose"
}

/// Settings → Services: a SonusLibri server, and what it and this Mac lend each other.
struct ServerConnectionSettings: View {
    @Bindable private var remote = RemoteCD.shared
    @Bindable private var sharing = ServerSharing.shared
    @ViewState private var result = ""
    @ViewState private var checking = false

    var body: some View {
        Section {
            TextField("Address", text: $remote.address, prompt: Text("server:8080"))
                .autocorrectionDisabled()
            SecureField("Token", text: $remote.token, prompt: Text("From the server's Settings, Access"))
            LabeledContent {
                Button("Check Connection") {
                    checking = true
                    Task {
                        result = await remote.check()
                        checking = false
                    }
                }
                .disabled(checking || remote.address.trimmingCharacters(in: .whitespaces).isEmpty)
            } label: {
                if checking { ProgressView().controlSize(.small) } else { Text(result).foregroundStyle(.secondaryText) }
            }
        } header: {
            Text("SonusLibri Server")
        } footer: {
            note("SonusLibri running in Docker on another computer. Create the token on the server's page, in Settings under Access. It is kept in the Keychain.")
        }
        if remote.server != nil {
            Section {
                Toggle("Listening", isOn: $sharing.sharesListening)
                    .disabled(!ChapterListener.isOffered)
            } header: {
                Text("Share with the Server")
            } footer: {
                note("The server's books are then listened to for chapters on this Mac, while SonusLibri is open. Turn it on at the server too, in Settings under Access.")
            }
            Section {
                Toggle(isOn: $remote.usesDrive) {
                    Text("CD Drive")
                    if let drive { Text(drive) }
                }
                .disabled(sharing.welcome?.drive == false)
                if remote.offersDrive {
                    Picker("Rip discs to", selection: $remote.ripHere) {
                        Text("This Mac").tag(true)
                        Text(remote.name).tag(false)
                    }
                }
            } header: {
                Text("Use from the Server")
            } footer: {
                note(!remote.offersDrive ? "Import CD offers the server's drive beside this Mac's when the server shares it."
                     : "Import CD offers the server's drive beside this Mac's, and the disc is ripped there. "
                     + (remote.ripHere ? "After each disc its book comes over into this Mac's library; once all its discs are in, it is taken off the server."
                                       : "The book stays in the server's library."))
            }
        }
    }

    /// How the server's drive is; nil until the server has said.
    private var drive: String? {
        sharing.welcome.map { $0.drive ? $0.driveInUse ? "In use" : "Available" : "Not shared" }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Settings → CDs: how CDs and sets of discs are imported, which reader reads them, and the
/// CD plugins' own settings (the lookup services, among others).
struct DiscLookupSettings: View {
    @Bindable private var s = AppSettings.shared
    @AppStorage("settingsTab") private var tab = "CDs"

    var body: some View {
        Form {
            Section {
                Toggle("Rip as Apple Lossless (an exact copy of the disc)", isOn: $s.cdLossless)
                Toggle("Eject each CD when it's imported", isOn: $s.ejectAfterCD)
                Toggle("Import the next disc of a set as soon as it's inserted", isOn: $s.continueDiscs)
                Toggle("Analyse each audiobook disc for chapters once it's ripped", isOn: $s.listenWhileRipping)
                    .help("While the next disc rips, the Mac's speech recognition hears the last one for chapter headings, "
                          + "so Find Chapters has them ready when the set is in")
            } header: {
                Text("Importing")
            } footer: {
                Text("Discs are ripped as audiobooks, in the audiobook quality unless Apple Lossless is on, and sets of discs are looked up in the catalogues.")
                    .font(.caption)
                    .foregroundStyle(.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section {
                LabeledContent("A server's CD drive") {
                    Button(RemoteCD.shared.server == nil ? "Set Up in Services…" : "Settings in Services…") { tab = "Services" }
                }
            }
            Section {
                LabeledContent {
                    Button("Start Drive Watcher") { DriveWatcher.relaunch(headless: true) }
                        .disabled(DocumentRegistry.shared.library.busy)
                        .help(DocumentRegistry.shared.library.busy ? "Wait until the current work is done"
                              : "Quit the app and keep watching the drive from the menu bar")
                } label: {
                    Label("Rip every disc without the window", systemImage: "opticaldiscdrive")
                }
            } header: {
                Text("Drive Watcher")
            } footer: {
                Text("Runs without the window and rips every audio CD that goes in: it looks the disc up, rips it into the library (the next disc of a set into the same book) and ejects it. A disc in the menu bar shows what it is doing; its settings are on a page in your browser at \(DriveWatcher.shared.address), which only this Mac can open.")
                    .font(.caption)
                    .foregroundStyle(.secondaryText)
            }
            if readers.count > 1 {
                Section {
                    Picker("Read discs with", selection: Binding(
                        get: { readers.contains { $0.id == s.discReader } ? s.discReader : readers[0].id },
                        set: { s.discReader = $0 })) {
                        ForEach(readers, id: \.id) { Text($0.name).tag($0.id) }
                    }
                }
            }
            PluginSwitches(section: .cds, title: "Reading and checking discs",
                           note: "A feature that is off is left out of every import; its settings are kept for when it is on again.")
        }
        .formStyle(.grouped)
    }

    private var readers: [any DiscReader] { Plugins.shared.enabled((any DiscReader).self) }
}

struct SettingsView: View {
    @Bindable private var s = AppSettings.shared
    /// The tab last shown (also set by `--settings-tab` for pictures of Settings).
    @AppStorage("settingsTab") private var tab = "General"
    private let sounds = [AppSettings.twoToneChime, AppSettings.shortChime, AppSettings.noSound] + AppSettings.availableSounds()

    // Every switch in Settings is green when on and grey when off; the style is set on each
    // pane, as on the TabView it would restyle the toolbar's tab buttons too.
    var body: some View {
        TabView(selection: $tab) {
            Tab("General", systemImage: "gearshape", value: "General") {
            Form {
                LibraryFolderSection()
                Section("Added files") {
                    Picker("Name added files by", selection: $s.fileNameStyle) {
                        ForEach(FileNameStyle.allCases) { Text($0.title).tag($0) }
                    }
                    Toggle("Split added files at their own chapter marks", isOn: $s.useFileChapters)
                        .help("A file that already has chapters (like an M4B) becomes one chapter per mark, named as in the file")
                }
                Section("Tags and file names") {
                    Picker("Write the author as", selection: $s.authorSlot) {
                        ForEach(TagSlot.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Write the narrator as", selection: $s.narratorSlot) {
                        ForEach(TagSlot.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Name one-file-per-chapter files by", selection: $s.perChapterPartNames) {
                        ForEach(PerChapterPartNames.allCases) { Text($0.title).tag($0) }
                    }
                }
                Section("Pictures") {
                    Picker("Scale covers and chapter pictures down to", selection: $s.largestPicture) {
                        ForEach(PictureSize.choices, id: \.self) { size in
                            Text(verbatim: size == 0 ? "Keep Them as They Are" : "\(size) × \(size) at Most").tag(size)
                        }
                    }
                    .help("Larger pictures are scaled down, keeping their shape, when they are added; 1500 is plenty for players and phones")
                    ColorPicker("Behind chapter pictures",
                                selection: Binding(get: { Color(nsColor: s.chapterArtBackground) },
                                                   set: { s.chapterArtBackground = NSColor($0) }),
                                supportsOpacity: false)
                }
                Section {
                    Picker("What it was made from", selection: $s.sourceCleanup) {
                        ForEach(SourceCleanup.allCases) { Text($0.title).tag($0) }
                    }
                } header: {
                    Text("Once an audiobook is made")
                } footer: {
                    Text(Self.cleanupNote(s.sourceCleanup))
                        .font(.caption)
                        .foregroundStyle(.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // Only the servers whose settings are filled in can be sent to; the rest are set up in Services.
                Section {
                    let servers = LibraryDocument.readyServers
                    ForEach(servers, id: \.id) { server in
                        Toggle("Send it to \(server.name)", isOn: Binding(get: { Plugins.shared.isOn(server) }, set: { Plugins.shared.setOn(server, $0) }))
                    }
                    if servers.isEmpty {
                        LabeledContent("No server is set up yet") {
                            Button("Set Up in Services…") { tab = "Services" }
                        }
                    } else if !LibraryDocument.serversSentTo.isEmpty {
                        Picker("Once it is sent", selection: $s.afterSending) {
                            ForEach(AfterSending.allCases) { Text($0.title).tag($0) }
                        }
                    }
                } header: {
                    Text("Send new audiobooks to a server")
                } footer: {
                    if !LibraryDocument.serversSentTo.isEmpty {
                        Text(LibraryDocument.sentNote(s.afterSending))
                            .font(.caption)
                            .foregroundStyle(.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                PluginSwitches(section: .general, title: "Features")
                Section {
                    Toggle("Check for a new version once a day", isOn: $s.checkForUpdates)
                } header: {
                    Text("Updates")
                } footer: {
                    Text("GitHub is asked for the latest version. Nothing about you or your books is sent.")
                        .font(.caption)
                        .foregroundStyle(.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .formStyle(.grouped)
            .toggleStyle(GreenSwitchStyle())
            }

            Tab("Output", systemImage: "folder", value: "Output") {
            Form {
                Section {
                    Toggle("Put each book in folders of its own", isOn: $s.organizeFolders)
                    NamePatternField(title: "Folders", pattern: $s.folderPattern, standard: NamePattern.standardFolders, forFiles: false)
                        .disabled(!s.organizeFolders)
                    NamePatternField(title: "File names", pattern: $s.fileNamePattern, standard: NamePattern.standardFile, forFiles: true)
                } header: {
                    Text("Folders and file names")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Inside the folder chosen below, for example: \(NamePattern.example(folders: s.organizeFolders ? s.folders : nil, files: s.fileNames))")
                        Text(NamePattern.howTo)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                }
                Section {
                    Toggle("Level the volume of new books", isOn: $s.levelVolume)
                } footer: {
                    Text("Every disc and file of a book brought to \(Int(Loudness.target)) LUFS when it is created, so the reader doesn't get louder or quieter between discs. Each file's loudness is measured once. A book can choose otherwise in Audiobook Options; levelled books are always encoded again.")
                        .font(.caption)
                        .foregroundStyle(.secondaryText)
                }
                Section("Audiobooks (M4B)") {
                    locationPicker("Audiobooks go to", location: $s.audiobookLocation, path: $s.audiobookPath, allowMusicMedia: false)
                }
                Section("After creating") {
                    // Apps on this Mac (Books); servers are in Services.
                    ForEach(Plugins.registry.plugins((any OutputTarget).self).filter { $0.section != .services }, id: \.id) { target in
                        Toggle(isOn: Binding(get: { Plugins.shared.isOn(target) }, set: { Plugins.shared.setOn(target, $0) })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(target.name)
                                Text(target.summary).font(.caption).foregroundStyle(.secondaryText)
                            }
                        }
                    }
                }
                PluginSettingsSections(section: .output, grouped: true)
            }
            .formStyle(.grouped)
            .toggleStyle(GreenSwitchStyle())
            }

            Tab("Services", systemImage: "server.rack", value: "Services") {
                ServicesSettings().toggleStyle(GreenSwitchStyle())
            }

            Tab("Notifications", systemImage: "bell.badge", value: "Notifications") {
            Form {
                Section {
                    notifyToggle("An audiobook is made", $s.notifyCreated)
                    notifyToggle("A CD is imported, in this Mac's drive or the server's", $s.notifyAfterCD)
                    notifyToggle("Chapters are found by listening", $s.notifyHeard)
                    notifyToggle("Added books are prepared", $s.notifyPrepared)
                    notifyToggle("Books are sent to a server", $s.notifySent)
                } header: {
                    Text("Show a notification when")
                } footer: {
                    Text("For work that can take a while, so you can be away from the Mac meanwhile.")
                        .font(.caption)
                        .foregroundStyle(.secondaryText)
                }
                Section {
                    soundPicker("When an audiobook is made", selection: $s.createdSound)
                    soundPicker("When a disc or files are added", selection: $s.addedSound)
                } header: {
                    Text("Sounds")
                } footer: {
                    Text("Add your own short sounds to the Sounds folder in your Library folder to see them here.")
                        .font(.caption)
                        .foregroundStyle(.secondaryText)
                }
                if s.notifiesAnything {
                    if let problem = Notifier.shared.problem {
                        Label(problem, systemImage: "exclamationmark.triangle.fill")
                            .symbolRenderingMode(.multicolor)
                            .font(.callout)
                    } else if s.notificationsDenied {
                        LabeledContent {
                            Button("Open Notification Settings…") { Notifier.openSystemSettings() }
                        } label: {
                            Label("macOS has notifications turned off for SonusLibri.", systemImage: "exclamationmark.triangle.fill")
                                .symbolRenderingMode(.multicolor)
                                .font(.callout)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .toggleStyle(GreenSwitchStyle())
            .onAppear { if s.notifiesAnything { Notifier.shared.requestPermission() } }
            }

            Tab("Metadata", systemImage: "magnifyingglass", value: "Metadata") {
                BookInfoSettings().toggleStyle(GreenSwitchStyle())
            }

            Tab("CDs", systemImage: "opticaldisc", value: "CDs") {
                DiscLookupSettings().toggleStyle(GreenSwitchStyle())
            }

            Tab("AI Models", systemImage: "waveform", value: "AI Models") {
                AIModelsSettings()
            }
        }
        // Each tab's help button, and the tab for Help → SonusLibri Help while Settings is in front.
        .settingsHelp(tab)
        .focusedSceneValue(\.settingsTab, tab)
        // The Sounds tab became Notifications, and Book Info Metadata.
        .onAppear {
            if tab == "Sounds" { tab = "Notifications" }
            if tab == "Book Info" { tab = "Metadata" }
        }
        // Each pane is as tall as what it holds; the long ones scroll.
        // Wide enough for all seven tabs in the toolbar, without an overflow menu.
        .frame(width: 800, height: tab == "Notifications" ? 430 : tab == "Output" ? 540 : 620)
    }

    /// What the chosen way of clearing a made book's sources does, in full.
    static func cleanupNote(_ choice: SourceCleanup) -> String {
        let what = "A book's working audio is its ripped CD tracks, or the library's copies of files you added. The book itself stays in the library as the audiobook you made (sidebar → Audiobooks), so it can still be sent to a server."
        switch choice {
        case .ask:
            return "When an audiobook is made, you are asked whether to clear the book's working audio and, for added files, whether to move them to the Trash too. " + what
        case .keep:
            return "Books keep their working audio after they are made, so they can be changed and made again. " + what
        case .removeFromLibrary:
            return "Once an audiobook is made, its working audio goes to the Trash when the app quits (Undo brings it back until then). The files you added stay where they were. " + what
        case .removeAndTrashOriginals:
            return "Once an audiobook is made, its working audio is cleared, and the files it was added from (your MP3s, for example) are moved to the Trash at once. You can put them back from the Trash. " + what
        }
    }

    private func locationPicker(_ title: String, location: Binding<OutputLocation>, path: Binding<String>, allowMusicMedia: Bool) -> some View {
        VStack(alignment: .leading) {
            Picker(title, selection: Binding(get: { location.wrappedValue }, set: { value in
                if value == .path {
                    FolderPanel.choose { url in
                        path.wrappedValue = url.path
                        location.wrappedValue = .path
                    }
                } else {
                    location.wrappedValue = value
                }
            })) {
                if allowMusicMedia { Text(OutputLocation.musicMedia.title).tag(OutputLocation.musicMedia) }
                Text(OutputLocation.ask.title).tag(OutputLocation.ask)
                Text(location.wrappedValue == .path && !path.wrappedValue.isEmpty
                     ? (path.wrappedValue as NSString).abbreviatingWithTildeInPath : OutputLocation.path.title)
                    .tag(OutputLocation.path)
            }
        }
    }

    /// One kind of notification; switching one on asks macOS for permission, when not asked yet.
    private func notifyToggle(_ title: String, _ on: Binding<Bool>) -> some View {
        Toggle(title, isOn: on)
            .onChange(of: on.wrappedValue) { if on.wrappedValue { Notifier.shared.requestPermission() } }
    }

    private func soundPicker(_ title: String, selection: Binding<String>) -> some View {
        Picker(title, selection: Binding(get: { selection.wrappedValue }, set: { selection.wrappedValue = $0; s.play($0) })) {
            ForEach(sounds, id: \.self) { Text($0).tag($0) }
        }
    }
}
