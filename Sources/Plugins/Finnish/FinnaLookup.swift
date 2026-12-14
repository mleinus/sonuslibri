import Foundation
import AudiobookCore

/// Finna (finna.fi), the shared catalogue of Finnish libraries, archives and museums: free,
/// with no account or key. Its audiobook records say which edition they describe (audio CDs,
/// online, Daisy), how many discs and how long it plays, who reads it, the publisher and
/// the subjects: what CD databases such as freedb don't carry. Several libraries usually hold
/// the same edition with records of different completeness (only one may name the reader),
/// so the copies of one edition are merged into one result.
package enum FinnaLookup {
    package static let api = "https://api.finna.fi/v1"
    package static let source = "Finna"

    private static let fields = ["id", "title", "nonPresenterAuthors", "presenters", "year", "physicalDescriptions",
                                 "publishers", "summary", "subjects", "genres", "languages", "images", "formats", "isbns",
                                 "titleSection", "series"]

    /// Audiobook editions matching the words, copies of one edition merged, in Finna's order.
    /// `cdOnly` asks for disc records only (and more of them): a long book's many cassette and
    /// box records would otherwise crowd its CD sets out of the answer.
    package static func search(_ query: String, cdOnly: Bool = false) async throws -> [BookResult] {
        var components = URLComponents(string: "\(api)/search")!
        let formats = cdOnly
            ? [URLQueryItem(name: "filter[]", value: #"~format:"2/Book/AudioBook/CD/""#),
               URLQueryItem(name: "filter[]", value: #"~format:"2/Book/AudioBook/Other/""#)]
            : [URLQueryItem(name: "filter[]", value: #"format:"1/Book/AudioBook/""#)]
        components.queryItems = [URLQueryItem(name: "lookfor", value: query), URLQueryItem(name: "limit", value: cdOnly ? "100" : "40")]
            + formats + fields.map { URLQueryItem(name: "field[]", value: $0) }
        guard let url = components.url else { return [] }
        let records = try await Web.json(from: url)["records"] as? [[String: Any]] ?? []
        var results = merge(records.compactMap(edition))
        // Each edition knows its book's other editions' ISBNs, for a cover when it has none.
        for i in results.indices {
            results[i].otherISBNs = results.filter { key($0.title) == key(results[i].title) && $0.author == results[i].author }
                .compactMap(\.isbn).filter { $0 != results[i].isbn }
        }
        return withSeries(results)
    }

    /// The audio CD editions (sets) of a book: the title must match, and the author's surname
    /// when one is known. Records of one set that only differ in what they fill in count as
    /// one; sets that really differ (number of discs, playing time, reader, year) stay apart
    /// so the person can say which one they have. Most complete first.
    package static func cdEditions(title: String, author: String) async throws -> [BookResult] {
        guard !BookMatch.titleKey(title).isEmpty else { return [] }
        let query = [author, title].filter { !$0.isEmpty }.joined(separator: " ")
        async let discs = search(query, cdOnly: true)
        async let all = search(query)
        // The disc records give the sets; all editions give ISBNs for covers.
        let found = (try await discs + ((try? await all) ?? []))
            .filter { BookMatch.isSameBook(title: title, author: author, as: $0) }
        // Other editions of the same book (online, MP3) usually share the cover picture.
        let others = found.compactMap(\.isbn)
        var sets = cdSets(withSeries(found))
        for i in sets.indices { sets[i].otherISBNs = others.filter { $0 != sets[i].isbn } }
        return await withTaskGroup(of: (Int, BookResult).self) { group in
            for (i, s) in sets.enumerated() { group.addTask { (i, await withCover(s)) } }
            var out = sets
            for await (i, s) in group { out[i] = s }
            return out
        }
    }

    // MARK: Covers

    /// Finna's cover service by ISBN; it has covers of many Finnish books (and their CD boxes)
    /// that no other catalogue has.
    package static func coverURL(isbn: String) -> URL? {
        URL(string: "https://www.finna.fi/Cover/Show?isbn=\(isbn)&size=large")
    }

    /// A real cover Finna has for an ISBN, with its measured size.
    package struct Cover: Sendable {
        package var url: URL
        package var isbn: String
        package var size: PixelSize?
    }

    /// Finna's real covers for the first four ISBNs, in order, stopping after `limit`. Only real
    /// covers count (see `isPlaceholder`).
    package static func covers(isbns: [String], limit: Int = 4) async -> [Cover] {
        var found: [Cover] = []
        for isbn in isbns.prefix(4) where found.count < limit {
            guard let url = coverURL(isbn: isbn), let data = try? await Web.data(from: url),
                  await !isPlaceholder(data) else { continue }
            found.append(Cover(url: url, isbn: isbn, size: ImageSize.of(data)))
        }
        return found
    }

    /// The result with a cover from its own ISBN, else from another edition's, when it has
    /// none yet.
    package static func withCover(_ result: BookResult) async -> BookResult {
        guard result.coverURL == nil,
              let cover = await covers(isbns: [result.isbn].compactMap { $0 } + result.otherISBNs, limit: 1).first else { return result }
        var withCover = result
        withCover.coverURL = cover.url
        withCover.thumbnailURL = cover.url
        withCover.coverSize = cover.size
        return withCover
    }

    /// Finna answers an ISBN it has no cover for with a picture saying "Kuva tulossa"
    /// ("picture coming") rather than "not found"; that picture is fetched once for a
    /// made-up ISBN and recognised by its bytes.
    package static func isPlaceholder(_ data: Data) async -> Bool {
        await PlaceholderCover.shared.matches(data)
    }

    private actor PlaceholderCover {
        package static let shared = PlaceholderCover()
        private var known: Data?
        package func matches(_ data: Data) async -> Bool {
            if known == nil, let url = FinnaLookup.coverURL(isbn: "9789999999991") {
                known = try? await Web.data(from: url)
            }
            return data == known || data.count < 1024
        }
    }

    /// The CD editions among results, copies of one set combined. Testable without the network.
    package static func cdSets(_ results: [BookResult]) -> [BookResult] {
        var sets: [BookResult] = []
        for r in results {
            guard let discs = r.discCount else { continue }
            // An audio CD plays at most about 80 minutes: "1 CD, 10 h" is an MP3 or Daisy disc,
            // which isn't ripped as an audio CD set.
            if let minutes = r.playMinutes, minutes > discs * 82 { continue }
            if let i = sets.firstIndex(where: { sameSet($0, r) }) { fill(&sets[i], from: r) } else { sets.append(r) }
        }
        return combineBoxes(sets).sorted { completeness($0) > completeness($1) }
    }

    /// Records of single boxes go into their whole set. A box record joins the publisher's
    /// whole-set record of the book when there is one. Otherwise the publisher's box records
    /// make the set together: each box counts its own discs (the fewest any record gives it,
    /// as "31 CD-äänilevyä, 15 CD-äänilevyä" is the set and its box 1), the boxes are added up
    /// when boxes 1…n are all known, and a total a record states wins when it is larger
    /// (Sinuhe egyptiläinen: box 1 15 + box 2 16 = the stated 31, in 2 boxes). Boxes that
    /// can't be put together (some missing) are left out when whole sets are known.
    package static func combineBoxes(_ sets: [BookResult]) -> [BookResult] {
        var out = sets.filter { $0.volume == nil }
        let wholesKnown = !out.isEmpty
        var loose: [BookResult] = []
        for box in sets where box.volume != nil {
            let parent = out.indices.filter { publisher(out[$0]) == publisher(box) && (out[$0].discCount ?? 0) >= (box.discCount ?? 0) }
                .max { (out[$0].discCount ?? 0) < (out[$1].discCount ?? 0) }
            if let parent { fill(&out[parent], from: box, asBox: true) } else { loose.append(box) }
        }
        for group in Dictionary(grouping: loose, by: publisher).values {
            var perBox: [Int: Int] = [:]
            for b in group {
                guard let n = boxNumber(b.volume), let own = b.boxDiscs ?? b.discCount else { continue }
                perBox[n] = min(perBox[n] ?? own, own)
            }
            let numbers = perBox.keys.sorted()
            let complete = !numbers.isEmpty && numbers == Array(1...numbers.count)
            let stated = group.compactMap(\.discCount).max() ?? 0
            guard complete || !wholesKnown else { continue }
            var set = group[0]
            for b in group.dropFirst() { fill(&set, from: b, asBox: true) }
            set.discCount = complete ? max(stated, perBox.values.reduce(0, +)) : stated
            if complete, numbers.count > 1 { set.boxes = numbers.count }
            set.volume = nil
            set.boxDiscs = nil
            set.edition = editionLabel(.cd, discs: set.discCount, minutes: set.playMinutes, boxes: set.boxes)
            out.append(set)
        }
        return out
    }

    /// The publisher's first word, for telling one publisher's sets from another's ("WSOY").
    private static func publisher(_ r: BookResult) -> String {
        r.copyright.replacingOccurrences(of: #"^℗\s*\d*\s*"#, with: "", options: .regularExpression)
            .lowercased().split(separator: " ").first.map(String.init) ?? ""
    }

    /// Same number of discs, and no difference in year, playing time or readers where both
    /// say. Readers agree when the lists share someone: records list them in different
    /// orders, lengths and spellings ("Karén", "Karen").
    private static func sameSet(_ a: BookResult, _ b: BookResult) -> Bool {
        func agree<T: Equatable>(_ x: T?, _ y: T?) -> Bool { x == nil || y == nil || x == y }
        func names(_ list: String?) -> Set<String>? {
            list.map { Set($0.components(separatedBy: ", ").map { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }) }
        }
        // One ISBN is one product, whatever year each library gave its record (the 15-CD
        // Tuntematon sotilas is catalogued as 1983 and as 2004 under the same ISBN).
        if let x = a.isbn, let y = b.isbn, x == y { return true }
        let readers: Bool
        if let x = names(a.narrator), let y = names(b.narrator) { readers = !x.isDisjoint(with: y) } else { readers = true }
        // Libraries date a set by different boxes or printings (2005, 2006, 2008 for one set).
        let years = a.year == nil || b.year == nil || abs(a.year! - b.year!) <= 3
        return a.discCount == b.discCount && a.volume == b.volume && years && agree(a.playMinutes, b.playMinutes) && readers
    }

    // MARK: Reading records

    /// One library record as a result. Testable without the network.
    package static func edition(_ r: [String: Any]) -> BookResult? {
        guard let id = r["id"] as? String, let fullTitle = r["title"] as? String else { return nil }
        // A record of one box of a set names the box in its title section ("Osa 2/2", "2")
        // or in the title itself ("Sinuhe egyptiläinen. Osa 2/2", "Sinuhe egyptiläinen 2 : …").
        let section = (r["titleSection"] as? String)?.trimmingCharacters(in: CharacterSet(charactersIn: " /.:,")) ?? ""
        let boxInTitle = fullTitle.range(of: #"(?i)\bosa\s*\d"#, options: .regularExpression) != nil
        let volume = !section.isEmpty ? section : (boxInTitle ? fullTitle : nil)
        let title = volume == nil ? mainTitle(fullTitle) : withoutVolume(mainTitle(fullTitle))
        guard !title.isEmpty else { return nil }
        let people = r["nonPresenterAuthors"] as? [[String: Any]] ?? []
        let presenters = (r["presenters"] as? [String: Any])?["presenters"] as? [[String: Any]] ?? []
        let persons = people.filter { ($0["type"] as? String) != "Corporate Name" }
        var authors = persons.filter { !isReader($0["role"] as? String) }.compactMap { ($0["name"] as? String).map(personName) }
        var readers = (presenters + people).filter { isReader($0["role"] as? String) }
            .compactMap { ($0["name"] as? String).map(personName) }
        // Some search answers leave out every role ("Vuorela, Aarni", "Rinne, Toivo"); in an
        // audiobook record the writer comes first and the people after are its readers.
        if readers.isEmpty, authors.count > 1, persons.allSatisfy({ ($0["role"] as? String) == nil }) {
            readers = Array(authors.dropFirst())
            authors = [authors[0]]
        }
        let physical = (r["physicalDescriptions"] as? [String] ?? []).joined(separator: " ")
        let format = ((r["formats"] as? [[String: Any]])?.last?["value"] as? String) ?? ""
        let kind = Kind(format: format, physical: physical)
        let year = BookLookup.year(in: r["year"] as? String)
        let publisher = (r["publishers"] as? [String])?.first?.trimmingCharacters(in: CharacterSet(charactersIn: " ,.:;"))
        let language = (r["languages"] as? [String])?.first.flatMap(BookLanguage.code(from:))
        let summary = (r["summary"] as? [String] ?? []).map(BookLookup.plainText).filter { !$0.isEmpty }.joined(separator: "\n\n")
        let subjects = (r["subjects"] as? [[String]] ?? []).compactMap { $0.count == 1 ? $0[0] : nil }
        let cover = (r["images"] as? [String])?.first.flatMap { path in
            URL(string: path.hasPrefix("/") ? "https://api.finna.fi" + path : path)
        }
        var result = BookResult(
            id: "finna-\(id)", source: source, title: title, author: Array(NSOrderedSet(array: authors)).compactMap { $0 as? String }.joined(separator: ", "),
            narrator: readers.isEmpty ? nil : Array(NSOrderedSet(array: readers)).compactMap { $0 as? String }.joined(separator: ", "),
            year: year, genres: genres(r["genres"] as? [String] ?? [], subjects: subjects),
            description: summary,
            copyright: [year.map { "℗ \($0)" }, publisher].compactMap { $0 }.joined(separator: " ").replacingOccurrences(of: "^℗ \\d+$", with: "", options: .regularExpression),
            coverURL: cover, thumbnailURL: cover)
        result.language = language
        let isbns = r["isbns"] as? [String] ?? []
        result.isbn = isbns.lazy.compactMap(ISBN.normalized).first
        // Disc ranges also hide in the title section and ISBN notes ("CD 16-31", "CDlevyt 1-31").
        let described = ([physical, section] + isbns).joined(separator: " ")
        result.discCount = kind == .cd ? discCount(described) : nil
        result.boxes = kind == .cd ? boxes(physical) : nil
        result.volume = volume
        result.boxDiscs = volume == nil || kind != .cd ? nil : firstDiscCount(physical)
        result.playMinutes = minutes(physical)
        result.edition = editionLabel(kind, discs: result.discCount, minutes: result.playMinutes, boxes: result.boxes)
        if let (name, number) = series(r["series"]) { result.series = name; result.seriesNumber = number }
        return result.withoutListAsSeries
    }

    /// A record's series and the book's number in it: `[{"name": "Elsa Brink", "additional":
    /// "5"}]`, which some libraries write in brackets ("[Elsa Brink]", "[5]."). Only a
    /// numbered series counts: one without a number is nearly always a publisher's list
    /// ("WSOY äänikirja"), which isn't a series the book belongs to.
    package static func series(_ value: Any?) -> (name: String, number: String)? {
        let untidy = CharacterSet(charactersIn: "[]().,;: ")
        for entry in value as? [[String: Any]] ?? [] {
            guard let name = (entry["name"] as? String)?.trimmingCharacters(in: untidy), !name.isEmpty,
                  let additional = entry["additional"] as? String,
                  let found = additional.range(of: #"\d+([.,]\d+)?"#, options: .regularExpression) else { continue }
            return (name, additional[found].replacingOccurrences(of: ",", with: "."))
        }
        return nil
    }

    /// Many records of a book leave its series out (the CD set's often does, where the online
    /// edition's has it): every edition of the book gets the series one of them gives.
    package static func withSeries(_ results: [BookResult]) -> [BookResult] {
        results.map { r in
            guard r.series == nil, let known = results.first(where: {
                $0.series != nil && BookMatch.isSameBook(title: r.title, author: r.author, as: $0)
            }) else { return r }
            var with = r
            with.series = known.series
            with.seriesNumber = known.seriesNumber
            return with
        }
    }

    package enum Kind {
        case cd, online, daisy, mp3, cassette, other
        package init(format: String, physical: String) {
            let p = physical.lowercased()
            // Some cassette editions are filed as CDs ("6 äänikasettia" under AudioBook/CD).
            if p.contains("kasett") || p.contains("c-kas") || p.contains("kassett") || p.contains("cassette") { self = .cassette }
            else if format.contains("/CD/") { self = .cd }
            else if format.contains("/Online/") { self = .online }
            else if format.contains("/Daisy/") || p.contains("daisy") { self = .daisy }
            else if p.contains("cd-rom") || p.contains("mp3") { self = .mp3 }
            else if p.range(of: #"\d+\s*(cd|ääni|audio|ljud)"#, options: .regularExpression) != nil { self = .cd }
            else { self = .other }
        }
    }

    /// "11 CD-äänilevyä (13 h 41 min)", "2 CD-skivor", "10 audio discs" → the number of discs.
    /// A set in boxes is described in many ways, so the highest disc number given counts:
    /// "31 CD-äänilevyä, 15 CD-äänilevyä" (the set and this box), "16 CD-levyä (16-31)",
    /// "Osa 2/2 CD 16-31", "15 cd-äänilevyä yht., (tässä kotelossa 9-15)". Cassettes
    /// ("6 äänikasettia") aren't discs.
    package static func discCount(_ text: String) -> Int? {
        let t = text.lowercased()
        let patterns = [#"(\d+)\s*(?:x\s*)?(?:cd|äänilevy|audio\s*dis|ljudskiv|compact\s*dis)"#,   // 31 CD-äänilevyä
                        #"cd[a-zäö-]*\s*\d+\s*[-–]\s*(\d+)"#,                                     // CD 16-31, CDlevyt 1-31
                        #"\d+\s*[-–]\s*(\d+)\s*cd"#,                                              // 9-15 cd
                        #"(?:levyä|levy|kotelossa)\s*\(?\s*\d+\s*[-–]\s*(\d+)"#]                   // (16-31), kotelossa 9-15
        var found: [Int] = []
        for pattern in patterns {
            guard let re = try? NSRegularExpression(pattern: pattern) else { continue }
            for m in re.matches(in: t, range: NSRange(t.startIndex..., in: t)) {
                if let r = Range(m.range(at: 1), in: t), let n = Int(t[r]), n > 0, n < 200 { found.append(n) }
            }
        }
        return found.max()
    }

    /// The first disc count written ("2 CD-äänilevyä (47, 42 min) 22 CD-äänilevyä…" → 2).
    package static func firstDiscCount(_ physical: String) -> Int? {
        let t = physical.lowercased()
        guard let r = t.range(of: #"(\d+)\s*(?:x\s*)?(?:cd|äänilevy|audio\s*dis|ljudskiv|compact\s*dis)"#, options: .regularExpression) else { return nil }
        return Int(t[r].prefix { $0.isNumber })
    }

    /// Which box a record describes: "Osa 2/2" → 2, "2, jaksot 7-12/22" → 2; nil when it can't
    /// be told ("Iii, 5: Kuoleman talo").
    package static func boxNumber(_ volume: String?) -> Int? {
        guard let v = volume?.lowercased() else { return nil }
        for pattern in [#"osa\s*(\d+)"#, #"^\s*(\d+)"#] {
            if let re = try? NSRegularExpression(pattern: pattern),
               let m = re.firstMatch(in: v, range: NSRange(v.startIndex..., in: v)),
               let r = Range(m.range(at: 1), in: v) { return Int(v[r]) }
        }
        return nil
    }

    /// "31 CD-äänilevyä kahdessa kotelossa" → 2; "22 cd-äänilevyä 11 pahvikotelossa" → 11.
    package static func boxes(_ physical: String) -> Int? {
        let t = physical.lowercased()
        let words = ["kahdessa": 2, "kolmessa": 3, "neljässä": 4, "viidessä": 5]
        guard let re = try? NSRegularExpression(pattern: #"(\d+|kahdessa|kolmessa|neljässä|viidessä)\s*(?:pahvi|muovi)?kotelo"#),
              let m = re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
              let r = Range(m.range(at: 1), in: t) else { return nil }
        let n = Int(t[r]) ?? words[String(t[r])] ?? 0
        return n > 1 ? n : nil
    }

    /// "Sinuhe egyptiläinen. Osa 2/2" → "Sinuhe egyptiläinen"; "Sinuhe egyptiläinen 2" → the same.
    package static func withoutVolume(_ title: String) -> String {
        title.replacingOccurrences(of: #"(?i)[\s.,:]*(?:osa\s*)?\d+(?:\s*/\s*\d+)?\s*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ".,:")))
    }

    /// "(13 h 41 min)", "[12 t 49 min]", "11 t 13 min." → minutes.
    package static func minutes(_ physical: String) -> Int? {
        guard let re = try? NSRegularExpression(pattern: #"(\d+)\s*(?:h|t|tim)\.?\s*(\d+)\s*min"#, options: .caseInsensitive),
              let m = re.firstMatch(in: physical, range: NSRange(physical.startIndex..., in: physical)),
              let h = Range(m.range(at: 1), in: physical).flatMap({ Int(physical[$0]) }),
              let min = Range(m.range(at: 2), in: physical).flatMap({ Int(physical[$0]) }) else { return nil }
        return h * 60 + min
    }

    package static func editionLabel(_ kind: Kind, discs: Int?, minutes: Int?, boxes: Int? = nil) -> String? {
        let what: String?
        switch kind {
        case .cd:
            let cds = discs.map { $0 == 1 ? "1 CD" : "\($0) CDs" } ?? "Audio CDs"
            what = boxes.map { "\(cds) in \($0) boxes" } ?? cds
        case .online: what = "Online"
        case .daisy: what = "Daisy"
        case .mp3: what = "MP3 CD"
        case .cassette: what = "Cassettes"
        case .other: what = nil
        }
        let time = minutes.map(Format.playTime)
        let parts = [what, time].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// "Myrskylyhty / romaani : Daisy-äänikirja" → "Myrskylyhty"; "Vedenjakaja : romaani" → "Vedenjakaja";
    /// "Tuntematon sotilas [Äänite]. / Osa 1 /." → "Tuntematon sotilas" (libraries mark
    /// recordings with "[Äänite]").
    package static func mainTitle(_ title: String) -> String {
        let unmarked = title.replacingOccurrences(of: #"\s*\[[^\]]*\]"#, with: "", options: .regularExpression)
        let beforeSlash = unmarked.components(separatedBy: " / ").first ?? unmarked
        return (beforeSlash.components(separatedBy: " : ").first ?? beforeSlash)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
    }

    /// "Vuorela, Aarni" → "Aarni Vuorela"; "Rinne, Toivo," → "Toivo Rinne".
    package static func personName(_ name: String) -> String {
        let parts = name.trimmingCharacters(in: CharacterSet(charactersIn: " ,.")).components(separatedBy: ", ")
        guard parts.count == 2 else { return parts.joined(separator: ", ") }
        return "\(parts[1]) \(parts[0])"
    }

    /// Reader roles as libraries write them (Finnish, Swedish, English, abbreviated or not).
    package static func isReader(_ role: String?) -> Bool {
        guard let role = role?.lowercased() else { return false }
        return ["esittäjä", "lukija", "esitt", "uppläsare", "inläsare", "narrator", "reader", "nrt"].contains { role.hasPrefix($0) }
    }

    /// Library genre terms (Finnish), plus genre-like subjects when the record has none. Terms
    /// that only say "novel", "fiction" or "audiobook" are left out.
    package static func genres(_ genres: [String], subjects: [String]) -> [String] {
        let generic: Set<String> = ["romaanit", "kaunokirjallisuus", "äänikirjat", "romaanisovitukset", "kertomukset",
                                    "suomenkielinen kirjallisuus", "kotimainen kaunokirjallisuus", "romaner", "skönlitteratur", "ljudböcker",
                                    "talböcker", "översättningar", "käännökset", "lukemisesteisten äänikirjat",
                                    "faksimil", "faksimile", "näköispainokset", "finsk litteratur", "suomalainen kirjallisuus"]
        let genreLike = ["romaan", "kirjallisuus", "novell", "dekkar", "jännitys", "fantasia", "elämäkert", "runo"]
        let candidates = genres.isEmpty ? subjects.filter { s in genreLike.contains { s.lowercased().contains($0) } } : genres
        return BookLookup.tidyGenres(candidates.filter { !generic.contains($0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) })
    }

    // MARK: Merging copies of one edition

    /// Title in comparable form: lower case, letters and digits only.
    package static func key(_ title: String) -> String {
        mainTitle(title).lowercased().filter { $0.isLetter || $0.isNumber }
    }

    package static func merge(_ copies: [BookResult]) -> [BookResult] {
        var order: [String] = []
        var merged: [String: BookResult] = [:]
        for copy in copies {
            let k = [key(copy.title), copy.author.lowercased(), copy.year.map(String.init) ?? "", copy.edition ?? ""].joined(separator: "|")
            if merged[k] == nil { order.append(k); merged[k] = copy } else { fill(&merged[k]!, from: copy) }
        }
        return order.compactMap { merged[$0] }
    }

    /// Fills what one record of an edition leaves out from another record of it. A box's
    /// record only lends its details; the whole set keeps its own number of discs.
    private static func fill(_ into: inout BookResult, from copy: BookResult, asBox: Bool = false) {
        if !asBox, let discs = copy.discCount, discs > (into.discCount ?? 0) { into.discCount = discs }
        if let boxes = copy.boxes, boxes > (into.boxes ?? 0) { into.boxes = boxes }
        // A box's playing time is only the box's (16 CDs, 20 h of a 31-CD set).
        if !asBox, into.playMinutes == nil { into.playMinutes = copy.playMinutes }
        if into.discCount != nil {
            into.edition = editionLabel(.cd, discs: into.discCount, minutes: into.playMinutes, boxes: into.boxes)
        }
        if into.narrator == nil { into.narrator = copy.narrator }
        if into.description.isEmpty { into.description = copy.description }
        if into.copyright.isEmpty { into.copyright = copy.copyright }
        if into.coverURL == nil { into.coverURL = copy.coverURL; into.thumbnailURL = copy.thumbnailURL }
        if into.language == nil { into.language = copy.language }
        if into.year == nil { into.year = copy.year }
        if into.isbn == nil { into.isbn = copy.isbn }
        if into.series == nil { into.series = copy.series; into.seriesNumber = copy.seriesNumber }
        for g in copy.genres where !into.genres.contains(g) && into.genres.count < 4 { into.genres.append(g) }
    }

    private static func completeness(_ r: BookResult) -> Int {
        [r.narrator != nil, !r.description.isEmpty, !r.copyright.isEmpty, r.coverURL != nil, !r.genres.isEmpty].filter { $0 }.count
    }
}
