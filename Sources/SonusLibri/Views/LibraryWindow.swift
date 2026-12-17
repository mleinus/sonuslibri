import SwiftUI
import UniformTypeIdentifiers
import AudiobookCore
import PlatformMac

struct LibraryWindow: View {
    /// The file addresses in a drop, in the order dropped, delivered together on the main thread.
    static func loadURLs(_ providers: [NSItemProvider], then handle: @escaping @MainActor ([URL]) -> Void) {
        let files = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        Task {
            var urls: [URL] = []
            for provider in files {
                let url: URL? = await withCheckedContinuation { done in
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in done.resume(returning: url) }
                }
                if let url { urls.append(url) }
            }
            handle(urls)
        }
    }

    @ViewState private var doc: LibraryDocument

    init(doc: LibraryDocument) {
        _doc = State(initialValue: doc)
    }

    var body: some View {
        @Bindable var doc = doc
        // At least as wide as the columns need (LibraryView.windowMinimum), and 520 high: a window
        // narrower than its split view aborts AppKit's layout. A frame's minWidth alone would hide
        // that need from the window.
        ZStack {
            Color.clear.frame(minWidth: LibraryView.windowMinimum(panelOpen: doc.bookPanelShown || HelpState.shared.shown), minHeight: 520)
            LibraryView(doc: doc)
        }
        // A library is saved as it changes, so it is never "Edited"; its folder shows below.
        .navigationTitle(doc.displayName)
        .navigationSubtitle(LibraryWindowTitle.subtitle(for: doc.library.root))
        .focusedSceneValue(\.libraryDocument, doc)
        .task { await RemoteCD.shared.keepBringing(into: doc) }
        // Whether the services are there, for their icons; asked anew a moment after their
        // settings change. Pictures, demo books and the self-test leave the person's services alone.
        .task(id: RemoteCD.shared.server) {
            guard !DocumentRegistry.leavesServicesAlone, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            await RemoteCD.shared.keepLooking()
        }
        .task(id: ServerSharing.shared.terms) {
            guard !DocumentRegistry.leavesServicesAlone, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            await ServerSharing.shared.run()
        }
        .task(id: Plugins.shared.revision) {
            guard !DocumentRegistry.leavesServicesAlone, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            doc.services.forgetTokens()
            await doc.services.check(asking: false)
            await doc.services.watch()
        }
        .task {
            guard !DocumentRegistry.leavesServicesAlone else { return }
            await doc.updates.watch()
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            LibraryWindow.loadURLs(providers) { urls in doc.addFiles(urls, into: doc.addTarget) }
            return true
        }
        .sheet(item: $doc.requestedSheet, onDismiss: { doc.sheetDismissed() }) { sheet in
            switch sheet {
            case .moreInfo: MoreInfoSheet(doc: doc)
            case .findInfo: FindBookInfoSheet(doc: doc)
            case .fetchChapters: FindBookInfoSheet(doc: doc, chaptersOnly: true)
            case .chooseCover: ChooseCoverSheet(doc: doc)
            case .audiobookOptions: AudiobookOptionsSheet(doc: doc)
            case .rename: RenameSheet(doc: doc)
            case .review: ReviewSheet(doc: doc)
            case .pauses: PausesSheet(doc: doc)
            case .checkup: CheckupSheet(doc: doc)
            case .importCD: ImportCDView(doc: doc, session: doc.cdImport)
            }
        }
        .alert(doc.alert?.title ?? "", isPresented: Binding(get: { doc.alert != nil }, set: { if !$0 { doc.alert = nil } }),
               presenting: doc.alert) { _ in
            Button("OK") {}
        } message: { alert in
            Text(alert.message)
        }
        // Books are removed with their own question, which asks about their files.
        .onChange(of: doc.requestRemove) { _, asked in
            guard asked, doc.openBookID == nil else { return }
            doc.requestRemove = false
            doc.removeBooksAsking(doc.selectedBooks)
        }
        .confirmationDialog("Remove the selection from the book?",
                            isPresented: Binding(get: { doc.requestRemove && doc.openBookID != nil }, set: { doc.requestRemove = $0 })) {
            Button("Remove", role: .destructive) { doc.removeSelection() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The files stay in the book's folder. Undo brings them back.")
        }
        .onAppear { DemoBooks.fill(doc) }
        .onDisappear { doc.writeLibrary() }
    }
}

extension LibraryDocument {
    /// Where added files go: new books in the library, or into the book that is open.
    var addTarget: AddTarget {
        return openBookID.map { .book($0) } ?? .newBooks
    }
}

/// The library window's subtitle. The title isn't drawn (the toolbar's status display stands
/// in its place), but VoiceOver, the Window menu and Mission Control say it: the folder's
/// name, not its whole path.
enum LibraryWindowTitle {
    static func subtitle(for folder: URL) -> String { folder.lastPathComponent }
}
