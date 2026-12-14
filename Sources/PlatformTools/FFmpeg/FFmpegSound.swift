import Foundation
import AudiobookCore

/// Decoded sound through FFmpeg, which writes the samples to its output as they are asked for
/// (float for listening, 16-bit for checking CD audio) and this reads them as they come.
package struct FFmpegSound: SoundReader {
    package init() {}

    package func read(_ url: URL, from start: Double, seconds: Double?, sampleRate: Double, channels: Int,
                      take: (UnsafeBufferPointer<Float>) throws -> Void) async throws {
        var arguments = ["-v", "error", "-nostdin"]
        if start > 0 { arguments += ["-ss", Tools.time(start)] }
        if let seconds { arguments += ["-t", Tools.time(seconds)] }
        arguments += Tools.localOnly + ["-i", url.path, "-vn", "-sn", "-map", "0:a:0", "-f", "f32le", "-ac", String(channels), "-ar", String(Int(sampleRate)), "-"]
        // Pieces come as the pipe hands them over, not on sample boundaries: what is left of a
        // sample waits for the next piece.
        var rest = Data()
        let result = try await ToolRunner.stream(try Tools.require("ffmpeg"), arguments) { piece in
            rest.append(piece)
            let whole = rest.count - rest.count % MemoryLayout<Float>.size
            guard whole > 0 else { return }
            try rest.prefix(whole).withUnsafeBytes { raw in
                // A copy lines the bytes up as floats whatever the piece's address was.
                let samples = Array(raw.bindMemory(to: UInt8.self)).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
                try samples.withUnsafeBufferPointer { try take($0) }
            }
            rest = Data(rest.dropFirst(whole))
        }
        if result.status != 0 { throw WriterError.cannotRead(Self.unreadable(url, result)) }
    }

    package func readCDAudio(_ url: URL, take: (Data) throws -> Void) async throws {
        let result = try await ToolRunner.stream(try Tools.require("ffmpeg"),
            ["-v", "error", "-nostdin"] + Tools.localOnly + ["-i", url.path, "-vn", "-sn", "-map", "0:a:0", "-f", "s16le", "-ac", "2", "-ar", "44100", "-"], take: take)
        if result.status != 0 { throw WriterError.cannotRead(Self.unreadable(url, result)) }
    }

    private static func unreadable(_ url: URL, _ result: ToolResult) -> String {
        let why = result.errorTail.split(separator: "\n").last.map(String.init) ?? ""
        return "“\(url.lastPathComponent)” can't be read" + (why.isEmpty ? "." : ": \(why)")
    }

    /// Whether a file's two channels carry different sound (true stereo) or the same sound
    /// (mono recorded as stereo, as on many spoken-word CDs). Listens to up to `seconds` from
    /// a quarter of the way in, as the Mac does. Nil when it can't tell (silence, unreadable).
    package static func isTrueStereo(_ url: URL, seconds: Double) async -> Bool? {
        guard let probed = try? await FFmpegProbe.probe(url) else { return nil }
        if probed.channels < 2 { return false }
        let start = probed.duration > seconds * 2 ? min(probed.duration * 0.25, 600) : 0
        var difference = 0.0, total = 0.0
        do {
            try await FFmpegSound().read(url, from: start, seconds: seconds, sampleRate: probed.sampleRate > 0 ? probed.sampleRate : 44_100, channels: 2) { block in
                var i = 0
                while i + 1 < block.count {
                    let l = Double(block[i]), r = Double(block[i + 1])
                    difference += (l - r) * (l - r)
                    total += l * l + r * r
                    i += 2
                }
            }
        } catch {
            return nil
        }
        guard total > 1e-6 else { return nil }
        // Channels within -30 dB of each other count as the same sound.
        return difference / total > 0.001
    }
}
