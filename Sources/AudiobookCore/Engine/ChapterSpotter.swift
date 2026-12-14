import Foundation

/// A word the speech recogniser heard, and when (seconds in the book).
package struct HeardWord: Hashable, Sendable {
    package var text: String
    package var start: Double
    package var end: Double

    package init(_ text: String, start: Double, end: Double) {
        self.text = text
        self.start = start
        self.end = end
    }
}

/// What was heard from one stretch of audio (a file, or the start of one): its words, and
/// where in the book the stretch starts. A heading right at its start needs no pause before it.
package struct HeardStretch: Hashable, Sendable {
    package var start: Double
    package var words: [HeardWord]

    package init(start: Double, words: [HeardWord]) {
        self.start = start
        self.words = words
    }
}

/// A chapter heading heard in the book.
package struct HeardChapter: Codable, Hashable, Sendable, Identifiable {
    package enum Kind: String, Codable, Hashable, Sendable {
        case chapter, part, named
        /// A number said on its own ("Yksi.", "Two."): a chapter only when the numbers run in
        /// order, which `ChapterSpotter` checks before reporting it (as a chapter).
        case number
    }

    package var id = UUID()
    package var kind: Kind
    /// The chapter's name: the heading word and its number in digits ("Chapter 21", "Luku 2").
    package var title: String
    /// Where the chapter starts: in the pause before the heading.
    package var start: Double
    /// The heading and the words after it, as heard.
    package var heard: String
    /// The heading's number, when it has one ("Luku 3", "Kolmas luku" → 3).
    package var number: Int?
    /// The chapter's own title, when the reader says one after the heading ("Chapter one.
    /// Reenlisting."): the words between the heading and the long pause before the text begins.
    package var spokenTitle: String? = nil
    /// The short first sentence after the heading, when there is one. Not known to be a title
    /// by itself (no long pause after it); in a book whose chapters have titles, it is this
    /// chapter's, said with less of a pause.
    package var firstSentence: String? = nil
    /// A heading only when it is the next in order (part 4 after part 3): what was heard is
    /// also an everyday word ("neljäsosa", a quarter, for "Neljäs osa"), so it is checked
    /// against the rest of the book before it is reported (`ChapterSpotter.tidied`).
    package var inOrderOnly: Bool? = nil

    /// "Chapter 1: Reenlisting" with the title the reader said, in a book whose chapters have
    /// titles (`ChapterSpotter.hasSpokenTitles`) and when asked for.
    package func name(withSpokenTitle: Bool) -> String {
        guard withSpokenTitle, let said = spokenTitle ?? firstSentence, !said.isEmpty else { return title }
        return "\(title): \(said)"
    }

    package init(kind: Kind = .chapter, title: String, start: Double, heard: String, number: Int? = nil) {
        self.kind = kind
        self.title = title
        self.start = start
        self.heard = heard
        self.number = number
    }
}

/// The headings heard in one whole file (while its disc was ripped), in seconds from the file's
/// start, before they are checked against the rest of the book; and the language heard.
package struct HeardInFile: Codable, Hashable, Sendable {
    package var language: String
    package var headings: [HeardChapter]
    /// The title, author and reader said before the first heading, when they were (OpeningSpotter).
    package var opening: HeardOpening? = nil
    /// The file was analysed by a version that also looks for the chapters' own titles; one
    /// analysed before is analysed again when chapters are next looked for.
    package var titles: Bool? = nil
    /// Which version of the finder analysed the file (nil for the first). A file analysed by an
    /// earlier one is analysed again when chapters are next looked for: what is kept is what
    /// that version took for headings, not the words.
    package var version: Int? = nil
    /// Only the start of the file was heard, for the book's opening (a book being prepared):
    /// its headings aren't known yet, and it is analysed in full when its turn comes.
    package var openingOnly: Bool? = nil

    /// The finder's version now. 2 reads chapter numbers from a hundred on, takes a number set
    /// apart by a lesser pause and a long one, and starts a file's first heading where the file starts.
    package static let currentVersion = 2

    /// Whether the file was analysed by the finder as it is now.
    package var isCurrent: Bool { openingOnly != true && titles == true && (version ?? 1) >= Self.currentVersion }

    package init(language: String, headings: [HeardChapter], opening: HeardOpening? = nil) {
        self.language = language
        self.headings = headings
        self.opening = opening
    }
}

/// What the person changed in a book's headings before using them: the ones left out, and
/// the names typed over the ones heard.
package struct HeadingEdits: Equatable, Sendable {
    package var skipped: Set<UUID> = []
    package var names: [UUID: String] = [:]

    package init() {}

    package var isEmpty: Bool { skipped.isEmpty && names.isEmpty }

    /// The headings to use: those not left out, each with the name typed for it (kept as
    /// typed, whatever title the reader said after it).
    package func applied(to headings: [HeardChapter]) -> [HeardChapter] {
        headings.filter { !skipped.contains($0.id) }.map { heading in
            guard let name = names[heading.id]?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { return heading }
            var named = heading
            named.title = name
            named.spokenTitle = nil
            named.firstSentence = nil
            return named
        }
    }
}

