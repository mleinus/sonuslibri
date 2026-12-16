import Foundation

/// How a language says "first", "second", "third": chapters are often announced so ("Pierwszy
/// rozdział", "Глава третья", "Harmadik fejezet"). The system spells out "three" in every
/// language but not "third", so the words are listed here, and the longer ones put together.
/// The system's "three" is wrong or too narrow in a few languages (`counting`).
struct OrdinalWords {
    /// First to nineteenth, as far as they can't be put together from shorter ones.
    private let first: [[String]]
    /// Tenth, twentieth… ninetieth.
    private let tens: [[String]]
    /// What joins tens and ones ("двадесет и първа").
    private let links: [String]
    /// What makes "thirteen" the thirteenth ("dreizehn" + "te").
    private let endings: [String]

    /// Numbers are separated by commas, the forms of one by slashes.
    private init(_ first: String, tens: String = "", links: [String] = [], endings: [String] = []) {
        func forms(_ list: String) -> [[String]] {
            list.isEmpty ? [] : list.components(separatedBy: ", ").map { $0.components(separatedBy: "/").filter { !$0.isEmpty } }
        }
        self.first = forms(first)
        self.tens = forms(tens)
        self.links = [""] + links
        self.endings = endings
    }

    /// The first twelve of these languages are known in every book, whatever its language.
    private static let everywhere = ["en", "fi", "sv", "da", "nb", "de", "nl", "fr", "es", "it", "pt"]
    private static let sameAs = ["no": ["nb"], "nn": ["nb"], "bs": ["hr"], "sh": ["hr"], "sr": ["hr", "sr"], "ms": ["id"]]

    /// The ordinals to know in a book in `language`, as heard words are compared
    /// (`NumberWords.squash`). `cardinals` are that language's words for one, two, three.
    static func known(in language: String, cardinals: [String: Int]) -> [String: Int] {
        let spelled = Dictionary(grouping: cardinals.keys) { cardinals[$0] ?? 0 }
        var known: [String: Int] = [:]
        for code in everywhere { languages[code]?.addShort(upTo: 12, to: &known) }
        for code in ["en", "fi"] where code != language {
            languages[code]?.addLonger(to: &known, cardinals: [:])
            languages[code]?.addShort(upTo: 19, to: &known)
        }
        for code in sameAs[language] ?? [language] {
            languages[code]?.addLonger(to: &known, cardinals: spelled)
            languages[code]?.addShort(upTo: 19, to: &known)
        }
        return known
    }

    /// Words for one, two, three in `language` beside the system's own.
    static func cardinals(in language: String) -> [String: Int] {
        var known: [String: Int] = [:]
        for code in sameAs[language] ?? [language] {
            counting[code]?.addLonger(to: &known, cardinals: [:])
            counting[code]?.addShort(upTo: 19, to: &known)
        }
        return known
    }

    private func addShort(upTo last: Int, to known: inout [String: Int]) {
        for (i, forms) in first.prefix(last).enumerated() {
            for form in forms { known[NumberWords.squash(form)] = i + 1 }
        }
    }

    private func addLonger(to known: inout [String: Int], cardinals: [Int: [String]]) {
        func spelled(_ n: Int) -> [String] { cardinals[n] ?? [] }
        func squashed(_ forms: [String]) -> [String] { forms.map(NumberWords.squash) }
        let ones = first.prefix(9).map(squashed)
        for n in 13...99 {
            for word in spelled(n) {
                for ending in endings.map(NumberWords.squash) {
                    known[word + ending] = n
                    known[word.dropLast() + ending] = n
                }
            }
        }
        for (i, forms) in tens.enumerated() {
            let ten = (i + 1) * 10, round = squashed(forms)
            for word in round { known[word] = ten }
            for (j, one) in ones.enumerated() {
                for link in squashed(links) {
                    for a in round + spelled(ten) { for b in one { known[a + link + b] = ten + j + 1 } }
                    for a in one + spelled(j + 1) { for b in round { known[a + link + b] = ten + j + 1 } }
                }
            }
        }
    }

