import AppKit
import IOKit
import AudiobookCore

/// Audio CDs as macOS mounts them (cddafs): a volume of AIFF files, one per track, with the
/// disc's table of contents in .TOC.plist.
package enum CDLibrary {
    package static func audioCDs() -> [AudioCD] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.volumeLocalizedFormatDescriptionKey, .volumeNameKey, .volumeTypeNameKey, .volumeIsLocalKey]
        let volumes = fm.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return volumes.compactMap { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            let type = (values?.volumeTypeName ?? "").lowercased()
            guard mayHoldAudioCD(type: type, isLocal: values?.volumeIsLocal) else { return nil }
            let items = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
            let aiffs = items.filter { ["aiff", "aif"].contains($0.pathExtension.lowercased()) }
            guard type.contains("cdda") || (!aiffs.isEmpty && aiffs.count == items.filter { !$0.lastPathComponent.hasPrefix(".") }.count) else { return nil }
            let tracks = aiffs.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                .enumerated().map { i, u in
                    CDTrack(url: u, name: Self.trackName(u), number: i + 1)
                }
            return AudioCD(url: url, name: values?.volumeName ?? url.lastPathComponent, tracks: tracks)
        }
    }

    /// Whether a volume is looked into for audio tracks. A network share is not: listing one
    /// that has stopped answering blocks for as long as the system waits for it, and this runs
    /// when the window opens.
    package static func mayHoldAudioCD(type: String, isLocal: Bool?) -> Bool {
        type.lowercased().contains("cdda") || isLocal == true
    }

    /// "1 Track Name.aiff" → "Track Name".
    private static func trackName(_ url: URL) -> String {
        let base = url.deletingPathExtension().lastPathComponent
        let parts = base.split(separator: " ", maxSplits: 1)
        if parts.count == 2, Int(parts[0]) != nil { return String(parts[1]) }
        return base
    }

    package static func eject(_ cd: AudioCD) throws {
        try NSWorkspace.shared.unmountAndEjectDevice(at: cd.url)
    }
}

extension DiscTOC {
    /// The disc's own table, without touching the audio: available as soon as the disc mounts.
    package static func table(of url: URL) -> DiscTOC? {
        (try? Data(contentsOf: url.appendingPathComponent(".TOC.plist"))).flatMap(parse)
    }
}

extension CDLibrary {
    /// The disc's device ("/dev/disk6"), from the volume it is mounted as.
    package static func device(of disc: AudioCD) -> String? {
        var info = statfs()
        guard statfs(disc.url.path, &info) == 0 else { return nil }
        return withUnsafeBytes(of: &info.f_mntfromname) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    /// The drive's vendor and product ("HL-DT-ST BD-RE EF56GH78"), from the device's
    /// characteristics in the I/O registry.
    /// Every optical drive connected now, disc or no disc, by vendor and product as
    /// `driveName(device:)` names them, so a drive's settings are found by either.
    package static func connectedDrives() -> [String] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOCDBlockStorageDevice"), &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }
        var names: [String] = []
        var service = IOIteratorNext(iterator)
        while service != 0 {
            if let name = characteristicsName(of: service), !names.contains(name) { names.append(name) }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return names
    }

    /// "Vendor Product" from the "Device Characteristics" of the entry or the entries above it.
    private static func characteristicsName(of service: io_object_t) -> String? {
        let options = IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
        guard let found = IORegistryEntrySearchCFProperty(service, kIOServicePlane, "Device Characteristics" as CFString,
                                                          kCFAllocatorDefault, options),
              let characteristics = found as? [String: Any] else { return nil }
        let parts = ["Vendor Name", "Product Name"].compactMap { (characteristics[$0] as? String)?.trimmingCharacters(in: .whitespaces) }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    package static func driveName(device: String) -> String? {
        let bsd = device.replacingOccurrences(of: "/dev/", with: "")
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOBSDNameMatching(kIOMainPortDefault, 0, bsd))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        return characteristicsName(of: service)
    }
}

/// Tells when an optical drive is connected or disconnected (a USB drive plugged in, or swapped
/// for another), so the drives listed and their read offsets follow without a disc going in.
/// Calls `changed` on the main queue; watches while it is kept.
package final class DriveWatch: @unchecked Sendable {
    private let port: IONotificationPortRef
    private var iterators: [io_iterator_t] = []
    private let changed: @MainActor () -> Void

    package init?(changed: @escaping @MainActor () -> Void) {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return nil }
        self.port = port
        self.changed = changed
        IONotificationPortSetDispatchQueue(port, .main)
        let me = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOServiceMatchingCallback = { refcon, iterator in
            guard let refcon else { return }
            DriveWatch.drain(iterator)
            let watch = Unmanaged<DriveWatch>.fromOpaque(refcon).takeUnretainedValue()
            // The drive's name is in the registry a moment after it appears.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { watch.changed() } }
        }
        for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            if IOServiceAddMatchingNotification(port, kind, IOServiceMatching("IOCDBlockStorageDevice"), callback, me, &iterator) == KERN_SUCCESS {
                // Going through the drives there now arms the notification.
                Self.drain(iterator)
                iterators.append(iterator)
            }
        }
    }

    deinit {
        for iterator in iterators { IOObjectRelease(iterator) }
        IONotificationPortDestroy(port)
    }

    private static func drain(_ iterator: io_iterator_t) {
        var service = IOIteratorNext(iterator)
        while service != 0 {
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
    }
}