/// Finds where chapters begin in a book's transcript: a heading such as "Chapter 3", "Luku 3",
/// "Kapitel drei", "3. fejezet", "第3章", "Part Two" or "Prologue", said after a pause and followed
/// by one. A heading word in the middle of a sentence ("as we saw in chapter 3") isn't taken.
///
/// Heading words of many languages are known at once, so the book's language only adds its own
/// spelled-out numbers (from the system's number spelling) to English ones.
package enum ChapterSpotter {
    /// A pause at least this long (seconds) before a heading marks it as one.
    static let pauseBefore = 0.6
    /// After a sentence ends, a shorter pause is enough.
    static let pauseAfterSentence = 0.25
    /// The heading's last word must be followed by at least this pause, or end a sentence.
    static let pauseAfter = 0.25

    package static func find(in stretches: [HeardStretch], language: String?) -> [HeardChapter] {
        var spotter = LiveChapterSpotter(language: language)
        for stretch in stretches {
            spotter.begin(at: stretch.start)
            spotter.add(stretch.words)
        }
        spotter.end()
        return spotter.found
    }

    /// The chapters to cut the book into: a first chapter from the start of the book ("Opening"
    /// when the first heading comes more than a minute in), then one per heading.
    package static func marks(_ chapters: [HeardChapter], bookLength: Double, spokenTitles: Bool = false) -> [SourceChapter] {
        var list = chapters.filter { $0.start < bookLength - 1 }.sorted { $0.start < $1.start }
        guard let first = list.first else { return [] }
        if first.start > 60 {
            list.insert(HeardChapter(kind: .named, title: "Opening", start: 0, heard: ""), at: 0)
        } else {
            list[0].start = 0
        }
        return list.enumerated().map { i, c in
            SourceChapter(title: c.name(withSpokenTitle: spokenTitles), start: c.start, duration: (i + 1 < list.count ? list[i + 1].start : bookLength) - c.start)
        }
    }

    /// Headings found in pieces heard apart (files heard while ripping, and the rest), checked
    /// together in book order: numbers said alone run on from disc to disc.
    package static func tidied(_ headings: [HeardChapter], language: String?) -> [HeardChapter] {
        tidy(headings.sorted { $0.start < $1.start }, names: NumberWords.names(language))
    }

    /// What looks wrong in a book's headings, in words, for a look before they are used: a
    /// count that starts at two (the first chapter wasn't heard), and numbers a count passes
    /// over ("82, 84": chapter 83 is still inside 82). A count that begins again at one or two
    /// is a new part, not a gap.
    package static func gaps(in headings: [HeardChapter]) -> [String] {
        var notes: [String] = []
        var last: Int?
        var missing: [ClosedRange<Int>] = []
        for heading in headings.sorted(by: { $0.start < $1.start }) where heading.kind != .named {
            guard heading.kind == .chapter, let n = heading.number else { continue }
            if let before = last {
                if n > before + 1 { missing.append((before + 1)...(n - 1)) }
            } else if n == 2 {
                notes.append("The first heading heard is number 2: chapter 1 may be missing")
            }
            last = n
        }
        if !missing.isEmpty {
            let shown = missing.prefix(4).map { $0.count == 1 ? "\($0.lowerBound)" : "\($0.lowerBound) to \($0.upperBound)" }
            let count = missing.reduce(0) { $0 + $1.count }
            notes.append("\(count == 1 ? "Number" : "Numbers") \(shown.joined(separator: ", "))\(missing.count > 4 ? " and more" : "") "
                         + "\(count == 1 ? "wasn't" : "weren't") heard: \(count == 1 ? "that chapter is" : "those chapters are") inside the one before")
        }
        return notes
    }

    /// What was heard earlier in a book's files in `language` (`AudioFile.heard`), each heading
    /// placed where it sits in the book, and the places (in book order) of the files not heard in
    /// that language yet. A file cut into pieces (chapters inside it) gives each piece the
    /// headings in its stretch, a heading in the second before a piece starts (the pause before
    /// it) being that piece's.
    package static func heardBefore(_ chapters: [Chapter], language: String?) -> (known: [HeardChapter], unheard: [Int]) {
        var known: [HeardChapter] = []
        var unheard: [Int] = []
        var at = 0.0
        for (index, file) in chapters.flatMap(\.files).enumerated() {
            if let language, let heard = file.heard, heard.language == language, heard.openingOnly != true {
                known += place(heard.headings, in: file, at: at)
            } else {
                unheard.append(index)
            }
            at += file.duration
        }
        return (known, unheard)
    }

    /// Headings heard in a whole stored file, placed in the book for one piece of it (`file`)
    /// that starts `at` seconds into the book: those in the piece's stretch, a heading in the
    /// second before the piece starts (the pause before it) being that piece's.
    package static func place(_ headings: [HeardChapter], in file: AudioFile, at: Double) -> [HeardChapter] {
        let from = file.startInFile - 1, to = file.startInFile + file.duration - 1
        return headings.filter { $0.start >= from && $0.start < to }.map { heading in
            var placed = heading
            placed.start = max(at, at + heading.start - file.startInFile)
            return placed
        }
    }

    /// The headings of a whole book whose every file has been heard (while ripping, or queued
    /// from Find Chapters), in the language most of them were heard in; nil while a file isn't
    /// heard in it.
    package static func heardInBook(_ chapters: [Chapter]) -> (language: String, headings: [HeardChapter])? {
        let languages = chapters.flatMap(\.files).compactMap(\.heard?.language)
        let counts = Dictionary(languages.map { ($0, 1) }, uniquingKeysWith: +)
        guard let language = counts.max(by: { ($0.value, $1.key) < ($1.value, $0.key) })?.key else { return nil }
        let before = heardBefore(chapters, language: language)
        guard before.unheard.isEmpty else { return nil }
        return (language, tidied(before.known, language: language))
    }

    /// What the reader said before the book begins (title, author, reader), heard at the start of
    /// the book's first file; nil when that file isn't heard or nothing of the kind was said.
    package static func opening(inBook chapters: [Chapter]) -> HeardOpening? {
        guard let first = chapters.first?.files.first, first.startInFile < 1 else { return nil }
        return first.heard?.opening
    }

    // MARK: - Headings

    /// The heading starting at (or, with an ordinal before it, ending at) `words[i]`, when it is one.
    /// `partBefore` is where the heading before this one starts, when it is a part heading: a
    /// number said soon after it is the chapter's ("Viides osa. Velka. 25."), and needs no long pause.
    /// `opensStretch` is whether no heading was found in this stretch before this one.
    fileprivate static func heading(at i: Int, in stretchStart: Double, words: [HeardWord], tokens: [String], keys: [String],
                                    numbers: NumberWords, partBefore: Double? = nil, opensStretch: Bool = true) -> (chapter: HeardChapter, last: Int)? {
        func isSetApart(first: Int, last: Int, words: [HeardWord], kind: HeardChapter.Kind) -> Bool {
            let afterPart = partBefore.map { words[first].start - $0 < partReach } ?? false
            // In the first seconds of a file readers leave less of a pause around the heading:
            // a jingle's last word and "Osa yksi", a date and the chapter's number.
            let atStart = words[first].start - stretchStart < startReach
            // A chapter heading right after its part's ("Ensimmäinen osa. Ensimmäinen luku.") is
            // said with as little pause.
            return Self.isSetApart(first: first, last: last, words: words, kind: kind,
                                   headingPause: atStart || (afterPart && kind == .chapter) ? pauseAfterSentence : pauseBefore,
                                   numberPause: afterPart || atStart ? pauseBefore : pauseBeforeNumber)
        }
        // A heading word may read two ways ("Toinen luku ensimmäinen…": "2. luku" with a title,
        // or "Luku 1" after a stray word): the one set apart by pauses is the heading.
        let readings = headings(at: i, words: words, tokens: tokens, keys: keys, numbers: numbers)
        let match: Match
        if let apart = readings.first(where: { isSetApart(first: $0.first, last: $0.last, words: words, kind: $0.kind) }) {
            match = apart
        } else if var led = readings.first, led.kind != .number, led.first > 0,
                  numbers.readAlone(tokens, from: led.first - 1)?.count == 1,
                  words[led.first].start - words[led.first - 1].end < pauseAfter {
            // A number said just before a heading word, with no pause between them ("Yksi. Luku
            // yksi": a part's number, or the chapter's said twice): the pause that sets the
            // heading apart is the one before that number, and the chapter starts there.
            led.first -= 1
            guard isSetApart(first: led.first, last: led.last, words: words, kind: led.kind) else { return nil }
            match = led
        } else {
            return nil
        }
        let lead = match.first == 0 ? stretchStart : words[match.first - 1].end
        let begins = words[match.first].start
        // The first heading in a file's first seconds starts its chapter where the file starts: the
        // few words before it are its own (a section's title, a date), not the end of the chapter before.
        let atStart = match.first == 0 ? begins - stretchStart < 3 : opensStretch && begins - stretchStart < startReach
        let start = atStart
            ? stretchStart
            : max(begins - 1, (lead + begins) / 2)
        let heard = words[match.first..<min(words.count, match.last + 9)].map { clean($0.text) }.joined(separator: " ")
        var chapter = HeardChapter(kind: match.kind, title: match.title, start: start, heard: heard, number: match.number)
        if match.inOrderOnly { chapter.inOrderOnly = true }
        chapter.spokenTitle = spokenTitle(after: match.last, words: words)
        chapter.firstSentence = firstSentence(after: match.last, words: words)
        return (chapter, match.last)
    }

    /// The pause that ends a chapter's title, in seconds. Readers pause a second or two between
    /// a title and the text, and well under a second between sentences; some pause less, and
    /// then only after a title that is one short sentence.
    private static let titlePause = 0.9
    private static let shortTitlePause = 0.55

    /// The title said after a heading: the few words up to the first long pause, when that
    /// pause stands out from those inside them. A chapter that goes straight into its text has
    /// no such pause near its start, so it has no title.
    private static func spokenTitle(after last: Int, words: [HeardWord]) -> String? {
        let from = last + 1
        guard from < words.count - 1 else { return nil }
        func gap(_ i: Int) -> Double { words[i + 1].start - words[i].end }
        // A long pause wins, however many sentences the title has before it; without one, a
        // lesser pause after a single short sentence.
        let reach = from..<min(words.count - 1, from + 14)
        let end = reach.first { gap($0) >= titlePause }
            ?? reach.prefix(6).first { endsSentence(words[$0].text) }.flatMap { gap($0) >= shortTitlePause ? $0 : nil }
        guard let end, words[end].end - words[from].start <= 12 else { return nil }
        let inside = (from..<end).map(gap).max() ?? 0
        guard gap(end) >= inside * 1.3 else { return nil }
        return titled(words[from...end])
    }

    /// The first sentence after a heading, when it is short enough to be a title.
    private static func firstSentence(after last: Int, words: [HeardWord]) -> String? {
        let from = last + 1
        guard from < words.count - 1,
              let end = (from..<min(words.count - 1, from + 8)).first(where: { endsSentence(words[$0].text) }) else { return nil }
        return titled(words[from...end])
    }

    private static func titled(_ words: ArraySlice<HeardWord>) -> String? {
        var text = words.map { $0.text.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " .,;:"))
        guard text.contains(where: \.isLetter) else { return nil }
        if text == text.uppercased() { text = text.capitalized }
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// Whether a book's chapters have titles: most of its numbered headings were followed by
    /// one. A pause for effect after a short first sentence looks like a title in one chapter;
    /// it doesn't in most of a book's chapters, so a few alone don't count. Nor do long ones:
    /// some readers pause after the first sentence of most chapters, and a sentence of the
    /// text runs longer than a title does.
    package static func hasSpokenTitles(_ headings: [HeardChapter]) -> Bool {
        let numbered = headings.filter { $0.number != nil }
        guard !numbered.isEmpty else { return false }
        let titled = numbered.filter {
            guard let said = $0.spokenTitle, !said.isEmpty else { return false }
            return said.split(separator: " ").count <= titleWords
        }.count
        return numbered.count < 3 ? titled == numbered.count : Double(titled) >= Double(numbered.count) * 0.6
    }

    /// The most words a chapter's title has, for telling a book with titles from one whose
    /// chapters open with a sentence and a pause.
    private static let titleWords = 6

    fileprivate struct Match {
        var first: Int, last: Int
        var kind: HeardChapter.Kind
        var title: String
        var number: Int?
        var inOrderOnly = false
    }

    /// The ways the words at `i` read as a heading, the likeliest first.
    private static func headings(at i: Int, words: [HeardWord], tokens: [String], keys: [String], numbers: NumberWords) -> [Match] {
        let key = keys[i]
        let kind: HeardChapter.Kind? = chapterWords.contains(key) ? .chapter : partWords.contains(key) ? .part : nil
        // Whether a word follows the one before it with no pause: digits said as one number do.
        let runsOn: (Int) -> Bool = { $0 > 0 && $0 < words.count && words[$0].start - words[$0 - 1].end < digitGap }
        if let kind {
            let word = capitalized(clean(words[i].text))
            var readings: [Match] = []
            if let n = numbers.read(tokens, from: i + 1, ordinalsOnly: false, runsOn: runsOn) {
                readings.append(Match(first: i, last: i + n.count, kind: kind, title: "\(word) \(n.value)", number: n.value))
            }
            if let n = numbers.read(tokens, endingAt: i - 1, runsOn: runsOn) {
                readings.append(Match(first: i - n.count, last: i, kind: kind, title: "\(n.value). \(clean(words[i].text).lowercased())", number: n.value))
            }
            return readings
        }
        if namedWords.contains(key) {
            return [Match(first: i, last: i, kind: .named, title: capitalized(clean(words[i].text)))]
        }
        // The heading word cut short ("Lu 100" for "Luku sata"): a heading only as the next chapter.
        if key.count >= 2, key.count < numbers.chapterKey.count, numbers.chapterKey.hasPrefix(key),
           let n = numbers.read(tokens, from: i + 1, ordinalsOnly: false, runsOn: runsOn) {
            return [Match(first: i, last: i + n.count, kind: .chapter, title: "\(numbers.chapterWord) \(n.value)", number: n.value, inOrderOnly: true)]
        }
        // Chinese and Japanese 第3章, Korean 제3장: often one word, sometimes split in three.
        for count in 1...3 where i + count <= words.count {
            let joined = words[i..<(i + count)].map { clean($0.text) }.joined()
            if let n = numbers.cjkChapter(joined) {
                return [Match(first: i, last: i + count - 1, kind: .chapter, title: n, number: Int(n.filter(\.isNumber)))]
            }
        }
        // An ordinal and the heading word written as one ("Neljäs osa" as "neljäsosa").
        for (word, kind) in headingWords where key.count > word.count && key.hasSuffix(word) {
            if let n = numbers.read([String(key.dropLast(word.count))], from: 0, ordinalsOnly: true), Self.digitsOnly(key.dropLast(word.count)) == false {
                return [Match(first: i, last: i, kind: kind, title: "\(n.value). \(word)", number: n.value, inOrderOnly: true)]
            }
        }
        // Digits, then the heading word and its title written as one ("10. osa. Maksu" as "10 osamaksu").
        if let fused = fusedHeadingWord(key), i > 0, tokens[i - 1].first?.isNumber == true,
           let n = numbers.read(tokens, endingAt: i - 1, runsOn: runsOn) {
            return [Match(first: i - n.count, last: i, kind: fused.kind, title: "\(n.value). \(fused.word)", number: n.value, inOrderOnly: true)]
        }
        // A number on its own, unless a heading word follows it ("3. luku" is found at "luku").
        if let n = numbers.readAlone(tokens, from: i, runsOn: runsOn) {
            let after = i + n.count
            if after >= keys.count || !(chapterWords.contains(keys[after]) || partWords.contains(keys[after]) || fusedHeadingWord(keys[after]) != nil) {
                return [Match(first: i, last: after - 1, kind: .number, title: "\(numbers.chapterWord) \(n.value)", number: n.value)]
            }
        }
        return []
    }

    /// Every chapter and part word with its kind, the longest first.
    private static let headingWords: [(word: String, kind: HeardChapter.Kind)] =
        (chapterWords.map { ($0, HeardChapter.Kind.chapter) } + partWords.map { ($0, HeardChapter.Kind.part) })
            .sorted { ($0.0.count, $0.0) > ($1.0.count, $1.0) }

    /// The heading word a longer word begins with, when at least this many letters follow it:
    /// a title run together with it ("osamaksu"), not a case ending ("osassa").
    private static let fusedTitleLetters = 4

    private static func fusedHeadingWord(_ key: String) -> (word: String, kind: HeardChapter.Kind)? {
        headingWords.first { key.count >= $0.word.count + fusedTitleLetters && key.hasPrefix($0.word) }
    }

    private static func digitsOnly(_ text: Substring) -> Bool {
        !text.isEmpty && text.allSatisfy(\.isNumber)
    }

    /// Whether a heading stands apart from the narration: a pause (or a sentence end and a
    /// shorter pause) before it, and a pause or a sentence end after it.
    private static func isSetApart(first: Int, last: Int, words: [HeardWord], kind: HeardChapter.Kind,
                                   headingPause: Double, numberPause: Double) -> Bool {
        if first > 0 {
            let gap = words[first].start - words[first - 1].end
            let sentence = endsSentence(words[first - 1].text)
            if kind == .number {
                // A number alone could be an answer in dialogue ("How many?" "Two."); a chapter
                // break has a long pause before it (or starts a file), or a lesser one before
                // it and a long one after ("…lukija Maija Meikäläinen. Yksi." and then the text).
                let after = last + 1 < words.count ? words[last + 1].start - words[last].end : 0
                guard gap >= numberPause || (gap >= pauseBeforeNumberApart && after >= pauseAfterNumberApart) else { return false }
            } else {
                guard gap >= headingPause || (sentence && gap >= pauseAfterSentence) else { return false }
            }
        }
        guard last + 1 < words.count else { return true }
        let next = words[last + 1]
        let gap = next.start - words[last].end
        // The recogniser often marks the pause after a heading with a comma ("Chapter 8, The
        // road…"), or times it as part of the next word; a heading said mid-sentence has
        // already failed the pause before it.
        let comma = kind != .named && endsClause(words[last].text)
        let drawnOut = next.end - next.start >= drawnOutWord
        return gap >= (kind == .named ? pauseBefore : pauseAfter) || endsSentence(words[last].text) || comma || drawnOut
    }

    /// A word lasting this long (seconds) after a heading has the pause inside it.
    static let drawnOutWord = 0.9
    /// The pause before a number said on its own, for it to start a chapter.
    static let pauseBeforeNumber = 1.5
    /// A number said on its own with this pause before it starts a chapter when the pause after
    /// it is long too.
    static let pauseBeforeNumberApart = 1.0
    static let pauseAfterNumberApart = 2.0
    /// A chapter heading this soon (seconds) after a part heading belongs with it ("Part 2, Chapter 7").
    static let partReach = 20.0
    /// A heading that begins this soon (seconds) after a stretch starts is at the file's start.
    static let startReach = 5.0
    /// Digits heard closer together than this (seconds) are one number ("2 0" is twenty).
    static let digitGap = 0.5

    private static func endsClause(_ text: String) -> Bool {
        guard let last = text.trimmingCharacters(in: .whitespaces).last else { return false }
        return ",，、".contains(last)
    }

    /// A number said on its own starts a chapter when it is the next chapter number (or the one
    /// after, when one was missed), or 1 or 2 after a part heading or at the start; or when the
    /// number said alone after it runs on from it and it is higher than the last (several were
    /// missed, or the book's first ones were) or is 1 or 2 (the count begins again, as in a
    /// book whose every part or file counts from one). A part heading
    /// followed closely by a chapter heading becomes one ("Part 2, Chapter 7"); the same heading
    /// heard twice within two minutes, or two within a few seconds, counts once.
    ///
    /// In a book that says its chapters with a heading word ("Luku 3"), a number said alone is
    /// a time or a list in the text, and a chapter only where it fills the one gap in the count.
    /// In a book that names no parts but counts its chapters from one again and again (each
    /// section has a title of its own, and nobody says "part"), each new count is a part, named
    /// by its place ("Osa 3, Luku 1"), so the chapters can be told apart.
    ///
    /// `names` are what a chapter and a part are called in the book's language.
    fileprivate static func tidy(_ found: [HeardChapter], names: (chapter: String, part: String)) -> [HeardChapter] {
        func worded(_ heading: HeardChapter) -> Bool { heading.kind == .chapter && heading.number != nil && heading.inOrderOnly != true }
        let wordedBook = found.filter(worded).count >= wordedChapters
        var out: [HeardChapter] = []
        var lastNumber = 0
        var lastPart = 0
        var afterPart = true
        var partsSaid = false
        // Whether the last chapter taken was a number said alone.
        var countsAlone = false
        // Where in `out` a count of numbers said alone begins: the book's first, then each time it begins again.
        var counts: [Int] = []
        for (index, var heading) in found.enumerated() {
            var beginsCount = false
            switch heading.kind {
            case .part:
                if heading.inOrderOnly == true, heading.number != lastPart + 1 { continue }
                if let n = heading.number { lastPart = n }
                afterPart = true
                partsSaid = true
            case .chapter:
                if heading.inOrderOnly == true {
                    guard heading.number == lastNumber + 1 else { continue }
                    // In a book that counts with numbers alone, a number and the word after it
                    // read as a heading ("4 0 päiväkirja" as "40. päivä") is the next number.
                    if countsAlone { heading.title = "\(names.chapter) \(lastNumber + 1)" }
                } else {
                    countsAlone = false
                }
                if let n = heading.number { lastNumber = n }
                afterPart = false
            case .named:
                break
            case .number:
                guard let n = heading.number else { continue }
                let next = found[(index + 1)...].first { $0.kind == .number }?.number
                let runsOn = next == n + 1 || next == n + 2
                if wordedBook {
                    let nextWorded = found[(index + 1)...].first(where: worded)?.number
                    guard n == lastNumber + 1, nextWorded.map({ $0 > n }) ?? true else { continue }
                } else {
                    // In a book whose count keeps beginning again, a one followed by another one is
                    // a section of a single chapter.
                    let alone = n == 1 && next == 1 && !partsSaid && counts.count > countsForParts
                    guard n == lastNumber + 1 || n == lastNumber + 2 || (afterPart && n <= 2)
                            || (runsOn && (n > lastNumber || n <= 2)) || alone else { continue }
                    beginsCount = counts.isEmpty || n <= lastNumber
                }
                heading.kind = .chapter
                lastNumber = n
                afterPart = false
                countsAlone = true
            }
            if var last = out.last {
                if last.kind == .part, heading.kind == .chapter, heading.start - last.start < partReach {
                    last.title += ", \(heading.title)"
                    last.kind = .chapter
                    last.number = heading.number
                    out[out.count - 1] = last
                    continue
                }
                if heading.start - last.start < 3 { continue }
                if out.contains(where: { normalized($0.title) == normalized(heading.title) && heading.start - $0.start < 120 }) { continue }
            }
            out.append(heading)
            if beginsCount { counts.append(out.count - 1) }
        }
        if !partsSaid, counts.count > countsForParts {
            for (part, at) in counts.enumerated() { out[at].title = "\(names.part) \(part + 1), \(out[at].title)" }
        }
        return out
    }

    /// A book with at least this many headings said with a chapter word says its chapters so.
    static let wordedChapters = 3
    /// A count of numbers said alone that begins again more often than this makes each count a part.
    static let countsForParts = 2

    // MARK: - Words

    /// Lower case, without accents or the punctuation around it.
    package static func normalized(_ text: String) -> String {
        clean(text).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters).union(.symbols))
    }

    /// "Chapter" for "chapter" and for "CHAPTER" (the recogniser now and then writes a heading
    /// in capitals); a word in mixed case is left as it is.
    private static func capitalized(_ word: String) -> String {
        let rest = word.dropFirst()
        return word.prefix(1).uppercased() + (word.count > 1 && word == word.uppercased() ? rest.lowercased() : String(rest))
    }

    private static func endsSentence(_ text: String) -> Bool {
        guard let last = text.trimmingCharacters(in: .whitespaces).last else { return false }
        return ".!?…:;。！？".contains(last)
    }

    /// "Chapter" in the languages the recognisers write.
    static let chapterWords: Set<String> = Set([
        "chapter", "luku", "kapitel", "kapittel", "hoofdstuk", "chapitre", "capítulo", "capitulo", "capítol",
        "capitolo", "capitolul", "rozdział", "rozdzial", "kapitola", "fejezet", "poglavlje", "poglavje", "κεφάλαιο",
        "глава", "розділ", "bölüm", "peatükk", "nodaļa", "skyrius", "bab", "chương", "פרק", "الفصل", "فصل",
        "अध्याय", "kafli", "บทที่", "장",
        // "Day one": a book told day by day.
        "päivä",
    ].map(normalized))

    /// "Part" (of a book), said with a number.
    static let partWords: Set<String> = Set([
        "part", "osa", "del", "teil", "deel", "partie", "parte", "część", "část", "časť", "rész", "часть", "частина",
        "kısım", "dio", "knjiga", "book", "kirja", "bok", "buch", "livre", "libro",
    ].map(normalized))

    /// Headings without a number, taken only when said on their own.
    static let namedWords: Set<String> = Set([
        "prologue", "prolog", "prologi", "prólogo", "prologo", "pròleg", "пролог", "epilogue", "epilog", "epilogi",
        "epílogo", "epilogo", "épilogue", "эпилог", "introduction", "johdanto", "inledning", "einleitung", "introducción",
        "introduzione", "inleiding", "preface", "foreword", "esipuhe", "förord", "forord", "vorwort", "préface",
        "prefacio", "prefazione", "voorwoord", "afterword", "jälkisanat", "efterord", "nachwort", "postface",
        "interlude", "välisoitto", "mellanspel", "zwischenspiel",
    ].map(normalized))
}

