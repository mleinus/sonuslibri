import Foundation
import Testing
import AudiobookCore
import PlatformTools

@Suite struct DecodedSound {
    let sound = FFmpegSound()

    @Test func aSineIsReadAtTheAskedRateAndChannels() async throws {
        var count = 0
        var peak: Float = 0
        try await sound.read(try await MadeAudio.file("plain.wav"), from: 0, seconds: nil, sampleRate: 16_000, channels: 1) { block in
            count += block.count
            for sample in block { peak = max(peak, abs(sample)) }
        }
        // 2.5 seconds at 16 kHz, one channel; FFmpeg's sine is an eighth of full scale.
        #expect(abs(count - 40_000) < 200, "got \(count) samples")
        #expect(abs(peak - 0.125) < 0.02, "got a peak of \(peak)")
    }

    @Test func readingFromTheMiddle() async throws {
        var count = 0
        try await sound.read(try await MadeAudio.file("plain.wav"), from: 1, seconds: 0.5, sampleRate: 44_100, channels: 2) { count += $0.count }
        #expect(abs(count - 44_100) < 400, "half a second of stereo, got \(count) samples")
    }

    @Test func aStartAHairAfterZeroIsRead() async throws {
        // What is left over from subtracting two times: FFmpeg doesn't take "1.4e-14" as a time.
        var count = 0
        try await FFmpegSound().read(try await MadeAudio.file("tone-a.wav"), from: 1.4210854715202004e-14, seconds: 0.5, sampleRate: 16000, channels: 1) { count += $0.count }
        #expect(abs(count - 8000) < 200)
    }

    @Test func takeThrowingStopsTheRead() async throws {
        struct Enough: Error {}
        let file = try await MadeAudio.file("plain.wav")
        await #expect(throws: Enough.self) {
            try await sound.read(file, from: 0, seconds: nil, sampleRate: 44_100, channels: 2) { _ in throw Enough() }
        }
    }

    @Test func aFileThatCannotBeReadThrows() async throws {
        let file = try await MadeAudio.file("notes.txt")
        await #expect(throws: WriterError.self) {
            try await sound.read(file, from: 0, seconds: nil, sampleRate: 44_100, channels: 2) { _ in }
        }
    }

    @Test func cdAudioComesBackByteForByte() async throws {
        // A second of CD audio with every sample different, as a WAV file.
        var samples = Data()
        for i in 0..<(44_100 * 2) { withUnsafeBytes(of: Int16(truncatingIfNeeded: i &* 31 &- 12_345).littleEndian) { samples.append(contentsOf: $0) } }
        var wav = Data()
        func tag(_ s: String) { wav.append(contentsOf: Array(s.utf8)) }
        func le32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { wav.append(contentsOf: $0) } }
        func le16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { wav.append(contentsOf: $0) } }
        tag("RIFF"); le32(36 + samples.count); tag("WAVE")
        tag("fmt "); le32(16); le16(1); le16(2); le32(44_100); le32(44_100 * 4); le16(4); le16(16)
        tag("data"); le32(samples.count)
        wav.append(samples)
        let file = MadeAudio.folder.appendingPathComponent("exact-\(UUID().uuidString).wav")
        try wav.write(to: file)
        var read = Data()
        try await sound.readCDAudio(file) { read.append($0) }
        #expect(read == samples)
    }

    @Test func twoDifferentChannelsAreTrueStereoAndTwoEqualOnesAreNot() async throws {
        let same = MadeAudio.folder.appendingPathComponent("same-\(UUID().uuidString).wav")
        try await MadeAudio.make(MadeAudio.sine(440, seconds: 2) + ["-ac", "2", same.path])
        let different = MadeAudio.folder.appendingPathComponent("different-\(UUID().uuidString).wav")
        try await MadeAudio.make(MadeAudio.sine(440, seconds: 2) + MadeAudio.sine(660, seconds: 2)
                                 + ["-filter_complex", "[0:a][1:a]amerge=inputs=2", "-ac", "2", different.path])
        let mono = MadeAudio.folder.appendingPathComponent("mono-\(UUID().uuidString).wav")
        try await MadeAudio.make(MadeAudio.sine(440, seconds: 2) + ["-ac", "1", mono.path])
        let silent = MadeAudio.folder.appendingPathComponent("silent-\(UUID().uuidString).wav")
        try await MadeAudio.make(["-f", "lavfi", "-i", "anullsrc=r=44100:cl=stereo", "-t", "1", silent.path])
        #expect(await FFmpegSound.isTrueStereo(same, seconds: 10) == false)
        #expect(await FFmpegSound.isTrueStereo(different, seconds: 10) == true)
        #expect(await FFmpegSound.isTrueStereo(mono, seconds: 10) == false)
        #expect(await FFmpegSound.isTrueStereo(silent, seconds: 10) == nil, "silence can't be told")
        #expect(await FFmpegSound.isTrueStereo(try await MadeAudio.file("notes.txt"), seconds: 10) == nil)
    }
}
