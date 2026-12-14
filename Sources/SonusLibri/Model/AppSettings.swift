import AppKit
import SwiftUI
import AudiobookCore
import AudiobookEngine

// What the Mac app adds to the shared settings (AudiobookEngine's AppSettings): colours and
// sounds as AppKit has them, and the catalogue switches as SwiftUI bindings.

extension AppSettings {
    var chapterArtBackground: NSColor {
        get { NSColor(hex: chapterArtBackgroundHex) ?? .white }
        set { chapterArtBackgroundHex = newValue.hexString }
    }

    /// Sounds from the user, local and system Sounds folders.
    static func availableSounds() -> [String] {
        let fm = FileManager.default
        let dirs = [fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Sounds"),
                    URL(fileURLWithPath: "/Library/Sounds"),
                    URL(fileURLWithPath: "/System/Library/Sounds")]
        var names = Set<String>()
        for dir in dirs {
            let items = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            for item in items where ["aiff", "aif", "wav", "m4a", "caf", "mp3"].contains(item.pathExtension.lowercased()) {
                names.insert(item.deletingPathExtension().lastPathComponent)
            }
        }
        return names.sorted()
    }

    func play(_ name: String) {
        guard name != Self.noSound else { return }
        let sound: NSSound?
        switch name {
        case Self.twoToneChime: sound = ChimeSound.make(notes: [659.25, 880.0], noteLength: 0.16)
        case Self.shortChime: sound = ChimeSound.make(notes: [1046.5], noteLength: 0.12)
        default: sound = NSSound(named: NSSound.Name(name))
        }
        sound?.play()
    }
}

extension NSColor {
    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
                  blue: CGFloat(v & 0xff) / 255, alpha: 1)
    }

    var hexString: String {
        let c = usingColorSpace(.sRGB) ?? .black
        return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}

/// The app's own short chimes, made as sound data so no recording has to ship with it.
enum ChimeSound {
    static func make(notes: [Double], noteLength: Double) -> NSSound? {
        let rate = 44_100.0
        let perNote = Int(noteLength * rate)
        let tail = Int(0.35 * rate)
        var samples = [Int16](repeating: 0, count: perNote * notes.count + tail)
        for (n, hz) in notes.enumerated() {
            let offset = n * perNote
            for i in 0..<(samples.count - offset) {
                let t = Double(i) / rate
                let attack = min(1, t / 0.005)
                let v = sin(2 * .pi * hz * t) * exp(-t * 9) * attack * 0.35
                let mixed = Double(samples[offset + i]) + v * Double(Int16.max)
                samples[offset + i] = Int16(max(Double(Int16.min), min(Double(Int16.max), mixed)))
            }
        }
        var wav = Data()
        func put32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { wav.append(contentsOf: $0) } }
        func put16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { wav.append(contentsOf: $0) } }
        let bytes = UInt32(samples.count * 2)
        wav.append(contentsOf: Array("RIFF".utf8)); put32(36 + bytes)
        wav.append(contentsOf: Array("WAVEfmt ".utf8)); put32(16); put16(1); put16(1)
        put32(UInt32(rate)); put32(UInt32(rate) * 2); put16(2); put16(16)
        wav.append(contentsOf: Array("data".utf8)); put32(bytes)
        samples.withUnsafeBytes { wav.append(contentsOf: $0) }
        return NSSound(data: wav)
    }
}

extension AppSettings {
    /// Whether Find Book Info searches a catalogue, as a switch.
    func searches(_ provider: any BookInfoProvider) -> Binding<Bool> {
        let name = provider.catalogue.rawValue
        return Binding(get: { self.searchCatalogues.contains(name) }, set: { on in self.setSearches(provider, on) })
    }
}