    /// One to nineteen and ten to ninety where the system's words are misspelled on Linux
    /// (Slovenian, Greek, Romanian), join tens and ones another way (Serbian), or leave out a
    /// form that is said ("jedna", "двадесет").
    private static let counting: [String: OrdinalWords] = [
        "sl": .init("ena/eno/en, dve/dva, tri, štiri, pet, šest, sedem, osem, devet, deset, enajst, dvanajst, trinajst, štirinajst, petnajst, šestnajst, sedemnajst, osemnajst, devetnajst",
                    tens: "deset, dvajset, trideset, štirideset, petdeset, šestdeset, sedemdeset, osemdeset, devetdeset", links: ["in"]),
        "hr": .init("jedan/jedna/jedno, dva/dvije/dve, tri, četiri, pet, šest, sedam, osam, devet",
                    tens: "deset, dvadeset, trideset, četrdeset, pedeset, šezdeset, sedamdeset, osamdeset, devedeset", links: ["i"]),
        "sr": .init("један/једна/једно, два/две, три, четири, пет, шест, седам, осам, девет",
                    tens: "десет, двадесет, тридесет, четрдесет, педесет, шездесет, седамдесет, осамдесет, деведесет", links: ["и"]),
        "bg": .init("едно/една/един, две/два, три, четири, пет, шест, седем, осем, девет, десет, единадесет, дванадесет, тринадесет, четиринадесет, петнадесет, шестнадесет, седемнадесет, осемнадесет, деветнадесет",
                    tens: "десет, двадесет, тридесет, четиридесет, петдесет, шестдесет, седемдесет, осемдесет, деветдесет", links: ["и"]),
        "el": .init("ένα/μία, δύο, τρία, τέσσερα, πέντε, έξι, επτά/εφτά, οκτώ/οχτώ, εννέα/εννιά",
                    tens: "δέκα, είκοσι, τριάντα, σαράντα, πενήντα, εξήντα, εβδομήντα, ογδόντα, ενενήντα"),
        "ro": .init("unu/una, doi/două, trei, patru, cinci, șase, șapte, opt, nouă, zece, unsprezece, doisprezece/douăsprezece, treisprezece, paisprezece, cincisprezece, șaisprezece, șaptesprezece, optsprezece, nouăsprezece"),
        "cs": .init("jedna/jeden, dva/dvě"),
        "sk": .init("jeden/jedna, dva/dve"),
        "pl": .init("jeden/jedna, dwa/dwie"),
        "ru": .init("один/одна, два/две"),
        "uk": .init("один/одна, два/дві"),
    ]

