import Foundation

/// Which catalogue result is the book whose start was heard, from the title and author as the
/// speech recogniser heard them: "And Nora Kings" by "Rhys Penrose" is Anorak Kings, "Unohdettu
/// merkki" by "Tim Archer" is Tom Archer's. Titles are compared by their letters read together and
/// by their sound, as names are (NameMatcher), and a result counts only when its author is the
/// one heard as well. Nothing is suggested when two different books are about as likely.
package enum BookSuggestion {
    /// How alike the titles must be (0…1). Misheard titles run lower than names ("And Nora
    /// Kings" and "Anorak Kings" are 0.75), so the author must agree as well.
    package static let closeTitle = 0.6
    /// Among all the books of the author heard (the second search), the title must be closer:
    /// "Ascension" isn't the same author's "Accession" (0.78), "The Gadgit Future" is "The
    /// Gadget Future" (0.92).
    package static let closeTitleByAuthor = 0.85
    /// A different book scoring within this of the best leaves no telling which was meant.
    package static let margin = 0.05
    /// How far a recording's length may be from the book's for its chapter list to be offered.
    package static let lengthTolerance = 0.02

    /// The CD set of a book made of CD rips, among the sets the catalogues know: the only one
    /// with the rip's own count of discs (`known`), or with no count, the only one with room
    /// for the highest disc added. Two that fit leave no telling, so none is taken.
    package static func cdSet(among sets: [BookResult], discs: Int, known: Int?) -> BookResult? {
        guard discs > 0 else { return nil }
        let fitting = sets.filter { set in
            guard let count = set.discCount else { return false }
            return known.map { count == $0 } ?? (count >= discs)
        }
        return fitting.count == 1 ? fitting[0] : nil
    }

    /// The searches to make, in turn, until one finds the book: the title with the author's first
    /// name (the catalogues forgive a misheard title more than a misheard surname), then the
    /// author's name alone, among whose books the title is looked for.
    package static func queries(title: String, authors: [String]) -> [String] {
        let title = title.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return [] }
        guard let author = authors.first?.trimmingCharacters(in: .whitespaces), !author.isEmpty else { return [title] }
        let first = author.split(separator: " ").first(where: { !$0.hasSuffix(".") && $0.count > 1 }).map(String.init)
        return [[title, first].compactMap { $0 }.joined(separator: " "), author]
    }

    /// The result that is the book heard, or nil. `authors` and `narrators` may hold both the
    /// names as heard and as spelled from names known; any of them agreeing counts.
    /// `least` is how alike the titles must be: `closeTitleByAuthor` among an author's books.
    package static func best(title: String, authors: [String], narrators: [String], among results: [BookResult],
                             least: Double = closeTitle) -> BookResult? {
        let heardWords = BookMatch.words(title)
        let scored = results.enumerated().compactMap { order, result -> (result: BookResult, score: Double, reader: Bool, order: Int)? in
            let reader = !narrators.isEmpty && peopleAgree(narrators, result.narrator ?? "")
            let person = authors.isEmpty ? reader : peopleAgree(authors, result.author)
            let title = titleLikeness(title, result.title)
            guard person, title >= least else { return nil }
            return (result, title, reader, order)
        }
        // The likeliest edition of the likeliest book: its title as heard (not "Part Two" or a
        // series note), the reader heard, a cover, a description.
        func rank(_ s: (result: BookResult, score: Double, reader: Bool, order: Int)) -> (Double, Int, Int, Int, Int, Int) {
            (s.score, asHeard(s.result.title) == heardWords ? 1 : 0, s.reader ? 1 : 0,
             s.result.coverURL == nil ? 0 : 1, s.result.description.isEmpty ? 0 : 1, -s.order)
        }
        // Titled as heard once "(Unabridged)", said of every recording, is left off.
        func asHeard(_ written: String) -> [String] {
            let words = BookMatch.words(written)
            return ["unabridged", "abridged"].contains(words.last ?? "") ? Array(words.dropLast()) : words
        }
        guard let top = scored.max(by: { rank($0) < rank($1) }) else { return nil }
        let rival = scored.contains { other in
            other.score > top.score - margin && !BookMatch.isSameBook(title: top.result.title, author: top.result.author, as: other.result)
        }
        return rival ? nil : top.result
    }

    /// What to search with when what was heard found no book: the book's own title and author,
    /// as its files' tags wrote them, unless they are what was heard. A title said before its
    /// author is misread where speech is heard without punctuation ("Talviyö Henrik Lindqvist"
    /// as "Lindqvist" by Talviyö Henrik), and the tags are often right.
    package static func writtenSearch(title: String, author: String, heardTitle: String, heardAuthors: [String]) -> (title: String, author: String)? {
        let title = title.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return nil }
        let sameTitle = BookMatch.titleKey(title) == BookMatch.titleKey(heardTitle)
        let sameAuthor = NameMatcher.people(in: author).isEmpty || peopleAgree(heardAuthors, author)
        return sameTitle && sameAuthor ? nil : (title, author)
    }

    /// The result that is the book a title and author written in its files' tags name, or nil.
    /// Tags are written, not misheard, so the title must be closer than one heard; without an
    /// author it must be the same, and carried by one book alone ("Emma" is two).
    package static func bestForTags(title: String, author: String, among results: [BookResult]) -> BookResult? {
        let people = NameMatcher.people(in: author)
        guard people.isEmpty else { return best(title: title, authors: people, narrators: [], among: results, least: closeTitleByAuthor) }
        let key = BookMatch.titleKey(title)
        let same = results.filter { !key.isEmpty && BookMatch.titleKey($0.title) == key }
        guard let first = same.first,
              same.allSatisfy({ BookMatch.isSameBook(title: first.title, author: first.author, as: $0) }) else { return nil }
        return same.first { $0.coverURL != nil } ?? first
    }

    /// How alike a title heard is to one written (0…1): the same once articles and subtitles are
    /// set aside, or heard running on into the subtitle ("Warlord, the walls of Carthage"), is 1.
    package static func titleLikeness(_ heard: String, _ written: String) -> Double {
        // "And Nora Kings, a Story": a word or two after a comma may be said of the title, not be
        // part of it. More is a subtitle ("Warlord, the Walls of Carthage"), and the title before it
        // alone too short to tell ("Warlord" sounds like "Warlock").
        if let comma = heard.firstIndex(of: ","), heard[..<comma].contains(where: \.isLetter),
           heard[heard.index(after: comma)...].split(separator: " ").count <= 2 {
            return max(likeness(heard, written), likeness(String(heard[..<comma]), written))
        }
        return likeness(heard, written)
    }

    private static func likeness(_ heard: String, _ written: String) -> Double {
        let a = BookMatch.titleKey(heard), b = BookMatch.titleKey(written)
        guard !a.isEmpty, !b.isEmpty else { return 0 }
        if a == b || a.hasPrefix(b + " ") { return 1 }
        let x = a.replacingOccurrences(of: " ", with: ""), y = b.replacingOccurrences(of: " ", with: "")
        return max(NameMatcher.ratio(Array(x), Array(y)), NameMatcher.ratio(Array(NameMatcher.sound(x)), Array(NameMatcher.sound(y))) * 0.95)
    }

    /// Whether one of the names heard is one of those written: the same first name, or alike
    /// in sound as names of a book's own authors are (`NameMatcher.sameTitle`).
    package static func peopleAgree(_ heard: [String], _ written: String) -> Bool {
        let people = NameMatcher.people(in: written)
        return heard.contains { name in
            people.contains { person in
                let mine = BookMatch.words(name), theirs = BookMatch.words(person)
                return (mine.count > 1 && theirs.count > 1 && mine.first == theirs.first) || NameMatcher.likeness(name, person) >= NameMatcher.sameTitle
            }
        }
    }

    /// A catalogue's title as a book's title: notes in brackets at its end ("(Unabridged)",
    /// "(Kerr/Vance 1)", "(Part Two)") left off, and the shop's "Keeper of the Nine Lanterns,
    /// A" becomes "A Keeper of the Nine Lanterns".
    package static func bookTitle(_ title: String) -> String {
        var text = title.trimmingCharacters(in: .whitespaces)
        while text.hasSuffix(")"), let open = text.lastIndex(of: "("), open > text.startIndex {
            text = text[..<open].trimmingCharacters(in: .whitespaces)
        }
        for article in ["The", "A", "An"] where text.hasSuffix(", \(article)") {
            text = "\(article) " + text.dropLast(article.count + 2)
        }
        // "GADGET FUTURE": a title written all in capitals is written as titles are.
        let letters = text.filter(\.isLetter)
        if letters.count > 3, letters.allSatisfy(\.isUppercase) {
            let small: Set<String> = ["a", "an", "the", "of", "and", "or", "in", "on", "at", "to", "for", "by", "with", "from"]
            text = text.lowercased().split(separator: " ").enumerated().map { i, word in
                i > 0 && small.contains(String(word)) ? String(word) : word.prefix(1).uppercased() + word.dropFirst()
            }.joined(separator: " ")
        }
        return text
    }

    /// A catalogue's author line as a book's: a library's "Whitlock, Anne, Anne Whitlock" is "Anne
    /// Whitlock" (single words that are part of a whole name given too are left off).
    package static func bookAuthor(_ author: String) -> String {
        let people = NameMatcher.people(in: author)
        let whole = people.filter { $0.contains(" ") }
        let kept = people.filter { person in
            person.contains(" ") || !whole.contains { $0.split(separator: " ").contains(Substring(person)) }
        }
        return kept.joined(separator: ", ")
    }

    /// The recording whose length is the book's, within `lengthTolerance`, that has a chapter list.
    package static func recording(_ recordings: [CatalogRecording], bookSeconds: Double) -> CatalogRecording? {
        guard bookSeconds > 0 else { return nil }
        return recordings.filter { $0.chapterCount > 0 && $0.minutes != nil }
            .map { ($0, abs(Double($0.minutes!) * 60 - bookSeconds) / bookSeconds) }
            .filter { $0.1 <= lengthTolerance }
            .min { $0.1 < $1.1 }?.0
    }
}

