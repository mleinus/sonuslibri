import Foundation
import AudiobookCore

/// The audio engine where FFmpeg does what AVFoundation does on the Mac: reading files' details,
/// decoding, encoding and joining. Installed once at start (`Platform.install(audio:)`).
package struct FFmpegAudioEngine: AudioEngine {
    /// The drives, for what is asked of a track still on a disc (`cdda:` addresses): Core asks
    /// a track's length and whether it is stereo the same way it asks of a file.
    let discs: LinuxDiscReader?

    package init(discs: LinuxDiscReader? = nil) { self.discs = discs }

    package func probe(_ url: URL) async throws -> ProbedAudio {
        guard url.scheme == LinuxDiscReader.scheme else { return try await FFmpegProbe.probe(url) }
        // A CD's sound: 16 bits, two channels, 44.1 kHz.
        return ProbedAudio(title: nil, duration: try await duration(of: url), formatID: AudioFormat.linearPCM, formatDescriptionCount: 1,
                           bitRate: 1_411_200, channels: 2, sampleRate: 44_100, artwork: nil)
    }

    package func duration(of url: URL) async throws -> Double {
        guard url.scheme == LinuxDiscReader.scheme else { return try await FFmpegProbe.duration(of: url) }
        guard let seconds = discs?.seconds(ofTrackAt: url) else { throw WriterError.cannotRead("The disc's track can't be found.") }
        return seconds
    }

    package func write(_ job: AudioWriter, to url: URL) async throws { try await FFmpegWriter(job: job).write(to: url) }

    package func isTrueStereo(_ url: URL, seconds: Double) async -> Bool? {
        guard url.scheme == LinuxDiscReader.scheme else { return await FFmpegSound.isTrueStereo(url, seconds: seconds) }
        return await discs?.isTrueStereo(trackAt: url, seconds: seconds)
    }

    package func readsAudio(extension ext: String) -> Bool { FFmpegProbe.readsAudio(extension: ext) }

    package func encodableBitRates(format: UInt32, sampleRate: Double, channels: Int) -> [Int] {
        guard (1...2).contains(channels), let ffmpeg = Tools.find("ffmpeg") else { return [] }
        let encoders = Tools.encodersNow(of: ffmpeg)
        switch format {
        case AudioFormat.aac:
            guard encoders.contains("libfdk_aac") || encoders.contains("aac"), FFmpegWriter.aacSampleRates.contains(Int(sampleRate)) else { return [] }
            // AAC holds at most 6144 bits for a channel in each block of 1024 samples.
            let most = Int(6144 * sampleRate / 1024) * channels
            return AudioSettings.dataRatesKbps.map { $0 * 1000 }.filter { $0 >= 8000 * channels && $0 <= most }
        case AudioFormat.heAAC:
            // Only Fraunhofer's encoder makes HE-AAC, and not every FFmpeg is built with it.
            // It doubles the sample rate on playback, which starts to pay from 32 kHz.
            guard encoders.contains("libfdk_aac"), [32_000, 44_100, 48_000].contains(Int(sampleRate)) else { return [] }
            return AudioSettings.heDataRatesKbps.map { $0 * 1000 }.filter { $0 <= 64_000 * channels }
        default:
            return []
        }
    }
}