/// Finds chapter headings while a book is being heard: words are added as the recogniser hears
/// them, and the headings found so far can be read at any moment. A heading counts once enough
/// words follow it to judge it (its number, the pause after it, the words shown with it), or
/// when its stretch ends; headings already found keep their id as more are found.
package struct LiveChapterSpotter: Sendable {
    /// Words heard after a heading's first word before it is judged: up to three number words,
    /// the pause after them and the eight words shown with it.
    static let wordsAfter = 12

    private let numbers: NumberWords
    private var stretchStart = 0.0
    private var words: [HeardWord] = []
    private var keys: [String] = []
    private var tokens: [String] = []
    /// The first word not yet looked at as the start of a heading.
    private var next = 0
    private var heard: [HeardChapter] = []
    /// How many headings the stretch being heard has given.
    private var inStretch = 0
    /// The headings found so far, in book order, tidied.
    package private(set) var found: [HeardChapter] = []

    package init(language: String?) {
        numbers = NumberWords(language: language)
    }

    /// Every heading found so far, before they are checked against each other (a number said
    /// alone is still a number): what is kept for a file heard on its own.
    package var candidates: [HeardChapter] { heard.sorted { $0.start < $1.start } }

    /// Takes headings found earlier (in files heard before, placed in the book) with the ones
    /// found here.
    package mutating func include(_ earlier: [HeardChapter]) {
        guard !earlier.isEmpty else { return }
        heard += earlier
        found = ChapterSpotter.tidy(heard.sorted { $0.start < $1.start }, names: (numbers.chapterWord, numbers.partWord))
    }

    /// Starts a stretch (a file, or the part of one a chapter uses) at this time in the book,
    /// ending the one before.
    package mutating func begin(at start: Double) {
        end()
        stretchStart = start
    }

    package mutating func add(_ more: [HeardWord]) {
        for word in more where !ChapterSpotter.clean(word.text).isEmpty {
            words.append(word)
            keys.append(ChapterSpotter.normalized(word.text))
            tokens.append(word.text)
        }
        look(upTo: words.count - Self.wordsAfter)
    }

    /// Ends the stretch: the headings at its very end are judged too.
    package mutating func end() {
        look(upTo: words.count)
        words = []
        keys = []
        tokens = []
        next = 0
        inStretch = 0
    }

    private mutating func look(upTo limit: Int) {
        guard next < limit else { return }
        var i = next
        var more = false
        while i < limit {
            // Only the first heading after a part heading is taken for its chapter.
            let part = heard.last.flatMap { $0.kind == .part ? $0.start : nil }
            if let found = ChapterSpotter.heading(at: i, in: stretchStart, words: words, tokens: tokens, keys: keys, numbers: numbers, partBefore: part,
                                                     opensStretch: inStretch == 0) {
                heard.append(found.chapter)
                inStretch += 1
                more = true
                i = found.last + 1
            } else {
                i += 1
            }
        }
        next = i
        if more { found = ChapterSpotter.tidy(heard.sorted { $0.start < $1.start }, names: (numbers.chapterWord, numbers.partWord)) }
    }
}

