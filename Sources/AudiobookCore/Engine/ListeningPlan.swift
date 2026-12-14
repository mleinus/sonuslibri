import Foundation

/// Which parts of a file to hear for chapter headings. A heading is said after a pause, and a
/// file's pauses are measured in under a second (`PauseFinder`), while hearing speech takes a
/// second for every minute of it. So only the start of the file and a short while after each
/// long pause is heard: an eighth to under a half of a book, by its reader's pauses.
///
/// Measured on three Finnish books (120 headings): every heading inside a file followed a pause
/// of 2.1 seconds or more; all others were at a file's start.
package enum ListeningPlan {
    /// A part of a file: where it starts and how long it is, in seconds.
    package struct Stretch: Hashable, Sendable {
        package var start: Double
        package var seconds: Double
        package var end: Double { start + seconds }

        package init(start: Double, seconds: Double) {
            self.start = start
            self.seconds = seconds
        }
    }

    /// A heading may follow a pause at least this long (seconds).
    package static let shortestPause = 2.0
    /// Hearing starts this long before the pause ends, inside it, so the first word is whole.
    package static let lead = 1.0
    /// How long is heard after a pause: the heading, its number, and the title said after it.
    package static let after = 20.0
    /// The start of every file is heard this long: a heading there needs no pause before it.
    package static let fileStart = 30.0
    /// The start of the book's first file is heard this long. Before the first chapter come the
    /// credits, a dedication or a list of characters, read with pauses of every length, and the
    /// first heading may follow a pause of a second ("…Ensimmäinen osa. Ensimmäinen luku.",
    /// 2 min 47 s into one book).
    package static let bookStart = 300.0
    /// Stretches closer together than this are heard as one.
    package static let join = 2.0
    /// When the stretches come to this much of the file, all of it is heard in one go.
    package static let mostOfIt = 0.8

    /// The stretches to hear in a file `length` seconds long with these pauses (on the file's
    /// timeline), in order. `start` is how much of the file's beginning is heard (longer for
    /// the book's first file, where the title, author and reader are said).
    package static func stretches(pauses: [Pause], length: Double, start: Double = fileStart) -> [Stretch] {
        guard length > 0 else { return [] }
        var spans = [(from: 0.0, to: min(start, length))]
        for pause in pauses.sorted(by: { $0.start < $1.start }) where pause.duration >= shortestPause {
            let from = max(0, pause.end - lead), to = min(length, pause.end + after)
            // A pause that ends the file has nothing after it.
            guard to - from > lead + 0.5 else { continue }
            if from - spans[spans.count - 1].to <= join {
                spans[spans.count - 1].to = max(spans[spans.count - 1].to, to)
            } else {
                spans.append((from, to))
            }
        }
        let heard = spans.reduce(0) { $0 + $1.to - $1.from }
        if heard >= length * mostOfIt { return [Stretch(start: 0, seconds: length)] }
        return spans.map { Stretch(start: $0.from, seconds: $0.to - $0.from) }
    }

    /// Whether the plan is the whole file in one stretch.
    package static func isWhole(_ stretches: [Stretch], length: Double) -> Bool {
        stretches.count == 1 && stretches[0].start == 0 && stretches[0].seconds >= length
    }
}
