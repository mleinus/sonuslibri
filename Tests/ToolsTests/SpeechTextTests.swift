import Foundation
import Testing
import AudiobookCore
import PlatformTools

@Suite struct SpeechAsText {
    /// What `whisper-cli -ojf` writes, in the layout of whisper.cpp's examples/cli/cli.cpp: two
    /// lines, their tokens with times in milliseconds, special tokens in square brackets.
    static let whisperJSON = Data("""
        {
          "systeminfo": "AVX = 1", "model": { "type": "small", "multilingual": true },
          "params": { "model": "ggml-small.bin", "language": "en", "translate": false },
          "result": { "language": "en" },
          "transcription": [
            { "timestamps": { "from": "00:00:00,000", "to": "00:00:02,400" }, "offsets": { "from": 0, "to": 2400 },
              "text": " Chapter one.",
              "tokens": [
                { "text": "[_BEG_]", "timestamps": { "from": "00:00:00,000", "to": "00:00:00,000" }, "offsets": { "from": 0, "to": 0 }, "id": 50364, "p": 0.98, "t_dtw_start": -1, "t_dtw": -1 },
                { "text": " Chap", "timestamps": { "from": "00:00:00,100", "to": "00:00:00,400" }, "offsets": { "from": 100, "to": 400 }, "id": 761, "p": 0.91, "t_dtw_start": -1, "t_dtw": -1 },
                { "text": "ter", "timestamps": { "from": "00:00:00,400", "to": "00:00:00,700" }, "offsets": { "from": 400, "to": 700 }, "id": 391, "p": 0.99, "t_dtw_start": -1, "t_dtw": -1 },
                { "text": " one", "timestamps": { "from": "00:00:00,800", "to": "00:00:01,300" }, "offsets": { "from": 800, "to": 1300 }, "id": 472, "p": 0.97, "t_dtw_start": -1, "t_dtw": -1 },
                { "text": ".", "timestamps": { "from": "00:00:01,300", "to": "00:00:01,400" }, "offsets": { "from": 1300, "to": 1400 }, "id": 13, "p": 0.88, "t_dtw_start": -1, "t_dtw": -1 },
                { "text": "[_TT_120]", "timestamps": { "from": "00:00:02,400", "to": "00:00:02,400" }, "offsets": { "from": 2400, "to": 2400 }, "id": 50484, "p": 0.31, "t_dtw_start": -1, "t_dtw": -1 }
              ] },
            { "timestamps": { "from": "00:00:02,400", "to": "00:00:06,000" }, "offsets": { "from": 2400, "to": 6000 },
              "text": " It was a dark night.",
              "tokens": [
                { "text": " It", "offsets": { "from": 2500, "to": 2700 }, "id": 1, "p": 0.9, "t_dtw_start": -1, "t_dtw": -1 },
                { "text": " was", "offsets": { "from": 2700, "to": 3000 }, "id": 2, "p": 0.9, "t_dtw_start": -1, "t_dtw": -1 },
                { "text": " a", "offsets": { "from": 3000, "to": 3100 }, "id": 3, "p": 0.9, "t_dtw_start": -1, "t_dtw": -1 },
                { "text": " dark", "offsets": { "from": 3100, "to": 3600 }, "id": 4, "p": 0.9, "t_dtw_start": -1, "t_dtw": -1 },
                { "text": " night", "offsets": { "from": 3600, "to": 4200 }, "id": 5, "p": 0.9, "t_dtw_start": -1, "t_dtw": -1 },
                { "text": ".", "offsets": { "from": 4200, "to": 4300 }, "id": 13, "p": 0.9, "t_dtw_start": -1, "t_dtw": -1 }
              ] }
          ]
        }
        """.utf8)

