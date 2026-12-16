import Foundation

/// The number a disc of a set says it is, before it goes on with the book ("Author, title, disc
/// ten"). Publishers of audiobooks on CD have it read at the start of every disc, and it is often
/// all that tells one disc from another: many discs carry no text, and no database knows them.
package enum SpokenDisc {
    /// How much of a disc's first track is heard for it.
    package static let seconds = 30.0

    /// What a disc is called when its number is said, by language; "CD" is known in all of them,
    /// and is all a language not listed has.
    private static let discWords: [String: [String]] = [
        "en": ["disc", "disk"], "fi": ["levy"], "sv": ["skiva"], "nb": ["plate"], "no": ["plate"], "da": ["plade"],
        "de": ["disc", "disk", "scheibe"], "nl": ["disc", "disk", "schijf"], "fr": ["disque"], "es": ["disco"], "it": ["disco"],
        "pt": ["disco"], "ca": ["disc"], "ro": ["disc", "discul"], "pl": ["płyta"], "cs": ["disk"], "sk": ["disk"], "hu": ["lemez"],
        "ru": ["диск"], "uk": ["диск"], "et": ["plaat"], "tr": ["disk"],
    ]
    /// Said between the two: "disc number three", "disque numéro trois".
    private static let numberSigns = Set(["number", "no", "nr", "nro", "nummer", "numero", "numer", "número", "numéro", "номер"].map(NumberWords.squash))
    /// How many words after the title a misheard number may begin.
    private static let afterTitle = 4
    /// Shorter words than this, put together ("cdtwo"), are too like others to be told when misheard.
    private static let shortestMisheard = 8
    /// How much better than the next number's the best one's reading must be.
    private static let margin = 2

    /// The number said in these words, from the start of a disc's first track. Small models write
    /// it in many ways ("levykymmenen", "levyy yksi toista", "Levin Elija" for "levy neljä"), so right
    /// after the book's `title` the numbers the set can have are each compared with what was heard.
    /// Only there: elsewhere a story's own words can come as near ("il dit que deux" to "disque
    /// deux"). Nil when none is said, when the set has no such disc, and when two numbers fit about
    /// as well: a wrong number is worse than none.
    package static func number(in words: [HeardWord], language: String, count: Int?, title: String = "") -> Int? {
        let code = Locale(identifier: language).language.languageCode?.identifier ?? language
        let heard = tokens(words)
        let numbers = NumberWords(language: code)
        let names = (discWords[code] ?? []).map(NumberWords.squash) + ["cd"]
        let last = max(1, min(count ?? 40, 99))
        var scores: [Int: Int] = [:]
        func note(_ number: Int, _ score: Int) { scores[number] = max(scores[number] ?? .min, score) }

        // Heard as it is said: "disc ten", "CD 10", "levykymmenen", "kymmenes levy".
        for i in heard.indices {
            for name in names where heard[i].key.hasPrefix(name) {
                let fused = String(heard[i].key.dropFirst(name.count))
                // The number is in the same breath: "levy kaksi, neljäs luku" is disc 2.
                var after = breath(heard, from: i + 1)
                if fused.isEmpty, let sign = after.first, numberSigns.contains(sign.key) { after = breath(heard, from: i + 2) }
                let said = (fused.isEmpty ? [] : [fused]) + after.map(\.text)
                // "Disque premier": as an ordinal only in the same breath ("Disc. First chapter").
                if let n = numbers.readAlone(said, from: 0) ?? (heard[i].ends ? nil : numbers.read(said, from: 0, ordinalsOnly: true)) {
                    // Past what the set has, it still counts against the others.
                    note(n.value, name.count + NumberWords.squash(said.prefix(n.count).joined()).count)
                } else if fused.isEmpty, i > 0, let n = numbers.read(heard.map(\.text), endingAt: i - 1) {
                    note(n.value, name.count + NumberWords.squash(heard[(i - n.count)..<i].map(\.text).joined()).count)
                }
            }
        }
        // Misheard, after the title: what was heard is compared with "levyyksi", "levykaksi"… letter by letter.
        let spell = NumberFormatter()
        spell.locale = Locale(identifier: code)
        spell.numberStyle = .spellOut
        let said = titleEnd(title, in: heard).map { Array(heard[$0...]) } ?? []
        for name in names where !said.isEmpty {
            for n in 1...last {
                guard let word = spell.string(from: NSNumber(value: n)) else { continue }
                let target = Array(name + NumberWords.squash(word))
                guard target.count >= shortestMisheard else { continue }
                for stretch in stretches(said, like: target, firstMayEnd: name.count + 1)
                    where stretch.from < afterTitle && stretch.letters.prefix(2) == target.prefix(2) {
                    let apart = distance(stretch.letters, target)
                    if apart <= target.count / 4 { note(n, target.count - 3 * apart) }
                }
            }
        }
        let ranked = scores.sorted { $0.value > $1.value }
        guard let best = ranked.first, (1...last).contains(best.key) else { return nil }
        if ranked.count > 1, best.value - ranked[1].value < margin { return nil }
        return best.key
    }

    /// Whether the book's title is said in these words, allowing for how it may be misheard
    /// ("harmaakorteli"); a subtitle isn't waited for.
    package static func says(_ title: String, in words: [HeardWord]) -> Bool {
        titleEnd(title, in: tokens(words)) != nil
    }

    /// Where the words go on once the title is said.
    private static func titleEnd(_ title: String, in heard: [Token]) -> Int? {
        let main = title.split(separator: ":").first.map(String.init) ?? title
        let target = Array(NumberWords.squash(main).filter { $0.isLetter || $0.isNumber })
        guard target.count >= 4 else { return nil }
        return stretches(heard, like: target, firstMayEnd: .max, acrossSentences: true)
            .map { (end: $0.end, apart: distance($0.letters, target)) }
            .filter { $0.apart <= target.count / 4 }.min { $0.apart < $1.apart }?.end
    }

    private struct Token {
        var text: String
        var key: String
        /// Punctuation follows it: what comes next is said apart.
        var ends: Bool
    }

    private static func tokens(_ words: [HeardWord]) -> [Token] {
        words.flatMap { $0.text.split(whereSeparator: \.isWhitespace) }.compactMap { part in
            let text = String(part), key = NumberWords.squash(text)
            return key.isEmpty ? nil : Token(text: text, key: key, ends: text.last.map { ".,;:!?".contains($0) } ?? false)
        }
    }

    /// The few words from `start` up to the next punctuation.
    private static func breath(_ heard: [Token], from start: Int) -> [Token] {
        var found: [Token] = []
        for token in heard.dropFirst(start).prefix(4) {
            found.append(token)
            if token.ends { break }
        }
        return found
    }

    /// The stretches of words about as long as `target`, each run together. They stop at
    /// punctuation, but for one after a first word of up to `firstMayEnd` letters ("Levy. Kolme").
    private static func stretches(_ heard: [Token], like target: [Character], firstMayEnd: Int, acrossSentences: Bool = false)
        -> [(letters: [Character], from: Int, end: Int)] {
        let slack = target.count / 4
        var found: [(letters: [Character], from: Int, end: Int)] = []
        for start in heard.indices {
            var said: [Character] = []
            for i in start..<heard.count {
                said += heard[i].key
                if said.count > target.count + slack { break }
                if said.count >= target.count - slack { found.append((said, start, i + 1)) }
                if heard[i].ends, !acrossSentences, i > start || said.count > firstMayEnd { break }
            }
        }
        return found
    }

    /// How many letters must be changed, added or left out to make one of the other.
    private static func distance(_ a: [Character], _ b: [Character]) -> Int {
        var row = Array(0...b.count)
        for (i, x) in a.enumerated() {
            var diagonal = row[0]
            row[0] = i + 1
            for (j, y) in b.enumerated() {
                let above = row[j + 1]
                row[j + 1] = min(above + 1, row[j] + 1, diagonal + (x == y ? 0 : 1))
                diagonal = above
            }
        }
        return row[b.count]
    }
}
