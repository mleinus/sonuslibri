import Foundation
import Testing
@testable import AudiobookCore

/// Chapter headings as readers say them in each language.
@Suite struct ChapterLanguages {
    /// The headings found where `heading` is said between two stretches of text.
    private func found(_ heading: String, _ language: String) -> [HeardChapter] {
        var at = 0.0
        var words: [HeardWord] = []
        func say(_ text: String, pause: Double) {
            for word in text.split(separator: " ") {
                words.append(HeardWord(String(word), start: at, end: at + 0.3))
                at += 0.35
            }
            at += pause
        }
        say("xx yy zz qq.", pause: 2.5)
        say(heading + ".", pause: 1.5)
        say("aa bb cc dd ee ff gg hh ii jj kk ll mm nn.", pause: 0)
        return ChapterSpotter.find(in: [HeardStretch(start: 0, words: words)], language: language)
    }

    @Test(arguments: [
        ("ar", "الفصل الأول", 1), ("ar", "الفصل الحادي والعشرون", 21), ("bg", "Глава първа", 1), ("bg", "Глава двадесет и първа", 21),
        ("bg", "Глава дванадесета", 12), ("ca", "Capítol tercer", 3), ("cs", "Třetí kapitola", 3), ("cs", "Kapitola dvacátá první", 21),
        ("cs", "Jednadvacátá kapitola", 21), ("da", "Andet kapitel", 2), ("da", "Enogtyvende kapitel", 21), ("da", "Attende kapitel", 18),
        ("de", "Dreizehntes Kapitel", 13), ("de", "Einundzwanzigstes Kapitel", 21), ("el", "Κεφάλαιο πρώτο", 1), ("el", "Κεφάλαιο δέκατο τρίτο", 13),
        ("en", "Twenty-first chapter", 21), ("es", "Capítulo decimoctavo", 18), ("es", "Capítulo vigésimo primero", 21),
        ("et", "Esimene peatükk", 1), ("et", "Kahekümne esimene peatükk", 21), ("fi", "Kolmastoista luku", 13),
        ("fi", "Kahdeskymmenesensimmäinen luku", 21), ("fr", "Vingt et unième chapitre", 21), ("he", "פרק ראשון", 1),
        ("hr", "Prvo poglavlje", 1), ("hr", "Dvadeset prvo poglavlje", 21), ("hu", "Első fejezet", 1), ("hu", "Huszonegyedik fejezet", 21),
        ("hu", "Harmincharmadik fejezet", 33), ("id", "Bab ketiga", 3), ("is", "Þriðji kafli", 3), ("it", "Capitolo tredicesimo", 13),
        ("it", "Capitolo ventunesimo", 21), ("lt", "Pirmas skyrius", 1), ("lv", "Pirmā nodaļa", 1), ("lv", "Divdesmit pirmā nodaļa", 21),
        ("nb", "Åttende kapittel", 8), ("nb", "Tjueførste kapittel", 21), ("nl", "Dertiende hoofdstuk", 13), ("nl", "Eenentwintigste hoofdstuk", 21),
        ("pl", "Rozdział pierwszy", 1), ("pl", "Rozdział pięćdziesiąty pierwszy", 51), ("pt", "Capítulo décimo terceiro", 13),
        ("ro", "Capitolul întâi", 1), ("ro", "Al doilea capitol", 2), ("ru", "Глава третья", 3), ("ru", "Глава двадцать первая", 21),
        ("sk", "Kapitola prvá", 1), ("sk", "Dvadsiata prvá kapitola", 21), ("sl", "Prvo poglavje", 1), ("sl", "Enaindvajseto poglavje", 21),
        ("sr", "Прво поглавље", 1), ("sr", "Prvo poglavlje", 1), ("sv", "Tredje kapitlet", 3), ("sv", "Tjugoandra kapitlet", 22),
        ("tr", "Birinci bölüm", 1), ("tr", "Yirmi birinci bölüm", 21), ("uk", "Розділ перший", 1), ("uk", "Розділ п’ятий", 5),
        ("vi", "Chương thứ hai", 2),
    ])
    func aChapterSaidAsAnOrdinal(language: String, heading: String, number: Int) {
        let chapters = found(heading, language)
        #expect(chapters.map(\.number) == [number] && chapters.first?.kind == .chapter, "\(language): \(heading)")
    }

