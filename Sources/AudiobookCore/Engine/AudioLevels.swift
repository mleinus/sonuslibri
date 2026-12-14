import Foundation

/// How loud a file is over time, for finding its pauses (#9): its level every `window`
/// seconds, in dBFS, read as mono at a low rate (enough to tell voice from silence, and fast).
package enum AudioLevels {
    private static let rate = 8_000.0

    /// `seconds` of the file from `start` (to its end when nil). Stops with
    /// `WriterError.canceled` when `cancel` is set; reports how far it is (0…1).
    package static func levels(of url: URL, from start: Double = 0, seconds: Double? = nil, window: Double = PauseFinder.window,
                               cancel: CancelFlag?, progress: (Double) -> Void = { _ in },
                               reader: any SoundReader = Platform.sound) async throws -> [Float] {
        let perWindow = max(1, Int(rate * window))
        let expected = seconds.map { $0 * rate }
        var levels: [Float] = []
        var sum: Float = 0
        var count = 0
        var read = 0
        try await reader.read(url, from: start, seconds: seconds, sampleRate: rate, channels: 1) { samples in
            if cancel?.isSet == true { throw WriterError.canceled }
            for s in samples {
                sum += s * s
                count += 1
                if count == perWindow {
                    levels.append(10 * log10(max(sum / Float(count), 1e-12)))
                    sum = 0
                    count = 0
                }
            }
            read += samples.count
            if let expected, expected > 0 { progress(min(1, Double(read) / expected)) }
        }
        if count > perWindow / 2 { levels.append(10 * log10(max(sum / Float(count), 1e-12))) }
        return levels
    }
}

/// How loud a whole file is (#11), measured at its own sample rate and channels (more than two
/// are mixed to stereo, as players do).
package enum LoudnessMeasure {
    /// Stops with `WriterError.canceled` when `cancel` is set; reports how far it is (0…1) of
    /// `seconds`, when known.
    package static func loudness(of url: URL, sampleRate: Double, channels: Int, seconds: Double = 0, cancel: CancelFlag?,
                                 progress: (Double) -> Void = { _ in },
                                 reader: any SoundReader = Platform.sound) async throws -> Loudness {
        let rate = sampleRate > 0 ? sampleRate : 44_100
        let count = min(2, max(1, channels))
        var meter = LoudnessMeter(sampleRate: rate, channels: count)
        var read = 0
        let expected = seconds * rate
        try await reader.read(url, from: 0, seconds: nil, sampleRate: rate, channels: count) { samples in
            if cancel?.isSet == true { throw WriterError.canceled }
            meter.add(samples)
            read += samples.count / count
            if expected > 0 { progress(min(1, Double(read) / expected)) }
        }
        return meter.result
    }
}
