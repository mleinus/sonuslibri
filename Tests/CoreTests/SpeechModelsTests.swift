import Foundation
import Testing
import AudiobookCore

@Suite struct WhisperModelsAndWords {
    private func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.0001 }

    @Test func aModelSaysWhichLanguagesItHearsBeforeItIsDownloaded() {
        #expect(SpeechModels.whisperLanguages.count == 100 && SpeechModels.whisperLanguages.contains("fi"))
        #expect(SpeechModels.languages(ofFile: "ggml-small.bin") == SpeechModels.whisperLanguages)
        #expect(SpeechModels.languages(ofFile: "ggml-base.en.bin") == ["en"])
        #expect(SpeechModels.languages(ofFile: "ggml-my-own.bin") == SpeechModels.whisperLanguages)
        let listed = SpeechModel(file: "ggml-x.bin", name: "X", megabytes: 1, about: "", url: "https://example.com/x", languages: ["fi", "sv"])
        #expect(listed.languages == ["fi", "sv"])
    }

    @Test func theBooksLanguagesAreComparedWithWhatAModelHears() {
        // Books name their language as "fi", "fi_FI" or "en-GB"; each is counted once, in the books' order.
        let english = SpeechModels.compare(hears: ["en"], books: ["fi_FI", "en", "en-GB", "fi", ""])
        #expect(english.heard == ["en"] && english.missed == ["fi"])
        let all = SpeechModels.compare(hears: SpeechModels.whisperLanguages, books: ["fi", "en_US"])
        #expect(all.heard == ["fi", "en"] && all.missed.isEmpty)
        #expect(SpeechModels.compare(hears: ["en"], books: []) == (heard: [], missed: []))
        #expect(SpeechModels.languageCode("fi_FI") == "fi" && SpeechModels.languageCode("EN-gb") == "en" && SpeechModels.languageCode("") == "")
    }

    @Test func aModelsSizeGivesTheAttentionUsedToTimeItsWords() {
        #expect(SpeechModels.alignment(ofFile: "ggml-tiny.bin") == "tiny")
        #expect(SpeechModels.alignment(ofFile: "ggml-base.en.bin") == "base.en")
        #expect(SpeechModels.alignment(ofFile: "ggml-small.bin") == "small")
        #expect(SpeechModels.alignment(ofFile: "ggml-medium.en.bin") == "medium.en")
        #expect(SpeechModels.alignment(ofFile: "ggml-large-v3-turbo-q5_0.bin") == "large.v3.turbo")
        #expect(SpeechModels.alignment(ofFile: "ggml-large-v3-turbo.bin") == "large.v3.turbo")
        #expect(SpeechModels.alignment(ofFile: "ggml-large-v3.bin") == "large.v3")
        #expect(SpeechModels.alignment(ofFile: "ggml-large-v2.bin") == "large.v2")
        #expect(SpeechModels.alignment(ofFile: "ggml-large.bin") == "large.v1")
        // A model of its own make is timed as it times itself.
        #expect(SpeechModels.alignment(ofFile: "ggml-finnish-tuned.bin") == nil)
        #expect(SpeechModels.known.allSatisfy { SpeechModels.alignment(ofFile: $0.file) != nil }, "every listed model's words are timed by attention")
    }

    @Test func piecesBecomeWordsTimedByTheModelOrByWhenItHeardThem() {
        let piece = { (text: String, start: Double, end: Double, moment: Double?) in
            WhisperWords.Piece(Array(text.utf8), start: start, end: end, moment: moment)
        }
        // The model's own times: a word runs from its first piece's start to its last's end.
        let own = WhisperWords.words([piece("[_BEG_]", 0, 0, nil), piece(" Chap", 0.1, 0.4, nil), piece("ter", 0.4, 0.7, nil),
                                      piece(" one", 0.8, 1.3, nil), piece(".", 1.3, 2.4, nil)])
        #expect(own == [HeardWord("Chapter", start: 0.1, end: 0.7), HeardWord("one.", start: 0.8, end: 2.4)])
        // When it heard each piece: a word starts a little before its first and ends a little
        // after its last, and a full stop heard late leaves the pause after the word alone.
        let heard = WhisperWords.words([piece("[_BEG_]", 0, 0, 0), piece(" Chap", 0.1, 0.4, 0.3), piece("ter", 0.4, 0.7, 0.5),
                                        piece(" one", 0.8, 1.3, 1.0), piece(".", 1.3, 2.4, 2.2), piece(" It", 2.4, 2.6, 2.6)])
        #expect(heard.map(\.text) == ["Chapter", "one.", "It"])
        #expect(close(heard[0].start, 0.15) && close(heard[0].end, 0.75))
        #expect(close(heard[1].start, 0.85) && close(heard[1].end, 1.25), "the full stop at 2.2 s doesn't stretch \"one.\" over the pause")
        #expect(close(heard[2].start, 2.45) && close(heard[2].end, 2.85))
        // Two pieces heard close together never overlap: the second word starts as the first ends.
        let near = WhisperWords.words([piece(" a", 0, 0.1, 0.2), piece(" b", 0.1, 0.2, 0.3)])
        #expect(close(near[1].start, near[0].end))
        // One piece with no moment and the line keeps the model's own times.
        let mixed = WhisperWords.words([piece(" Luku", 1, 1.5, 1.2), piece(" yksi", 1.5, 2, nil)])
        #expect(mixed == [HeardWord("Luku", start: 1, end: 1.5), HeardWord("yksi", start: 1.5, end: 2)])
    }

    @Test func aLetterCutBetweenPiecesIsPutBackTogether() {
        let a = Array("ä".utf8)
        let words = WhisperWords.words([WhisperWords.Piece(Array(" Hyv".utf8) + [a[0]], start: 0, end: 0.4, moment: 0.2),
                                        WhisperWords.Piece([a[1]] + Array("ä".utf8), start: 0.4, end: 0.6, moment: 0.5),
                                        WhisperWords.Piece(Array(" iltaa".utf8), start: 0.6, end: 1, moment: 0.8)])
        #expect(words.map(\.text) == ["Hyvää", "iltaa"])
        // A letter still cut short where the word ends is marked, not lost with the word.
        let cut = WhisperWords.words([WhisperWords.Piece(Array(" Hyv".utf8) + [a[0]], start: 0, end: 0.4)])
        #expect(cut.count == 1 && cut[0].text.hasPrefix("Hyv"))
        // Notes such as "[Music]" or "(laughs)" aren't words.
        #expect(WhisperWords.words([WhisperWords.Piece(Array(" [Music]".utf8), start: 0, end: 1)]).isEmpty)
    }
}
