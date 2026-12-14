import AppKit
import SwiftUI

/// The guide's sections that help opens at, by what is on screen.
enum HelpTopic {
    static let library = "library.md#cards-and-the-list"
    static let book = "library.md#a-books-page"
    static let queue = "making-audiobooks.md#queue"
    static let shortcuts = "shortcuts.md"
    static let troubleshooting = "troubleshooting.md"

    /// What the library window shows.
    static func context(_ doc: LibraryDocument) -> String {
        doc.showsQueue ? queue : doc.openBookID != nil ? book : library
    }

    /// A Settings tab: the section of settings.md with the tab's name.
    static func settings(_ tab: String) -> String {
        HelpGuide.bundled?.section(page: "settings.md", titled: tab)?.id ?? "settings.md"
    }

    /// A sheet of the library window.
    static func sheet(_ sheet: WindowSheet) -> String {
        switch sheet {
        case .moreInfo: "metadata.md#more-info"
        case .findInfo: "metadata.md#fetch-metadata"
        case .fetchChapters: "chapters.md#fetch-chapters"
        case .chooseCover: "metadata.md#covers"
        case .audiobookOptions: "making-audiobooks.md#audiobook-options"
        case .rename: "chapters.md#rename-chapters"
        case .review: "adding-and-reviewing.md#review"
        case .pauses: "chapters.md#find-chapters-from-pauses-mac"
        case .checkup: "adding-and-reviewing.md#check-library"
        case .importCD: "cds.md#import-cd"
        }
    }
}

/// Where a reader of the guide is: the section shown, the way back, and a search.
@MainActor @Observable
final class HelpNavigator {
    var topic: String
    var back: [String] = []
    var query = ""
    /// A heading inside the section to scroll to, when a link pointed at one.
    var heading: String?

    init(_ topic: String) {
        self.topic = HelpGuide.bundled?.section(topic)?.id ?? topic
        heading = HelpGuide.split(topic).anchor
    }

    var canGoBack: Bool { !query.isEmpty || !back.isEmpty }

    func go(_ id: String) {
        let section = HelpGuide.bundled?.section(id)
        let to = section?.id ?? id
        if to != topic { back.append(topic) }
        topic = to
        let anchor = HelpGuide.split(id).anchor
        heading = anchor == HelpGuide.split(to).anchor ? nil : anchor
        query = ""
    }

    func goBack() {
        if !query.isEmpty { query = ""; return }
        guard let last = back.popLast() else { return }
        topic = last
        heading = nil
    }
}

/// Help in the library window's side panel, where the book's details are otherwise.
@MainActor @Observable
final class HelpState {
    static let shared = HelpState()
    var shown = false
    let navigator = HelpNavigator(HelpTopic.library)

    func open(_ topic: String) {
        if !shown { navigator.back = [] }
        navigator.go(topic)
        shown = true
    }
}

/// The guide: search, the way back and the pages at the top, the section below.
struct HelpReader: View {
    @Bindable var navigator: HelpNavigator
    private let guide = HelpGuide.bundled

