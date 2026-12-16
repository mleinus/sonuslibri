import Foundation
import Testing
import AudiobookCore

/// The number a disc of a set says it is at its start, as small speech models write it.
@Suite struct SpokenDiscNumbers {
    private func words(_ text: String) -> [HeardWord] {
        text.split(separator: " ").enumerated().map { i, word in
            HeardWord(String(word), start: Double(i) * 0.4, end: Double(i) * 0.4 + 0.35)
        }
    }

    private func number(_ text: String, _ language: String = "fi", of count: Int? = 11, title: String = "Harmaakortteli") -> Int? {
        SpokenDisc.number(in: words(text), language: language, count: count, title: title)
    }

    @Test func aNumberSaidAfterTheWordForADisc() {
        #expect(number("Kari Vuoristo, Harmaakortteli, levy kolme. Hinausauton lava on ylhäällä.") == 3)
        #expect(number("Kari Vuoristo, Harmaakortteli, levykymmenen. Kahdeskymmenesviides luku.") == 10)
        #expect(number("Kari Vuoristo, Harmaakortteli, levykaksi, neljäs luku, auto pysähtyy.") == 2)
        #expect(number("Kari Vuoristo Harmaakortteli levy 10 25. luku") == 10)
        #expect(number("Harmaakortteli, kymmenes levy.") == 10)
        #expect(number("The Lantern Keeper, by Ada Marsh. Disc seven. Chapter twelve.", "en") == 7)
        #expect(number("This is CD 4 of The Lantern Keeper.", "en") == 4)
        #expect(number("Der Laternenwärter. CD drei.", "de") == 3)
    }

    @Test(arguments: [
        ("en", "The Lantern Keeper, by Ada Marsh. Disc number ten. Chapter one.", 10), ("en", "Disc 12 of The Lantern Keeper.", 12),
        ("en", "The Lantern Keeper, compact disc twenty one.", 21), ("en", "The Lantern Keeper. Third disc.", 3),
        ("fr", "Le gardien du phare, disque dix. Chapitre trois.", 10), ("fr", "Le gardien du phare. CD numéro quatre.", 4),
        ("fr", "Le gardien du phare, disque 7.", 7), ("fr", "Premier disque. Le gardien du phare.", 1),
        ("de", "Der Laternenwärter. CD zwölf. Kapitel eins.", 12), ("de", "Der Laternenwärter, CD 5.", 5),
        ("sv", "Fyrvaktaren, skiva sju. Kapitel ett.", 7), ("nb", "Fyrvokteren, CD åtte.", 8), ("da", "Fyrpasseren, CD fire.", 4),
        ("nl", "De vuurtorenwachter, CD negen.", 9), ("es", "El guardián del faro, disco once.", 11), ("it", "Il guardiano del faro, disco sei.", 6),
        ("pt", "O guardião do farol, disco três.", 3), ("pl", "Latarnik, płyta pięć.", 5),
    ])
    func numbersAreKnownInOtherLanguages(language: String, said: String, disc: Int) {
        #expect(number(said, language, of: 24, title: "") == disc)
    }

    /// A story's own words may come near "disc two" in a language that runs words together.
    @Test func aStorysWordsArentANumberMisheard() {
        #expect(number("Le soir tombe. Il dit que deux hommes attendent dehors, et on dit que six autres viendront.", "fr", title: "Le gardien du phare") == nil)
        #expect(number("Le gardien du phare. Le soir tombait sur la côte quand il dit que deux hommes attendaient.", "fr", title: "Le gardien du phare") == nil)
        #expect(number("He put the disc to one side. Discover what three people knew.", "en", title: "The Lantern Keeper") == nil)
        #expect(number("Le gardien du phare, disce quatre.", "fr", title: "Le gardien du phare") == 4)
    }

    @Test func aNumberMisheardIsTheOneItIsClosestTo() {
        #expect(number("Harmaakortteli, levekuusi. Neljästoista luku.") == 6)
        #expect(number("Harmaakortteli, levysäidsemen. Kuudestoista luku.") == 7)
        #expect(number("Harmaakortteli, levyy yksi toista. 27 luku.") == 11)
        #expect(number("Harmaakortteli, Levin Elija, Yhdeksäs luku.") == 4)
    }

    @Test func nothingIsMadeOfWhatDoesntSayIt() {
        #expect(number("Kustantajan äänikirja, Kari Vuoristo, Harmaakortteli, lukija Mia Lund.") == nil)
        #expect(number("Yhdeksäs luku. Isossa mukissa on enää vähän kahvia.") == nil)
        #expect(number("Levyllä soi vanha laulu. Kolme miestä kuunteli.") == nil)
        #expect(number("There is three of them, he said, and this one is mine.", "en") == nil)
        // A number the set doesn't have was heard wrong, or is another set's.
        #expect(number("Harmaakortteli, levy kaksitoista.") == nil)
        // Two numbers: neither is sure.
        #expect(number("Harmaakortteli, levy kolme. Levy viisi.") == nil)
    }

    @Test func theTitleIsKnownThoughMisheard() {
        let heard = words("Karivuoristo, harmaakorteli, levy viisi.")
        #expect(SpokenDisc.says("Harmaakortteli", in: heard))
        #expect(SpokenDisc.says("Harmaakortteli: romaani", in: heard))
        #expect(!SpokenDisc.says("Myrskylyhty", in: heard) && !SpokenDisc.says("", in: heard))
    }
}
