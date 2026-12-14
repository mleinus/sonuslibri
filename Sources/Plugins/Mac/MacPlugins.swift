import AppKit
import AudiobookCore

/// The macOS CD reader: the discs macOS mounts (cddafs), their .TOC.plist, and each track
/// copied from the AIFF file macOS shows. Reads at the drive's speed, as macOS reads; it doesn't
/// re-read damaged spots (the careful reader does).
package struct MacDiscReader: DiscReader {
    package init() {}
    package let id = "macos-disc-reader"
    package let name = "macOS CD Reader"
    package let summary = "Reads audio CDs through macOS, as fast as the drive allows."
    package let version = "1.1.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.cds

    package func audioDiscs() -> [AudioCD] { CDLibrary.audioCDs() }
    package func tableOfContents(of disc: AudioCD) -> DiscTOC? { DiscTOC.table(of: disc.url) }
    package func driveName(of disc: AudioCD) -> String? { CDLibrary.device(of: disc).flatMap { CDLibrary.driveName(device: $0) } }
    package func eject(_ disc: AudioCD) throws { try CDLibrary.eject(disc) }
    package func connectedDrives() -> [String] { CDLibrary.connectedDrives() }

    /// macOS says when a volume is mounted or unmounted; an audio CD is one.
    package func watchDiscs(_ changed: @escaping @Sendable (DiscChange) -> Void) -> AnyObject? {
        let center = NSWorkspace.shared.notificationCenter
        _ = center.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { note in
            changed(.appeared(note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL))
        }
        _ = center.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { note in
            changed(.gone(note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL))
        }
        return nil
    }

    /// Copies the track's AIFF file a megabyte at a time, so progress shows and Stop works.
    package func readTrack(_ track: CDTrack, of disc: AudioCD, into folder: URL, cancel: CancelFlag?,
                           progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let dest = folder.appendingPathComponent(String(format: "%02d.aiff", track.number))
        try await Task.detached {
            let fm = FileManager.default
            try? fm.removeItem(at: dest)
            guard fm.createFile(atPath: dest.path, contents: nil),
                  let input = FileHandle(forReadingAtPath: track.url.path),
                  let output = FileHandle(forWritingAtPath: dest.path) else {
                throw WriterError.cannotRead("Track \(track.number) can't be read from the disc.")
            }
            defer { try? input.close(); try? output.close() }
            let total = Double((try? fm.attributesOfItem(atPath: track.url.path)[.size] as? Int) ?? 0)
            var copied = 0.0
            while true {
                if cancel?.isSet == true { throw WriterError.canceled }
                let chunk: Data
                do { chunk = try input.read(upToCount: 1 << 20) ?? Data() } catch {
                    throw WriterError.cannotRead("Track \(track.number) can't be read: \(error.localizedDescription)")
                }
                if chunk.isEmpty { break }
                try output.write(contentsOf: chunk)
                copied += Double(chunk.count)
                if total > 0 { progress(min(1, copied / total)) }
            }
        }.value
        return dest
    }
}

/// Opens finished files with a Mac app that files them in its library.
private func open(_ files: [URL], withApp bundleID: String) {
    guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
    NSWorkspace.shared.open(files, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
}

/// Adds each finished audiobook (M4B) to the Books app.
package struct BooksAppTarget: OutputTarget {
    package init() {}
    package let id = "books-app"
    package let name = "Send to Books"
    package let summary = "Adds each finished audiobook to the Books app."
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.output
    package let formats: Set<OutputFormat> = [.m4b]
    // Was a setting of its own before plugins.
    package var onByDefault: Bool { UserDefaults.standard.object(forKey: "addToBooks") as? Bool ?? true }
    package func deliver(_ files: [URL], format: OutputFormat, book: Metadata) async throws {
        await MainActor.run { open(files, withApp: "com.apple.iBooksX") }
    }
}

/// Adds each finished M4A to the Music app's library.
package struct MusicAppTarget: OutputTarget {
    package init() {}
    package let id = "music-app"
    package let name = "Send to Music"
    package let summary = "Adds finished M4A files to the Music app's library."
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.output
    package let formats: Set<OutputFormat> = [.m4a]
    // Was a setting of its own before plugins.
    package var onByDefault: Bool { UserDefaults.standard.object(forKey: "addToMusic") as? Bool ?? true }
    package func deliver(_ files: [URL], format: OutputFormat, book: Metadata) async throws {
        await MainActor.run { open(files, withApp: "com.apple.Music") }
    }
}

/// Adds the tracks selected in the Music app, read with Apple Events.
package struct MusicSelectionSource: AudioSource {
    package init() {}
    package let id = "music-selection"
    package let name = "Music Selection"
    package let summary = "Adds the tracks selected in the Music app to the open book."
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.general
    package let menuTitle = "Add Music Selection"

    /// File locations of the tracks selected in the Music app, read with Apple Events.
    package func audioFiles() async throws -> [URL] {
        try await Task.detached {
            let source = """
            tell application "Music"
                set out to {}
                repeat with t in (get selection)
                    try
                        set end of out to POSIX path of (get location of t)
                    end try
                end repeat
                return out
            end tell
            """
            guard NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").first != nil else {
                throw MessageError(message: "Music isn't open. Open Music, select some tracks, and try again.")
            }
            var error: NSDictionary?
            guard let script = NSAppleScript(source: source) else { throw MessageError(message: "Music isn't available.") }
            let result = script.executeAndReturnError(&error)
            if let error {
                let message = error[NSAppleScript.errorMessage] as? String ?? "Music isn't responding."
                throw MessageError(message: message + "\nTry dragging the selection from Music, instead.")
            }
            var urls: [URL] = []
            if result.numberOfItems > 0 {
                for i in 1...result.numberOfItems {
                    if let path = result.atIndex(i)?.stringValue { urls.append(URL(fileURLWithPath: path)) }
                }
            } else if let single = result.stringValue {
                urls.append(URL(fileURLWithPath: single))
            }
            return urls
        }.value
    }
}
