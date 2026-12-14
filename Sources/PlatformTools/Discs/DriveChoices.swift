import Foundation
import AudiobookCore

/// Which optical drives the program uses, as chosen in setup: the drives the system lists,
/// less those switched off, plus those added by their device (for a system that doesn't list
/// its drives where the program looks).
package enum DriveChoices {
    package static let offKey = "drives.off", addedKey = "drives.added"

    package static func off(settings: any SettingsStore = Platform.settings) -> [String] { settings.stringArray(forKey: offKey) ?? [] }
    package static func added(settings: any SettingsStore = Platform.settings) -> [String] { settings.stringArray(forKey: addedKey) ?? [] }

    private static func keep(_ list: [String], _ key: String, _ settings: any SettingsStore) {
        settings.set(list.isEmpty ? nil : list, forKey: key)
    }

    package static func setOn(_ device: String, _ on: Bool, settings: any SettingsStore = Platform.settings) {
        var list = off(settings: settings).filter { $0 != device }
        if !on { list.append(device) }
        keep(list.sorted(), offKey, settings)
    }

    /// Adds a drive by its device. Only a device under /dev will do: the program opens it and
    /// sends it the commands a CD drive takes.
    package static func add(_ device: String, settings: any SettingsStore = Platform.settings) throws {
        let device = device.trimmingCharacters(in: .whitespaces)
        guard device.hasPrefix("/dev/"), device.count > 5, URL(fileURLWithPath: device).standardizedFileURL.path == device, !device.hasSuffix("/") else {
            throw WriterError.cannotRead("A drive is added by its device, like /dev/sr1.")
        }
        let kind = (try? FileManager.default.attributesOfItem(atPath: device))?[.type] as? FileAttributeType
        guard let kind else { throw WriterError.cannotRead("There is no device at \(device). In Docker, pass the drive in with --device \(device).") }
        guard kind == .typeBlockSpecial || kind == .typeCharacterSpecial else { throw WriterError.cannotRead("\(device) isn't a device.") }
        var list = added(settings: settings).filter { $0 != device }
        list.append(device)
        keep(list, addedKey, settings)
    }

    package static func remove(_ device: String, settings: any SettingsStore = Platform.settings) {
        keep(added(settings: settings).filter { $0 != device }, addedKey, settings)
        setOn(device, true, settings: settings)
    }
}
