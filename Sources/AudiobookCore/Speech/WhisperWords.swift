import Foundation

/// Whisper's answer put together into timed words, the same whether it comes from
/// whisper-cli's JSON (Linux) or from whisper.cpp itself (the Mac).
package enum WhisperWords {
    /// One of the model's pieces of a word, with its time in seconds. A piece is raw bytes:
    /// it can end inside a letter, which the next piece finishes.
    package struct Piece: Sendable {
        package var bytes: [UInt8]
        package var start: Double
        package var end: Double
        /// When the model heard the piece, by matching its attention to the sound (whisper.cpp's
        /// DTW times), where that was asked for. Much nearer the truth than `start` and `end`,
        /// which are spread over the line and stretch a line's last word over the pause after it.
        package var moment: Double?

        package init(_ bytes: [UInt8], start: Double, end: Double, moment: Double? = nil) {
            (self.bytes, self.start, self.end, self.moment) = (bytes, start, end, moment)
        }

        /// Whether it is part of a word said, not a full stop or a comma.
        var isSaid: Bool { bytes.contains { (0x30...0x39).contains($0) || (0x41...0x5A).contains($0) || (0x61...0x7A).contains($0) || $0 >= 0x80 } }

        /// The model's own marks ("[_BEG_]", "[_TT_120]") aren't speech.
        package var isMark: Bool { bytes.starts(with: Array("[_".utf8)) }
    }

    /// The words of one line (a segment) of the answer. A piece that begins with a space
    /// begins a word; any other goes on with the word before.
    package static func words(_ pieces: [Piece]) -> [HeardWord] {
        var words: [(bytes: [UInt8], start: Double, end: Double)] = []
        let pieces = pieces.filter { !$0.isMark }
        let timed = pieces.allSatisfy { $0.moment != nil }
        var lastSaid: Double?
        for piece in pieces {
            var start = piece.start, end = piece.end
            if timed, let moment = piece.moment {
                // A piece is heard about its middle: its word starts a little before and ends a
                // little after. A full stop's moment is when the model chose to end the
                // sentence, often well into the pause after it, so it doesn't move the end.
                start = moment - momentBefore
                end = piece.isSaid ? moment + momentAfter : (lastSaid.map { $0 + momentAfter } ?? moment)
            }
            if piece.isSaid { lastSaid = piece.moment }
            if piece.bytes.first == UInt8(ascii: " ") || words.isEmpty {
                // Never before the word before it ends.
                words.append((piece.bytes, timed ? max(start, words.last?.end ?? 0) : start, end))
            } else {
                words[words.count - 1].bytes += piece.bytes
                words[words.count - 1].end = end
            }
        }
        return words.compactMap { word in
            // A letter still cut short at a word's end is replaced rather than lost with the word.
            let text = String(decoding: word.bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty || isNote(text) ? nil : HeardWord(text, start: word.start, end: max(word.start, word.end))
        }
    }

    /// How long before and after its moment a piece is taken to start and end, in seconds.
    static let momentBefore = 0.15, momentAfter = 0.25

    /// A note in place of speech: "[BLANK_AUDIO]", "(music)".
    package static func isNote(_ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return (text.hasPrefix("[") && text.hasSuffix("]")) || (text.hasPrefix("(") && text.hasSuffix(")"))
    }
}
