import AppKit
import AudiobookCore
import PlatformMac

/// Open panels asked for from a menu choice ("Choose a Folder…", "Choose Image…").
@MainActor
enum FolderPanel {
    /// Asks for a folder; `chosen` gets a writable one.
    static func choose(prompt: String = "Choose", message: String? = nil, chosen: @escaping @MainActor (URL) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = prompt
        if let message { panel.message = message }
        present(panel) { url in
            guard FileManager.default.isWritableFile(atPath: url.path) else {
                let alert = NSAlert()
                alert.messageText = "“\(url.lastPathComponent)” can't be written to"
                alert.informativeText = "Choose a folder you can save files in, such as one in your home folder."
                alert.runModal()
                return
            }
            chosen(url)
        }
    }

    /// Shows a panel once the menu that asked for it has let go of the keyboard, as a sheet on
    /// the window the menu was in.
    ///
    /// While a menu is open the app runs in event-tracking mode, and keystrokes go to the menu
    /// (typing selects items). Work queued with DispatchQueue.main.async still runs in that
    /// mode, so a panel opened that way appeared before the menu had finished, and its text
    /// fields (the New Folder name) got no typing. Run-loop work for the default mode only
    /// runs after the menu is done.
    static func present(_ panel: NSOpenPanel, chosen: @escaping @MainActor (URL) -> Void) {
        RunLoop.main.perform(inModes: [.default]) {
            MainActor.assumeIsolated {
                NSApp.activate()
                let finish: (NSApplication.ModalResponse) -> Void = { response in
                    if response == .OK, let url = panel.url { chosen(url) }
                }
                if let window = NSApp.keyWindow ?? NSApp.mainWindow, window.attachedSheet == nil {
                    panel.beginSheetModal(for: window, completionHandler: finish)
                } else {
                    finish(panel.runModal())
                }
            }
        }
    }
}
