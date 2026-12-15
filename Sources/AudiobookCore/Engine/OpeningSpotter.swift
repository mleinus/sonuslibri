import Foundation

/// What the reader says before the book begins: its title, who wrote it, who reads it and
/// whether it is unabridged
/// ("Save the Goose Girl. By Marian T. Holloway and Owen Garrity. Read for you by Colin Avery.").
/// Names are as the speech recogniser heard them, so their spelling wants a look.
package struct HeardOpening: Codable, Hashable, Sendable {
    package var title: String?
    package var authors: [String]
    package var narrators: [String]
    /// "Unabridged" or "abridged", when the reader says which.
    package var edition: Edition? = nil
    /// The names as they were heard, when a known spelling was put in their place (NameMatcher),
    /// and where that spelling is from ("your library", a catalogue).
    package var heardAuthors: [String]? = nil
    package var heardNarrators: [String]? = nil
    package var spellingFrom: String? = nil
    /// The catalogues were asked for the names' spelling already.
    package var namesChecked: Bool? = nil
    /// The catalogues were asked for the book heard (BookSuggestion), and the book they gave,
    /// with its details, to be used or set aside ("Not This Book").
    package var lookedUp: Bool? = nil
    package var suggested: BookResult? = nil
    package var notThisBook: Bool? = nil
    /// The catalogues were asked for the chapter list of the suggested book's recording whose
    /// length is the book's, once the book was complete, and the list they gave.
    package var chaptersLookedUp: Bool? = nil
    package var chapterList: CatalogueChapterList? = nil
    package var chapterListSetAside: Bool? = nil
    /// The words it was taken from, to show beside it.
    package var said: String

    package init(title: String? = nil, authors: [String] = [], narrators: [String] = [], edition: Edition? = nil, said: String = "") {
        self.title = title
        self.authors = authors
        self.narrators = narrators
        self.edition = edition
        self.said = said
    }

    package var author: String { authors.joined(separator: ", ") }
    package var narrator: String { narrators.joined(separator: ", ") }

    /// The details it has that a book still lacks; nil when the book lacks none of them.
    package func filling(_ metadata: Metadata) -> HeardOpening? {
        func empty(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }
        var fill = HeardOpening(title: empty(metadata.title) ? title : nil, authors: empty(metadata.author) ? authors : [],
                                narrators: empty(metadata.narratedBy) ? narrators : [],
                                edition: metadata.edition == nil ? edition : nil, said: said)
        fill.heardAuthors = fill.authors.isEmpty ? nil : heardAuthors
        fill.heardNarrators = fill.narrators.isEmpty ? nil : heardNarrators
        fill.spellingFrom = spellingFrom
        return fill.title == nil && fill.authors.isEmpty && fill.narrators.isEmpty && fill.edition == nil ? nil : fill
    }

    /// "Title “Save the Goose Girl” · Author Marian T. Holloway · Read by Colin Avery".
    package var summary: String {
        var parts: [String] = []
        if let title { parts.append("Title “\(title)”") }
        if !authors.isEmpty { parts.append("Author \(author)") }
        if !narrators.isEmpty { parts.append("Read by \(narrator)") }
        if let edition { parts.append("Edition \(edition.rawValue)") }
        return parts.joined(separator: " · ")
    }
}

extension HeardOpening {
    /// The names as they were heard, before any known spelling took their place.
    package var authorsAsHeard: [String] { heardAuthors ?? authors }
    package var narratorsAsHeard: [String] { heardNarrators ?? narrators }

    /// Puts known spellings in place of the names heard, keeping what was heard beside them.
    package mutating func spell(authors newAuthors: [String], narrators newNarrators: [String], from source: String) {
        let wasAuthors = authorsAsHeard, wasNarrators = narratorsAsHeard
        guard newAuthors != authors || newNarrators != narrators else { return }
        authors = newAuthors
        narrators = newNarrators
        heardAuthors = newAuthors == wasAuthors ? nil : wasAuthors
        heardNarrators = newNarrators == wasNarrators ? nil : wasNarrators
        spellingFrom = heardAuthors == nil && heardNarrators == nil ? nil : source
    }

    /// Back to the names as they were heard.
    package mutating func spellAsHeard() {
        authors = authorsAsHeard
        narrators = narratorsAsHeard
        heardAuthors = nil
        heardNarrators = nil
        spellingFrom = nil
    }
}

