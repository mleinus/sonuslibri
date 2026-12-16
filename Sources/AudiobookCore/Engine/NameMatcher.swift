import Foundation

/// Tells which known name a misheard one most likely is ("Steeven Kink" → "Stephen King"):
/// speech recognition gets ordinary words right and names often wrong, but close in sound.
/// Names are compared word by word, by their letters and by their consonants (which survive
/// mishearing better than vowels), and a name is only suggested when it is clearly the closest.
/// Different people's names are often as alike in sound as that, so sound decides only among the
/// authors of the very book heard; elsewhere the letters must agree.
package enum NameMatcher {
    /// How alike two names must be (0…1) among the few authors a catalogue gives for the very
    /// title heard.
    package static let sameTitle = 0.55
    /// The same by their letters, for the readers it gives: another edition has another reader.
    package static let sameTitleReader = 0.7
    /// And by their letters among names seen with other books: a letter or so wrong.
    package static let otherBooks = 0.9

    /// The known name `heard` most likely is, written as it is known; nil when it is none of
    /// them, or already written exactly so.
    package static func closest(to heard: String, among known: [String], atLeast threshold: Double, byLetters: Bool = false) -> String? {
        let name = words(heard)
        guard !name.isEmpty else { return nil }
        var best: (name: String, score: Double)?
        var second = 0.0
        var seen = Set<String>()
        for candidate in known where seen.insert(candidate.lowercased()).inserted {
            let score = likeness(name, words(candidate), byLetters: byLetters)
            if score > (best?.score ?? 0) {
                second = best?.score ?? 0
                best = (candidate, score)
            } else if score > second {
                second = score
            }
        }
        guard let best, best.score >= threshold, best.name != heard else { return nil }
        // Two known names about as close: no telling which was meant.
        if best.score < 0.999, best.score - second < 0.04 { return nil }
        return best.name
    }

    /// The name seen with another book that `heard` is, but for a letter or so.
    package static func misspelt(_ heard: String, among known: [String]) -> String? {
        closest(to: heard, among: known, atLeast: otherBooks, byLetters: true)
    }

    /// How alike two names are, 0…1.
    package static func likeness(_ a: String, _ b: String) -> Double { likeness(words(a), words(b)) }

    /// The names in "Marian T. Holloway, Owen Garrity & Colin Avery", one by one.
    package static func people(in text: String) -> [String] {
        text.replacingOccurrences(of: " & ", with: ", ").replacingOccurrences(of: " and ", with: ", ")
            .replacingOccurrences(of: ";", with: ",")
            .components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// A name's words in small letters without accents; initials ("S.") are left out, as they
    /// are heard or not by chance.
    private static func words(_ name: String) -> [String] {
        let all = name.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
        let full = all.filter { $0.count > 1 }
        return full.isEmpty ? all : full
    }

    private static func likeness(_ a: [String], _ b: [String], byLetters: Bool = false) -> Double {
        guard !a.isEmpty, a.count == b.count else { return 0 }
        var sum = 0.0
        for (x, y) in zip(a, b) {
            let letters = ratio(Array(x), Array(y))
            let word = byLetters ? letters : max(letters, ratio(Array(sound(x)), Array(sound(y))) * 0.95)
            // One word quite unlike spoils the name, however alike the others are.
            if word < 0.4 { return 0 }
            sum += word
        }
        return sum / Double(a.count)
    }

    /// A word's consonants, with those that sound alike made the same ("ph" and "v" as "f",
    /// "c", "g" and "q" as "k", "z" as "s") and doubled ones once.
    static func sound(_ word: String) -> String {
        var out: [Character] = []
        let text = word.replacingOccurrences(of: "ph", with: "f").replacingOccurrences(of: "ck", with: "k")
            .replacingOccurrences(of: "x", with: "ks")
        for (i, letter) in text.enumerated() {
            let key: Character?
            switch letter {
            case "a", "e", "i", "o", "u", "y", "h": key = i == 0 ? "a" : nil
            case "b", "p": key = "p"
            case "d", "t": key = "t"
            case "c", "g", "k", "q": key = "k"
            case "f", "v", "w": key = "f"
            case "s", "z": key = "s"
            case "m", "n": key = "n"
            case "j": key = "j"
            default: key = letter
            }
            if let key, out.last != key { out.append(key) }
        }
        return String(out)
    }

    /// 1 for the same letters, less by each letter to change, add or drop.
    static func ratio(_ a: [Character], _ b: [Character]) -> Double {
        guard !a.isEmpty, !b.isEmpty else { return a.isEmpty && b.isEmpty ? 1 : 0 }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var previous = row[0]
            row[0] = i
            for j in 1...b.count {
                let above = row[j]
                row[j] = min(above + 1, row[j - 1] + 1, previous + (a[i - 1] == b[j - 1] ? 0 : 1))
                previous = above
            }
        }
        return 1 - Double(row[b.count]) / Double(max(a.count, b.count))
    }
}

/// The names of authors and readers the app has seen written properly (in the catalogues), kept
/// in the library's `names.json` so a misheard name can be put right from them later, also for
/// books no longer in the library. The library's own books are added to them when asked.
package struct KnownNames: Codable, Equatable {
    package var authors: [String] = []
    package var narrators: [String] = []

    package init() {}

    /// Adds the names not yet known; says whether any were new.
    @discardableResult
    package mutating func remember(authors more: [String] = [], narrators readers: [String] = []) -> Bool {
        func add(_ names: [String], to list: inout [String]) -> Bool {
            var added = false
            for name in names.map({ $0.trimmingCharacters(in: .whitespaces) }) where name.split(separator: " ").count >= 2 {
                if !list.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                    list.append(name)
                    added = true
                }
            }
            return added
        }
        let a = add(more, to: &authors), n = add(readers, to: &narrators)
        return a || n
    }
}

extension Library {
    package static let namesFile = "names.json"

    package func readNames() -> KnownNames {
        (try? Data(contentsOf: staging.appendingPathComponent(Self.namesFile)))
            .flatMap { try? JSONDecoder().decode(KnownNames.self, from: $0) } ?? KnownNames()
    }

    package func writeNames(_ names: KnownNames) throws {
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(names).write(to: staging.appendingPathComponent(Self.namesFile), options: .atomic)
    }
}
