import Foundation

/// How loud a file is (#11): its integrated loudness by ITU-R BS.1770 / EBU R128, in LUFS, and
/// its loudest sample, in dBFS. Kept with the file once measured.
package struct Loudness: Codable, Hashable, Sendable {
    package var lufs: Double
    package var peak: Double
    /// How long the measured audio is: a disc's loudness counts each track by its length.
    package var seconds: Double

    package init(lufs: Double, peak: Double, seconds: Double) {
        self.lufs = lufs
        self.peak = peak
        self.seconds = seconds
    }

    /// Where a levelled audiobook's speech sits: the middle of what audiobook shops ask for.
    package static let target = -18.0
    /// No sample is lifted past this (dBFS), leaving room for the encoder.
    package static let ceiling = -1.0

    /// Several stretches' loudness together, each counted by its length: their energies
    /// averaged, the loudest peak kept.
    package static func combined(_ parts: [Loudness]) -> Loudness? {
        let total = parts.reduce(0) { $0 + $1.seconds }
        guard total > 0 else { return nil }
        let energy = parts.reduce(0) { $0 + $1.seconds * pow(10, $1.lufs / 10) } / total
        return Loudness(lufs: 10 * log10(max(energy, 1e-12)), peak: parts.map(\.peak).max() ?? -120, seconds: total)
    }

    /// Quieter than this (LUFS) is silence: the gate BS.1770 leaves out.
    package static let silence = -70.0
    /// No file is raised more than this (dB), so a near-silent one doesn't become hiss.
    package static let mostGain = 20.0

    /// The gain (dB) that brings this to the target, held back so the loudest sample stays
    /// under the ceiling; none for silence.
    package var levellingGain: Double {
        lufs <= Self.silence ? 0 : min(Self.target - lufs, Self.ceiling - peak, Self.mostGain)
    }
}

/// Measures loudness as BS.1770-4 says: each channel K-weighted (a high shelf near 1.7 kHz and a
/// high-pass at 38 Hz, made for the file's sample rate), mean squares over 400 ms blocks that
/// overlap by 75%, blocks under −70 LUFS left out, then those more than 10 LU under the rest.
/// A mono file counts as the same sound in both speakers, as players play it.
package struct LoudnessMeter {
    private struct Biquad {
        var b0, b1, b2, a1, a2: Double
        var z1 = 0.0, z2 = 0.0

        mutating func run(_ x: Double) -> Double {
            let y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            return y
        }
    }

    private let channels: Int
    private var shelf: [Biquad]
    private var highPass: [Biquad]
    private let perStep: Int
    private var stepSum = 0.0
    private var stepCount = 0
    /// Mean square (summed over the channels) of each 100 ms step.
    private var steps: [Double] = []
    private var peak: Float = 0
    private var frames = 0
    private let sampleRate: Double

    package init(sampleRate: Double, channels: Int) {
        self.channels = max(1, channels)
        self.sampleRate = sampleRate
        var k = tan(Double.pi * 1681.974450955533 / sampleRate)
        let vh = pow(10, 3.999843853973347 / 20), vb = pow(vh, 0.4996667741545416), q = 0.7071752369554196
        var a0 = 1 + k / q + k * k
        let s = Biquad(b0: (vh + vb * k / q + k * k) / a0, b1: 2 * (k * k - vh) / a0, b2: (vh - vb * k / q + k * k) / a0,
                       a1: 2 * (k * k - 1) / a0, a2: (1 - k / q + k * k) / a0)
        k = tan(Double.pi * 38.13547087602444 / sampleRate)
        let q2 = 0.5003270373238773
        a0 = 1 + k / q2 + k * k
        let h = Biquad(b0: 1, b1: -2, b2: 1, a1: 2 * (k * k - 1) / a0, a2: (1 - k / q2 + k * k) / a0)
        shelf = Array(repeating: s, count: self.channels)
        highPass = Array(repeating: h, count: self.channels)
        perStep = max(1, Int((sampleRate / 10).rounded()))
    }

    /// Interleaved samples, `channels` to a frame.
    package mutating func add(_ samples: UnsafeBufferPointer<Float>) {
        let frames = samples.count / channels
        let weight = channels == 1 ? 2.0 : 1.0
        for f in 0..<frames {
            var sum = 0.0
            for c in 0..<channels {
                let x = samples[f * channels + c]
                peak = max(peak, abs(x))
                let y = highPass[c].run(shelf[c].run(Double(x)))
                sum += y * y
            }
            stepSum += sum * weight
            stepCount += 1
            self.frames += 1
            if stepCount == perStep {
                steps.append(stepSum / Double(perStep))
                stepSum = 0
                stepCount = 0
            }
        }
    }

    package mutating func add(_ samples: [Float]) {
        samples.withUnsafeBufferPointer { add($0) }
    }

    /// The loudness so far: `Loudness.silence` when nothing loud enough was heard (silence, or
    /// under 400 ms).
    package var result: Loudness {
        let peakDB = 20 * log10(max(Double(peak), 1e-6)), seconds = Double(frames) / sampleRate
        let silent = Loudness(lufs: Loudness.silence, peak: peakDB, seconds: seconds)
        guard steps.count >= 4 else { return silent }
        // 400 ms blocks: four 100 ms steps each, a step apart.
        var blocks: [Double] = []
        for i in 0...(steps.count - 4) {
            let sum: Double = steps[i] + steps[i + 1] + steps[i + 2] + steps[i + 3]
            blocks.append(sum / 4)
        }
        func lufs(_ power: Double) -> Double { -0.691 + 10 * log10(max(power, 1e-20)) }
        let loud = blocks.filter { lufs($0) > Loudness.silence }
        guard !loud.isEmpty else { return silent }
        let gate = lufs(loud.reduce(0, +) / Double(loud.count)) - 10
        let kept = loud.filter { lufs($0) > gate }
        return Loudness(lufs: lufs(kept.reduce(0, +) / Double(kept.count)), peak: peakDB, seconds: seconds)
    }
}

extension Book {
    /// The gain (dB) for each file when the book is levelled, by file id: a disc's tracks get one
    /// gain (a disc is mastered as a whole, and its quiet and loud parts stay so), other files
    /// one each, pieces of one file the same. Files not measured yet get none.
    package var levellingGains: [UUID: Double] {
        var groups: [String: [AudioFile]] = [:]
        for file in chapters.flatMap(\.files) {
            groups[file.disc.map { "disc \($0)" } ?? "file \(file.storedName)", default: []].append(file)
        }
        var gains: [UUID: Double] = [:]
        for files in groups.values {
            guard let together = Self.loudness(of: files) else { continue }
            for f in files { gains[f.id] = together.levellingGain }
        }
        return gains
    }

    /// The stored files that still need measuring before the book can be levelled.
    package var unmeasuredFiles: [AudioFile] {
        var seen = Set<String>()
        return chapters.flatMap(\.files).filter { $0.loudness == nil && seen.insert($0.storedName).inserted }
    }

    /// A disc's loudness, when all its tracks are measured.
    package func loudness(ofDisc disc: Int) -> Loudness? {
        Self.loudness(of: chapters.flatMap(\.files).filter { $0.disc == disc })
    }

    /// Files' loudness together, each stored file counted once however many pieces it is cut
    /// into; nil unless every one is measured.
    package static func loudness(of files: [AudioFile]) -> Loudness? {
        var seen = Set<String>()
        var parts: [Loudness] = []
        for f in files where seen.insert(f.storedName).inserted {
            guard let l = f.loudness else { return nil }
            parts.append(l)
        }
        return Loudness.combined(parts)
    }
}