    var body: some View {
        VStack(spacing: 0) {
            if let guide {
                VStack(alignment: .leading, spacing: 8) {
                    HelpSearchField(text: $navigator.query)
                        .frame(height: 28)
                    HStack(spacing: 6) {
                        Button { navigator.goBack() } label: { Image(systemName: "chevron.backward") }
                            .buttonStyle(.borderless)
                            .disabled(!navigator.canGoBack)
                            .help("Back")
                            .accessibilityLabel("Back")
                        Menu(pageTitle(guide)) {
                            ForEach(guide.pages) { page in
                                if let first = page.sections.first {
                                    Button(page.title) { navigator.go(first.id) }
                                }
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .font(.headline)
                        .help("The guide's pages")
                        Spacer()
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 8)
                Divider()
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            if navigator.query.trimmingCharacters(in: .whitespaces).isEmpty {
                                section(guide)
                            } else {
                                hits(guide)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .id("top")
                    }
                    .task(id: navigator.topic + (navigator.heading ?? "") + navigator.query) {
                        proxy.scrollTo(navigator.heading ?? "top", anchor: .top)
                    }
                }
            } else {
                ContentUnavailableView("No Help in This Copy", systemImage: "questionmark.circle",
                                       description: Text("The guide wasn't put in when this copy of SonusLibri was built."))
            }
        }
        .tint(.linkText)
        .environment(\.openURL, OpenURLAction { url in
            guard url.scheme == "help" else { return .systemAction }
            navigator.go(String(url.absoluteString.dropFirst("help:".count)))
            return .handled
        })
    }

    private func pageTitle(_ guide: HelpGuide) -> String {
        guide.section(navigator.topic).flatMap(guide.page(of:))?.title ?? "Help"
    }

    @ViewBuilder private func section(_ guide: HelpGuide) -> some View {
        if let section = guide.section(navigator.topic) {
            Text(section.title)
                .font(.title2.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
            HelpBlocks(blocks: section.blocks)
            let others = guide.page(of: section)?.sections.filter { $0.id != section.id } ?? []
            if !others.isEmpty, let page = guide.page(of: section) {
                VStack(alignment: .leading, spacing: 6) {
                    Divider().padding(.bottom, 4)
                    Text("More in \(page.title)").font(.headline)
                    ForEach(others) { other in
                        Button(other.title) { navigator.go(other.id) }
                            .buttonStyle(.link)
                    }
                }
                .padding(.top, 10)
            }
        }
    }

    @ViewBuilder private func hits(_ guide: HelpGuide) -> some View {
        let query = navigator.query.trimmingCharacters(in: .whitespaces)
        let found = guide.search(query)
        Text(found.isEmpty ? "Nothing in the guide mentions “\(query)”." : found.count == 1 ? "1 section mentions “\(query)”" : "\(found.count) sections mention “\(query)”")
            .foregroundStyle(.secondaryText)
        ForEach(found) { hit in
            Button { navigator.go(hit.section.id) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(hit.section.title).fontWeight(.semibold)
                    Text("\(guide.page(of: hit.section)?.title ?? "") · \(hit.snippet)")
                        .font(.callout)
                        .foregroundStyle(.secondaryText)
                        .lineLimit(3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// A section's paragraphs, lists, settings and keys.
struct HelpBlocks: View {
    let blocks: [HelpGuide.Block]

    var body: some View {
        ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
            switch block {
            case .heading(let text, let anchor):
                Text(text).font(.headline).padding(.top, 8).id(anchor)
            case .paragraph(let text):
                Text(Self.styled(text)).fixedSize(horizontal: false, vertical: true)
            case .list(let items, let numbered):
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(numbered ? "\(i + 1)." : "•").foregroundStyle(.secondaryText).monospacedDigit()
                            Text(Self.styled(item)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            case .options(let rows):
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(rows, id: \.self) { row in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Self.styled(row.name)).fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
                            ForEach(row.about, id: \.self) { said in
                                Text(Self.styled(said)).foregroundStyle(.secondaryText).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            case .code(let text):
                Text(text)
                    .font(.system(.callout, design: .monospaced))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary.opacity(0.5)))
            }
        }
    }

    static func styled(_ markdown: String) -> AttributedString {
        (try? AttributedString(markdown: markdown, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(markdown)
    }
}

/// The system's search field, which a side panel can't get from `.searchable`.
struct HelpSearchField: NSViewRepresentable {
    @Binding var text: String

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = "Search Help"
        field.controlSize = .large
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        if field.stringValue != text { field.stringValue = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        let text: Binding<String>
        init(text: Binding<String>) { self.text = text }
        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSSearchField { text.wrappedValue = field.stringValue }
        }
    }
}

/// A sheet's help button: the sheet keeps its window busy, so its help opens beside the
/// button rather than in the window's side panel.
struct HelpButton: View {
    let topic: String
    @ViewState private var shown = false

    var body: some View {
        HelpLink { shown = true }
            .help("Help for this window")
            .popover(isPresented: $shown, arrowEdge: .top) { HelpPopover(topic: topic) }
    }
}

private struct HelpPopover: View {
    @ViewState private var navigator: HelpNavigator

    init(topic: String) { _navigator = ViewState(initialValue: HelpNavigator(topic)) }

    var body: some View {
        HelpReader(navigator: navigator).frame(width: 400, height: 520)
    }
}

/// A Settings tab's help button, at the tab's lower edge: it opens help at the tab in the
/// library window's side panel.
struct SettingsHelp: ViewModifier {
    let tab: String
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Spacer()
                HelpLink {
                    HelpState.shared.open(HelpTopic.settings(tab))
                    openWindow(id: "library")
                }
                .help("Help for \(tab) settings")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }
}

extension View {
    func settingsHelp(_ tab: String) -> some View { modifier(SettingsHelp(tab: tab)) }
}

struct SettingsTabKey: FocusedValueKey {
    typealias Value = String
}

extension FocusedValues {
    /// The Settings tab shown, while the Settings window is the one in front.
    var settingsTab: String? {
        get { self[SettingsTabKey.self] }
        set { self[SettingsTabKey.self] = newValue }
    }
}