/// Numbers as heard: digits ("21", "3.", "3rd"), Roman numerals after a heading word ("IV"),
/// and spelled out in English and the book's language ("twenty-one", "kaksi", "einundzwanzig").
struct NumberWords {
    private var cardinals: [String: Int] = [:]
    private var ordinals: [String: Int] = [:]
    /// What a chapter is called in the book's language, for chapters heard as a bare number.
    let chapterWord: String
    /// `chapterWord` as words heard are compared (`ChapterSpotter.normalized`).
    let chapterKey: String
    /// What a part is called in the book's language, for parts nobody names (`ChapterSpotter.tidy`).
    let partWord: String

    /// What a chapter and a part are called in the book's language.
    static func names(_ language: String?) -> (chapter: String, part: String) {
        let book = language.map { Locale(identifier: $0).language.languageCode?.identifier ?? $0 } ?? "en"
        return (chapterNames[book] ?? "Chapter", partNames[book] ?? "Part")
    }

    init(language: String?) {
        let book = language.map { Locale(identifier: $0).language.languageCode?.identifier ?? $0 } ?? "en"
        chapterWord = Self.chapterNames[book] ?? "Chapter"
        chapterKey = ChapterSpotter.normalized(chapterWord)
        partWord = Self.partNames[book] ?? "Part"
        for code in Set(["en", book]) {
            let spell = NumberFormatter()
            spell.locale = Locale(identifier: code)
            spell.numberStyle = .spellOut
            for n in 1...150 {
                if let s = spell.string(from: NSNumber(value: n)) { cardinals[Self.squash(s)] = n }
            }
        }
        for list in Self.ordinalWords {
            for (i, forms) in list.enumerated() {
                for form in forms.split(separator: "/") { ordinals[Self.squash(String(form))] = i + 1 }
            }
        }
        for (word, n) in Self.longerOrdinals() { ordinals[Self.squash(word)] = n }
    }

