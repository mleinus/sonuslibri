import Foundation
import Synchronization
import AudiobookCore

/// What audio settings come out as with the encoders an FFmpeg has.
///
/// HE-AAC is made only by Fraunhofer's encoder (libfdk_aac), which FFmpeg may not be given
/// out with: Debian's has none, and so has the image. A book set to HE-AAC (the Mac's "small"
/// choices, or a library that came from a Mac) is then made as plain AAC at twice the bit
/// rate, which says about as much, instead of not being made at all.
package enum MadeSound {
    package static func made(_ settings: AudioSettings, encoders: Set<String>) -> AudioSettings {
        guard settings.encoder == .heAAC, !encoders.contains("libfdk_aac"), encoders.contains("aac") else { return settings }
        var made = settings
        made.encoder = .aac
        made.preset = .custom
        let wanted = settings.dataRate * 2
        let rates = AudioSettings.dataRatesKbps.map { $0 * 1000 }
        made.dataRate = rates.min { abs($0 - wanted) < abs($1 - wanted) } ?? wanted
        return made
    }

    /// What to tell the person when their settings come out as something else; nil when they don't.
    package static func note(for settings: AudioSettings, encoders: Set<String>) -> String? {
        let made = made(settings, encoders: encoders)
        guard made != settings else { return nil }
        return "HE-AAC can't be made here (this FFmpeg has no libfdk_aac), so it is made as AAC at \(made.dataRate / 1000) kbps, which sounds the same and takes twice the room."
    }

    private static let looked = Mutex<(at: Date, encoders: Set<String>)?>(nil)

    /// The encoders of the FFmpeg in use; empty when there is none. Looked for again every few
    /// seconds at most (every book shown asks), so one set in Settings is soon noticed.
    package static var encodersNow: Set<String> {
        if let known = looked.withLock({ $0 }), Date().timeIntervalSince(known.at) < 5 { return known.encoders }
        let encoders = Tools.find("ffmpeg").map(Tools.encodersNow(of:)) ?? []
        looked.withLock { $0 = (Date(), encoders) }
        return encoders
    }

    package static var makesHEAAC: Bool { encodersNow.contains("libfdk_aac") }
}
