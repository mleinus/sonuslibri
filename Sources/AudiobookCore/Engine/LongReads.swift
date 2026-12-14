import Foundation

/// Apple's decoder stops for good, without an error, once one read has given about 2³¹
/// samples: 13½ hours of a 44.1 kHz file (a one-file 30-hour MP3 froze Find Chapters there).
/// A read that starts part way into the file counts from where it starts, so a long stretch is
/// read as several shorter ones, one after another.
package enum LongReads {
    /// The most one read covers: well under the limit at any rate up to 96 kHz.
    package static let longest = 4 * 3600.0

    /// The starts and lengths of the reads that cover `seconds` from `start`, each at most
    /// `longest` (a last bit under a second long goes with the one before). One read when
    /// `seconds` isn't known.
    package static func pieces(from start: Double, seconds: Double, longest: Double = longest) -> [(start: Double, seconds: Double)] {
        guard seconds.isFinite, seconds > longest else { return [(start, seconds)] }
        var pieces: [(start: Double, seconds: Double)] = []
        var at = 0.0
        while at < seconds {
            let left = seconds - at
            let length = left <= longest + 1 ? left : longest
            pieces.append((start + at, length))
            at += length
        }
        return pieces
    }
}

/// One read of a writer segment: all of it, or one of the pieces a long one is read in.
package struct SegmentRead: Sendable {
    package var piece: WriterSegment
    /// Seconds of the segment read before this piece.
    package var before: Double
    /// The whole segment's length, for the rule on files that end a little early.
    package var whole: Double

    package init(piece: WriterSegment, before: Double, whole: Double) {
        self.piece = piece
        self.before = before
        self.whole = whole
    }
}

extension WriterSegment {
    /// The reads that decode this segment (`LongReads`).
    package var reads: [SegmentRead] {
        LongReads.pieces(from: start, seconds: duration).map { piece in
            SegmentRead(piece: WriterSegment(url: url, start: piece.start, duration: piece.seconds, gain: gain),
                        before: piece.start - start, whole: duration)
        }
    }
}
