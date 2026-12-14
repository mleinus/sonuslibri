import Foundation

/// A stretch of near-silence in a book, in seconds on the book's timeline.
package struct Pause: Hashable, Sendable {
    package var start: Double
    package var duration: Double
    package var end: Double { start + duration }

    /// Where a chapter starting after this pause begins: a little before the reader speaks
    /// again, so the first word isn't cut.
    package var chapterStart: Double { end - min(0.5, duration / 2) }

    package init(start: Double, duration: Double) {
        self.start = start
        self.duration = duration
    }
}

/// Finds chapters in a book whose reader doesn't say the headings and that no catalogue lists
/// (#9): narrators pause longer between chapters than between paragraphs, so the longest
/// pauses, a chapter's length apart, are where chapters start.
package enum PauseFinder {
    /// The levels are measured over windows of this many seconds.
    package static let window = 0.05
    /// How far under the reader's voice a window must be to count as silence, in dB.
    package static let belowVoice: Float = 25
    /// Silence is never louder than this (dBFS), however loud the voice is.
    package static let loudestSilence: Float = -35
    /// Shorter pauses than this aren't kept at all (seconds): they are between sentences.
    package static let shortestKept = 0.8

    /// The reader's voice level in a file's levels (dBFS per window): the median of the
    /// windows that aren't silent, so pauses and the odd loud word don't move it.
    package static func voiceLevel(_ levels: [Float]) -> Float? {
        let sounding = levels.filter { $0 > -60 }.sorted()
        return sounding.isEmpty ? nil : sounding[sounding.count / 2]
    }

    /// The pauses in one stretch of audio, from its levels (dBFS each `window` seconds), on
    /// the book's timeline from `offset`.
    package static func pauses(levels: [Float], window: Double = window, offset: Double) -> [Pause] {
        let quiet = min(loudestSilence, (voiceLevel(levels) ?? -20) - belowVoice)
        var found: [Pause] = []
        var run: Int?
        for i in 0...levels.count {
            let silent = i < levels.count && levels[i] <= quiet
            if silent, run == nil { run = i }
            if !silent, let start = run {
                let duration = Double(i - start) * window
                // A file starting or ending in silence keeps even a short pause there: it
                // may join the next file's into a long one.
                if duration >= shortestKept || start == 0 || i == levels.count {
                    found.append(Pause(start: offset + Double(start) * window, duration: duration))
                }
                run = nil
            }
        }
        return found
    }

    /// The pauses of a book's files put together: a pause ending one file and one starting the
    /// next are one pause.
    package static func joined(_ pauses: [Pause], window: Double = window) -> [Pause] {
        var out: [Pause] = []
        for p in pauses.sorted(by: { $0.start < $1.start }) {
            if let last = out.last, p.start - last.end <= window * 1.5 {
                out[out.count - 1].duration = max(last.end, p.end) - last.start
            } else {
                out.append(p)
            }
        }
        return out.filter { $0.duration >= shortestKept }
    }

    /// The pauses chapters start at: of those at least `shortestPause` long, the longest first,
    /// each kept when it is at least `shortestChapter` from the book's start and end and from
    /// those kept before it. In book order.
    package static func chapterStarts(_ pauses: [Pause], bookLength: Double, shortestPause: Double, shortestChapter: Double) -> [Pause] {
        var kept: [Pause] = []
        for p in pauses.filter({ $0.duration >= shortestPause }).sorted(by: { $0.duration > $1.duration }) {
            let at = p.chapterStart
            guard at >= shortestChapter, bookLength - at >= shortestChapter,
                  kept.allSatisfy({ abs($0.chapterStart - at) >= shortestChapter }) else { continue }
            kept.append(p)
        }
        return kept.sorted { $0.start < $1.start }
    }

    /// Where the shortest pause starts out for a book, from its own pauses: publishers leave
    /// the same pause between chapters, longer than any other, so the longest pauses stand
    /// apart from the rest (4.2–4.6 s, then 3.6 s in one book; 3.8–5.6 s, then 2.9 s in
    /// another). Midway across the biggest drop among them, when there is a clear one; else
    /// `fallback`. Only as many pauses as there could be chapters (one each two minutes) count.
    package static func suggestedShortestPause(_ pauses: [Pause], bookLength: Double, fallback: Double = 2) -> Double {
        let longest = pauses.map(\.duration).filter { $0 >= 1.5 }.sorted(by: >).prefix(max(3, Int(bookLength / 120)))
        let d = Array(longest)
        var best: (drop: Double, at: Int)?
        for i in d.indices.dropFirst(2).dropLast() {
            let drop = d[i] - d[i + 1]
            if drop > (best?.drop ?? 0) + 0.001 { best = (drop, i) }
        }
        guard let best, best.drop >= 0.3 else { return fallback }
        let middle = (d[best.at] + d[best.at + 1]) / 2
        return min(6, max(1, (middle * 10).rounded() / 10))
    }

    /// Chapter marks for the book: Chapter 1 from its start, then one at each pause.
    package static func marks(_ starts: [Pause], bookLength: Double) -> [SourceChapter] {
        let times = [0] + starts.map(\.chapterStart)
        return times.enumerated().map { i, t in
            let end = i + 1 < times.count ? times[i + 1] : bookLength
            return SourceChapter(title: "Chapter \(i + 1)", start: t, duration: max(0, end - t))
        }
    }
}
