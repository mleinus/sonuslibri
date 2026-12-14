import AVFoundation
import Accelerate
import AppKit
import AudiobookCore

/// Writes an AudioWriter's file with AVFoundation: the audio (encoded, passed through or
/// Apple Lossless), a QuickTime text chapter track, a JPEG chapter-picture track and the tags.
package struct MacAudioWriter {
    let job: AudioWriter
    var segments: [WriterSegment] { job.segments }
    var chapters: [WriterChapter] { job.chapters }
    var metadata: [Tag] { job.metadata }
    var settings: AudioSettings { job.settings }
    var passthrough: Bool { job.passthrough }
    var lossless: Bool { job.lossless }
    var language: String? { job.language }
    var cancel: CancelFlag? { job.cancel }
    var progress: @Sendable (Double) -> Void { job.progress }
    var totalDuration: Double { job.totalDuration }

    private func isCanceled() -> Bool { cancel?.isSet ?? false }

    /// Players read a track's language from its three-letter code and its full language tag.
    private func markLanguage(_ input: AVAssetWriterInput) {
        guard let language, let code = BookLanguage.trackCode(language) else { return }
        input.languageCode = code
        input.extendedLanguageTag = language
    }

    func write(to url: URL) async throws {
        try? FileManager.default.removeItem(at: url)
        let writer: AVAssetWriter
        do { writer = try AVAssetWriter(outputURL: url, fileType: .m4a) } catch {
            throw WriterError.cannotWrite("Unable to create \"\(url.lastPathComponent)\": \(error.localizedDescription)")
        }
        writer.shouldOptimizeForNetworkUse = true
        writer.metadata = metadata.map(MacTags.item)

        let audioInput: AVAssetWriterInput
        if lossless {
            var layout = AudioChannelLayout()
            layout.mChannelLayoutTag = settings.channels == 1 ? kAudioChannelLayoutTag_Mono : kAudioChannelLayoutTag_Stereo
            let layoutData = Data(bytes: &layout, count: MemoryLayout<AudioChannelLayout>.size)
            audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatAppleLossless,
                AVSampleRateKey: settings.sampleRate,
                AVNumberOfChannelsKey: settings.channels,
                AVEncoderBitDepthHintKey: 16,
                AVChannelLayoutKey: layoutData
            ])
        } else if passthrough {
            let hint = try await firstFormatDescription()
            audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: hint)
        } else {
            var layout = AudioChannelLayout()
            layout.mChannelLayoutTag = settings.channels == 1 ? kAudioChannelLayoutTag_Mono : kAudioChannelLayoutTag_Stereo
            let layoutData = Data(bytes: &layout, count: MemoryLayout<AudioChannelLayout>.size)
            audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: settings.encoder.formatID,
                AVSampleRateKey: settings.sampleRate,
                AVNumberOfChannelsKey: settings.channels,
                AVEncoderBitRateKey: settings.dataRate,
                AVChannelLayoutKey: layoutData
            ])
        }
        audioInput.expectsMediaDataInRealTime = false
        markLanguage(audioInput)
        guard writer.canAdd(audioInput) else {
            throw WriterError.cannotWrite("These audio settings (\(settings.summary), \(settings.encoder.title)) aren't supported by the encoder.")
        }
        writer.add(audioInput)

        var textInput: AVAssetWriterInput?
        var imageInput: AVAssetWriterInput?
        var textSamples: [CMSampleBuffer] = []
        var imageSamples: [CMSampleBuffer] = []
        if !chapters.isEmpty {
            let desc = try MacAudioWriter.textFormatDescription()
            let input = AVAssetWriterInput(mediaType: .text, outputSettings: nil, sourceFormatHint: desc)
            input.marksOutputTrackAsEnabled = false
            markLanguage(input)
            if writer.canAdd(input) {
                writer.add(input)
                if audioInput.canAddTrackAssociation(withTrackOf: input, type: AVAssetTrack.AssociationType.chapterList.rawValue) {
                    audioInput.addTrackAssociation(withTrackOf: input, type: AVAssetTrack.AssociationType.chapterList.rawValue)
                }
                textInput = input
                textSamples = try chapters.map { try Self.textSample($0.title, start: $0.start, duration: $0.duration, format: desc) }
            }
            if let first = chapters.compactMap(\.image).first, let size = NSImage(data: first)?.pixelSize {
                var desc: CMVideoFormatDescription?
                CMVideoFormatDescriptionCreate(allocator: nil, codecType: kCMVideoCodecType_JPEG,
                                               width: Int32(size.width), height: Int32(size.height),
                                               extensions: nil, formatDescriptionOut: &desc)
                if let desc {
                    let input = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: desc)
                    input.marksOutputTrackAsEnabled = false
                    if writer.canAdd(input) {
                        writer.add(input)
                        if audioInput.canAddTrackAssociation(withTrackOf: input, type: AVAssetTrack.AssociationType.chapterList.rawValue) {
                            audioInput.addTrackAssociation(withTrackOf: input, type: AVAssetTrack.AssociationType.chapterList.rawValue)
                        }
                        imageInput = input
                        var lastImage = first
                        imageSamples = try chapters.map { ch in
                            if let img = ch.image { lastImage = img }
                            return try Self.dataSample(lastImage, start: ch.start, duration: ch.duration, format: desc)
                        }
                    }
                }
            }
        }

        guard writer.startWriting() else {
            throw WriterError.cannotWrite(writer.error?.localizedDescription ?? "Unable to start writing.")
        }
        writer.startSession(atSourceTime: .zero)

        // Chapter tracks are marked finished as soon as their last sample is in, otherwise the
        // writer keeps waiting for chapter data to cover audio past the final marker.
        func feedChapters() -> Bool {
            var progressed = false
            if let t = textInput, !textSamples.isEmpty, t.isReadyForMoreMediaData {
                t.append(textSamples.removeFirst()); progressed = true
                if textSamples.isEmpty { t.markAsFinished() }
            }
            if let v = imageInput, !imageSamples.isEmpty, v.isReadyForMoreMediaData {
                v.append(imageSamples.removeFirst()); progressed = true
                if imageSamples.isEmpty { v.markAsFinished() }
            }
            return progressed
        }

        // Each segment is placed right after what was already written, so encoder priming and
        // packet rounding at the joins can never make timestamps overlap.
        var writtenEnd = CMTime.zero
        var lastReport = Date.distantPast
        let total = max(totalDuration, 0.001)
        // Decoded, a long segment is read in pieces (`LongReads`); passed through, it isn't
        // decoded, and the first and last segments keep their trims.
        let reads = passthrough ? segments.map { SegmentRead(piece: $0, before: 0, whole: $0.duration) } : segments.flatMap(\.reads)
        do {
            for (index, read) in reads.enumerated() {
                let segment = read.piece
                let (reader, output) = try await MacAudioReader.start(
                    segment.url, from: segment.start, seconds: segment.duration,
                    settings: passthrough ? nil : MacAudioReader.floatPCM(sampleRate: settings.sampleRate, channels: settings.channels))
                var isFirstBuffer = true
                // How far into the segment the file has been read, for the damaged-file rule.
                var reached = 0.0
                let factor = Float(pow(10, segment.gain / 20))
                func nextBuffer() throws -> CMSampleBuffer? {
                    while let b = output.copyNextSampleBuffer() {
                        let end = CMSampleBufferGetPresentationTimeStamp(b) + CMSampleBufferGetDuration(b)
                        if end.seconds.isFinite { reached = max(reached, end.seconds - segment.start) }
                        guard passthrough else { return factor == 1 ? b : try Self.scaled(b, by: factor) }
                        let keepStart = index == 0 && isFirstBuffer
                        isFirstBuffer = false
                        if let kept = Self.stripMidTrackTrims(b, keepStart: keepStart, keepEnd: index == reads.count - 1) {
                            return kept
                        }
                    }
                    return nil
                }
                var pending: CMSampleBuffer? = try nextBuffer()
                let firstPTS = pending.map { CMSampleBufferGetPresentationTimeStamp($0) } ?? .zero
                let shift = writtenEnd - (firstPTS.isValid ? firstPTS : .zero)
                while pending != nil || !textSamples.isEmpty || !imageSamples.isEmpty {
                    if isCanceled() { reader.cancelReading(); throw WriterError.canceled }
                    if writer.status == .failed {
                        reader.cancelReading()
                        throw WriterError.cannotWrite(writer.error?.localizedDescription ?? "Unable to write audio.")
                    }
                    var progressed = false
                    progressed = feedChapters() || progressed
                    if let buffer = pending, audioInput.isReadyForMoreMediaData {
                        let shifted = Self.retimed(buffer, by: shift) ?? buffer
                        guard audioInput.append(shifted) else {
                            throw WriterError.cannotWrite(writer.error?.localizedDescription ?? "Unable to write audio.")
                        }
                        let end = CMSampleBufferGetPresentationTimeStamp(shifted) + CMSampleBufferGetDuration(shifted)
                        if end.isValid && end > writtenEnd { writtenEnd = end }
                        // About ten reports a second: each one is a trip to the main thread.
                        if writtenEnd.seconds.isFinite, Date().timeIntervalSince(lastReport) >= 0.1 {
                            lastReport = Date()
                            progress(min(1, writtenEnd.seconds / total))
                        }
                        pending = try nextBuffer()
                        progressed = true
                    }
                    if pending == nil {
                        try MacAudioReader.checkEnd(of: reader, url: segment.url, reached: read.before + reached, wanted: read.whole)
                    }
                    if pending == nil { break }
                    if !progressed { try await Task.sleep(nanoseconds: 2_000_000) }
                }
            }
            // Chapter samples beyond the audio still have to be delivered before finishing.
            while !textSamples.isEmpty || !imageSamples.isEmpty {
                if isCanceled() { throw WriterError.canceled }
                if writer.status == .failed { throw WriterError.cannotWrite(writer.error?.localizedDescription ?? "Unable to write chapters.") }
                if !feedChapters() { try await Task.sleep(nanoseconds: 2_000_000) }
            }
        } catch {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        audioInput.markAsFinished()
        writer.endSession(atSourceTime: CMTime(seconds: total, preferredTimescale: 600_000))
        await writer.finishWriting()
        if writer.status != .completed {
            throw WriterError.cannotWrite(writer.error?.localizedDescription ?? "Unable to finish writing.")
        }
        progress(1)
    }

    private func firstFormatDescription() async throws -> CMFormatDescription? {
        guard let first = segments.first else { return nil }
        let tracks = try await AVURLAsset(url: first.url).loadTracks(withMediaType: .audio)
        return try await tracks.first?.load(.formatDescriptions).first
    }

    /// The writer only accepts trimmed packets at the very start and end of a track, so
    /// trims inside the joined track are dropped: fully trimmed packets (encoder priming)
    /// are skipped and partly trimmed ones are kept whole.
    private static func stripMidTrackTrims(_ buffer: CMSampleBuffer, keepStart: Bool, keepEnd: Bool) -> CMSampleBuffer? {
        let startKey = kCMSampleBufferAttachmentKey_TrimDurationAtStart
        let endKey = kCMSampleBufferAttachmentKey_TrimDurationAtEnd
        let duration = CMSampleBufferGetDuration(buffer)
        var trimmed = CMTime.zero
        if let d = CMGetAttachment(buffer, key: startKey, attachmentModeOut: nil) as? NSDictionary {
            trimmed = trimmed + CMTimeMakeFromDictionary(d)
        }
        if let d = CMGetAttachment(buffer, key: endKey, attachmentModeOut: nil) as? NSDictionary {
            trimmed = trimmed + CMTimeMakeFromDictionary(d)
        }
        if trimmed.isValid, duration.isValid, trimmed >= duration, !(keepStart || keepEnd) { return nil }
        if !keepStart { CMRemoveAttachment(buffer, key: startKey) }
        if !keepEnd { CMRemoveAttachment(buffer, key: endKey) }
        return buffer
    }

    /// A copy of a buffer of float samples, each multiplied by `factor` (levelling, #11).
    private static func scaled(_ buffer: CMSampleBuffer, by factor: Float) throws -> CMSampleBuffer {
        let failed = WriterError.cannotWrite("The volume couldn't be levelled.")
        guard let block = CMSampleBufferGetDataBuffer(buffer), let format = CMSampleBufferGetFormatDescription(buffer) else { throw failed }
        let length = CMBlockBufferGetDataLength(block)
        var copy: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: length, blockAllocator: nil,
                                                 customBlockSource: nil, offsetToData: 0, dataLength: length,
                                                 flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &copy) == kCMBlockBufferNoErr,
              let copy else { throw failed }
        var data: UnsafeMutablePointer<CChar>?
        guard CMBlockBufferGetDataPointer(copy, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: nil, dataPointerOut: &data) == kCMBlockBufferNoErr,
              let data, CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: data) == kCMBlockBufferNoErr else { throw failed }
        data.withMemoryRebound(to: Float.self, capacity: length / 4) { samples in
            var f = factor
            vDSP_vsmul(samples, 1, &f, samples, 1, vDSP_Length(length / 4))
        }
        var out: CMSampleBuffer?
        guard CMAudioSampleBufferCreateReadyWithPacketDescriptions(
                allocator: nil, dataBuffer: copy, formatDescription: format, sampleCount: CMSampleBufferGetNumSamples(buffer),
                presentationTimeStamp: CMSampleBufferGetPresentationTimeStamp(buffer), packetDescriptions: nil, sampleBufferOut: &out) == noErr,
              let out else { throw failed }
        return out
    }

    private static func retimed(_ buffer: CMSampleBuffer, by shift: CMTime) -> CMSampleBuffer? {
        var count: CMItemCount = 0
        CMSampleBufferGetSampleTimingInfoArray(buffer, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count)
        guard count > 0 else { return nil }
        var timing = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(), count: count)
        CMSampleBufferGetSampleTimingInfoArray(buffer, entryCount: count, arrayToFill: &timing, entriesNeededOut: &count)
        for i in timing.indices {
            if timing[i].presentationTimeStamp.isValid { timing[i].presentationTimeStamp = timing[i].presentationTimeStamp + shift }
            if timing[i].decodeTimeStamp.isValid { timing[i].decodeTimeStamp = timing[i].decodeTimeStamp + shift }
        }
        var out: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(allocator: nil, sampleBuffer: buffer, sampleTimingEntryCount: count,
                                              sampleTimingArray: &timing, sampleBufferOut: &out)
        return out
    }

    // MARK: Chapter samples

    package static func textFormatDescription() throws -> CMFormatDescription {
        let color: [String: Any] = [kCMTextFormatDescriptionColor_Red as String: 0, kCMTextFormatDescriptionColor_Green as String: 0,
                                    kCMTextFormatDescriptionColor_Blue as String: 0, kCMTextFormatDescriptionColor_Alpha as String: 255]
        let extensions: [String: Any] = [
            kCMTextFormatDescriptionExtension_DisplayFlags as String: 0,
            kCMTextFormatDescriptionExtension_BackgroundColor as String: color,
            kCMTextFormatDescriptionExtension_DefaultTextBox as String: [
                kCMTextFormatDescriptionRect_Top as String: 0, kCMTextFormatDescriptionRect_Left as String: 0,
                kCMTextFormatDescriptionRect_Bottom as String: 0, kCMTextFormatDescriptionRect_Right as String: 0],
            kCMTextFormatDescriptionExtension_DefaultStyle as String: [
                kCMTextFormatDescriptionStyle_StartChar as String: 0, kCMTextFormatDescriptionStyle_EndChar as String: 0,
                kCMTextFormatDescriptionStyle_Font as String: 1, kCMTextFormatDescriptionStyle_FontFace as String: 0,
                kCMTextFormatDescriptionStyle_ForegroundColor as String: color,
                kCMTextFormatDescriptionStyle_FontSize as String: 12],
            kCMTextFormatDescriptionExtension_HorizontalJustification as String: 0,
            kCMTextFormatDescriptionExtension_VerticalJustification as String: 0,
            kCMTextFormatDescriptionExtension_FontTable as String: ["1": "Sans-Serif"]
        ]
        var desc: CMFormatDescription?
        let status = CMFormatDescriptionCreate(allocator: nil, mediaType: kCMMediaType_Text,
                                               mediaSubType: 0x7478_3367, // 'tx3g' timed text

                                               extensions: extensions as CFDictionary, formatDescriptionOut: &desc)
        guard status == noErr, let desc else { throw WriterError.cannotWrite("Unable to create chapter markers (\(status)).") }
        return desc
    }

    package static func textSample(_ text: String, start: Double, duration: Double, format: CMFormatDescription) throws -> CMSampleBuffer {
        let utf8 = Array(text.utf8.prefix(65_000))
        var bytes = [UInt8(utf8.count >> 8 & 0xff), UInt8(utf8.count & 0xff)]
        bytes.append(contentsOf: utf8)
        return try dataSample(Data(bytes), start: start, duration: duration, format: format)
    }

    package static let chapterTimescale: CMTimeScale = 1000

    package static func dataSample(_ data: Data, start: Double, duration: Double, format: CMFormatDescription) throws -> CMSampleBuffer {
        var block: CMBlockBuffer?
        var status = CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: data.count,
                                                        blockAllocator: nil, customBlockSource: nil, offsetToData: 0,
                                                        dataLength: data.count, flags: kCMBlockBufferAssureMemoryNowFlag,
                                                        blockBufferOut: &block)
        guard status == noErr, let block else { throw WriterError.cannotWrite("Unable to create chapter data (\(status)).") }
        status = data.withUnsafeBytes { raw in
            CMBlockBufferReplaceDataBytes(with: raw.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: data.count)
        }
        guard status == noErr else { throw WriterError.cannotWrite("Unable to fill chapter data (\(status)).") }
        // Chapter samples are timed in milliseconds: an MP4 sample's length is a 32-bit count of
        // its track's time units, so at 1/600000 s a chapter of 59.65 minutes or more overflowed
        // and the writer failed with "The operation could not be completed". At 1/1000 s a
        // chapter can last 596 hours. Start and end are rounded the same way so markers stay
        // back to back.
        let begin = CMTime(seconds: start, preferredTimescale: Self.chapterTimescale)
        let end = CMTime(seconds: start + duration, preferredTimescale: Self.chapterTimescale)
        var timing = CMSampleTimingInfo(duration: max(end - begin, CMTime(value: 1, timescale: Self.chapterTimescale)),
                                        presentationTimeStamp: begin, decodeTimeStamp: .invalid)
        var size = data.count
        var sample: CMSampleBuffer?
        status = CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1,
                                           sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                                           sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample)
        guard status == noErr, let sample else { throw WriterError.cannotWrite("Unable to create chapter sample (\(status)).") }
        return sample
    }
}
