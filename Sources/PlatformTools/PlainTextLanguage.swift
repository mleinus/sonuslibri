import Foundation
import AudiobookCore

/// A language teller in plain Swift, for systems without one: it counts each language's
/// commonest small words (and, the, och, ja, und …) in the text. Those words make up a large
/// share of any running text and differ sharply between languages, which is enough to tell a
/// stretch of a dozen words or more. A language it has no words for is never told (0).
package struct PlainTextLanguage: TextLanguage {
    package init() {}

    package func confidence(that text: String, is code: String) -> Double {
        let wanted = String(code.lowercased().prefix(2))
        let words = text.lowercased().split { !$0.isLetter }.map(String.init)
        guard let mine = Self.commonWords[wanted] else { return 0 }
        let own = words.count { mine.contains($0) }
        guard own > 0 else { return 0 }
        // Against the next best language, by the words only it has: close languages share
        // many small words (Swedish and Norwegian "och/og" apart, "det", "som", "var" alike),
        // and a shared word says nothing about which of the two the text is in.
        let rival = Self.commonWords.filter { $0.key != wanted }.values
            .map { other in words.count { other.contains($0) && !mine.contains($0) } }.max() ?? 0
        return Double(own) / Double(own + rival)
    }

    /// The commonest words of each language it tells, by two-letter code.
    static let commonWords: [String: Set<String>] = [
        "en": ["the", "and", "of", "to", "a", "in", "that", "it", "was", "he", "for", "with", "as", "his", "on", "be", "at", "by",
               "had", "not", "but", "from", "they", "she", "which", "you", "were", "her", "all", "there", "been", "have", "this",
               "when", "would", "what", "their", "said", "is", "are", "we", "them", "then", "could", "like", "already", "yet", "others"],
        "fi": ["ja", "on", "oli", "että", "hän", "ei", "se", "kun", "niin", "mutta", "kuin", "ovat", "myös", "joka", "sen", "ole",
               "olla", "vain", "tai", "jo", "minä", "sinä", "me", "he", "tämä", "siitä", "sitä", "hänen", "olivat", "mitä", "nyt",
               "vielä", "kaikki", "sitten", "jos", "mikä", "kanssa", "olin", "ollut", "siellä", "sinne", "kuitenkaan", "kuitenkin",
               "sanoi", "tuli", "minun", "ne", "nämä", "koska", "aina"],
        "sv": ["och", "att", "det", "i", "en", "som", "på", "är", "av", "för", "med", "till", "den", "har", "de", "inte", "om",
               "ett", "han", "men", "var", "jag", "sig", "från", "vi", "så", "kan", "hon", "när", "hade", "nu", "där", "eller",
               "vad", "alla", "skulle", "efter", "också", "ännu", "redan", "dit", "sade", "dem", "andra", "mig", "mycket", "bara"],
        "de": ["der", "die", "und", "in", "den", "von", "zu", "das", "mit", "sich", "des", "auf", "für", "ist", "im", "dem", "nicht",
               "ein", "eine", "als", "auch", "es", "an", "er", "hat", "aus", "sie", "nach", "wird", "bei", "einer", "um", "am",
               "sind", "noch", "wie", "einem", "über", "so", "zum", "war", "haben", "nur", "oder", "aber", "ich", "dass", "schon",
               "ihnen", "alle", "anderen"],
        "fr": ["le", "la", "les", "de", "des", "et", "un", "une", "du", "en", "que", "qui", "dans", "est", "pour", "pas", "au",
               "sur", "se", "ne", "ce", "il", "elle", "plus", "par", "je", "avec", "tout", "nous", "mais", "comme", "ou", "si",
               "leur", "y", "dit", "était", "avait", "vous", "sont", "cette", "on", "aux", "été", "très", "même", "où", "sans"],
        "es": ["el", "la", "los", "las", "de", "y", "que", "en", "un", "una", "por", "con", "no", "se", "su", "para", "es", "al",
               "lo", "como", "más", "pero", "sus", "le", "ya", "o", "fue", "este", "ha", "sí", "porque", "esta", "son", "entre",
               "cuando", "muy", "sin", "sobre", "también", "me", "hasta", "hay", "donde", "quien", "desde", "todo", "nos", "era"],
        "it": ["il", "lo", "la", "i", "gli", "le", "di", "e", "che", "in", "un", "una", "per", "con", "non", "si", "da", "del",
               "della", "dei", "al", "alla", "come", "più", "ma", "sono", "era", "ha", "anche", "se", "o", "io", "questo", "quando",
               "nel", "nella", "suo", "sua", "loro", "tutto", "ci", "cosa", "così", "ancora", "già", "dove", "molto", "perché"],
        "nl": ["de", "het", "een", "en", "van", "in", "is", "dat", "op", "te", "zijn", "met", "voor", "niet", "aan", "er", "maar",
               "om", "ook", "als", "bij", "nog", "naar", "dan", "uit", "hij", "ze", "was", "wordt", "door", "over", "tot", "je",
               "heeft", "ik", "zij", "wat", "worden", "deze", "meer", "haar", "geen", "kan", "hun", "werd", "zo", "al", "toen"],
        "da": ["og", "i", "at", "det", "en", "den", "til", "er", "som", "på", "de", "med", "han", "af", "for", "ikke", "der",
               "var", "mig", "sig", "men", "et", "har", "om", "vi", "min", "havde", "ham", "hun", "nu", "over", "da", "fra", "du",
               "ud", "sin", "dem", "os", "op", "man", "hans", "hvor", "eller", "hvad", "skal", "selv", "her", "alle", "blev"],
        "no": ["og", "i", "det", "på", "en", "at", "er", "som", "til", "av", "for", "med", "han", "ikke", "den", "var", "de", "et",
               "har", "om", "jeg", "seg", "men", "fra", "vi", "så", "kan", "hun", "da", "hadde", "nå", "der", "eller", "hva",
               "alle", "skulle", "etter", "også", "bare", "meg", "dem", "ble", "ut", "opp", "noe", "være", "mot", "disse"],
        "et": ["ja", "on", "ei", "et", "see", "ta", "oli", "kui", "ka", "mis", "aga", "oma", "ma", "siis", "nii", "või", "seda",
               "kes", "tema", "selle", "ning", "veel", "nagu", "mida", "olid", "kuid", "ole", "välja", "juba", "sest", "kõik",
               "pole", "need", "olla", "mind", "mul", "sa", "me", "nad", "üks", "minu", "tuli", "väga", "nüüd", "ainult", "isegi"]
    ]
}
