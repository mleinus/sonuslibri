import AVFoundation
import AudiobookCore
import Synchronization

/// Reading a file's audio: the one way the audiobook writer, the stereo check and Find
/// Chapters read it, so a file Find Chapters hears is a file an audiobook can be made from.
package enum MacAudioReader {
    /// Of what was asked, the share a read must reach to count when the file stops early: some
    /// MP3 files end a little before their header says, and what they hold is kept.
    package static let enough = 0.98

    /// Float samples, interleaved, at the rate and channel count asked for (else the file's own).
    package static func floatPCM(sampleRate: Double? = nil, channels: Int? = nil) -> [String: Any] {
        var settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
                                       AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]
        if let sampleRate { settings[AVSampleRateKey] = sampleRate }
        if let channels { settings[AVNumberOfChannelsKey] = channels }
        return settings
    }

    /// A reader of `seconds` of the file's audio from `start` (to its end when nil), started.
    /// `settings` nil gives the samples as stored, for passing them through unchanged.
    package static func start(_ url: URL, from start: Double = 0, seconds: Double? = nil,
                              settings: [String: Any]?) async throws -> (reader: AVAssetReader, output: AVAssetReaderTrackOutput) {
        let name = url.lastPathComponent
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
            throw WriterError.cannotRead("\"\(name)\" has no audio.")
        }
        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: asset) } catch {
            throw WriterError.cannotRead("\"\(name)\" can't be opened: \(error.localizedDescription)")
        }
        if start > 0 || seconds != nil {
            reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600_000),
                                           duration: seconds.map { CMTime(seconds: $0, preferredTimescale: 600_000) } ?? .positiveInfinity)
        }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw WriterError.cannotRead("\"\(name)\" can't be decoded.") }
        reader.add(output)
        guard reader.startReading() else { throw damaged(name) }
        return (reader, output)
    }

    /// The one rule for a read that has run out: it counts when the reader finished, or when it
    /// failed after reaching `enough` of the `wanted` seconds; otherwise the file is damaged.
    package static func checkEnd(of reader: AVAssetReader, url: URL, reached: Double, wanted: Double) throws {
        guard counts(failed: reader.status == .failed, reached: reached, wanted: wanted) else { throw damaged(url.lastPathComponent) }
    }

    /// Whether a read that has run out counts (`checkEnd`), without the reader.
    package static func counts(failed: Bool, reached: Double, wanted: Double) -> Bool {
        !failed || (wanted.isFinite && wanted > 0 && reached >= wanted * enough)
    }

    /// A read that has waited this long for the decoder's next buffer has stalled: it is
    /// stopped and the file reported, so what was waiting on it (the Find Chapters queue) goes on.
    package static let stallLimit: Duration = .seconds(90)

    /// Reads `seconds` of the file from `start` (to its end when nil) as buffers in `format`
    /// (float, interleaved), giving each to `take` as it comes. A long stretch is read in pieces
    /// of at most `longest` seconds (`LongReads`); cancelling the task stops the read.
    package static func read(_ url: URL, from start: Double = 0, seconds: Double? = nil, as format: AVAudioFormat,
                             longest: Double = LongReads.longest,
                             take: (AVAudioPCMBuffer) throws -> Void) async throws {
        let name = url.lastPathComponent
        let wanted: Double
        if let seconds { wanted = seconds } else { wanted = ((try? await AVURLAsset(url: url).load(.duration).seconds) ?? .infinity) - start }
        let settings = floatPCM(sampleRate: format.sampleRate, channels: Int(format.channelCount))
        let pieces = LongReads.pieces(from: start, seconds: wanted, longest: longest)
        var reached = 0.0
        for (index, piece) in pieces.enumerated() {
            let last = index == pieces.count - 1
            // Asked for all of it, the last piece reads to wherever the file really ends.
            let (reader, output) = try await Self.start(url, from: piece.start, seconds: last && seconds == nil ? nil : piece.seconds,
                                                        settings: settings)
            let guarded = GuardedRead(reader)
            let watchdog = Task.detached {
                while !Task.isCancelled, !guarded.stopIfStalled(after: stallLimit) {
                    try? await Task.sleep(for: .seconds(5))
                }
            }
            defer { watchdog.cancel() }
            try await withTaskCancellationHandler {
                while let sample = guarded.next(from: output) {
                    let frames = CMSampleBufferGetNumSamples(sample)
                    guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { continue }
                    buffer.frameLength = AVAudioFrameCount(frames)
                    let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(frames), into: buffer.mutableAudioBufferList)
                    guard status == noErr else { throw damaged(name) }
                    let end = CMSampleBufferGetPresentationTimeStamp(sample) + CMSampleBufferGetDuration(sample)
                    if end.seconds.isFinite { reached = max(reached, end.seconds - start) }
                    do { try take(buffer) } catch { reader.cancelReading(); throw error }
                }
            } onCancel: {
                guarded.stop()
            }
            if guarded.stalled {
                throw WriterError.cannotRead("Reading \"\(name)\" stopped at \(Format.clock(reached)): the Mac's decoder gave no more audio.")
            }
            try Task.checkCancellation()
            // Only the end of the whole read may come a little early; a piece before it must be read whole.
            try checkEnd(of: reader, url: url, reached: reached, wanted: last ? wanted : piece.start + piece.seconds - start)
        }
    }

    static func damaged(_ name: String) -> WriterError {
        .cannotRead("The file \"\(name)\" appears to be damaged and can't be read.")
    }
}

/// A started read that can be stopped from another thread: when its task is cancelled, or when
/// the decoder has kept it waiting for a buffer longer than `MacAudioReader.stallLimit`.
/// (`copyNextSampleBuffer` blocks its thread, so cancelling the task alone can't reach it.)
private final class GuardedRead: @unchecked Sendable {
    private let reader: AVAssetReader
    private let state = Mutex<(waitingSince: ContinuousClock.Instant?, stalled: Bool)>((nil, false))

    init(_ reader: AVAssetReader) { self.reader = reader }

    var stalled: Bool { state.withLock { $0.stalled } }

    func next(from output: AVAssetReaderTrackOutput) -> CMSampleBuffer? {
        state.withLock { $0.waitingSince = .now }
        defer { state.withLock { $0.waitingSince = nil } }
        return output.copyNextSampleBuffer()
    }

    /// Stops the read when it has waited longer than `limit` for a buffer; true when it has.
    func stopIfStalled(after limit: Duration) -> Bool {
        let stalled = state.withLock { state in
            if let since = state.waitingSince, ContinuousClock.now - since > limit { state.stalled = true }
            return state.stalled
        }
        if stalled { reader.cancelReading() }
        return stalled
    }

    func stop() { reader.cancelReading() }
}
