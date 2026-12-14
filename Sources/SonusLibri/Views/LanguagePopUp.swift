import AppKit
import AudiobookCore
import SwiftUI

/// The Language menu of the book panel: a pop-up button that holds only the chosen language
/// until it is opened. As a picker, its 180 languages took some 10 MB while the panel showed,
/// whether or not the menu was ever opened.
struct LanguagePopUp: NSViewRepresentable {
    @Binding var selection: String?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        context.coordinator.attach(to: button)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.parent = self
        if !context.coordinator.open { context.coordinator.show(selection, in: button) }
    }

    @MainActor final class Coordinator: NSObject, NSMenuDelegate {
        var parent: LanguagePopUp
        /// Set while the menu is on screen: the button isn't touched under it.
        var open = false
        private weak var button: NSPopUpButton?

        init(_ parent: LanguagePopUp) { self.parent = parent }

        func attach(to button: NSPopUpButton) {
            button.menu?.delegate = self
            button.target = self
            button.action = #selector(chosen(_:))
            button.setAccessibilityLabel("Language")
            // As wide as the chosen language, as a picker is.
            button.setContentHuggingPriority(.required, for: .horizontal)
            show(parent.selection, in: button)
        }

        private static func item(_ code: String?) -> NSMenuItem {
            let item = NSMenuItem(title: code.map(BookLanguage.label) ?? "Not Set", action: nil, keyEquivalent: "")
            item.representedObject = code
            return item
        }

        /// The button with the one language it shows.
        func show(_ code: String?, in button: NSPopUpButton) {
            self.button = button
            if button.numberOfItems == 1, button.selectedItem?.representedObject as? String == code { return }
            button.menu?.removeAllItems()
            button.menu?.addItem(Self.item(code))
            button.selectItem(at: 0)
            button.invalidateIntrinsicContentSize()
        }

        func menuNeedsUpdate(_ menu: NSMenu) {
            guard let button else { return }
            open = true
            let current = parent.selection
            menu.removeAllItems()
            for entry in BookLanguage.menu(current: current) {
                switch entry {
                case .notSet: menu.addItem(Self.item(nil))
                case .line: menu.addItem(.separator())
                case .language(let code): menu.addItem(Self.item(code))
                }
            }
            let chosen = menu.items.firstIndex { !$0.isSeparatorItem && $0.representedObject as? String == current } ?? 0
            button.selectItem(at: chosen)
        }

        /// The choice is sent after the menu has closed, so the list goes a moment later:
        /// whichever comes first, the button keeps what was chosen.
        func menuDidClose(_ menu: NSMenu) {
            Task { @MainActor [weak self] in
                guard let self, let button = self.button else { return }
                self.open = false
                self.show(button.selectedItem?.representedObject as? String, in: button)
            }
        }

        @objc func chosen(_ sender: NSPopUpButton) {
            let code = sender.selectedItem?.representedObject as? String
            if parent.selection != code { parent.selection = code }
        }
    }
}