/// A catalogue's chapter list for a book's recording, waiting to be used.
package struct CatalogueChapterList: Codable, Hashable, Sendable {
    package var source: String
    /// The recording it is for: "Gareth Lowe · 17 h 32 min · 2012 · 121 chapters".
    package var recording: String
    package var marks: [SourceChapter]

    package init(source: String, recording: String, marks: [SourceChapter]) {
        self.source = source
        self.recording = recording
        self.marks = marks
    }
}

extension Metadata {
    /// The details that make a book complete beyond what it needs to be made (title, author,
    /// cover): few enough that every book can have them all. Not the series (many books have
    /// none) nor the language (it is set when the book is analysed).
    package static let completingDetails: [BookField] = [.narrator, .genres, .year, .description]

    /// Which of those the book has nothing for yet, in the panel's order.
    package var incompleteDetails: [BookField] {
        let missing = missingDetails(hasCover: true)
        return Self.completingDetails.filter(missing.contains)
    }

    /// The checklist's line for them: what is missing ("No reader or year"), or what it covers.
    package var detailsLine: String { Self.detailsLine(missing: incompleteDetails) }

    package static func detailsLine(missing: [BookField]) -> String {
        func listed(_ fields: [BookField]) -> String {
            let names = fields.map { $0 == .narrator ? "reader" : $0.rawValue.lowercased() }
            guard names.count > 1 else { return names.first ?? "" }
            return names.dropLast().joined(separator: ", ")
        }
        guard !missing.isEmpty else {
            let all = listed(completingDetails) + " and " + completingDetails.last!.rawValue.lowercased()
            return all.prefix(1).uppercased() + all.dropFirst()
        }
        return missing.count == 1 ? "No \(listed(missing))" : "No \(listed(missing)) or \(missing.last!.rawValue.lowercased())"
    }

