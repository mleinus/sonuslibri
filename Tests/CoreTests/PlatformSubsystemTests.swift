import Foundation
import Testing
import AudiobookCore
import PlatformTools

/// A stand-in for a platform's decoder: gives the samples it was made with, in blocks.
private struct ScriptedSound: SoundReader {
    var samples: [Float]
    var block = 1000

    func readCDAudio(_ url: URL, take: (Data) throws -> Void) async throws {}

    func read(_ url: URL, from start: Double, seconds: Double?, sampleRate: Double, channels: Int,
              take: (UnsafeBufferPointer<Float>) throws -> Void) async throws {
        var at = 0
        while at < samples.count {
            let end = min(samples.count, at + block)
            try samples[at..<end].withUnsafeBufferPointer { try take($0) }
            at = end
        }
    }
}

@Suite struct PlatformSubsystems {
    private let anyFile = URL(fileURLWithPath: "/nowhere/sound.m4a")

    @Test func plainTextLanguageTellsLanguagesApart() {
        let teller = PlainTextLanguage()
        let texts = [
            "fi": "Hän sanoi että se oli jo ollut niin kuin kaikki muutkin mutta ei kuitenkaan vielä ollut tullut sinne kun minä olin siellä",
            "en": "He said that it was already like all the others but had not yet come there when I was with them in the house",
            "sv": "Han sade att det redan var som alla de andra men hade inte ännu kommit dit när jag var där med dem i huset",
            "de": "Er sagte dass es schon wie alle anderen war aber noch nicht dorthin gekommen ist als ich mit ihnen in dem Haus war"
        ]
        for (code, text) in texts {
            #expect(teller.confidence(that: text, is: code) >= 0.7, "\(code) is told as itself")
            for other in texts.keys where other != code {
                #expect(teller.confidence(that: text, is: other) < 0.3, "\(code) is not taken for \(other)")
            }
        }
    }

    @Test func plainTextLanguageIsUnsureOfWhatIsNoLanguage() {
        let teller = PlainTextLanguage()
        #expect(teller.confidence(that: "1234 5678 , , ,", is: "fi") == 0)
        #expect(teller.confidence(that: "", is: "en") == 0)
        #expect(teller.confidence(that: "He said that it was already like all the others", is: "xx") == 0)
    }

    @Test func levelsTellSilenceFromSound() async throws {
        // A second of silence, then a second at half of full scale, at the 8 kHz levels are read at.
        let sound = ScriptedSound(samples: [Float](repeating: 0, count: 8000) + [Float](repeating: 0.5, count: 8000))
        let levels = try await AudioLevels.levels(of: anyFile, window: 0.5, cancel: nil, reader: sound)
        #expect(levels.count == 4)
        #expect(levels[0] == -120 && levels[1] == -120, "silence is the floor")
        #expect(abs(levels[2] - -6.0206) < 0.001 && abs(levels[3] - -6.0206) < 0.001, "half of full scale is 6 dB down")
    }

    @Test func levelsStopWhenAsked() async {
        let cancel = CancelFlag()
        cancel.set()
        let sound = ScriptedSound(samples: [Float](repeating: 0.1, count: 8000))
        await #expect(throws: WriterError.self) {
            _ = try await AudioLevels.levels(of: anyFile, cancel: cancel, reader: sound)
        }
    }

    @Test func loudnessOfSilenceIsRead() async throws {
        let sound = ScriptedSound(samples: [Float](repeating: 0, count: 44_100 * 2))
        var last = 0.0
        _ = try await LoudnessMeasure.loudness(of: anyFile, sampleRate: 44_100, channels: 1, seconds: 2, cancel: nil,
                                               progress: { last = $0 }, reader: sound)
        #expect(last == 1, "progress reaches the end")
    }

    @Test func pictureSizesOffered() {
        #expect(PictureSize.choices == [1000, 1500, 2000, 3000, 0] && PictureSize.standard == 1500)
    }
}
