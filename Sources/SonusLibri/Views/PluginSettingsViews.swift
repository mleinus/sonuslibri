import SwiftUI
import AudiobookCore
import PlatformMac
import CDPlugins
import ServerPlugins

/// The settings of the plugins that belong in one Settings tab, each under its name. Each
/// plugin describes its settings (PluginSetting); this draws them. Plugins that are off, or
/// have nothing to set, aren't shown here. Used where a tab's plugins have no switch of their
/// own there (Output's apps are switched under After creating).
struct PluginSettingsSections: View {
    let section: SettingsSection
    /// In a grouped form each plugin is a form section; otherwise a block under a divider.
    var grouped = false
    private var plugins: Plugins { .shared }

    var body: some View {
        let shown = plugins.enabled((any AudiobookPlugin).self).filter { $0.section == section && !$0.settings.isEmpty }
        ForEach(shown, id: \.id) { plugin in
            if grouped {
                Section {
                    ForEach(plugin.settings) { PluginSettingRow(plugin: plugin, setting: $0, grouped: true) }
                } header: {
                    Text(plugin.name)
                } footer: {
                    Text(plugin.summary).font(.caption).foregroundStyle(.secondaryText)
                }
            } else {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text(plugin.name).font(.headline)
                    Text(plugin.summary).font(.callout).foregroundStyle(.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(plugin.settings) { PluginSettingRow(plugin: plugin, setting: $0) }
                }
            }
        }
    }
}

/// One plugin setting, as its kind asks: a switch, a menu, a number, a text field, or the
/// plugin's own view.
struct PluginSettingRow: View {
    let plugin: any AudiobookPlugin
    let setting: PluginSetting
    /// In a grouped form (label left, control right) titles carry no colon.
    var grouped = false

    private var title: String {
        grouped && setting.title.hasSuffix(":") ? String(setting.title.dropLast()) : setting.title
    }

    var body: some View {
        let values = plugin.stored
        let key = setting.key
        Group {
            switch setting.kind {
            case .toggle:
                Toggle(title, isOn: binding(get: { values.bool(key) }, set: { values.set($0, key) }))
            case .choice(let options, _):
                Picker(title, selection: binding(get: { values.string(key) }, set: { values.set($0, key) })) {
                    ForEach(options, id: \.value) { Text($0.label).tag($0.value) }
                }
                .frame(maxWidth: 420)
            case .number(let range, let step, _, let unit):
                let value = binding(get: { values.number(key) }, set: { values.set($0, key) })
                Stepper("\(title) \(value.wrappedValue.formatted()) \(unit)", value: value, in: range, step: step)
            case .text(_, let prompt):
                TextField(title, text: binding(get: { values.string(key) }, set: { values.set($0, key) }),
                          prompt: Text(prompt))
                    .frame(maxWidth: 420)
            case .custom:
                CustomPluginSettings.view(plugin: plugin, setting: setting)
            }
        }
        .help(setting.help)
    }

    /// A binding that tells the window a plugin setting changed, so it is drawn again.
    private func binding<T>(get: @escaping () -> T, set: @escaping (T) -> Void) -> Binding<T> {
        Binding(get: { _ = Plugins.shared.revision; return get() }, set: { set($0); Plugins.shared.changed() })
    }
}

/// Views for plugin settings drawn by the app rather than from their description (lists and
/// the like). A plugin with a `.custom` setting registers its view here.
enum CustomPluginSettings {
    @ViewBuilder static func view(plugin: any AudiobookPlugin, setting: PluginSetting) -> some View {
        switch (plugin.id, setting.key) {
        case ("disc-databases", "services"): DiscServicesEditor()
        case ("accuraterip", "offsets"): DriveOffsetsEditor()
        // In Settings' grouped form, labels carry no colon.
        default:
            if let server = plugin as? HomeServerTarget {
                HomeServerSettingView(target: server, key: setting.key, title: String(setting.title.trimmingSuffix(":")))
            } else {
                Text("\(setting.title): no view for this setting in this app.").foregroundStyle(.secondaryText)
            }
        }
    }
}

private extension String {
    func trimmingSuffix(_ suffix: String) -> Substring { hasSuffix(suffix) ? dropLast(suffix.count) : Substring(self) }
}

/// One home server in Settings → Services: its settings shown from the start, a check that
/// the address and key work, and the switch that sends each new audiobook there, which turns
/// on once what it needs is filled in.
struct HomeServerSettings: View {
    let target: HomeServerTarget
    @ViewState private var checking = false
    @ViewState private var result: (ok: Bool, text: String)?
    private var plugins: Plugins { .shared }