    /// A number said on its own: digits (1 to 199) or a spelled-out cardinal ("yksi", "two").
    /// Not Roman numerals ("I" is a word) or ordinals ("toinen" also means "other").
    func readAlone(_ tokens: [String], from start: Int, runsOn: (Int) -> Bool = { _ in false }) -> (value: Int, count: Int)? {
        guard start < tokens.count else { return nil }
        if let n = Self.digitByDigit(tokens, from: start, runsOn: runsOn) { return n.value < 200 ? n : nil }
        if let n = Self.digits(tokens[start]) { return n < 200 ? (n, 1) : nil }
        for count in stride(from: min(3, tokens.count - start), through: 1, by: -1) {
            if let n = cardinals[Self.squash(tokens[start..<(start + count)].joined())] { return (n, count) }
        }
        return nil
    }

    /// English and Finnish ordinals from 13 to 99 ("thirteenth", "twenty-first", "kolmastoista",
    /// "kahdeskymmenesensimmäinen"), for headings such as "Kolmastoista luku".
    static func longerOrdinals() -> [(String, Int)] {
        let enUnits = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth"]
        let enTeens = ["thirteenth", "fourteenth", "fifteenth", "sixteenth", "seventeenth", "eighteenth", "nineteenth"]
        let enTens = ["twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
        let enTenths = ["twentieth", "thirtieth", "fortieth", "fiftieth", "sixtieth", "seventieth", "eightieth", "ninetieth"]
        let fiUnits = ["ensimmäinen", "toinen", "kolmas", "neljäs", "viides", "kuudes", "seitsemäs", "kahdeksas", "yhdeksäs"]
        // In compounds "ensimmäinen" and "toinen" become "yhdes" and "kahdes".
        let fiStems = ["yhdes", "kahdes", "kolmas", "neljäs", "viides", "kuudes", "seitsemäs", "kahdeksas", "yhdeksäs"]
        var list: [(String, Int)] = []
        for (i, word) in enTeens.enumerated() { list.append((word, 13 + i)) }
        for unit in 3...9 { list.append((fiStems[unit - 1] + "toista", 10 + unit)) }
        for tens in 2...9 {
            list.append((enTenths[tens - 2], tens * 10))
            list.append((fiStems[tens - 1] + "kymmenes", tens * 10))
            for unit in 1...9 {
                list.append((enTens[tens - 2] + enUnits[unit - 1], tens * 10 + unit))
                list.append((fiStems[tens - 1] + "kymmenes" + fiUnits[unit - 1], tens * 10 + unit))
            }
        }
        return list
    }

    /// "Chapter" in each language, for chapters found as a number said on its own.
    static let chapterNames: [String: String] = [
        "en": "Chapter", "fi": "Luku", "sv": "Kapitel", "da": "Kapitel", "nb": "Kapittel", "no": "Kapittel", "de": "Kapitel",
        "nl": "Hoofdstuk", "fr": "Chapitre", "es": "Capítulo", "pt": "Capítulo", "it": "Capitolo", "ca": "Capítol",
        "ro": "Capitolul", "pl": "Rozdział", "cs": "Kapitola", "sk": "Kapitola", "hu": "Fejezet", "hr": "Poglavlje",
        "ru": "Глава", "uk": "Розділ", "tr": "Bölüm", "el": "Κεφάλαιο", "id": "Bab", "ms": "Bab", "vi": "Chương",
    ]

    /// "Part" in each language, for the parts of a book that only counts its chapters from one again.
    static let partNames: [String: String] = [
        "en": "Part", "fi": "Osa", "sv": "Del", "da": "Del", "nb": "Del", "no": "Del", "de": "Teil", "nl": "Deel",
        "fr": "Partie", "es": "Parte", "pt": "Parte", "it": "Parte", "pl": "Część", "cs": "Část", "sk": "Časť", "hu": "Rész",
        "ru": "Часть", "uk": "Частина", "tr": "Kısım",
    ]

    /// The number starting at `tokens[start]`, and how many words it took (the longest reading wins).
    func read(_ tokens: [String], from start: Int, ordinalsOnly: Bool, runsOn: (Int) -> Bool = { _ in false }) -> (value: Int, count: Int)? {
        guard start < tokens.count else { return nil }
        if let n = inPieces(tokens, from: start, runsOn: runsOn) { return n }
        if let n = Self.digitByDigit(tokens, from: start, runsOn: runsOn) { return n }
        if let n = Self.digits(tokens[start]) ?? (ordinalsOnly ? nil : Self.roman(tokens[start])) { return (n, 1) }
        for count in stride(from: min(3, tokens.count - start), through: 1, by: -1) {
            let joined = Self.squash(tokens[start..<(start + count)].joined())
            if let n = ordinals[joined] ?? (ordinalsOnly ? nil : cardinals[joined]) { return (n, count) }
        }
        return nil
    }

    /// An ordinal (or digits) ending at `tokens[end]`, said before a heading word: "kolmas luku",
    /// "3. fejezet", "drittes Kapitel".
    func read(_ tokens: [String], endingAt end: Int, runsOn: (Int) -> Bool = { _ in false }) -> (value: Int, count: Int)? {
        guard end >= 0 else { return nil }
        for count in stride(from: min(3, end + 1), through: 1, by: -1) {
            let first = end - count + 1
            if let n = read(Array(tokens[first...end]), from: 0, ordinalsOnly: true, runsOn: { runsOn($0 + first) }), n.count == count { return n }
        }
        return nil
    }

    /// A number heard in pieces, each following the one before with no pause (`runsOn`), as
    /// Finnish dictation writes some: a hundred and its ones as "10 8" (108), a hundred and
    /// its tens as "1 15" (115), and tens with the ones as a word, "8 0 kolme" (83).
    func inPieces(_ tokens: [String], from start: Int, runsOn: (Int) -> Bool) -> (value: Int, count: Int)? {
        // Digits alone: punctuation after them ends the number.
        func digits(_ i: Int) -> (value: Int, count: Int)? {
            guard i < tokens.count else { return nil }
            let t = tokens[i].trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty, t.count <= 2, t.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(t) else { return nil }
            return (n, t.count)
        }
        if let first = digits(start), let second = digits(start + 1), runsOn(start + 1),
           !(digits(start + 2) != nil && runsOn(start + 2)) {
            if first.value == 10, second.count == 1 { return (100 + second.value, 2) }
            if first.count == 1, first.value > 0, second.count == 2, second.value >= 10 { return (first.value * 100 + second.value, 2) }
        }
        if let tens = Self.digitByDigit(tokens, from: start, runsOn: runsOn), tens.count == 2, tens.value % 10 == 0,
           start + 2 < tokens.count, runsOn(start + 2),
           let ones = cardinals[Self.squash(tokens[start + 2])], ones < 10, digits(start + 2) == nil {
            return (tens.value + ones, 3)
        }
        return nil
    }

    /// A number heard digit by digit: some recognisers (Finnish dictation) write twenty as
    /// "2 0" and twenty-one as "2 1". Two or three single digits, each following the one before
    /// with no pause (`runsOn`), the first not zero; a fourth digit running on makes it no
    /// chapter number ("2 8 0 0").
    static func digitByDigit(_ tokens: [String], from start: Int, runsOn: (Int) -> Bool) -> (value: Int, count: Int)? {
        func digit(_ i: Int) -> Int? {
            guard i < tokens.count else { return nil }
            let t = ChapterSpotter.clean(tokens[i])
            return t.count == 1 && t.first?.isASCII == true ? t.first?.wholeNumberValue : nil
        }
        guard let first = digit(start), first > 0 else { return nil }
        var value = first, count = 1
        // A digit with punctuation after it ends the number ("2. 1" is two, then one).
        while tokens[start + count - 1].trimmingCharacters(in: .whitespaces).count == 1,
              let next = digit(start + count), runsOn(start + count) {
            value = value * 10 + next
            count += 1
        }
        return count >= 2 && count <= 3 ? (value, count) : nil
    }

    /// 第3章 / 第三章 / 제3장 / 3장 as a chapter title, when the text is one.
    func cjkChapter(_ text: String) -> String? {
        let chinese = text.hasPrefix("第") && text.hasSuffix("章") && text.count > 2
        let korean = text.hasSuffix("장") && text.count > 1 && (text.hasPrefix("제") || text.first?.isNumber == true)
        guard chinese || korean else { return nil }
        let inner = text.dropFirst(text.first?.isNumber == true ? 0 : 1).dropLast()
        // Capped like digits, so chapter numbers stay small enough to compare in order.
        guard let n = Int(inner) ?? Self.chineseNumber(String(inner)), n > 0, n < 10_000 else { return nil }
        return chinese ? "第\(n)章" : "제\(n)장"
    }

    static func squash(_ text: String) -> String {
        ChapterSpotter.normalized(text).filter { !$0.isWhitespace && $0 != "-" && $0 != "\u{AD}" }
    }

    /// "21", "21.", "21st", "3rd", "2e", "1er", "1º".
    static func digits(_ token: String) -> Int? {
        let t = ChapterSpotter.normalized(token)
        let lead = t.prefix { $0.isASCII && $0.isNumber }
        guard !lead.isEmpty, let n = Int(lead), n > 0, n < 10_000 else { return nil }
        let rest = t.dropFirst(lead.count)
        return ["", "st", "nd", "rd", "th", "e", "er", "eme", "re", "o", "a", "º", "ª", "°", "nd", "ste", "de", "te"].contains(String(rest)) ? n : nil
    }

    /// Upper-case Roman numerals up to 399 ("IV", "XXI").
    static func roman(_ token: String) -> Int? {
        let t = ChapterSpotter.clean(token)
        guard !t.isEmpty, t.count <= 9, t.allSatisfy({ "IVXLC".contains($0) }) else { return nil }
        let value: [Character: Int] = ["I": 1, "V": 5, "X": 10, "L": 50, "C": 100]
        var total = 0, previous = 0
        for c in t.reversed() {
            let v = value[c] ?? 0
            total += v < previous ? -v : v
            previous = max(previous, v)
        }
        return total > 0 && total < 400 ? total : nil
    }

    /// 一 to 九十九 (十, 十二, 二十, 二十一...).
    static func chineseNumber(_ text: String) -> Int? {
        let digit: [Character: Int] = ["零": 0, "〇": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]
        let chars = Array(text)
        guard !chars.isEmpty else { return nil }
        if let ten = chars.firstIndex(of: "十") {
            let tens = ten == 0 ? 1 : (ten == 1 ? digit[chars[0]] : nil)
            let ones = ten == chars.count - 1 ? 0 : (ten == chars.count - 2 ? digit[chars[chars.count - 1]] : nil)
            guard let tens, let ones else { return nil }
            return tens * 10 + ones
        }
        guard chars.count == 1, let n = digit[chars[0]], n > 0 else { return nil }
        return n
    }

    /// First to twelfth in languages whose recogniser may spell ordinals out (forms split by "/").
    static let ordinalWords: [[String]] = [
        ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "eleventh", "twelfth"],
        ["ensimmäinen", "toinen", "kolmas", "neljäs", "viides", "kuudes", "seitsemäs", "kahdeksas", "yhdeksäs", "kymmenes",
         "yhdestoista", "kahdestoista"],
        ["första", "andra", "tredje", "fjärde", "femte", "sjätte", "sjunde", "åttonde", "nionde", "tionde", "elfte", "tolfte"],
        ["første", "anden/andre", "tredje", "fjerde", "femte", "sjette", "syvende/sjuende", "ottende/åttende", "niende",
         "tiende", "ellevte", "tolvte"],
        ["erste/erstes/erster/ersten", "zweite/zweites/zweiter", "dritte/drittes/dritter", "vierte/viertes/vierter",
         "fünfte/fünftes/fünfter", "sechste/sechstes/sechster", "siebte/siebtes/siebter", "achte/achtes/achter",
         "neunte/neuntes/neunter", "zehnte/zehntes/zehnter", "elfte/elftes/elfter", "zwölfte/zwölftes/zwölfter"],
        ["eerste", "tweede", "derde", "vierde", "vijfde", "zesde", "zevende", "achtste", "negende", "tiende", "elfde", "twaalfde"],
        ["premier/première", "deuxième/second/seconde", "troisième", "quatrième", "cinquième", "sixième", "septième",
         "huitième", "neuvième", "dixième", "onzième", "douzième"],
        ["primero/primer/primera", "segundo/segunda", "tercero/tercer/tercera", "cuarto/cuarta", "quinto/quinta",
         "sexto/sexta", "séptimo/séptima", "octavo/octava", "noveno/novena", "décimo/décima", "undécimo/undécima",
         "duodécimo/duodécima"],
        ["primo/prima", "secondo/seconda", "terzo/terza", "quarto/quarta", "quinto/quinta", "sesto/sesta",
         "settimo/settima", "ottavo/ottava", "nono/nona", "decimo/decima", "undicesimo/undicesima", "dodicesimo/dodicesima"],
        ["primeiro/primeira", "segundo/segunda", "terceiro/terceira", "quarto/quarta", "quinto/quinta", "sexto/sexta",
         "sétimo/sétima", "oitavo/oitava", "nono/nona", "décimo/décima", "décimo primeiro", "décimo segundo"],
    ]
}