    @Test func aCharacterCutInTwoByTheModelDoesNotLoseTheWholeAnswer() throws {
        // whisper-cli writes each piece of a word as raw bytes; a piece can end in the middle
        // of a letter such as "ä", which is then not text any more.
        var data = Data(#"{"transcription":[{"offsets":{"from":0,"to":900},"text":" Hyv"#.utf8)
        data.append(contentsOf: [0xC3])
        data.append(Data(#" ilta","tokens":[{"text":" Hyv"#.utf8))
        data.append(contentsOf: [0xC3])
        data.append(Data(#"","offsets":{"from":0,"to":400}},{"text":" ilta","offsets":{"from":400,"to":900}}]}]}"#.utf8))
        let words = try SpeechText.words(whisperJSON: data)
        #expect(words.count == 2 && words[1].text == "ilta" && words[0].text.hasPrefix("Hyv"))
    }

    @Test func whisperJSONBecomesTimedWords() throws {
        let words = try SpeechText.words(whisperJSON: Self.whisperJSON)
        #expect(words.map(\.text) == ["Chapter", "one.", "It", "was", "a", "dark", "night."])
        #expect(words[0] == HeardWord("Chapter", start: 0.1, end: 0.7) && words[1] == HeardWord("one.", start: 0.8, end: 1.4))
        #expect(words[6] == HeardWord("night.", start: 3.6, end: 4.3))
        // Without the tokens (plain -oj), or with tokens that carry no times, a line's words share its time evenly.
        let plain = Data(#"{"transcription":[{"offsets":{"from":1000,"to":3000},"text":" Luku yksi"},{"offsets":{"from":3000,"to":4000},"text":" [BLANK_AUDIO]"},{"offsets":{"from":4000,"to":5000},"text":" Ilta","tokens":[{"text":" Ilta","id":7,"p":0.5}]}]}"#.utf8)
        #expect(try SpeechText.words(whisperJSON: plain) == [HeardWord("Luku", start: 1, end: 2), HeardWord("yksi", start: 2, end: 3), HeardWord("Ilta", start: 4, end: 5)])
        #expect(throws: (any Error).self) { try SpeechText.words(whisperJSON: Data("not json".utf8)) }
        #expect(try SpeechText.words(whisperJSON: Data("{}".utf8)).isEmpty)
    }

    @Test func withDTWEachWordIsTimedByWhenTheModelHeardIt() throws {
        // `-dtw` adds "t_dtw" to each piece, in hundredths of a second; -1 where it wasn't found.
        // The pieces' own offsets run "one." on to the line's end, over the pause after it.
        let data = Data(#"{"transcription":[{"offsets":{"from":0,"to":2400},"text":" Chapter one.","tokens":[{"text":"[_BEG_]","offsets":{"from":0,"to":0},"t_dtw":-1},{"text":" Chap","offsets":{"from":100,"to":400},"t_dtw":30},{"text":"ter","offsets":{"from":400,"to":700},"t_dtw":50},{"text":" one","offsets":{"from":800,"to":1300},"t_dtw":100},{"text":".","offsets":{"from":1300,"to":2400},"t_dtw":220}]}]}"#.utf8)
        let words = try SpeechText.words(whisperJSON: data)
        #expect(words.map(\.text) == ["Chapter", "one."])
        #expect(abs(words[0].start - 0.15) < 0.0001 && abs(words[0].end - 0.75) < 0.0001)
        #expect(abs(words[1].start - 0.85) < 0.0001 && abs(words[1].end - 1.25) < 0.0001, "got \(words[1])")
        // Without it (as in the answer above) the offsets are used.
        #expect(try SpeechText.words(whisperJSON: Self.whisperJSON)[1] == HeardWord("one.", start: 0.8, end: 1.4))
    }

    @Test func srtLinesSpreadTheirWordsEvenly() {
        let srt = "\u{FEFF}1\r\n00:00:01,000 --> 00:00:03,000\r\nLuku yksi\r\n\r\n2\r\n00:00:05,500 --> 00:00:06,500\r\n<i>Oli pimeä</i>\r\nyö.\r\n\r\nrubbish\r\n\r\n3\r\n01:00:00.000 --> 01:00:01.000\r\nLoppu\r\n"
        let words = SpeechText.words(srt: srt)
        #expect(words.map(\.text) == ["Luku", "yksi", "Oli", "pimeä", "yö.", "Loppu"])
        #expect(words[0] == HeardWord("Luku", start: 1, end: 2) && words[1] == HeardWord("yksi", start: 2, end: 3))
        #expect(abs(words[2].start - 5.5) < 0.001 && abs(words[3].start - 5.8333) < 0.001 && abs(words[4].end - 6.5) < 0.001)
        #expect(words[5] == HeardWord("Loppu", start: 3600, end: 3601))
        #expect(SpeechText.words(srt: "").isEmpty)
    }

    @Test func aServersAnswerGivesWordsOrItsLinesSpread() throws {
        let timed = Data(#"{"text":"Chapter one","words":[{"word":" Chapter","start":0.1,"end":0.7},{"word":"one","start":0.8,"end":1.4}],"segments":[{"start":0,"end":2,"text":" Chapter one"}]}"#.utf8)
        #expect(try SpeechText.words(transcription: timed) == [HeardWord("Chapter", start: 0.1, end: 0.7), HeardWord("one", start: 0.8, end: 1.4)])
        let lines = Data(#"{"text":"Chapter one","segments":[{"id":0,"start":0,"end":2.0,"text":" Chapter one"}]}"#.utf8)
        #expect(try SpeechText.words(transcription: lines) == [HeardWord("Chapter", start: 0, end: 1), HeardWord("one", start: 1, end: 2)])
        #expect(throws: (any Error).self) { try SpeechText.words(transcription: Data("<html>".utf8)) }
    }

    @Test func aCommandLineIsSplitAsAShellWould() {
        #expect(SpeechCommand.arguments(of: #"whisper-cli -m "/my models/ggml small.bin" -l {language} 'a b' c\ d "#) == ["whisper-cli", "-m", "/my models/ggml small.bin", "-l", "{language}", "a b", "c d"])
        #expect(SpeechCommand.arguments(of: "   ").isEmpty)
    }
}
