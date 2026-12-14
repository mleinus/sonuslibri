import Foundation

/// Decoded sound from an audio file, for what listens to it rather than copies it: finding
/// pauses, measuring loudness, speech. Each platform supplies one (the Mac's is
/// `MacSoundReader` over AVFoundation; elsewhere FFmpeg) and installs it at start.
package protocol SoundReader: Sendable {
    /// Reads `seconds` of the file from `start` (to its end when nil) as float samples at
    /// `sampleRate`, interleaved over `channels`, giving each block to `take` as it comes.
    /// Whatever `take` throws stops the read and is thrown on.
    func read(_ url: URL, from start: Double, seconds: Double?, sampleRate: Double, channels: Int,
              take: (UnsafeBufferPointer<Float>) throws -> Void) async throws
    /// Reads the whole file as CD audio, exactly (16-bit little-endian samples, 44.1 kHz,
    /// stereo, interleaved: 4 bytes a frame), giving each piece to `take` as it comes, so a
    /// lossless rip can be checked sample for sample. Whatever `take` throws stops the read
    /// and is thrown on.
    func readCDAudio(_ url: URL, take: (Data) throws -> Void) async throws
}