    private static let languages: [String: OrdinalWords] = [
        "en": .init("first, second, third, fourth, fifth, sixth, seventh, eighth, ninth, tenth, eleventh, twelfth, thirteenth, fourteenth, fifteenth, sixteenth, seventeenth, eighteenth, nineteenth",
                    tens: "tenth, twentieth/twenty, thirtieth/thirty, fortieth/forty, fiftieth/fifty, sixtieth/sixty, seventieth/seventy, eightieth/eighty, ninetieth/ninety"),
        // In compounds "ensimmäinen" and "toinen" become "yhdes" and "kahdes".
        "fi": .init("ensimmäinen, toinen, kolmas, neljäs, viides, kuudes, seitsemäs, kahdeksas, yhdeksäs, kymmenes, yhdestoista, kahdestoista, kolmastoista, neljästoista, viidestoista, kuudestoista, seitsemästoista, kahdeksastoista, yhdeksästoista",
                    tens: "kymmenes, kahdeskymmenes, kolmaskymmenes, neljäskymmenes, viideskymmenes, kuudeskymmenes, seitsemäskymmenes, kahdeksaskymmenes, yhdeksäskymmenes"),
        "sv": .init("första/förste, andra/andre, tredje, fjärde, femte, sjätte, sjunde, åttonde, nionde, tionde, elfte, tolfte, trettonde, fjortonde, femtonde, sextonde, sjuttonde, artonde, nittonde",
                    tens: "tionde, tjugonde, trettionde, fyrtionde, femtionde, sextionde, sjuttionde, åttionde, nittionde"),
        "da": .init("første, anden/andet, tredje, fjerde, femte, sjette, syvende, ottende, niende, tiende, ellevte, tolvte, trettende, fjortende, femtende, sekstende, syttende, attende, nittende",
                    endings: ["nde", "te", "indstyvende"]),
        // Without accents the eighteenth ("attende") is the eighth ("åttende"), which is said more often.
        "nb": .init("første, andre, tredje, fjerde, femte, sjette, sjuende/syvende, åttende, niende, tiende, ellevte, tolvte, trettende, fjortende, femtende, sekstende, syttende, , nittende",
                    tens: "tiende, tjuende, trettiende, førtiende, femtiende, sekstiende, syttiende, åttiende, nittiende"),
        "de": .init("erste/erstes/erster/ersten, zweite/zweites/zweiter, dritte/drittes/dritter, vierte/viertes/vierter, fünfte/fünftes/fünfter, sechste/sechstes/sechster, siebte/siebtes/siebter, achte/achtes/achter, neunte/neuntes/neunter, zehnte/zehntes/zehnter, elfte/elftes/elfter, zwölfte/zwölftes/zwölfter",
                    endings: ["te", "tes", "ter", "ste", "stes", "ster"]),
        "nl": .init("eerste, tweede, derde, vierde, vijfde, zesde, zevende, achtste, negende, tiende, elfde, twaalfde", endings: ["de", "ste"]),
        "is": .init("fyrsti/fyrsta/fyrstur, annar/annað/önnur, þriðji/þriðja, fjórði/fjórða, fimmti/fimmta, sjötti/sjötta, sjöundi/sjöunda, áttundi/áttunda, níundi/níunda, tíundi/tíunda, ellefti/ellefta, tólfti/tólfta"),
        "fr": .init("premier/première, deuxième/second/seconde, troisième, quatrième, cinquième, sixième, septième, huitième, neuvième, dixième, onzième, douzième",
                    endings: ["ième", "uième", "vième"]),
        "es": .init("primero/primer/primera, segundo/segunda, tercero/tercer/tercera, cuarto/cuarta, quinto/quinta, sexto/sexta, séptimo/séptima, octavo/octava, noveno/novena, décimo/décima, undécimo/undécima, duodécimo/duodécima, decimotercero/decimotercera, decimocuarto/decimocuarta, decimoquinto/decimoquinta, decimosexto/decimosexta, decimoséptimo/decimoséptima, decimoctavo/decimoctava, decimonoveno/decimonovena",
                    tens: "décimo/décima, vigésimo/vigésima, trigésimo/trigésima, cuadragésimo/cuadragésima, quincuagésimo/quincuagésima, sexagésimo/sexagésima, septuagésimo/septuagésima, octogésimo/octogésima, nonagésimo/nonagésima"),
        "pt": .init("primeiro/primeira, segundo/segunda, terceiro/terceira, quarto/quarta, quinto/quinta, sexto/sexta, sétimo/sétima, oitavo/oitava, nono/nona, décimo/décima",
                    tens: "décimo/décima, vigésimo/vigésima, trigésimo/trigésima, quadragésimo/quadragésima, quinquagésimo/quinquagésima, sexagésimo/sexagésima, septuagésimo/septuagésima, octogésimo/octogésima, nonagésimo/nonagésima"),
        "it": .init("primo/prima, secondo/seconda, terzo/terza, quarto/quarta, quinto/quinta, sesto/sesta, settimo/settima, ottavo/ottava, nono/nona, decimo/decima, undicesimo/undicesima, dodicesimo/dodicesima",
                    endings: ["esimo", "esima"]),
        "ca": .init("primer/primera, segon/segona, tercer/tercera, quart/quarta, cinquè/cinquena, sisè/sisena, setè/setena, vuitè/vuitena, novè/novena, desè/desena, onzè/onzena, dotzè/dotzena",
                    endings: ["è", "ena", "què", "quena", "vè", "vena", "nè", "nena"]),
        "ro": .init("primul/prima/întâi/întâiul, al doilea/a doua, al treilea/a treia, al patrulea/a patra, al cincilea/a cincea, al șaselea/a șasea, al șaptelea/a șaptea, al optulea/a opta, al nouălea/a noua, al zecelea/a zecea, al unsprezecelea/a unsprezecea, al doisprezecelea/a douăsprezecea, al treisprezecelea/a treisprezecea, al paisprezecelea/a paisprezecea, al cincisprezecelea/a cincisprezecea, al șaisprezecelea/a șaisprezecea, al șaptesprezecelea/a șaptesprezecea, al optsprezecelea/a optsprezecea, al nouăsprezecelea/a nouăsprezecea",
                    tens: "al zecelea/a zecea, al douăzecilea/a douăzecea, al treizecilea/a treizecea, al patruzecilea/a patruzecea, al cincizecilea/a cincizecea, al șaizecilea/a șaizecea, al șaptezecilea/a șaptezecea, al optzecilea/a optzecea, al nouăzecilea/a nouăzecea"),
        "pl": .init("pierwszy/pierwsza, drugi/druga, trzeci/trzecia, czwarty/czwarta, piąty/piąta, szósty/szósta, siódmy/siódma, ósmy/ósma, dziewiąty/dziewiąta, dziesiąty/dziesiąta, jedenasty/jedenasta, dwunasty/dwunasta, trzynasty/trzynasta, czternasty/czternasta, piętnasty/piętnasta, szesnasty/szesnasta, siedemnasty/siedemnasta, osiemnasty/osiemnasta, dziewiętnasty/dziewiętnasta",
                    tens: "dziesiąty/dziesiąta, dwudziesty/dwudziesta, trzydziesty/trzydziesta, czterdziesty/czterdziesta, pięćdziesiąty/pięćdziesiąta, sześćdziesiąty/sześćdziesiąta, siedemdziesiąty/siedemdziesiąta, osiemdziesiąty/osiemdziesiąta, dziewięćdziesiąty/dziewięćdziesiąta"),
        "cs": .init("první, druhý/druhá, třetí, čtvrtý/čtvrtá, pátý/pátá, šestý/šestá, sedmý/sedmá, osmý/osmá, devátý/devátá, desátý/desátá, jedenáctý/jedenáctá, dvanáctý/dvanáctá, třináctý/třináctá, čtrnáctý/čtrnáctá, patnáctý/patnáctá, šestnáctý/šestnáctá, sedmnáctý/sedmnáctá, osmnáctý/osmnáctá, devatenáctý/devatenáctá",
                    tens: "desátý/desátá, dvacátý/dvacátá, třicátý/třicátá, čtyřicátý/čtyřicátá, padesátý/padesátá, šedesátý/šedesátá, sedmdesátý/sedmdesátá, osmdesátý/osmdesátá, devadesátý/devadesátá", links: ["a"]),
        "sk": .init("prvý/prvá, druhý/druhá, tretí/tretia, štvrtý/štvrtá, piaty/piata, šiesty/šiesta, siedmy/siedma, ôsmy/ôsma, deviaty/deviata, desiaty/desiata, jedenásty/jedenásta, dvanásty/dvanásta, trinásty/trinásta, štrnásty/štrnásta, pätnásty/pätnásta, šestnásty/šestnásta, sedemnásty/sedemnásta, osemnásty/osemnásta, devätnásty/devätnásta",
                    tens: "desiaty/desiata, dvadsiaty/dvadsiata, tridsiaty/tridsiata, štyridsiaty/štyridsiata, päťdesiaty/päťdesiata, šesťdesiaty/šesťdesiata, sedemdesiaty/sedemdesiata, osemdesiaty/osemdesiata, deväťdesiaty/deväťdesiata"),
        "ru": .init("первый/первая, второй/вторая, третий/третья, четвёртый/четвёртая, пятый/пятая, шестой/шестая, седьмой/седьмая, восьмой/восьмая, девятый/девятая, десятый/десятая, одиннадцатый/одиннадцатая, двенадцатый/двенадцатая, тринадцатый/тринадцатая, четырнадцатый/четырнадцатая, пятнадцатый/пятнадцатая, шестнадцатый/шестнадцатая, семнадцатый/семнадцатая, восемнадцатый/восемнадцатая, девятнадцатый/девятнадцатая",
                    tens: "десятый/десятая, двадцатый/двадцатая, тридцатый/тридцатая, сороковой/сороковая, пятидесятый/пятидесятая, шестидесятый/шестидесятая, семидесятый/семидесятая, восьмидесятый/восьмидесятая, девяностый/девяностая"),
        "uk": .init("перший/перша, другий/друга, третій/третя, четвертий/четверта, п'ятий/п'ята, шостий/шоста, сьомий/сьома, восьмий/восьма, дев'ятий/дев'ята, десятий/десята, одинадцятий/одинадцята, дванадцятий/дванадцята, тринадцятий/тринадцята, чотирнадцятий/чотирнадцята, п'ятнадцятий/п'ятнадцята, шістнадцятий/шістнадцята, сімнадцятий/сімнадцята, вісімнадцятий/вісімнадцята, дев'ятнадцятий/дев'ятнадцята",
                    tens: "десятий/десята, двадцятий/двадцята, тридцятий/тридцята, сороковий/сорокова, п'ятдесятий/п'ятдесята, шістдесятий/шістдесята, сімдесятий/сімдесята, вісімдесятий/вісімдесята, дев'яностий/дев'яноста"),
        // "Twenty" is двайсет as said and двадесет as written.
        "bg": .init("първи/първа, втори/втора, трети/трета, четвърти/четвърта, пети/пета, шести/шеста, седми/седма, осми/осма, девети/девета, десети/десета, единайсети/единайсета/единадесета, дванайсети/дванайсета/дванадесета, тринайсети/тринайсета/тринадесета, четиринайсети/четиринайсета/четиринадесета, петнайсети/петнайсета/петнадесета, шестнайсети/шестнайсета/шестнадесета, седемнайсети/седемнайсета/седемнадесета, осемнайсети/осемнайсета/осемнадесета, деветнайсети/деветнайсета/деветнадесета",
                    tens: "десети/десета, двайсети/двайсета/двадесета/двадесет, трийсети/трийсета/тридесета/тридесет, четиресети/четиресета/четиридесета/четиридесет, петдесети/петдесета, шейсети/шейсета/шестдесета/шестдесет, седемдесети/седемдесета, осемдесети/осемдесета, деветдесети/деветдесета", links: ["и"]),
        "hr": .init("prvi/prva/prvo, drugi/druga/drugo, treći/treća/treće, četvrti/četvrta/četvrto, peti/peta/peto, šesti/šesta/šesto, sedmi/sedma/sedmo, osmi/osma/osmo, deveti/deveta/deveto, deseti/deseta/deseto, jedanaesti/jedanaesta/jedanaesto, dvanaesti/dvanaesta/dvanaesto, trinaesti/trinaesta/trinaesto, četrnaesti/četrnaesta/četrnaesto, petnaesti/petnaesta/petnaesto, šesnaesti/šesnaesta/šesnaesto, sedamnaesti/sedamnaesta/sedamnaesto, osamnaesti/osamnaesta/osamnaesto, devetnaesti/devetnaesta/devetnaesto",
                    tens: "deseti/deseta/deseto, dvadeseti/dvadeseta/dvadeseto/dvadeset, trideseti/trideseta/trideseto/trideset, četrdeseti/četrdeseta/četrdeseto/četrdeset, pedeseti/pedeseta/pedeseto/pedeset, šezdeseti/šezdeseta/šezdeseto/šezdeset, sedamdeseti/sedamdeseta/sedamdeseto/sedamdeset, osamdeseti/osamdeseta/osamdeseto/osamdeset, devedeseti/devedeseta/devedeseto/devedeset", links: ["i"]),
        "sr": .init("први/прва/прво, други/друга/друго, трећи/трећа/треће, четврти/четврта/четврто, пети/пета/пето, шести/шеста/шесто, седми/седма/седмо, осми/осма/осмо, девети/девета/девето, десети/десета/десето, једанаести/једанаеста/једанаесто, дванаести/дванаеста/дванаесто, тринаести/тринаеста/тринаесто, четрнаести/четрнаеста/четрнаесто, петнаести/петнаеста/петнаесто, шеснаести/шеснаеста/шеснаесто, седамнаести/седамнаеста/седамнаесто, осамнаести/осамнаеста/осамнаесто, деветнаести/деветнаеста/деветнаесто",
                    tens: "десети/десета/десето, двадесети/двадесета/двадесето, тридесети/тридесета/тридесето, четрдесети/четрдесета/четрдесето, педесети/педесета/педесето, шездесети/шездесета/шездесето, седамдесети/седамдесета/седамдесето, осамдесети/осамдесета/осамдесето, деведесети/деведесета/деведесето", links: ["и"]),
        "sl": .init("prvi/prva/prvo, drugi/druga/drugo, tretji/tretja/tretje, četrti/četrta/četrto, peti/peta/peto, šesti/šesta/šesto, sedmi/sedma/sedmo, osmi/osma/osmo, deveti/deveta/deveto, deseti/deseta/deseto, enajsti/enajsta/enajsto, dvanajsti/dvanajsta/dvanajsto",
                    endings: ["i", "a", "o"]),
        "el": .init("πρώτος/πρώτη/πρώτο, δεύτερος/δεύτερη/δεύτερο, τρίτος/τρίτη/τρίτο, τέταρτος/τέταρτη/τέταρτο, πέμπτος/πέμπτη/πέμπτο, έκτος/έκτη/έκτο, έβδομος/έβδομη/έβδομο, όγδοος/όγδοη/όγδοο, ένατος/ένατη/ένατο, δέκατος/δέκατη/δέκατο, ενδέκατος/ενδέκατη/ενδέκατο/εντέκατο, δωδέκατος/δωδέκατη/δωδέκατο",
                    tens: "δέκατος/δέκατη/δέκατο, εικοστός/εικοστή/εικοστό, τριακοστός/τριακοστή/τριακοστό, τεσσαρακοστός/τεσσαρακοστή/τεσσαρακοστό, πεντηκοστός/πεντηκοστή/πεντηκοστό, εξηκοστός/εξηκοστή/εξηκοστό, εβδομηκοστός/εβδομηκοστή/εβδομηκοστό, ογδοηκοστός/ογδοηκοστή/ογδοηκοστό, ενενηκοστός/ενενηκοστή/ενενηκοστό"),
        "tr": .init("birinci/ilk, ikinci, üçüncü, dördüncü, beşinci, altıncı, yedinci, sekizinci, dokuzuncu",
                    tens: "onuncu, yirminci, otuzuncu, kırkıncı, ellinci, altmışıncı, yetmişinci, sekseninci, doksanıncı"),
        // "Huszon" is what twenty becomes before ones.
        "hu": .init("első, második, harmadik, negyedik, ötödik, hatodik, hetedik, nyolcadik, kilencedik, tizedik, tizenegyedik, tizenkettedik, tizenharmadik",
                    tens: "tizedik, huszadik/huszon, harmincadik, negyvenedik, ötvenedik, hatvanadik, hetvenedik, nyolcvanadik, kilencvenedik", endings: ["edik", "adik", "odik"]),
        "et": .init("esimene, teine, kolmas, neljas, viies, kuues, seitsmes, kaheksas, üheksas, kümnes, üheteistkümnes, kaheteistkümnes, kolmeteistkümnes, neljateistkümnes, viieteistkümnes, kuueteistkümnes, seitsmeteistkümnes, kaheksateistkümnes, üheksateistkümnes",
                    tens: "kümnes, kahekümnes/kahekümne, kolmekümnes/kolmekümne, neljakümnes/neljakümne, viiekümnes/viiekümne, kuuekümnes/kuuekümne, seitsmekümnes/seitsmekümne, kaheksakümnes/kaheksakümne, üheksakümnes/üheksakümne"),
        "lv": .init("pirmā/pirmais, otrā/otrais, trešā/trešais, ceturtā/ceturtais, piektā/piektais, sestā/sestais, septītā/septītais, astotā/astotais, devītā/devītais, desmitā/desmitais, vienpadsmitā, divpadsmitā, trīspadsmitā, četrpadsmitā, piecpadsmitā, sešpadsmitā, septiņpadsmitā, astoņpadsmitā, deviņpadsmitā",
                    tens: "desmitā, divdesmitā, trīsdesmitā, četrdesmitā, piecdesmitā, sešdesmitā, septiņdesmitā, astoņdesmitā, deviņdesmitā"),
        "lt": .init("pirmas/pirma, antras/antra, trečias/trečia, ketvirtas/ketvirta, penktas/penkta, šeštas/šešta, septintas/septinta, aštuntas/aštunta, devintas/devinta, dešimtas/dešimta, vienuoliktas/vienuolikta, dvyliktas/dvylikta, tryliktas/trylikta, keturioliktas/keturiolikta, penkioliktas/penkiolikta, šešioliktas/šešiolikta, septynioliktas/septyniolikta, aštuonioliktas/aštuoniolikta, devynioliktas/devyniolikta",
                    tens: "dešimtas/dešimta, dvidešimtas/dvidešimta, trisdešimtas/trisdešimta, keturiasdešimtas/keturiasdešimta, penkiasdešimtas/penkiasdešimta, šešiasdešimtas/šešiasdešimta, septyniasdešimtas/septyniasdešimta, aštuoniasdešimtas/aštuoniasdešimta, devyniasdešimtas/devyniasdešimta"),
        // "الحادي" is the first in "twenty-first".
        "ar": .init("الأول/الأولى/الحادي/الحادية, الثاني/الثانية, الثالث/الثالثة, الرابع/الرابعة, الخامس/الخامسة, السادس/السادسة, السابع/السابعة, الثامن/الثامنة, التاسع/التاسعة, العاشر/العاشرة, الحادي عشر/الحادية عشرة, الثاني عشر/الثانية عشرة, الثالث عشر/الثالثة عشرة, الرابع عشر/الرابعة عشرة, الخامس عشر/الخامسة عشرة, السادس عشر/السادسة عشرة, السابع عشر/السابعة عشرة, الثامن عشر/الثامنة عشرة, التاسع عشر/التاسعة عشرة",
                    tens: "العاشر, العشرون/العشرين, الثلاثون/الثلاثين, الأربعون/الأربعين, الخمسون/الخمسين, الستون/الستين, السبعون/السبعين, الثمانون/الثمانين, التسعون/التسعين", links: ["و"]),
        "he": .init("ראשון/ראשונה, שני/שניה/שנייה, שלישי/שלישית, רביעי/רביעית, חמישי/חמישית, שישי/שישית, שביעי/שביעית, שמיני/שמינית, תשיעי/תשיעית, עשירי/עשירית, אחד עשר/אחת עשרה, שנים עשר/שניים עשר/שתים עשרה, שלושה עשר/שלוש עשרה, ארבעה עשר/ארבע עשרה, חמישה עשר/חמש עשרה, שישה עשר/שש עשרה, שבעה עשר/שבע עשרה, שמונה עשר/שמונה עשרה, תשעה עשר/תשע עשרה"),
        "id": .init("pertama, kedua, ketiga, keempat, kelima, keenam, ketujuh, kedelapan, kesembilan, kesepuluh, kesebelas, kedua belas, ketiga belas, keempat belas, kelima belas, keenam belas, ketujuh belas, kedelapan belas, kesembilan belas"),
        "vi": .init("thứ nhất, thứ hai/thứ nhì, thứ ba, thứ tư, thứ năm, thứ sáu, thứ bảy, thứ tám, thứ chín, thứ mười"),
    ]
}
