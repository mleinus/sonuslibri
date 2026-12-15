import SwiftUI
import AppKit

extension View {
    /// A sheet no taller than the window it hangs from: a taller one hangs out of the window,
    /// and its buttons with it. The part that gives way is the sheet's own `ScrollView`.
    func fitsInSheetWindow() -> some View { modifier(FitsInSheetWindow()) }
}

private struct FitsInSheetWindow: ViewModifier {
    @ViewState private var room: CGFloat?

    func body(content: Content) -> some View {
        content
            .frame(maxHeight: room, alignment: .top)
            .background(SheetParentHeight(height: $room))
    }
}

/// The height of the window a sheet hangs from, below its toolbar, kept up as it is resized.
private struct SheetParentHeight: NSViewRepresentable {
    @Binding var height: CGFloat?

    func makeNSView(context: Context) -> Watcher {
        let height = $height
        return Watcher { if height.wrappedValue != $0 { height.wrappedValue = $0 } }
    }

    func updateNSView(_ view: Watcher, context: Context) {}

    final class Watcher: NSView {
        private let report: (CGFloat) -> Void
        private var resizing: NSObjectProtocol?

        init(report: @escaping (CGFloat) -> Void) {
            self.report = report
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let resizing { NotificationCenter.default.removeObserver(resizing) }
            resizing = nil
            // A sheet's window is given its parent as it is shown, just after the view is in it.
            DispatchQueue.main.async { [weak self] in self?.watchParent() }
        }

        private func watchParent() {
            guard resizing == nil, let parent = window?.sheetParent else { return }
            report(parent.contentLayoutRect.height)
            resizing = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: parent,
                                                              queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.report(parent.contentLayoutRect.height) }
            }
        }
    }
}
