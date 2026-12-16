import Foundation
import Testing
import AudiobookCore
import AudiobookEngine

/// Listening for chapters and openings through whichever speech recogniser is on.
@MainActor @Suite struct ListeningThroughARecogniser {
    init() { FakePlatform.installed }

    private let file = URL(fileURLWithPath: "/nowhere/01.mp3")
    private let english = SpeechLanguage(locale: Locale(identifier: "en_US"), name: "English", installed: true)
    private let opening = "Penguin Random House Audio Presents. Save the Goose Girl. The Tales of Wendmoor. by Marian T. Holloway and Owen Gary. Read for you by Colin Avery. Chapter one. In a cellar"

    @Test func nothingIsOfferedWithoutARecogniser() async {
        await ChapterListener.with(recogniser: nil) {
            #expect(!ChapterListener.isOffered)
            #expect(await ChapterListener.languages().isEmpty)
            await #expect(throws: SpeechFailure.self) {
                _ = try await ChapterListener.heard(in: file, name: "01", language: english)
            }
            await #expect(throws: SpeechFailure.self) {
                _ = try await ChapterListener.transcribe(file, name: "01", locale: english.locale, range: nil, onHeard: { _ in })
            }
        }
    }

    @Test func aFileIsHeardThroughTheRecogniser() async throws {
        let fake = FakeRecogniser(words: spoken(opening))
        try await ChapterListener.with(recogniser: fake) {
            #expect(ChapterListener.isOffered)
            let heard = try await ChapterListener.heard(in: file, name: "01", language: english)
            #expect(heard.opening?.title == "Save the Goose Girl")
            #expect(heard.opening?.narrators == ["Colin Avery"])
            #expect(heard.language == "en_US")
            #expect(heard.headings == ChapterListener.heard(spoken(opening), language: english).headings)
        }
        #expect(fake.asked.all == ["whole"])
    }

    @Test func theOpeningIsHeardInTheFirstMinuteOnly() async throws {
        let fake = FakeRecogniser(words: spoken(opening))
        let heard = try await ChapterListener.with(recogniser: fake) {
            try await ChapterListener.opening(in: file, name: "01", language: english)
        }
        #expect(fake.asked.all == ["0+60"])
        #expect(heard.openingOnly == true && heard.headings.isEmpty && heard.opening?.title == "Save the Goose Girl")
    }

    @Test func theLanguagesAreTheRecognisers() async {
        let languages = await ChapterListener.with(recogniser: FakeRecogniser()) { await ChapterListener.languages() }
        #expect(Set(languages.map(\.id)) == ["fi_FI", "en_US", "en_GB"])
        #expect(ChapterListener.preferred(in: languages, bookLanguage: "fi")?.id == "fi_FI")
        #expect(ChapterListener.codes(of: languages).sorted() == ["en", "fi"])
    }

    @Test func aRecogniserThatTellsTheLanguageItselfHearsEachStretchOnce() async {
        let finnish = "Hän sanoi että se oli niin kuin aina ennen ja me olimme siellä kun he tulivat sitten kotiin mutta ei vielä"
        // Heard in each language it knows, a stretch is heard once per language.
        let told = FakeRecogniser(words: spoken(finnish, from: 60))
        let guess = await ChapterListener.with(recogniser: told) {
            await ChapterListener.guessLanguage(of: file, name: "01", duration: 600)
        }
        #expect(guess?.id == "fi_FI")
        #expect(told.asked.all == ["60+25", "60+25"], "once in Finnish, once in English")
        // One that tells the language itself (Whisper knows 99) hears it once; music at a
        // minute in tells nothing, so the next stretch is heard, once again.
        var itself = FakeRecogniser(words: spoken(finnish, from: 240))
        itself.tellsLanguage = "fi"
        let heard = await ChapterListener.with(recogniser: itself) {
            await ChapterListener.guessLanguage(of: file, name: "01", duration: 600)
        }
        #expect(heard?.id == "fi_FI")
        #expect(itself.asked.all == ["own 60+25", "own 240+25"])
        // Its words must still be that language's: heard as a language it doesn't know, or
        // as words that aren't Finnish, nothing is told and the person is asked.
        var wrong = itself
        wrong.tellsLanguage = "en"
        #expect(await ChapterListener.with(recogniser: wrong) { await ChapterListener.guessLanguage(of: file, name: "01", duration: 600) } == nil)
        wrong.tellsLanguage = "xx"
        #expect(await ChapterListener.with(recogniser: wrong) { await ChapterListener.guessLanguage(of: file, name: "01", duration: 600) } == nil)
    }

    @Test func theStartOfARecordingNothingIsKnownOfIsHeardInTheLanguageItsWordsAreIn() async {
        // A recogniser that must be told the language hears the start in each, and the words
        // that read as their language give the opening.
        let told = FakeRecogniser(words: spoken(opening))
        let heard = await ChapterListener.with(recogniser: told) { await ChapterListener.startOfUnknown(file, name: "01")?.opening }
        #expect(heard?.title == "Save the Goose Girl" && heard?.narrators == ["Colin Avery"])
        #expect(told.asked.all == ["0+60", "0+60"])
        // A story that begins at once names nothing, though its first words read like a name.
        let quiet = FakeRecogniser(words: spoken("Hän sanoi että se oli niin kuin aina ennen ja me olimme siellä kun he tulivat sitten kotiin mutta ei vielä"))
        let none = await ChapterListener.with(recogniser: quiet) { await ChapterListener.startOfUnknown(file, name: "01")?.opening }
        #expect(none == nil, "got \(String(describing: none)) from \(quiet.asked.all)")
        #expect(await ChapterListener.with(recogniser: nil) { await ChapterListener.startOfUnknown(file, name: "01")?.opening } == nil)
    }

    @Test func wordsAreReportedInBookTimeWhileChaptersAreLookedFor() async throws {
        // The second file starts an hour into the book; its words are heard from its own start.
        let fake = FakeRecogniser(words: spoken("Chapter two. It was late", from: 4))
        let second = URL(fileURLWithPath: "/nowhere/02.mp3")
        let pieces = [ChapterListener.Piece(url: second, name: "02", startInFile: 0, duration: 600, bookStart: 3600)]
        var expected = LiveChapterSpotter(language: "en_US")
        expected.begin(at: 3600)
        expected.add(spoken("Chapter two. It was late", from: 3604))
        expected.end()
        let found = try await ChapterListener.with(recogniser: fake) {
            try await ChapterListener.findChapters(in: pieces, language: english, onlyStarts: false, progress: { _ in })
        }
        // Each heading found gets an id of its own, so they are compared by what was heard.
        #expect(!found.isEmpty && found.map(\.title) == expected.found.map(\.title))
        #expect(found.map(\.start) == expected.found.map(\.start) && found.allSatisfy { $0.start >= 3600 })
        #expect(fake.asked.all == ["whole"])
    }

    @Test func aFileWhosePausesCannotBeMeasuredIsHeardWhole() async throws {
        let fake = FakeRecogniser(words: spoken(opening))
        let words = try await ChapterListener.with(recogniser: fake) {
            try await ChapterListener.transcribeAfterPauses(file, name: "01", locale: english.locale, onHeard: { _ in })
        }
        #expect(fake.asked.all == ["whole"] && words.count == spoken(opening).count)
    }
}
