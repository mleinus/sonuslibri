import Foundation

/// One line of a chapter comparison: the book's chapter, the catalogue's, or both side by side.
package struct ChapterMatch: Hashable, Sendable {
    /// Index into the book's chapters; nil when only the catalogue has this chapter.
    package var ours: Int?
    /// Index into the catalogue's chapters; nil when only the book has this chapter.
    package var theirs: Int?
    /// The catalogue's start less the book's, in seconds, when both are there.
    package var offset: Double?
    /// Both names say the same, ignoring case, accents and punctuation.
    package var sameName: Bool

    package init(ours: Int?, theirs: Int?, offset: Double?, sameName: Bool) {
        self.ours = ours
        self.theirs = theirs
        self.offset = offset
        self.sameName = sameName
    }
}

/// How a catalogue's chapter list (AudioSilo's) lines up with the book's own chapters, so the
/// two can be read side by side before one is used: which chapters start at the same place,
/// how far apart the others are, and which names differ.
package enum ChapterComparison {
    /// Two starts this close (in seconds) are the same chapter break. Recordings of one edition
    /// put a break a few seconds apart; different chapters are minutes apart.
    package static let tolerance = 15.0

    /// The lines of the comparison. By time (`inOrder` off), chapters pair up when they start
    /// within `tolerance` of each other, and a chapter with no partner gets a line of its own,
    /// in the order the book plays. In order (for names only), the first pairs with the first,
    /// the second with the second, and the longer list's rest stand alone.
    package static func compare(ours: [SourceChapter], theirs: [SourceChapter], inOrder: Bool) -> [ChapterMatch] {
        func pair(_ i: Int, _ j: Int) -> ChapterMatch {
            ChapterMatch(ours: i, theirs: j, offset: theirs[j].start - ours[i].start,
                         sameName: sameName(ours[i].title, theirs[j].title))
        }
        if inOrder {
            let both = min(ours.count, theirs.count)
            var lines: [ChapterMatch] = (0..<both).map { pair($0, $0) }
            for k in both..<ours.count { lines.append(ChapterMatch(ours: k, theirs: nil, offset: nil, sameName: false)) }
            for k in both..<theirs.count { lines.append(ChapterMatch(ours: nil, theirs: k, offset: nil, sameName: false)) }
            return lines
        }
        var lines: [ChapterMatch] = []
        var i = 0, j = 0
        while i < ours.count || j < theirs.count {
            if i < ours.count, j < theirs.count {
                let gap = theirs[j].start - ours[i].start
                if abs(gap) <= tolerance {
                    lines.append(pair(i, j))
                    i += 1
                    j += 1
                } else if gap < 0 {
                    lines.append(ChapterMatch(ours: nil, theirs: j, offset: nil, sameName: false))
                    j += 1
                } else {
                    lines.append(ChapterMatch(ours: i, theirs: nil, offset: nil, sameName: false))
                    i += 1
                }
            } else if i < ours.count {
                lines.append(ChapterMatch(ours: i, theirs: nil, offset: nil, sameName: false))
                i += 1
            } else {
                lines.append(ChapterMatch(ours: nil, theirs: j, offset: nil, sameName: false))
                j += 1
            }
        }
        return lines
    }

    /// A sentence on how well the lists agree: "12 of 14 chapters start within 15 s of yours ·
    /// 9 names match · 2 only in AudioSilo".
    package static func summary(_ lines: [ChapterMatch], source: String, inOrder: Bool) -> String {
        let paired = lines.filter { $0.ours != nil && $0.theirs != nil }
        let theirCount = lines.filter { $0.theirs != nil }.count
        var parts: [String] = []
        if inOrder {
            parts.append("\(paired.count) of \(theirCount) names go on your chapters in order")
        } else {
            parts.append("\(paired.count) of \(theirCount) chapters start within \(Int(tolerance)) s of yours")
        }
        let same = paired.filter(\.sameName).count
        parts.append(same == 1 ? "1 name matches" : "\(same) names match")
        let onlyTheirs = lines.filter { $0.ours == nil }.count, onlyOurs = lines.filter { $0.theirs == nil }.count
        if onlyTheirs > 0 { parts.append("\(onlyTheirs) only in \(source)") }
        if onlyOurs > 0 { parts.append("\(onlyOurs) only in yours") }
        return parts.joined(separator: " · ")
    }

    /// The chapters of each list that don't line up with the other: no chapter of the other
    /// starts within `tolerance` of it, or the one that does runs on more than `tolerance`
    /// longer or shorter. Drawn in another colour on the chapter bars.
    package static func offTimes(ours: [SourceChapter], theirs: [SourceChapter]) -> (ours: Set<Int>, theirs: Set<Int>) {
        var offOurs: Set<Int> = [], offTheirs: Set<Int> = []
        for line in compare(ours: ours, theirs: theirs, inOrder: false) {
            switch (line.ours, line.theirs) {
            case let (i?, j?):
                if abs(ours[i].duration - theirs[j].duration) > tolerance {
                    offOurs.insert(i)
                    offTheirs.insert(j)
                }
            case let (i?, nil): offOurs.insert(i)
            case let (nil, j?): offTheirs.insert(j)
            case (nil, nil): break
            }
        }
        return (offOurs, offTheirs)
    }

    /// Where in the book a chapter only the catalogue has starts (line `index` of a comparison
    /// by time): its start in the catalogue, moved by as much as the nearest paired chapter
    /// before it is apart (after it, when none is before), as recordings drift a little.
    package static func startInBook(ofLine index: Int, in lines: [ChapterMatch], theirs: [SourceChapter]) -> Double? {
        guard lines.indices.contains(index), lines[index].ours == nil, let j = lines[index].theirs else { return nil }
        let nearest = lines[..<index].last { $0.offset != nil } ?? lines[(index + 1)...].first { $0.offset != nil }
        return max(0, theirs[j].start - (nearest?.offset ?? 0))
    }

    /// Chapter `j` of the catalogue's list as it would be added to the book: its name, and
    /// where it starts in the book (`startInBook`), worked out from the book's chapters as they
    /// are now. nil when the book has it already.
    package static func missing(_ j: Int, ours: [SourceChapter], theirs: [SourceChapter]) -> SourceChapter? {
        let lines = compare(ours: ours, theirs: theirs, inOrder: false)
        guard let index = lines.firstIndex(where: { $0.theirs == j && $0.ours == nil }),
              let start = startInBook(ofLine: index, in: lines, theirs: theirs) else { return nil }
        return SourceChapter(title: theirs[j].title, start: start, duration: theirs[j].duration)
    }

    /// The book's chapters on its own timeline, as a catalogue list is.
    package static func timeline(_ chapters: [Chapter]) -> [SourceChapter] {
        var start = 0.0
        return chapters.map { chapter in
            defer { start += chapter.duration }
            return SourceChapter(title: chapter.name, start: start, duration: chapter.duration)
        }
    }

    /// Names compared as a reader would: case, accents, punctuation and spacing don't count.
    package static func sameName(_ a: String, _ b: String) -> Bool {
        func plain(_ s: String) -> String {
            s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
                .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
        }
        return plain(a) == plain(b)
    }
}
