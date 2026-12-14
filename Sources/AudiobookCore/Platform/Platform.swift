import Foundation
import Synchronization

/// What Core needs from the system to read and write audio. Core itself uses Foundation only,
/// so it builds on Linux and Windows; each platform supplies an engine (on the Mac,
/// `MacAudioEngine` in PlatformMac, over AVFoundation) and installs it once at start.
package protocol AudioEngine: Sendable {
    /// Length, format, tags, cover and chapter marks of an audio file.
    func probe(_ url: URL) async throws -> ProbedAudio
    /// Only the length in seconds, without reading tags, cover or chapters.
    func duration(of url: URL) async throws -> Double
    /// Writes one MPEG-4 audio file as the writer describes (segments, chapters, tags).
    func write(_ job: AudioWriter, to url: URL) async throws
    /// Bit rates (bits per second) the encoder can make for this format, rate and channels,
    /// lowest first; empty when it can't encode them at all.
    func encodableBitRates(format: UInt32, sampleRate: Double, channels: Int) -> [Int]
    /// Whether the two channels carry different sound; nil when it can't tell.
    func isTrueStereo(_ url: URL, seconds: Double) async -> Bool?
    /// Whether the system can read files with this extension as audio (beyond Core's list).
    func readsAudio(extension ext: String) -> Bool
}

/// The platform's services, installed once when the program starts
/// (`Platform.install(audio: MacAudioEngine())`).
package enum Platform {
    private static let installed = Mutex<(any AudioEngine)?>(nil)

    package static func install(audio: any AudioEngine) {
        installed.withLock { $0 = audio }
    }

    package static var audio: any AudioEngine {
        guard let engine = installed.withLock({ $0 }) else {
            fatalError("No audio engine: the program must call Platform.install(audio:) when it starts")
        }
        return engine
    }

    package static var isInstalled: Bool { installed.withLock { $0 != nil } }

    private static let installedSettings = Mutex<(any SettingsStore)?>(nil)

    /// Where settings are kept, when not in the system's preferences
    /// (`Platform.install(settings: JSONSettingsStore(file:))` on Linux and Windows).
    package static func install(settings: any SettingsStore) {
        installedSettings.withLock { $0 = settings }
    }

    private static let installedPictures = Mutex<(any PictureTools)?>(nil)
    private static let installedSound = Mutex<(any SoundReader)?>(nil)
    private static let installedTextLanguage = Mutex<(any TextLanguage)?>(nil)

    /// The platform's picture tools and decoder for listening
    /// (`Platform.install(pictures: MacPictureTools(), sound: MacSoundReader())`).
    package static func install(pictures: any PictureTools, sound: any SoundReader) {
        installedPictures.withLock { $0 = pictures }
        installedSound.withLock { $0 = sound }
    }

    /// What tells a text's language (`MacTextLanguage` on the Mac, `PlainTextLanguage` elsewhere).
    package static func install(textLanguage: any TextLanguage) {
        installedTextLanguage.withLock { $0 = textLanguage }
    }

    package static var pictures: any PictureTools {
        guard let tools = installedPictures.withLock({ $0 }) else {
            fatalError("No picture tools: the program must call Platform.install(pictures:sound:) when it starts")
        }
        return tools
    }

    package static var sound: any SoundReader {
        guard let reader = installedSound.withLock({ $0 }) else {
            fatalError("No sound reader: the program must call Platform.install(pictures:sound:) when it starts")
        }
        return reader
    }

    package static var textLanguage: any TextLanguage {
        guard let teller = installedTextLanguage.withLock({ $0 }) else {
            fatalError("No language teller: the program must call Platform.install(textLanguage:) when it starts")
        }
        return teller
    }

    private static let installedSecrets = Mutex<any SecretsStore>(MemorySecretsStore())

    /// Where keys and passwords are kept (`Platform.install(secrets: MacSecretsStore())`).
    package static func install(secrets: any SecretsStore) {
        installedSecrets.withLock { $0 = secrets }
    }

    /// The secrets store; until one is installed, secrets last only as long as the program runs.
    package static var secrets: any SecretsStore { installedSecrets.withLock { $0 } }

    /// The settings store: the system's preferences unless another was installed.
    package static var settings: any SettingsStore {
        installedSettings.withLock { $0 } ?? UserDefaultsStore()
    }
}

/// Audio format ids as four-character codes, the values Apple's CoreAudio uses ('aac ',
/// 'alac', …), so Core names formats without a platform framework.
package enum AudioFormat {
    package static let aac: UInt32 = 0x6161_6320           // 'aac '
    package static let heAAC: UInt32 = 0x6161_6368         // 'aach'
    package static let heAACv2: UInt32 = 0x6161_6370       // 'aacp'
    package static let mp3: UInt32 = 0x2E6D_7033           // '.mp3'
    package static let appleLossless: UInt32 = 0x616C_6163 // 'alac'
    package static let linearPCM: UInt32 = 0x6C70_636D     // 'lpcm'
    package static let flac: UInt32 = 0x666C_6163          // 'flac'
    package static let opus: UInt32 = 0x6F70_7573          // 'opus'
}

/// A stop request one side sets and a background task checks, safely across threads.
package final class CancelFlag: Sendable {
    private let state = Mutex(false)
    package init() {}
    package var isSet: Bool { state.withLock { $0 } }
    package func set() { state.withLock { $0 = true } }
}
