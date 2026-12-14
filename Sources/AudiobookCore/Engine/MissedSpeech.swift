import Foundation

/// Speech a recogniser passed over in a whole file, heard again. The Mac's dictation recogniser
/// (Finnish and others) now and then fails inside a file without saying so, and gives nothing
/// for the next minute or so of speech; the same stretch heard on its own, in shorter pieces
/// when it fails again, is heard. Music or silence that long is heard again too, and gives
/// nothing again.
///
/// `hear` listens to a stretch of the file (its start and length in seconds) and gives its
/// words timed from the file's start, or nil when the recogniser failed on it.
package enum MissedSpeech {
    package typealias Hear = (_ start: Double, _ seconds: Double) async throws -> [HeardWord]?

    /// A stretch this long (seconds) with no words in a whole file is heard again on its own.
    package static let holeSeconds = 15.0
    /// A piece of a stretch heard again that still fails is given up at this length (seconds).
    package static let shortestPiece = 6.0
    /// How many times what is left of a stretch heard in part is heard again.
    package static let deepest = 6

    /// A file's next words with the words of each stretch before them that had none, in order.
    /// `heardTo` is where the last word given so far ended (0 at the start of the file).
    /// (`isolation`: `hear` is called where the caller runs.)
    package static func filled(_ words: [HeardWord], after heardTo: inout Double, isolation: isolated (any Actor)? = #isolation,
                               hear: Hear) async rethrows -> [HeardWord] {
        var all: [HeardWord] = []
        for word in words {
            if word.start - heardTo >= holeSeconds {
                all += try await hearAgain(from: heardTo, seconds: word.start - heardTo, isolation: isolation, hear: hear)
            }
            all.append(word)
            heardTo = max(heardTo, word.end)
        }
        return all
    }

    /// The words in a stretch that gave none when the whole file was heard. A stretch the
    /// recogniser fails on is heard as two halves, down to `shortestPiece`; so is one that gives
    /// nothing again (the failure is silent in a long stretch), down to `holeSeconds`, where
    /// nothing heard means nothing said. A stretch heard only in part (a few words, then
    /// nothing) has what is left of it heard the same way, to `deepest` such turns; as halves
    /// when nearly all of it is left, since heard whole again it would give the same. What
    /// still fails is left out.
    package static func hearAgain(from start: Double, seconds: Double, depth: Int = 0, isolation: isolated (any Actor)? = #isolation,
                                  hear: Hear) async rethrows -> [HeardWord] {
        let words = try await hear(start, seconds)
        if let words, !words.isEmpty {
            guard depth < deepest else { return words }
            var all: [HeardWord] = []
            var heardTo = start
            for word in words {
                all += try await left(from: heardTo, to: word.start, of: seconds, depth: depth, isolation: isolation, hear: hear)
                all.append(word)
                heardTo = max(heardTo, word.end)
            }
            return all + (try await left(from: heardTo, to: start + seconds, of: seconds, depth: depth, isolation: isolation, hear: hear))
        }
        guard seconds > (words == nil ? shortestPiece : holeSeconds) else { return [] }
        return try await halves(from: start, seconds: seconds, depth: depth, isolation: isolation, hear: hear)
    }

    /// What is left unheard, from `from` to `to`, of a stretch `whole` seconds long heard in part.
    private static func left(from: Double, to: Double, of whole: Double, depth: Int, isolation: isolated (any Actor)?,
                             hear: Hear) async rethrows -> [HeardWord] {
        guard to - from >= holeSeconds else { return [] }
        return to - from > whole * 0.8
            ? try await halves(from: from, seconds: to - from, depth: depth + 1, isolation: isolation, hear: hear)
            : try await hearAgain(from: from, seconds: to - from, depth: depth + 1, isolation: isolation, hear: hear)
    }

    private static func halves(from start: Double, seconds: Double, depth: Int, isolation: isolated (any Actor)?,
                               hear: Hear) async rethrows -> [HeardWord] {
        let half = seconds / 2
        let first = try await hearAgain(from: start, seconds: half, depth: depth, isolation: isolation, hear: hear)
        return first + (try await hearAgain(from: start + half, seconds: seconds - half, depth: depth, isolation: isolation, hear: hear))
    }
}
