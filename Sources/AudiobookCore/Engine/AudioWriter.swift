import Foundation

package struct WriterSegment: Sendable {
    package var url: URL
    package var start: Double
    package var duration: Double
    /// Decibels the samples are raised (or lowered) by, to level the book (#11). Only when
    /// encoding: files passed through stay as they are.
    package var gain: Double

    package init(url: URL, start: Double, duration: Double, gain: Double = 0) {
        self.url = url
        self.start = start
        self.duration = duration
        self.gain = gain
    }
}

package struct WriterChapter: Sendable {
    package var title: String
    package var start: Double
    package var duration: Double
    /// JPEG data shown while this chapter plays.
    package var image: Data?

    package init(title: String, start: Double, duration: Double, image: Data? = nil) {
        self.title = title
        self.start = start
        self.duration = duration
        self.image = image
    }
}

package enum WriterError: LocalizedError {
    case cannotRead(String)
    case cannotWrite(String)
    case canceled
    package var errorDescription: String? {
        switch self {
        case .cannotRead(let m): return m
        case .cannotWrite(let m): return m
        case .canceled: return "Creating the audiobook was stopped."
        }
    }
}

/// One MPEG-4 audio file to write: segments of source files played one after another, with
/// optional chapter markers, chapter pictures and tags. Used both for creating parts and for
/// importing CD tracks. The platform's AudioEngine does the writing (`write(to:)`).
///
/// Everything is given when it is made, so it can be handed to a background task.
package struct AudioWriter: Sendable {
    package let segments: [WriterSegment]
    package let chapters: [WriterChapter]
    package let metadata: [Tag]
    package let settings: AudioSettings
    package let passthrough: Bool
    /// Write Apple Lossless (an exact copy, for ripping CDs) at the settings' channels and rate.
    package let lossless: Bool
    /// The book's language code ("fi"): marked on the audio and chapter tracks.
    package let language: String?
    /// Checked as the writing goes; once set, the writing stops with WriterError.canceled.
    package let cancel: CancelFlag?
    /// How far the writing is, 0…1, called from the writing task about ten times a second.
    package let progress: @Sendable (Double) -> Void

    package init(segments: [WriterSegment], chapters: [WriterChapter] = [], metadata: [Tag] = [],
                 settings: AudioSettings, passthrough: Bool, lossless: Bool = false, language: String? = nil,
                 cancel: CancelFlag? = nil, progress: @escaping @Sendable (Double) -> Void = { _ in }) {
        self.segments = segments
        self.chapters = chapters
        self.metadata = metadata
        // Every caller gets settings the encoder can make (see AudioSettings.fittedToEncoder).
        self.settings = settings.fittedToEncoder()
        self.passthrough = passthrough
        self.lossless = lossless
        self.language = language
        self.cancel = cancel
        self.progress = progress
    }

    package var totalDuration: Double { segments.reduce(0) { $0 + $1.duration } }

    package func write(to url: URL) async throws {
        try await Platform.audio.write(self, to: url)
    }
}