extension Metadata {
    /// Fills the details still empty from what the reader said at the start.
    package mutating func fill(from opening: HeardOpening) {
        guard let fill = opening.filling(self) else { return }
        if let title = fill.title { self.title = title }
        if !fill.authors.isEmpty { author = fill.author }
        if !fill.narrators.isEmpty { narratedBy = fill.narrator }
        if let edition = fill.edition { self.edition = edition }
    }
}

/// Finds the opening announcement in the words heard at the start of a book's first file, the
/// way ChapterSpotter finds headings: by the words each language uses for it ("by", "read by",
/// "kirjoittanut", "lukija"). It is always said before the first chapter heading, so only the
/// words before that (or the first two minutes, when no heading is heard) are looked at.
/// A language is added by giving its words in `languages`.
package enum OpeningSpotter {
    /// How far into a file the announcement is looked for when no heading ends it.
    package static let seconds = 120.0

    struct Words {
        /// Before the reader's name, longest first: "read for you by", "narrated by".
        var narrator: [[String]]
        /// Before the author's name: "written by", "by".
        var author: [[String]]
        /// After the publisher's name, before the title: "presents".
        var presents: [String]
        /// Between two names: "and".
        var and: [String]
        /// In place of the reader's name when the author reads: "the author".
        var authorReads: [[String]]
        /// The words for the whole book and for a shortened one: "unabridged", "abridged".
        var unabridged: [String] = []
        var abridged: [String] = []
        /// Said before the title, not part of it: "the unabridged recording of".
        var titleLeads: [[String]] = []
        /// Said after the title, not part of it, after a comma: "a Sam Kestrel novel".
        var novel: [String] = []
        /// Starts the copyright notice, which names the author again ("copyright 2004 by …").
        var copyright: [String] = []
        /// After the publisher's name, before the author and title said with no word between
        /// them: "WSOY:n äänikirja Aarni Vuorela Myrskylyhty".
        var audiobookOf: [String] = []
        /// Words that end a title said without punctuation: "äänitys" (recorded at), "levy" (disc).
        var titleStops: [String] = []
        /// Titles are written with every main word capitalised (English), not only the first.
        var titleCase = false
        /// Heard without punctuation, an announcement opens with the author's name and the title
        /// with no word for either: "Kari Vuoristo Harmaakortteli kustantaja Crime Time".
        var authorFirst = false
        /// Said before a reader's name, not part of it: "näyttelijä" (actor).
        var roles: [String] = []
        /// Before the name of an author who also reads: "written and read by".
        var writtenAndRead: [[String]] = []
        /// Said of a series, not the title: "Book one of A Song of Salt and Stone",
        /// "Night Vows, Book Two, Ascension".
        var book: [String] = []
        var numbers: [String] = []
        /// Before the publisher's name, which is no reader: "published by".
        var published: [String] = []
        /// Opens a cassette's spoken label, before the title: "Side one, RC 37215, The Edge of Morning".
        var side: [String] = []
        /// After the reader's name, before the title: "this is Marisa Doyle, reading Silver Duke".
        var reading: [String] = []
    }

    /// The words of each language, by its two-letter code: the list of ways announcements say
    /// "written by", "read by", the publisher and where a title ends. To add a language, or a
    /// wording met on a real audiobook, add it here (and a check with the words as heard, in the
    /// self-test): nothing else needs to change. Use phrases that are only said in
    /// an announcement ("written by", "read by"); a bare word that is common in running text (a
    /// plain "by", "de", "von") is safe only where names alone are capitalised, as in English.
    /// English and Finnish are tried on real audiobooks; the others follow how audiobooks in
    /// those languages are usually announced and still want trying on real recordings.
    static let languages: [String: Words] = [
        "en": Words(narrator: [["read", "for", "you", "by"], ["read", "to", "you", "by"], ["narrated", "by"], ["performed", "by"],
                               ["read", "by"]],
                    author: [["written", "by"], ["by"]],
                    presents: ["presents", "present"], and: ["and"],
                    authorReads: [["the", "author"], ["the", "authors"]],
                    unabridged: ["unabridged"], abridged: ["abridged"],
                    titleLeads: [["the", "unabridged", "recording", "of"], ["an", "unabridged", "recording", "of"],
                                 ["the", "abridged", "recording", "of"], ["an", "abridged", "recording", "of"], ["a", "recording", "of"]],
                    novel: ["novel"], copyright: ["copyright", "copyrighted", "reserved"], titleCase: true,
                    writtenAndRead: [["written", "and", "read", "by"], ["written", "and", "narrated", "by"]],
                    book: ["book", "volume", "part"],
                    numbers: ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"],
                    published: ["published", "publisher", "publishers", "publishing"], side: ["side"], reading: ["reading"]),
        // "lukia": "lukija" as Whisper's smaller models hear it.
        "fi": Words(narrator: [["lukijana", "toimii"], ["lukijana"], ["lukija"], ["lukia"], ["lukijat"], ["lukenut"], ["lukee"],
                               ["kertojana"], ["kertoja"], ["kertojat"]],
                    author: [["kirjoittanut"], ["kirjoittaneet"], ["kirjoittaja"], ["kirjailija"]],
                    presents: ["esittää"], and: ["ja"],
                    authorReads: [["kirjailija", "itse"], ["kirjoittaja", "itse"]],
                    unabridged: ["lyhentämätön", "lyhentämättömänä"], abridged: ["lyhennetty", "lyhennelmä"],
                    novel: ["romaani"], audiobookOf: ["äänikirja", "äänikirjan"],
                    titleStops: ["äänitys", "äänitetty", "levy", "suomentanut", "suomentaneet", "suomentaja", "suomennos", "kirjoittanut",
                                 "lukija", "lukia", "lukijat", "lukijana", "kertoja", "kertojana", "kustantaja", "alkuperäinen", "julkaissut",
                                 "jatkoa", "alkuteos"],
                    authorFirst: true, roles: ["näyttelijä", "näyttelijät"],
                    writtenAndRead: [["kirjoittanut", "ja", "lukenut"]],
                    book: ["kirja", "osa"], numbers: ["yksi", "kaksi", "kolme", "neljä", "viisi", "kuusi", "seitsemän", "kahdeksan", "yhdeksän", "kymmenen"],
                    published: ["julkaissut", "kustantanut", "kustantaja"]),
        "sv": Words(narrator: [["uppläst", "av"], ["inläst", "av"], ["läst", "av"], ["uppläsare"], ["inläsare"]],
                    author: [["skriven", "av"], ["författare"]],
                    presents: ["presenterar"], and: ["och"],
                    authorReads: [["författaren"]],
                    unabridged: ["oavkortad", "oförkortad"], abridged: ["förkortad"]),
        "no": Words(narrator: [["lest", "av"], ["innlest", "av"], ["oppleser"]],
                    author: [["skrevet", "av"], ["forfatter"]],
                    presents: ["presenterer"], and: ["og"],
                    authorReads: [["forfatteren"]],
                    unabridged: ["uforkortet"], abridged: ["forkortet"]),
        "da": Words(narrator: [["læst", "af"], ["indlæst", "af"], ["oplæst", "af"], ["oplæser"]],
                    author: [["skrevet", "af"], ["forfatter"]],
                    presents: ["præsenterer"], and: ["og"],
                    authorReads: [["forfatteren"]],
                    unabridged: ["uforkortet"], abridged: ["forkortet"]),
        "de": Words(narrator: [["gelesen", "von"], ["gesprochen", "von"], ["vorgelesen", "von"], ["sprecher"], ["sprecherin"]],
                    author: [["geschrieben", "von"], ["ein", "roman", "von"]],
                    presents: ["präsentiert"], and: ["und"],
                    authorReads: [["vom", "autor"], ["von", "der", "autorin"]],
                    unabridged: ["ungekürzt", "ungekürzte"], abridged: ["gekürzt", "gekürzte"]),
        "nl": Words(narrator: [["voorgelezen", "door"], ["gelezen", "door"]],
                    author: [["geschreven", "door"]],
                    presents: ["presenteert"], and: ["en"],
                    authorReads: [["de", "auteur"]],
                    unabridged: ["onverkort", "onverkorte"], abridged: ["verkort", "verkorte"]),
        "fr": Words(narrator: [["lu", "par"], ["raconté", "par"], ["interprété", "par"]],
                    author: [["écrit", "par"], ["un", "roman", "de"]],
                    presents: ["présente"], and: ["et"],
                    authorReads: [["l'auteur"], ["l’auteur"]],
                    unabridged: ["intégral", "intégrale"], abridged: ["abrégé", "abrégée"]),
        "es": Words(narrator: [["narrado", "por"], ["leído", "por"]],
                    author: [["escrito", "por"], ["una", "novela", "de"]],
                    presents: ["presenta"], and: ["y"],
                    authorReads: [["el", "autor"], ["la", "autora"]],
                    unabridged: ["íntegra", "íntegro"], abridged: ["abreviada", "abreviado"]),
        "it": Words(narrator: [["letto", "da"], ["narrato", "da"]],
                    author: [["scritto", "da"], ["un", "romanzo", "di"]],
                    presents: ["presenta"], and: ["e"],
                    authorReads: [["dall'autore"], ["dall’autore"]],
                    unabridged: ["integrale"], abridged: ["ridotta", "ridotto"])
    ]

    /// The languages an announcement can be found in.
    package static var knownLanguages: [String] { languages.keys.sorted() }

    static func words(for language: String) -> Words? {
        languages[String(language.prefix(2)).lowercased()]
    }

    /// Words inside a name that aren't capitalised.
    /// Words written in lowercase inside an English title, and never a name.
    private static let smallWords: Set<String> = ["a", "an", "the", "of", "and", "or", "in", "on", "at", "to", "for", "by", "with", "from"]
    private static let particles: Set<String> = ["de", "del", "della", "van", "von", "der", "den", "af", "la", "le", "du", "di", "da", "bin", "al"]

    private struct Sentence {
        var words: [String]
        /// It ended in a colon ("Aarni Vuorela: Myrskylyhty").
        var colon = false
        var lower: [String] { words.map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",")) } }
    }

    /// The announcement in these words (times from the file's start), looking only before
    /// `limit` (the first chapter heading). Nil when no author or reader is named.
    package static func opening(in heard: [HeardWord], before limit: Double?, language: String) -> HeardOpening? {
        guard let markers = words(for: language) else { return nil }
        let end = min(limit ?? seconds, seconds)
        let spoken = heard.filter { $0.start < end }
        guard !spoken.isEmpty else { return nil }

        // Sentences, keeping commas (they part names) and initials ("S.") inside them.
        var sentences: [Sentence] = [Sentence(words: [])]
        let trim = CharacterSet(charactersIn: ".!?:;\"“”‘’'()[]…–—")
        for token in joiningCompounds(spoken.flatMap({ $0.text.split(separator: " ").map(String.init) }), markers) {
            let ends = token.last.map { ".!?:".contains($0) } ?? false
            let comma = token.hasSuffix(",")
            let core = token.trimmingCharacters(in: trim.union(CharacterSet(charactersIn: ",")))
            guard !core.isEmpty else { continue }
            // "S." and "R.R." are initials inside a name, not the end of a sentence.
            let initial = token.hasSuffix(".") && core.split(separator: ".").allSatisfy { $0.count == 1 && $0.first!.isLetter }
            sentences[sentences.count - 1].words.append(initial ? core + "." : (comma ? core + "," : core))
            if ends, !initial {
                sentences[sentences.count - 1].colon = token.hasSuffix(":")
                sentences.append(Sentence(words: []))
            }
        }
        sentences = Array(sentences.filter { !$0.words.isEmpty }.prefix(14))
        // Some languages are heard with no punctuation at all (Finnish): names can't be told
        // apart by commas there, so each is taken as first and last name.
        // (A date said as "12. 1." isn't punctuation.)
        let punctuated = spoken.contains { word in
            word.text.split(separator: " ").contains { ($0.last.map { ".,!?:".contains($0) } ?? false) && $0.contains(where: \.isLetter) }
        }
        // Marker words are never part of a name ("Nightwalker kirjoittanut Sami").
        let notNames = Set(markers.titleStops + markers.audiobookOf + markers.narrator.flatMap { $0 } + markers.author.flatMap { $0 })
        func named(_ words: [String]) -> (names: [String], used: Int) {
            Self.names(words, and: markers.and, punctuated: punctuated, notNames: notNames, roles: Set(markers.roles))
        }
        func names(_ words: [String]) -> [String] { named(words).names }
        /// A title said without punctuation runs until a word that ends it ("kustantaja", a
        /// "… kielinen alkuteos", the publisher's "Tammen äänikirja").
        func titleUntilStop(_ words: ArraySlice<String>) -> [String] {
            let words = Array(words)
            var title: [String] = []
            // A comma after a word ("Lukija, Pertti") doesn't hide it.
            func plain(_ word: String) -> String { word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",")) }
            for (k, word) in words.enumerated() {
                let low = plain(word)
                let next = k + 1 < words.count ? plain(words[k + 1]) : ""
                // "Tammen äänikirja": the publisher's name before the word for audiobook isn't the
                // title's; "Nainen lautalla äänikirjan on julkaissut …" ends the title at it.
                if markers.titleStops.contains(low) || markers.audiobookOf.contains(low) || next == markers.audiobookOf.first
                    || low.hasSuffix("kielinen") || low.hasSuffix("kielestä") || word.allSatisfy(\.isNumber) { break }
                title.append(word)
            }
            return title
        }

        func find(_ phrases: [[String]], in lower: [String]) -> (at: Int, length: Int)? {
            var best: (at: Int, length: Int)?
            for phrase in phrases where phrase.count <= lower.count {
                for at in 0...(lower.count - phrase.count) where Array(lower[at..<(at + phrase.count)]) == phrase {
                    if best == nil || at < best!.at || (at == best!.at && phrase.count > best!.length) { best = (at, phrase.count) }
                    break
                }
            }
            return best
        }

        var title: String?
        var authors: [String] = [], narrators: [String] = []
        var authorReads = false
        var candidates: [Sentence] = []

        /// A stretch that may name the author ("by X", "Title by X") or be the title.
        func take(_ sentence: Sentence) {
            let lower = sentence.lower
            if authors.isEmpty, let mark = find(markers.author, in: lower) {
                let found = names(Array(sentence.words[(mark.at + mark.length)...]))
                if !found.isEmpty {
                    authors = found
                    // "Title by Author": said in one breath with the author, it is the title, whatever
                    // was said before it ("This is Audible.").
                    if mark.at > 0 { candidates.insert(Sentence(words: Array(sentence.words[..<mark.at])), at: 0) }
                    return
                }
            }
            // "WSOY:n äänikirja Aarni Vuorela Myrskylyhty": the author's name, then the title.
            if authors.isEmpty, let at = lower.firstIndex(where: markers.audiobookOf.contains) {
                let rest = sentence.words[(at + 1)...].drop { $0.allSatisfy(\.isNumber) }
                let found = named(Array(rest))
                if !found.names.isEmpty {
                    authors = found.names
                    let title = titleUntilStop(rest.dropFirst(found.used))
                    candidates = title.isEmpty ? [] : [Sentence(words: title)]
                    return
                }
            }
            // "Kari Vuoristo Harmaakortteli kustantaja …": the author's name opens it, the title follows.
            if authors.isEmpty, markers.authorFirst, !punctuated {
                let found = named(sentence.words)
                let title = titleUntilStop(sentence.words.dropFirst(found.used))
                if !found.names.isEmpty, !title.isEmpty {
                    authors = found.names
                    candidates = [Sentence(words: title)]
                    return
                }
            }
            guard authors.isEmpty, narrators.isEmpty, !authorReads else { return }
            if let at = lower.firstIndex(where: markers.presents.contains) {
                // "Publisher presents": what was said before it isn't the title.
                candidates = []
                let rest = Array(sentence.words[(at + 1)...])
                if !rest.isEmpty { candidates.append(Sentence(words: rest)) }
            } else {
                candidates.append(sentence)
            }
        }

        var authorSentence: Int?
        for (index, sentence) in sentences.enumerated() {
            // Right after the author, "… by Name" in a short phrase is the reader, the words for
            // it misheard ("Red View by Adam Rusk").
            if index == authorSentence.map({ $0 + 1 }), narrators.isEmpty, !authorReads,
               let mark = find(markers.author, in: sentence.lower), (1...2).contains(mark.at),
               !sentence.lower.contains(where: { markers.copyright.contains($0) || markers.published.contains($0) || $0.contains(where: \.isNumber) }) {
                narrators = names(Array(sentence.words[(mark.at + mark.length)...]))
            }
            let hadAuthors = !authors.isEmpty
            defer { if !hadAuthors, !authors.isEmpty { authorSentence = index } }
            // The copyright notice names whoever holds the rights (often the author's company):
            // it isn't the announcement. (Its spelling of the author is used below.)
            let lower = sentence.lower
            if let at = lower.firstIndex(where: markers.copyright.contains), at < (find(markers.author, in: lower)?.at ?? .max) { continue }
            // "Milo Fenwick's Curious Salvage Bureau, written and read by Gerald Pomfrey".
            if authors.isEmpty, narrators.isEmpty, let mark = find(markers.writtenAndRead, in: lower) {
                let named = names(Array(sentence.words[(mark.at + mark.length)...]))
                if !named.isEmpty {
                    authors = named
                    narrators = named
                    if mark.at > 0 { candidates.insert(Sentence(words: Array(sentence.words[..<mark.at])), at: 0) }
                    break
                }
            }
            if narrators.isEmpty, !authorReads, var mark = find(markers.narrator, in: sentence.lower) {
                // "read by rick vane, read by rick rowley": said again, the second one corrects it.
                while let again = find(markers.narrator, in: Array(lower[(mark.at + mark.length)...])) {
                    mark = (mark.at + mark.length + again.at, again.length)
                }
                let after = Array(sentence.words[(mark.at + mark.length)...])
                let named = names(after)
                if !named.isEmpty {
                    narrators = named
                } else if find(markers.authorReads, in: Array(sentence.lower[(mark.at + mark.length)...]))?.at == 0 {
                    authorReads = true
                } else {
                    take(sentence)
                    continue
                }
                if mark.at > 0 { take(Sentence(words: Array(sentence.words[..<mark.at]))) }
            } else {
                take(sentence)
            }
            if !authors.isEmpty, !narrators.isEmpty || authorReads { break }
        }
        // "Aarni Vuorela: Myrskylyhty. Lukija …": the author before a colon, with no word for it.
        if authors.isEmpty, candidates.count >= 2, candidates[0].colon {
            let named = names(candidates[0].words)
            if !named.isEmpty, named.joined(separator: " ").split(separator: " ").count == candidates[0].words.count {
                authors = named
                candidates.removeFirst()
            }
        }
        // The copyright notice names the author again, often heard better ("Ross K. May …
        // copyrighted 2006 by Ross K. Mayne"): a name there with the same first name wins.
        for sentence in sentences where sentence.lower.contains(where: markers.copyright.contains) {
            guard let mark = find(markers.author, in: sentence.lower) else { continue }
            for written in names(Array(sentence.words[(mark.at + mark.length)...])) {
                let parts = written.split(separator: " ")
                if let i = authors.firstIndex(where: { $0 != written && $0.split(separator: " ").count == parts.count
                                                        && $0.split(separator: " ").first == parts.first }) {
                    authors[i] = written
                }
            }
        }
        // "Hugh Calloway. William Morrow … Copyright 1994 by Hugh Calloway.": a name said on its own
        // that the notice names too is the author; what else was said isn't known to be the title.
        if authors.isEmpty {
            for sentence in sentences where sentence.lower.contains(where: markers.copyright.contains) {
                guard let mark = find(markers.author, in: sentence.lower) else { continue }
                if let written = names(Array(sentence.words[(mark.at + mark.length)...])).first(where: { written in
                    sentences.contains { $0.words.joined(separator: " ") == written } }) {
                    authors = [written]
                    candidates = []
                    break
                }
            }
        }
        if authorReads { narrators = authors }
        // "Unabridged" is looked for first: a recording is never said to be both.
        let all = sentences.flatMap(\.lower)
        let edition: Edition? = all.contains(where: markers.unabridged.contains) ? .unabridged
            : all.contains(where: markers.abridged.contains) ? .abridged : nil
        guard !authors.isEmpty || !narrators.isEmpty || edition != nil else { return nil }
        // Without an author or a reader named, what was said isn't known to be an announcement.
        if authors.isEmpty, narrators.isEmpty { candidates = [] }
        // The first stretch that is a title, passing over "A Novel" and "Book One of …".
        if let first = candidates.lazy.map({ titleWords($0.words, markers) }).first(where: { !$0.isEmpty }), (1...12).contains(first.count) {
            title = tidyTitle(first.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ", ")), markers)
        }
        let said = spoken.prefix(60).map(\.text).joined(separator: " ")
        return HeardOpening(title: title, authors: authors, narrators: narrators, edition: edition, said: said)
    }

    /// A marker word heard as two ("ääni kirja": a Finnish compound split by the recogniser)
    /// made one again, keeping what follows the second half (its comma).
    private static func joiningCompounds(_ tokens: [String], _ markers: Words) -> [String] {
        let compounds = Set(markers.audiobookOf + (markers.narrator + markers.author).filter { $0.count == 1 }.map { $0[0] })
        let letters = CharacterSet.letters.inverted
        var joined: [String] = []
        var i = 0
        while i < tokens.count {
            // Both halves are words, and the first isn't the marker already ("äänikirja 2 0 16").
            let second = i + 1 < tokens.count ? tokens[i + 1].trimmingCharacters(in: letters) : ""
            if !second.isEmpty, tokens[i].rangeOfCharacter(from: letters) == nil, !compounds.contains(tokens[i].lowercased()),
               compounds.contains((tokens[i] + second).lowercased()) {
                joined.append(tokens[i] + tokens[i + 1])
                i += 2
            } else {
                joined.append(tokens[i])
                i += 1
            }
        }
        return joined
    }

    /// The title said, without what is said around it: up to "presents" (the publisher), a
    /// lead-in ("the unabridged recording of") and a trailing ", a … novel".
    private static func titleWords(_ words: [String], _ markers: Words) -> [String] {
        var words = words
        if let at = words.lastIndex(where: { markers.presents.contains($0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ","))) }) {
            words = Array(words[(at + 1)...])
        }
        // "this is Marisa Doyle, reading Silver Duke": the reader, then the title.
        if let at = words.lastIndex(where: markers.reading.contains), at > 0, words[at - 1].hasSuffix(",") {
            words = Array(words[(at + 1)...])
        }
        // "Side one, RC 37215, The Edge of Morning": the cassette's side and catalogue number.
        if let first = words.first?.lowercased(), markers.side.contains(first),
           let number = words.firstIndex(where: { $0.contains(where: \.isNumber) && $0.hasSuffix(",") }) {
            words = Array(words[(number + 1)...])
        }
        let lower = words.map { $0.lowercased() }
        if let lead = markers.titleLeads.first(where: { lower.starts(with: $0) }) { words = Array(words.dropFirst(lead.count)) }
        if let comma = words.firstIndex(where: { $0.hasSuffix(",") }) {
            let after = words[(comma + 1)...].map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",")) }
            if after.count <= 5, after.contains(where: markers.novel.contains) { words = Array(words[...comma]) }
        }
        let plain = words.map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",")) }
        // "A Novel", "A Sam Kestrel Novel": what the book is, not its title.
        if let last = plain.last, markers.novel.contains(last), plain.count <= 5, ["a", "an"].contains(plain[0]) { return [] }
        // "Book One of …" names the series; "Night Vows, Book Two, Ascension" ends in the title.
        func isNumber(_ word: String) -> Bool { word.allSatisfy(\.isNumber) || markers.numbers.contains(word) }
        if let at = plain.indices.first(where: { markers.book.contains(plain[$0]) && $0 + 1 < plain.count && isNumber(plain[$0 + 1]) }) {
            if at == 0 { return [] }
            if words[at + 1].hasSuffix(","), at + 2 < words.count { return Array(words[(at + 2)...]) }
            // "A Dance of Herons, book 4 of A Song of Salt and Stone": the title before it.
            if words[at - 1].hasSuffix(",") { return Array(words[..<at]) }
        }
        return words
    }

    /// A title heard in lowercase or in capitals, written as titles are: "a river of glass" is
    /// "A River of Glass" in English, "myrskylyhty" is "Myrskylyhty".
    private static func tidyTitle(_ title: String, _ markers: Words) -> String {
        let words = title.split(separator: " ").map(String.init)
        let lettered = words.filter { $0.contains(where: \.isLetter) }
        let lower = lettered.allSatisfy { $0 == $0.lowercased() }
        let capitals = lettered.filter { $0.count > 1 && $0 == $0.uppercased() }.count * 2 > lettered.count
        // English titles heard partly in lowercase ("The fall of Caldera"): each main word
        // capitalised, the rest of every word as heard.
        if markers.titleCase, !capitals, words.dropFirst().contains(where: { $0 == $0.lowercased() && !smallWords.contains($0) && $0.contains(where: \.isLetter) }) {
            return words.enumerated().map { i, word in
                i > 0 && smallWords.contains(word.lowercased()) ? word.lowercased() : word.prefix(1).uppercased() + word.dropFirst()
            }.joined(separator: " ")
        }
        guard lower || capitals else { return title.prefix(1).uppercased() + title.dropFirst() }
        return words.enumerated().map { i, word in
            let w = word.lowercased()
            return markers.titleCase ? (i > 0 && smallWords.contains(w) ? w : w.prefix(1).uppercased() + w.dropFirst())
                : (i == 0 ? w.prefix(1).uppercased() + w.dropFirst() : w)
        }.joined(separator: " ")
    }

    /// The names at the start of these words, and how many words they take: capitalised words,
    /// parted by commas and "and", each name two to five words. Stops at the first word that
    /// isn't part of a name. Without punctuation each name is a first and a last name (with a
    /// middle initial: "Jukka TK Rantala"), either of them may be heard in lowercase
    /// ("toivo Rinne", "Kalle granqvist"), and a role before it ("näyttelijä") is passed over.
    private static func names(_ words: [String], and: [String], punctuated: Bool = true,
                              notNames: Set<String> = [], roles: Set<String> = []) -> (names: [String], used: Int) {
        var names: [String] = []
        var current: [String] = []
        var used = 0
        func capitalised(_ word: String) -> String { word.prefix(1).uppercased() + word.dropFirst() }
        // "by hugh calloway, read by …", "by Frederick vane, narrated by …", "read by rick rowley.":
        // two or three words cut off by a comma or the sentence's end are a name heard in lowercase.
        var words = words
        if punctuated, let comma = words.firstIndex(where: { $0.hasSuffix(",") }) ?? ((2...3).contains(words.count) ? words.count - 1 : nil),
           (1...2).contains(comma),
           words[...comma].allSatisfy({ w in let core = w.trimmingCharacters(in: CharacterSet(charactersIn: ","))
               return core.count >= 2 && core.allSatisfy(\.isLetter) && !smallWords.contains(core.lowercased()) }) {
            for k in 0...comma { words[k] = capitalised(words[k]) }
        }
        func isCapital(_ word: String) -> Bool { word.first.map { $0.isUppercase } ?? false }
        func flush(at i: Int) {
            if (2...5).contains(current.count) { names.append(current.joined(separator: " ")); used = i + 1 }
            current = []
        }
        var i = 0
        while i < words.count, names.count < 4 {
            let word = words[i]
            let comma = word.hasSuffix(",")
            let core = comma ? String(word.dropLast()) : word
            let low = core.lowercased()
            if and.contains(low) {
                guard !current.isEmpty || !names.isEmpty else { break }
                if !current.isEmpty { flush(at: i - 1) }
                i += 1
                continue
            }
            if !punctuated, current.isEmpty, names.isEmpty, roles.contains(low) { i += 1; continue }
            if notNames.contains(low) { break }
            let letters = core.allSatisfy(\.isLetter)
            let next = i + 1 < words.count ? words[i + 1] : ""
            // "r j Hale": letters said alone are initials, when a name follows them.
            if core.count == 1, core.first!.isLetter, !["a", "i"].contains(low), isCapital(next) || next.count == 1 {
                current.append(core.uppercased() + ".")
            } else if isCapital(core) {
                current.append(core)
            } else if punctuated, i == 0, names.isEmpty, letters, core.count >= 2, !smallWords.contains(low), isCapital(next),
                      next.hasSuffix(",") || i + 2 == words.count {
                // "by hugh Calloway, narrated by …": a first name heard in lowercase before the surname.
                current.append(capitalised(core))
            } else if !punctuated, current.isEmpty, letters, core.count >= 2, isCapital(next), !notNames.contains(low) {
                current.append(capitalised(core))
            } else if !punctuated, current.count == 1, letters, core.count >= 4 {
                current.append(capitalised(core))
            } else if !current.isEmpty, particles.contains(low) {
                current.append(core)
            } else {
                break
            }
            let initials = current.count == 2 && current[1].count <= 3 && current[1] == current[1].uppercased()
            if comma || (!punctuated && current.count >= 2 && !initials) {
                flush(at: i)
                // Without punctuation another name follows only after "and".
                if !punctuated, !and.contains(next.lowercased()) { break }
            }
            i += 1
        }
        if !current.isEmpty { flush(at: i - 1) }
        return (Array(names.prefix(4)), used)
    }
}