    /// Where the system's own number words are misspelled or too narrow on one of the two systems.
    @Test(arguments: [
        ("bg", "Глава двадесет и пет", 25), ("cs", "Kapitola jedna", 1), ("el", "Κεφάλαιο ενενήντα ένα", 91), ("hr", "Poglavlje dvadeset jedan", 21),
        ("ro", "Capitolul paisprezece", 14), ("sl", "Poglavje enaindvajset", 21), ("sr", "Поглавље двадесет један", 21), ("uk", "Розділ п'ять", 5),
    ])
    func aChapterSaidWithItsNumber(language: String, heading: String, number: Int) {
        #expect(found(heading, language).map(\.number) == [number], "\(language): \(heading)")
    }

    @Test(arguments: [
        ("bg", "Част първа"), ("ca", "Primera part"), ("cs", "Část první"), ("el", "Μέρος πρώτο"), ("hr", "Prvi dio"), ("hu", "Első rész"),
        ("lt", "Pirma dalis"), ("lv", "Pirmā daļa"), ("pl", "Część pierwsza"), ("ro", "Partea întâi"), ("ru", "Часть первая"),
        ("sk", "Prvá časť"), ("tr", "Birinci kısım"), ("uk", "Частина перша"),
    ])
    func aPartSaidAsAnOrdinal(language: String, heading: String) {
        let parts = found(heading, language)
        #expect(parts.map(\.number) == [1] && parts.first?.kind == .part, "\(language): \(heading)")
    }

    @Test(arguments: [("cs", "Předmluva"), ("el", "Πρόλογος"), ("hu", "Előszó"), ("nl", "Proloog"), ("pl", "Wstęp"), ("pt", "Introdução"),
                      ("ru", "Предисловие"), ("tr", "Önsöz")])
    func aNamedChapter(language: String, heading: String) {
        #expect(found(heading, language).map(\.kind) == [.named], "\(language): \(heading)")
    }

    /// A short word for a part in one language begins words of another ("phần" and "phantoms").
    @Test func aNumberBeforeAWordThatBeginsLikeAPartIsStillAChapter() {
        var words: [HeardWord] = []
        for (n, number) in ["One.", "Two.", "Three."].enumerated() {
            let at = Double(n) * 60
            words.append(HeardWord(number, start: at, end: at + 0.4))
            for (i, word) in "Phantoms came and went in the old house by the sea that night.".split(separator: " ").enumerated() {
                words.append(HeardWord(String(word), start: at + 2.5 + Double(i) * 0.4, end: at + 2.8 + Double(i) * 0.4))
            }
        }
        let chapters = ChapterSpotter.find(in: [HeardStretch(start: 0, words: words)], language: "en_US")
        #expect(chapters.map(\.title) == ["Chapter 1", "Chapter 2", "Chapter 3"])
    }

    /// What is kept for a file is the headings found, so a finder that knows more hears it again;
    /// not in the languages it knew as well before.
    @Test func onlyLanguagesTheFinderLearnedAreHeardAgain() {
        func kept(_ language: String, version: Int) -> Bool {
            var heard = HeardInFile(language: language, headings: [])
            heard.titles = true
            heard.version = version
            return heard.isCurrent
        }
        #expect(kept("fi_FI", version: 2) && kept("en-GB", version: 2) && kept("en", version: 2))
        #expect(!kept("pl_PL", version: 2) && !kept("fi_FI", version: 1))
        #expect(kept("pl_PL", version: HeardInFile.currentVersion))
    }
}
