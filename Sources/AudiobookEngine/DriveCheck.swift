import Foundation
import Observation
import AudiobookCore
import CDPlugins

/// Checks the optical drives at every start and whenever a disc goes in: a drive seen for the
/// first time has its read offset looked up in AccurateRip's list and remembered, so a drive
/// swapped for another is found before its first disc, and a drive seen before isn't looked up
/// again. Settings → CDs shows the drives connected now.
@MainActor
package enum DriveCheck {
    package typealias Drive = ConnectedDrive

    /// Lists the connected drives and looks up the offsets not known yet (or all of them with
    /// `again`, Settings' Look Up Again).
    /// What a finished lookup shows: its drives, with any offset stored meanwhile (set by
    /// hand while the lookup ran) in place of what the lookup began with.
    package static func settled(_ looked: [Drive], stored: [String: Int]) -> [Drive] {
        looked.map { drive in
            guard let offset = stored[drive.name], offset != drive.offset else { return drive }
            return Drive(name: drive.name, offset: offset, state: .remembered)
        }
    }

    package static func run(again: Bool = false) {
        let plugin = AccurateRipCheck()
        let known = plugin.offsets
        let lookUp = plugin.stored.bool("lookUpOffsets")
        let names = EnginePlugins.platformDiscReader?.connectedDrives() ?? []
        var drives = names.map { name -> Drive in
            if let offset = known[name], !again { return Drive(name: name, offset: offset, state: .remembered) }
            return Drive(name: name, offset: known[name], state: lookUp ? .lookingUp : .lookupOff)
        }
        AppSettings.shared.drives = drives
        let wanted = drives.filter { $0.state == .lookingUp }.map(\.name)
        guard !wanted.isEmpty else { return }
        Task {
            let list = await AccurateRipCheck.offsetList()
            for i in drives.indices where wanted.contains(drives[i].name) {
                guard let list else { drives[i].state = .unreachable; continue }
                if let offset = AccurateRipCheck.offset(of: drives[i].name, inList: list) {
                    plugin.setOffset(offset, for: drives[i].name)
                    drives[i].offset = offset
                    drives[i].state = .found
                } else {
                    drives[i].state = .notListed
                }
            }
            // Only if the drives are still those (another check may have run meanwhile).
            if AppSettings.shared.drives.map(\.name) == drives.map(\.name) {
                AppSettings.shared.drives = settled(drives, stored: AccurateRipCheck().offsets)
            }
        }
    }
}
