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