    /// The details the book has nothing for yet, which Fetch Metadata's Fill Missing Only
    /// fills and nothing else. The series counts while its name, the book's number in it or
    /// its size is missing. Chapters are never among them: a book's chapters are its own.
    package func missingDetails(hasCover: Bool) -> Set<BookField> {
        func empty(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }
        var missing: Set<BookField> = []
        if empty(title) { missing.insert(.title) }
        if empty(author) { missing.insert(.author) }
        if empty(narratedBy) { missing.insert(.narrator) }
        if empty(series) || empty(seriesPosition) || empty(seriesTotal) { missing.insert(.series) }
        if realGenres.isEmpty { missing.insert(.genres) }
        if year == nil { missing.insert(.year) }
        if language == nil { missing.insert(.language) }
        if empty(description) { missing.insert(.description) }
        if !hasCover { missing.insert(.cover) }
        return missing
    }

    /// Takes a catalogue's series, its number and its size. With `onlyMissing`, a book without
    /// a series takes all three, and a book in the same-named series takes the number and
    /// size it lacks; a series named otherwise, and anything typed, is kept. Returns whether
    /// anything changed.
    @discardableResult
    package mutating func takeSeries(of result: BookResult, onlyMissing: Bool) -> Bool {
        func empty(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let name = result.series, !empty(name) else { return false }
        let before = (series, seriesPosition, seriesTotal)
        if !onlyMissing || empty(series) {
            series = name
            seriesPosition = result.seriesNumber ?? ""
            seriesTotal = result.seriesTotal ?? ""
        } else if name.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(series.trimmingCharacters(in: .whitespaces)) == .orderedSame {
            if empty(seriesPosition), let number = result.seriesNumber, !empty(number) { seriesPosition = number }
            if empty(seriesTotal), let total = result.seriesTotal, !empty(total) { seriesTotal = total }
        }
        return before != (series, seriesPosition, seriesTotal)
    }

    /// Fills the details still empty from a catalogue's book, and from what was heard where it
    /// tells about this recording (its reader, unabridged). Returns where each detail came from.
    package mutating func fill(from result: BookResult, heard: HeardOpening) -> [BookField: String] {
        func empty(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }
        var sources: [BookField: String] = [:]
        if empty(title) {
            let written = BookSuggestion.bookTitle(result.title)
            // A library's title in small letters ("The other side of night") is written as heard.
            let small = written.dropFirst().allSatisfy { !$0.isUppercase }
            if small, let said = heard.title, BookMatch.words(said) == BookMatch.words(written) { title = said } else { title = written }
            sources[.title] = result.source
        }
        if empty(author), !empty(result.author) { author = BookSuggestion.bookAuthor(result.author); sources[.author] = result.source }
        // The reader heard reads this recording; a catalogue's may read another.
        if empty(narratedBy) {
            if !heard.narrators.isEmpty { narratedBy = heard.narrator; sources[.narrator] = ChapterState.listeningSource }
            else if let reader = result.narrator, !empty(reader) { narratedBy = reader; sources[.narrator] = result.source }
        }
        if edition == nil, let heardEdition = heard.edition { edition = heardEdition }
        if takeSeries(of: result, onlyMissing: true) { sources[.series] = result.source }
        if realGenres.isEmpty, !result.genres.isEmpty { genres = result.genres; sources[.genres] = result.source }
        if year == nil, let found = result.year { year = found; sources[.year] = result.source }
        if language == nil, let found = result.language { language = found; sources[.language] = result.source }
        if empty(description), !empty(result.description) { description = result.description; sources[.description] = result.source }
        if empty(copyright), !empty(result.copyright) { copyright = result.copyright }
        addISBNs(of: result)
        return sources
    }
}
