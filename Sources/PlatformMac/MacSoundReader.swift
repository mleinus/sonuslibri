import AVFoundation
import AudiobookCore

/// The Mac's decoder for listening (pauses, loudness): AVFoundation, through `MacAudioReader`.
package struct MacSoundReader: SoundReader {
    package init() {}

    package func read(_ url: URL, from start: Double, seconds: Double?, sampleRate: Double, channels: Int,
                      take: (UnsafeBufferPointer<Float>) throws -> Void) async throws {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate,
                                         channels: AVAudioChannelCount(channels), interleaved: true) else {
            throw WriterError.cannotRead("“\(url.lastPathComponent)” can't be read.")
        }
        try await MacAudioReader.read(url, from: start, seconds: seconds, as: format) { buffer in
            // A buffer without samples still reaches `take`, empty, so a stop request is seen.
            let samples = buffer.floatChannelData?[0]
            try take(UnsafeBufferPointer(start: samples, count: samples == nil ? 0 : Int(buffer.frameLength) * channels))
        }
    }

    package func readCDAudio(_ url: URL, take: (Data) throws -> Void) async throws {
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
                                       AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
                                       AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 2]
        let (reader, output) = try await MacAudioReader.start(url, settings: settings)
        while let sample = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            var data = Data(count: CMBlockBufferGetDataLength(block))
            let status = data.withUnsafeMutableBytes { raw in
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: raw.count, destination: raw.baseAddress!)
            }
            guard status == kCMBlockBufferNoErr else {
                reader.cancelReading()
                throw WriterError.cannotRead("“\(url.lastPathComponent)” can't be read.")
            }
            do { try take(data) } catch {
                reader.cancelReading()
                throw error
            }
        }
        if reader.status == .failed { throw WriterError.cannotRead("“\(url.lastPathComponent)” can't be read to the end.") }
    }
}