    var body: some View {
        let _ = plugins.revision
        let on = plugins.isOn(target)
        let missing = target.missing
        Section {
            ForEach(target.settings.filter { shown($0.key) }) { PluginSettingRow(plugin: target, setting: $0, grouped: true) }
            HStack {
                Button("Check Connection", action: check)
                    .disabled(checking || (target.address.isEmpty && target.folder.isEmpty))
                    .help(target.address.isEmpty ? "Checks that the library folder is there" : "Asks \(target.name) whether the address and \(target.server.tokenName) work")
                if checking { ProgressView().controlSize(.small) }
                if let result {
                    Label(result.text, systemImage: result.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(result.ok ? .green : .orange)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Toggle(isOn: Binding(get: { on }, set: { plugins.setOn(target, $0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Send each new audiobook here")
                    if let missing {
                        Text(on ? "Fill in \(missing): until then nothing is sent." : "Fill in \(missing) to switch it on.")
                            .font(.caption).foregroundStyle(on ? AnyShapeStyle(Color.warningText) : AnyShapeStyle(.secondaryText))
                    } else {
                        Text("Books made before can be sent from the library: select them and click Send in the toolbar, or right-click them → Send to \(target.name).")
                            .font(.caption).foregroundStyle(.secondaryText).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .disabled(missing != nil && !on)
        } header: {
            ServiceHeader(service: target)
        } footer: {
            Text(target.summary).font(.caption).foregroundStyle(.secondaryText)
        }
    }

    /// Audiobookshelf asks for a library when it uploads and for a folder when it copies.
    private func shown(_ key: String) -> Bool {
        switch key {
        case "library": return target.uploads
        case "folder": return !target.uploads
        default: return true
        }
    }

    private func check() {
        checking = true
        result = nil
        let target = self.target
        let token = target.address.isEmpty ? nil : HomeServerToken.read(target.server)
        Task {
            do {
                let found = try await target.checkConnection(token: token)
                if target.uploads, !found.folders.isEmpty {
                    HomeServerLibraries.found[target.server] = found.folders
                    if target.shelfFolder.map(found.folders.contains) != true { target.setShelfFolder(found.folders[0]) }
                    Plugins.shared.changed()
                }
                result = (found.ok, found.summary)
            } catch {
                result = (false, error.localizedDescription.prefix(1).uppercased() + error.localizedDescription.dropFirst())
            }
            checking = false
        }
    }
}

/// The book libraries each server listed when its connection was last checked, while the app runs.
enum HomeServerLibraries {
    static var found: [HomeServer: [ShelfFolder]] = [:]
}

/// A home server setting the app draws itself: the library folder, the key, the library.
struct HomeServerSettingView: View {
    let target: HomeServerTarget
    let key: String
    let title: String

    var body: some View {
        switch key {
        case "folder": HomeServerFolderPicker(target: target, title: title)
        case "token": HomeServerTokenField(server: target.server, title: title)
        case "library": HomeServerLibraryPicker(target: target, title: title)
        default: EmptyView()
        }
    }
}

/// The library folder a home server reads: shown, and chosen in an open panel.
struct HomeServerFolderPicker: View {
    let target: HomeServerTarget
    let title: String

    var body: some View {
        let folder = { _ = Plugins.shared.revision; return target.folder }()
        LabeledContent(title) {
            HStack {
                Text(folder.isEmpty ? "Not chosen" : (folder as NSString).abbreviatingWithTildeInPath)
                    .foregroundStyle(folder.isEmpty ? .secondary : .primary)
                    .lineLimit(1).truncationMode(.middle)
                    .help(folder)
                Button("Choose…") {
                    FolderPanel.choose(message: "Choose the folder \(target.name)'s audiobook library reads.") { url in
                        target.setFolder(url.path)
                        Plugins.shared.changed()
                    }
                }
            }
        }
    }
}

/// The Audiobookshelf library uploads go to: the one chosen, or those Check Connection listed.
struct HomeServerLibraryPicker: View {
    let target: HomeServerTarget
    let title: String

    var body: some View {
        let chosen = { _ = Plugins.shared.revision; return target.shelfFolder }()
        let listed = HomeServerLibraries.found[target.server] ?? []
        let options = listed + (chosen.map { listed.contains($0) ? [] : [$0] } ?? [])
        if options.isEmpty {
            LabeledContent(title) {
                Text("Check Connection lists them").foregroundStyle(.secondaryText)
            }
        } else {
            Picker(title, selection: Binding(get: { chosen }, set: { target.setShelfFolder($0); Plugins.shared.changed() })) {
                ForEach(options, id: \.self) { Text($0.label).tag(Optional($0)) }
            }
        }
    }
}

/// A home server's key: typed or pasted, then kept in the keychain. A kept key is never shown
/// again, only replaced or removed.
struct HomeServerTokenField: View {
    let server: HomeServer
    let title: String
    @ViewState private var entry = ""
    @ViewState private var failed = false

    var body: some View {
        let saved = { _ = Plugins.shared.revision; return HomeServerToken.isSaved(server) }()
        LabeledContent(title) {
            HStack {
                SecureField(title, text: $entry, prompt: Text(saved ? "Kept in the keychain" : "Paste it here"))
                    .labelsHidden()
                    .frame(maxWidth: 260)
                    .onSubmit(save)
                Button("Save", action: save).disabled(entry.trimmingCharacters(in: .whitespaces).isEmpty)
                if saved {
                    Button("Remove") {
                        HomeServerToken.save("", for: server)
                        Plugins.shared.changed()
                    }
                }
            }
        }
        if failed {
            Text("It couldn't be kept in the keychain.").font(.caption).foregroundStyle(.problemText)
        }
    }

    private func save() {
        guard !entry.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        failed = !HomeServerToken.save(entry, for: server)
        entry = ""
        Plugins.shared.changed()
    }
}

/// The AccurateRip plugin's read offset for each drive: the drives connected now (checked at
/// every start, DriveCheck) and those used before, each changeable for a drive AccurateRip
/// doesn't list.
struct DriveOffsetsEditor: View {
    private let plugin = AccurateRipCheck()
    @ViewState private var offsets: [String: Int] = AccurateRipCheck().offsets
    private var connected: [DriveCheck.Drive] { AppSettings.shared.drives }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Drives connected now:").font(.callout)
                Spacer()
                Button("Look Up Again") { DriveCheck.run(again: true) }
                    .controlSize(.small)
                    .disabled(connected.contains { $0.state == .lookingUp })
                    .help("Check which drives are connected and look their offsets up on accuraterip.com")
            }
            if connected.isEmpty {
                Text("No CD drive is connected. Drives are checked each time the app starts and when a disc goes in.")
                    .font(.caption).foregroundStyle(.secondaryText).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(connected) { drive in
                row(drive.name, note: drive.note)
            }
            let others = offsets.keys.filter { name in !connected.contains { $0.name == name } }.sorted()
            if !others.isEmpty {
                Text("Used before:").font(.callout).padding(.top, 4)
                ForEach(others, id: \.self) { row($0, note: nil) }
            }
            Text("Read offsets are in samples. A drive's is looked up once and remembered.")
                .font(.caption).foregroundStyle(.secondaryText)
        }
        .onChange(of: offsets) {
            for drive in Set(plugin.offsets.keys).union(offsets.keys) where plugin.offsets[drive] != offsets[drive] {
                plugin.setOffset(offsets[drive], for: drive)
            }
        }
        // A lookup that finishes while Settings is open shows at once.
        .onChange(of: connected) { offsets = plugin.offsets }
        .onAppear { offsets = plugin.offsets }
    }

    private func row(_ drive: String, note: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text(drive).lineLimit(1)
                if let note { Text(note).font(.caption).foregroundStyle(.secondaryText) }
            }
            Spacer()
            TextField("Read offset of \(drive)", value: Binding(get: { offsets[drive] }, set: { offsets[drive] = $0 }), format: .number,
                      prompt: Text("?"))
                .labelsHidden()
                .frame(width: 70)
                .multilineTextAlignment(.trailing)
            Button { offsets[drive] = nil } label: { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless)
                .disabled(offsets[drive] == nil)
                .help("Forget it: it is looked up again at the next start")
                .accessibilityLabel("Forget the offset of \(drive)")
        }
    }
}

/// The features of one Settings tab under one heading, each with its switch and, while it is
/// on, its own settings under it. Every feature is on until it is turned off here; one that is
/// off is left out everywhere, its settings kept for when it is on again. Where made audiobooks
/// go is switched in Output and Services, and the Mac's own speech recognition has no switch.
struct PluginSwitches: View {
    let section: SettingsSection
    let title: String
    var note: String?
    private var plugins: Plugins { .shared }

    var body: some View {
        let shown = Self.shown.filter { $0.section == section }
        if !shown.isEmpty {
            Section {
                ForEach(shown, id: \.id) { plugin in
                    PluginSwitch(plugin: plugin)
                    if plugins.isOn(plugin) {
                        ForEach(plugin.settings) { PluginSettingRow(plugin: plugin, setting: $0, grouped: true).padding(.leading, 20) }
                    }
                }
            } header: {
                Text(title)
            } footer: {
                if let note {
                    Text(note).font(.caption).foregroundStyle(.secondaryText).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// The plugins that get a switch.
    static var shown: [any AudiobookPlugin] {
        Plugins.registry.all.filter { !($0 is any OutputTarget) && !($0 is any SpeechRecogniser) }
    }
}

/// One feature's switch: its name and what it does. One added to the app also says its version
/// and who made it; the app's own don't need to.
struct PluginSwitch: View {
    let plugin: any AudiobookPlugin
    private var plugins: Plugins { .shared }

    var body: some View {
        Toggle(isOn: Binding(get: { plugins.isOn(plugin) }, set: { plugins.setOn(plugin, $0) })) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(plugin.name)
                    if !plugin.isAppsOwn {
                        Text(plugin.version).font(.caption).foregroundStyle(.secondaryText).monospacedDigit()
                    }
                    if let url = plugin.sourceURL {
                        Link(destination: url) { Image(systemName: "arrow.up.forward.square") }
                            .font(.caption)
                            .accessibilityLabel("Source of \(plugin.name)")
                            .help("Its source: \(url.absoluteString)")
                    }
                }
                Text(([plugin.summary] + (plugin.isAppsOwn ? [] : ["by \(plugin.author)"])).joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .help("\(plugin.about)\n\n\(plugin.name) \(plugin.version) by \(plugin.author)")
    }
}

/// The Disc Databases plugin's setting: the services a CD is looked up on, tried from the top.
struct DiscServicesEditor: View {
    private let plugin = DiscDatabasesPlugin()
    @ViewState private var services: [DiscService] = DiscDatabasesPlugin().services
    @ViewState private var selection: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("An inserted CD is looked up on these services from the top; when one doesn't know the disc or doesn't answer, the next is tried.")
                .font(.callout)
                .foregroundStyle(.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            List(selection: $selection) {
                ForEach($services) { $service in
                    HStack {
                        Toggle("Use \(service.name)", isOn: $service.enabled).labelsHidden()
                        VStack(alignment: .leading, spacing: 1) {
                            Text(service.name.isEmpty ? "Untitled Service" : service.name)
                            Text("\(service.kind.rawValue) · \(service.address)")
                                .font(.caption)
                                .foregroundStyle(.secondaryText)
                                .lineLimit(1)
                        }
                    }
                    .tag(service.id)
                }
                .onMove { services.move(fromOffsets: $0, toOffset: $1) }
            }
            .frame(height: 124)
            HStack(spacing: 6) {
                Menu {
                    ForEach(DiscService.Kind.allCases) { kind in
                        Button("\(kind.rawValue) Server") {
                            let service = DiscService(kind: kind, name: "New \(kind.rawValue) Server", address: kind.exampleAddress)
                            services.append(service)
                            selection = service.id
                        }
                    }
                } label: { Label("Add a Service", systemImage: "plus").labelStyle(.iconOnly) }
                .fixedSize()
                .help("Add a lookup service")
                Button { services.removeAll { $0.id == selection }; selection = nil } label: { Label("Remove the selected service", systemImage: "minus").labelStyle(.iconOnly) }
                    .disabled(selection == nil)
                    .help("Remove the selected service")
                Button { move(-1) } label: { Label("Try it earlier", systemImage: "arrow.up").labelStyle(.iconOnly) }
                    .disabled(index == nil || index == 0)
                    .help("Try it earlier")
                Button { move(1) } label: { Label("Try it later", systemImage: "arrow.down").labelStyle(.iconOnly) }
                    .disabled(index == nil || index == services.count - 1)
                    .help("Try it later")
                Spacer()
                Button("Restore Defaults") { services = DiscService.defaults; selection = nil }
            }
            if let i = index {
                Form {
                    Picker("Kind:", selection: $services[i].kind) {
                        ForEach(DiscService.Kind.allCases) { Text($0.rawValue).tag($0) }
                    }
                    TextField("Name:", text: $services[i].name)
                    TextField("Address:", text: $services[i].address, prompt: Text(services[i].kind.exampleAddress))
                    if services[i].kind == .cddb {
                        TextField("Greeting email:", text: $services[i].greeting, prompt: Text("Optional"))
                        Text("Some CDDB servers, like gnudb, only answer when the greeting carries an email address. It is sent to this server only; left blank, a generic greeting is sent.")
                            .font(.caption)
                            .foregroundStyle(.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .formStyle(.columns)
            }
        }
        .onChange(of: services) { plugin.setServices(services) }
    }

    private var index: Int? { services.firstIndex { $0.id == selection } }

    private func move(_ by: Int) {
        guard let i = index, services.indices.contains(i + by) else { return }
        services.swapAt(i, i + by)
    }
}
