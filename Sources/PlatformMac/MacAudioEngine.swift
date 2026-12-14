import AVFoundation
import AudioToolbox
import UniformTypeIdentifiers
import AudiobookCore

/// The Mac's AudioEngine: AVFoundation reads and writes the files, AudioToolbox answers which
/// bit rates the encoder can make. Installed at start with `Platform.install(audio:)`.
package struct MacAudioEngine: AudioEngine {
    package init() {}

    package func probe(_ url: URL) async throws -> ProbedAudio {
        try await MacAudioProbe.probe(url)
    }

    package func write(_ job: AudioWriter, to url: URL) async throws {
        try await MacAudioWriter(job: job).write(to: url)
    }

    package func duration(of url: URL) async throws -> Double {
        try await AVURLAsset(url: url).load(.duration).seconds
    }

    package func isTrueStereo(_ url: URL, seconds: Double) async -> Bool? {
        await MacAudioProbe.isTrueStereo(url, seconds: seconds)
    }

    package func readsAudio(extension ext: String) -> Bool {
        UTType(filenameExtension: ext)?.conforms(to: .audio) ?? false
    }

    package func encodableBitRates(format formatID: UInt32, sampleRate: Double, channels: Int) -> [Int] {
        let ch = UInt32(max(1, channels))
        var input = AudioStreamBasicDescription(mSampleRate: sampleRate, mFormatID: kAudioFormatLinearPCM,
                                                mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                                                mBytesPerPacket: 4 * ch, mFramesPerPacket: 1, mBytesPerFrame: 4 * ch,
                                                mChannelsPerFrame: ch, mBitsPerChannel: 32, mReserved: 0)
        var output = AudioStreamBasicDescription(mSampleRate: sampleRate, mFormatID: formatID, mFormatFlags: 0,
                                                 mBytesPerPacket: 0, mFramesPerPacket: 0, mBytesPerFrame: 0,
                                                 mChannelsPerFrame: ch, mBitsPerChannel: 0, mReserved: 0)
        var rates: [Int] = []
        var converter: AudioConverterRef?
        if AudioConverterNew(&input, &output, &converter) == noErr, let converter {
            var size: UInt32 = 0
            if AudioConverterGetPropertyInfo(converter, kAudioConverterApplicableEncodeBitRates, &size, nil) == noErr, size > 0 {
                var ranges = [AudioValueRange](repeating: AudioValueRange(), count: Int(size) / MemoryLayout<AudioValueRange>.size)
                if AudioConverterGetProperty(converter, kAudioConverterApplicableEncodeBitRates, &size, &ranges) == noErr {
                    rates = Array(Set(ranges.flatMap { [Int($0.mMinimum), Int($0.mMaximum)] }.filter { $0 > 0 })).sorted()
                }
            }
            AudioConverterDispose(converter)
        }
        return rates
    }
}

/// Core's neutral tags as AVFoundation metadata items.
enum MacTags {
    static func item(_ tag: Tag) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        switch tag.key {
        case .atom(let key):
            item.keySpace = .iTunes
            item.key = key as NSString
        case .freeform(let name):
            item.identifier = AVMetadataIdentifier(rawValue: "itlk/com.apple.iTunes.\(name)")
        }
        switch tag.value {
        case .text(let text):
            item.value = text as NSString
            item.dataType = kCMMetadataBaseDataType_UTF8 as String
        case .jpeg(let data):
            item.value = data as NSData
            item.dataType = kCMMetadataBaseDataType_JPEG as String
        case .int8(let n):
            item.value = NSNumber(value: n)
            item.dataType = kCMMetadataBaseDataType_SInt8 as String
        case .int16(let n):
            item.value = NSNumber(value: n)
            item.dataType = kCMMetadataBaseDataType_SInt16 as String
        case .bytes(let data):
            item.value = data as NSData
        }
        return item.copy() as! AVMetadataItem
    }
}
