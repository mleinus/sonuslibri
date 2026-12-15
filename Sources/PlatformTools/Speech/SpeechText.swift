import Foundation
import AudiobookCore

/// What speech recognisers write, read into timed words: whisper.cpp's JSON, the common
/// transcription servers' JSON, and subtitles (SRT). Where only a line's time is known, its
/// words share the time evenly.
package enum SpeechText {
    /// The words in what `whisper-cli -oj` or `-ojf` wrote. With `-ojf` each word has its own
    /// time, put together from the model's pieces of words.
    package static func words(whisperJSON data: Data) throws -> [HeardWord] {
        // The model's pieces are written as raw bytes, and a piece can end inside a letter:
        // such a half letter is replaced rather than making the whole answer unreadable.
        let text = Data(String(decoding: data, as: UTF8.self).utf8)
        guard let root = try JSONSerialization.jsonObject(with: text) as? [String: Any] else { throw unreadable }
        var words: [HeardWord] = []
        for line in root["transcription"] as? [[String: Any]] ?? [] {
            let text = line["text"] as? String ?? ""
            guard !isNote(text), let (from, to) = times(line) else { continue }
            // The model's own marks ("[_BEG_]", "[_TT_120]") aren't speech.
            let pieces = (line["tokens"] as? [[String: Any]] ?? []).filter { !(($0["text"] as? String) ?? "").hasPrefix("[_") }
            let timed = pieces.compactMap { piece in
                times(piece).map {
                    // With `-dtw`, when the model heard the piece, in hundredths of a second (-1: not known).
                    let moment = ((piece["t_dtw"] as? NSNumber)?.doubleValue).flatMap { $0 >= 0 ? $0 / 100 : nil }
                    return WhisperWords.Piece(Array((piece["text"] as? String ?? "").utf8), start: $0.0, end: $0.1, moment: moment)
                }
            }
            guard !pieces.isEmpty, timed.count == pieces.count else {
                words += spread(text, from: from, to: to)
                continue
            }
            words += WhisperWords.words(timed)
        }
        return words
    }

    /// The language `whisper-cli` heard the words in, by its code ("fi"): the one it was told,
    /// or with `-l auto` the one the model took them to be.
    package static func language(whisperJSON data: Data) -> String? {
        let root = (try? JSONSerialization.jsonObject(with: Data(String(decoding: data, as: UTF8.self).utf8))) as? [String: Any]
        let code = (root?["result"] as? [String: Any])?["language"] as? String
        return code?.isEmpty == false ? code : nil
    }

    /// The words in a transcription server's answer (`verbose_json`): its words with their
    /// times when it gives them, else its lines spread.
    package static func words(transcription data: Data) throws -> [HeardWord] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw unreadable }
        func seconds(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue }
        let timed = (root["words"] as? [[String: Any]] ?? []).compactMap { word -> HeardWord? in
            guard let start = seconds(word["start"]), let end = seconds(word["end"]) else { return nil }
            let text = (word["word"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : HeardWord(text, start: start, end: end)
        }
        if !timed.isEmpty { return timed }
        return (root["segments"] as? [[String: Any]] ?? []).flatMap { line -> [HeardWord] in
            guard let start = seconds(line["start"]), let end = seconds(line["end"]), let text = line["text"] as? String, !isNote(text) else { return [] }
            return spread(text, from: start, to: end)
        }
    }

    /// The words in subtitles (SRT): each line's words spread over the line's time. What isn't
    /// a subtitle is passed over.
    package static func words(srt: String) -> [HeardWord] {
        let lines = srt.replacingOccurrences(of: "\u{FEFF}", with: "").replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var words: [HeardWord] = []
        var at = 0
        while at < lines.count {
            let parts = lines[at].components(separatedBy: "-->")
            at += 1
            guard parts.count == 2, let from = clock(parts[0]),
                  let to = clock(parts[1].trimmingCharacters(in: .whitespaces).components(separatedBy: " ").first ?? "") else { continue }
            var text: [String] = []
            while at < lines.count, !lines[at].trimmingCharacters(in: .whitespaces).isEmpty {
                text.append(lines[at])
                at += 1
            }
            words += spread(withoutTags(text.joined(separator: " ")), from: from, to: max(from, to))
        }
        return words
    }

    /// A line's words, sharing its time evenly.
    package static func spread(_ text: String, from: Double, to: Double) -> [HeardWord] {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        let each = (to - from) / Double(words.count)
        return words.enumerated().map { HeardWord($1, start: from + Double($0) * each, end: from + Double($0 + 1) * each) }
    }

    private static let unreadable = SpeechFailure.unsupported("The speech recogniser's answer couldn't be read.")

    private static func isNote(_ text: String) -> Bool { WhisperWords.isNote(text) }

    /// whisper.cpp's "offsets": from and to in milliseconds.
    private static func times(_ item: [String: Any]) -> (Double, Double)? {
        guard let offsets = item["offsets"] as? [String: Any], let from = (offsets["from"] as? NSNumber)?.doubleValue,
              let to = (offsets["to"] as? NSNumber)?.doubleValue, from >= 0, to >= from else { return nil }
        return (from / 1000, to / 1000)
    }

    /// "01:02:03,450" (or with a full stop, or without hours) as seconds.
    private static func clock(_ text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".").components(separatedBy: ":")
        guard (2...3).contains(parts.count) else { return nil }
        var seconds = 0.0
        for part in parts {
            guard let value = Double(part), value >= 0 else { return nil }
            seconds = seconds * 60 + value
        }
        return seconds
    }

    private static func withoutTags(_ text: String) -> String {
        var out = "", inTag = false
        for character in text {
            if character == "<" { inTag = true } else if character == ">", inTag { inTag = false } else if !inTag { out.append(character) }
        }
        return out
    }
}
