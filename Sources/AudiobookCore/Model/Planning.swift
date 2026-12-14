import Foundation

/// A piece of one file placed in a part.
package struct PartSegment: Hashable {
    package var file: AudioFile
    package var start: Double
    package var duration: Double

    package init(file: AudioFile, start: Double, duration: Double) {
        self.file = file
        self.start = start
        self.duration = duration
    }
}

/// A chapter marker inside one part.
package struct PartChapter: Hashable {
    package var chapterIndex: Int
    package var title: String
    package var start: Double
    package var duration: Double
    package var artName: String?

    package init(chapterIndex: Int, title: String, start: Double, duration: Double, artName: String? = nil) {
        self.chapterIndex = chapterIndex
        self.title = title
        self.start = start
        self.duration = duration
        self.artName = artName
    }
}

package struct PartPlan: Hashable {
    package var index: Int
    package var segments: [PartSegment]
    package var chapters: [PartChapter]
    /// Where the part starts on the whole book's timeline.
    package var start: Double = 0
    /// For One File per Chapter: the chapter it holds and which piece of it (1-based) when a
    /// chapter is longer than one part can be; 0 when the chapter fits in one part.
    package var perChapterIndex: Int?
    package var chunk = 0
    package var duration: Double { segments.reduce(0) { $0 + $1.duration } }

    package init(index: Int, segments: [PartSegment], chapters: [PartChapter], start: Double = 0, perChapterIndex: Int? = nil, chunk: Int = 0) {
        self.index = index
        self.segments = segments
        self.chapters = chapters
        self.start = start
        self.perChapterIndex = perChapterIndex
        self.chunk = chunk
    }
}

/// Splitting a book into parts (files). Parts are time ranges over the whole book; the files
/// and chapter markers inside each are then cut to them.
///
/// The book is made into the number of parts its options give (`AudiobookOptions.partsToMake`:
/// the count chosen on the Parts slider, else one its length gives, never fewer than the longest
/// part every player can take allows). Split at File Ends and Split at Chapter Ends make them as
/// even as their cut points let them be, cutting inside a file or chapter only when it is longer
/// than a part can be; Equal Parts cuts anywhere, into exactly equal parts; One File per Chapter
/// makes a part of each chapter, in equal pieces when one is too long for a file.
package enum PartPlanner {
    /// Pieces shorter than this many seconds aren't made: they are rounding between lengths.
    package static let slack = 0.01

    /// The whole book as one part, however long (a trial of how long one file can be).
    package static func whole(chapters: [Chapter]) -> [PartPlan] {
        let timeline = Timeline(chapters: chapters.filter { !$0.files.isEmpty })
        guard timeline.total > slack else { return [] }
        return [timeline.cut(index: 0, start: 0, end: timeline.total)]
    }

    package static func plan(chapters: [Chapter], options: AudiobookOptions) -> [PartPlan] {
        let chapters = chapters.filter { !$0.files.isEmpty }
        let timeline = Timeline(chapters: chapters)
        let total = timeline.total
        guard total > slack else { return [] }
        let longest = options.maximumPartSeconds(for: chapters)
        let count = options.partsToMake(seconds: total, longest: longest)
        var ranges: [(start: Double, end: Double, chapter: Int?, piece: Int)] = []

        switch options.partStyle {
        case .betweenFiles, .betweenChapters:
            let ends = options.partStyle == .betweenFiles ? timeline.fileEnds : timeline.chapterEnds
            var inside = evenCuts(into: count, at: ends, total: total, longest: longest)
            if options.partStyle == .betweenFiles {
                inside = onChapterStarts(inside, chapterEnds: timeline.chapterEnds, total: total, longest: longest)
            }
            let cuts = [0] + inside + [total]
            ranges = zip(cuts, cuts.dropFirst()).map { ($0, $1, nil, 0) }
        case .equalLength:
            let each = total / Double(count)
            for k in 0..<count { ranges.append((each * Double(k), k == count - 1 ? total : each * Double(k + 1), nil, 0)) }
        case .perChapter:
            for (i, start) in timeline.chapterStarts.enumerated() {
                let length = timeline.chapterEnds[i] - start
                guard length > slack else { continue }
                let pieces = partsNeeded(length, longest)
                let each = length / Double(pieces)
                for k in 0..<pieces {
                    let end: Double = k == pieces - 1 ? start + length : start + each * Double(k + 1)
                    ranges.append((start + each * Double(k), end, i, pieces > 1 ? k + 1 : 0))
                }
            }
        }
        return ranges.enumerated().map { i, r in
            var plan = timeline.cut(index: i, start: r.start, end: r.end)
            plan.perChapterIndex = r.chapter
            plan.chunk = r.piece
            return plan
        }
    }

    /// How many parts of at most `limit` seconds a length takes.
    private static func partsNeeded(_ length: Double, _ limit: Double) -> Int {
        max(1, Int((length / limit - 1e-9).rounded(.up)))
    }

    /// Where to cut a book into `count` parts, none longer than `longest`, as even as possible.
    /// Cuts fall on `ends` (file or chapter ends), or anywhere inside a stretch between two ends
    /// that is half again as long as an even part (`tooLong`), or longer than a part can be: a
    /// 16 hour book in one file still becomes two parts, while a file a little longer than half
    /// the book is kept whole. With fewer places to cut than parts asked for, the book gets as
    /// many as it can; when the ends are too far apart for `count`, it gets more.
    ///
    /// First the shortest longest part `count` parts can have (a binary search on it, as the
    /// fewest parts under a limit are found by always cutting as late as allowed); then each cut
    /// at the allowed point nearest to an even split of what is left, as long as the rest still fits.
    package static func evenCuts(into count: Int, at ends: [Double], total: Double, longest: Double) -> [Double] {
        guard count > 1, longest > 0, total > slack else { return [] }
        let points = CutPoints(ends: ends, total: total, target: tooLong(count: count, total: total, longest: longest))
        guard let fewest = points.parts(from: 0, limit: longest) else { return [] }
        let count = max(count, fewest)
        var low = total / Double(count), high = longest
        for _ in 0..<60 where high - low > 0.001 {
            let mid = (low + high) / 2
            if let n = points.parts(from: 0, limit: mid), n <= count { high = mid } else { low = mid }
        }
        let limit = high
        var cuts: [Double] = []
        var previous = 0.0
        for left in stride(from: count, to: 1, by: -1) {
            let even = previous + (total - previous) / Double(left)
            let fits = points.candidates(after: previous, upTo: previous + limit, near: even).filter { c in
                points.parts(from: c, limit: limit).map { $0 <= left - 1 } ?? false
            }
            guard let cut = fits.min(by: { abs($0 - even) < abs($1 - even) }) else { break }
            cuts.append(cut)
            previous = cut
        }
        return cuts
    }

    /// Cuts between files moved onto a chapter start nearby, so the next part begins with its
    /// chapter: a disc's track often ends half a minute before the reader starts the next chapter,
    /// and a player slow to go from one part to the next would start that chapter in the wrong
    /// file. A cut moves at most a fifth of an even part (at least 10 minutes), to the chapter
    /// start nearest it, and only while the parts on both sides still fit; with no chapter start
    /// that near (chapters far apart) it stays where it was.
    package static func onChapterStarts(_ cuts: [Double], chapterEnds: [Double], total: Double, longest: Double) -> [Double] {
        let starts = chapterEnds.filter { $0 > slack && $0 < total - slack }
        guard !cuts.isEmpty, !starts.isEmpty else { return cuts }
        let reach = max(600, total / Double(cuts.count + 1) / 5)
        var moved = cuts
        for i in moved.indices {
            let cut = moved[i]
            if starts.contains(where: { abs($0 - cut) <= slack }) { continue }
            let before = i == 0 ? 0 : moved[i - 1], after = i == moved.count - 1 ? total : moved[i + 1]
            let fits = starts.filter { start in
                abs(start - cut) <= reach && start > before + slack && start < after - slack
                    && start - before <= longest + 1e-9 && after - start <= longest + 1e-9
            }
            if let nearest = fits.min(by: { abs($0 - cut) < abs($1 - cut) }) { moved[i] = nearest }
        }
        return moved
    }

    /// How long a file or chapter must be before it is cut inside when the book is made into
    /// `count` parts at file or chapter ends.
    package static func tooLong(count: Int, total: Double, longest: Double) -> Double {
        min(longest, total / Double(max(count, 1)) * 1.5)
    }
}

/// The places a book may be cut: file or chapter ends, and the inside of any stretch between two
/// ends that is longer than the target (a file or chapter too long for one part).
private struct CutPoints {
    let total: Double
    /// Ends inside the book, in order.
    var ends: [Double] = []
    /// Stretches that may be cut anywhere.
    var open: [(start: Double, end: Double)] = []

    init(ends: [Double], total: Double, target: Double) {
        self.total = total
        var previous = 0.0
        for end in ends.sorted() + [total] where end > previous + PartPlanner.slack {
            if end - previous > target { open.append((previous, end)) }
            if end < total - PartPlanner.slack { self.ends.append(end) }
            previous = end
        }
    }

    /// The latest place to cut at or before `t` that is after `after`.
    func latest(atOrBefore t: Double, after: Double) -> Double? {
        if t > after + PartPlanner.slack, open.contains(where: { $0.start < t && t < $0.end }) { return t }
        var lo = 0, hi = ends.count
        while lo < hi { let mid = (lo + hi) / 2; if ends[mid] <= t + 1e-9 { lo = mid + 1 } else { hi = mid } }
        guard lo > 0, ends[lo - 1] > after + PartPlanner.slack else { return nil }
        return ends[lo - 1]
    }

    /// The fewest parts from `start` to the end, none longer than `limit`; nil when it can't be
    /// done (an end too far from the next).
    func parts(from start: Double, limit: Double) -> Int? {
        var at = start, n = 1
        while total - at > limit + 1e-9 {
            guard let next = latest(atOrBefore: at + limit, after: at) else { return nil }
            at = next
            n += 1
        }
        return n
    }

    /// Places to cut between `after` and `upTo`: the ends there, and in each open stretch the
    /// point nearest `near`.
    func candidates(after: Double, upTo: Double, near: Double) -> [Double] {
        var found = ends.filter { $0 > after + PartPlanner.slack && $0 <= upTo + 1e-9 }
        for zone in open {
            let a = max(zone.start, after + PartPlanner.slack), b = min(zone.end, upTo)
            if a < b { found.append(min(max(near, a), b)) }
        }
        return found.sorted()
    }
}

/// The book laid end to end: every file and chapter with where it starts and ends.
private struct Timeline {
    let chapters: [Chapter]
    var files: [(file: AudioFile, start: Double)] = []
    var fileEnds: [Double] = []
    var chapterStarts: [Double] = []
    var chapterEnds: [Double] = []
    var total = 0.0

    init(chapters: [Chapter]) {
        self.chapters = chapters
        for ch in chapters {
            chapterStarts.append(total)
            for f in ch.files {
                files.append((f, total))
                total += f.duration
                fileEnds.append(total)
            }
            chapterEnds.append(total)
        }
    }

    /// The first index whose end is after `t` (ends are in order).
    private static func first(endingAfter t: Double, in ends: [Double]) -> Int {
        var lo = 0, hi = ends.count
        while lo < hi { let mid = (lo + hi) / 2; if ends[mid] <= t { lo = mid + 1 } else { hi = mid } }
        return lo
    }

    /// The pieces of files and the chapter markers inside one part. Markers keep their chapter's
    /// name, start from the part's start and are clipped to it.
    func cut(index: Int, start: Double, end: Double) -> PartPlan {
        var segments: [PartSegment] = []
        var i = Self.first(endingAfter: start, in: fileEnds)
        while i < files.count, files[i].start < end {
            let (f, fileStart) = files[i]
            let from = max(start, fileStart), to = min(end, fileEnds[i])
            if to - from > PartPlanner.slack {
                segments.append(PartSegment(file: f, start: f.startInFile + from - fileStart, duration: to - from))
            }
            i += 1
        }
        var markers: [PartChapter] = []
        var c = Self.first(endingAfter: start, in: chapterEnds)
        while c < chapters.count, chapterStarts[c] < end {
            let from = max(start, chapterStarts[c]), to = min(end, chapterEnds[c])
            if to - from > PartPlanner.slack {
                markers.append(PartChapter(chapterIndex: c, title: chapters[c].name, start: from - start,
                                           duration: to - from, artName: chapters[c].artName))
            }
            c += 1
        }
        return PartPlan(index: index, segments: segments, chapters: markers, start: start)
    }
}

/// Names chapters from a pattern with placeholders: {number}, {count}, {name} (the chapter's
/// name now) and {title} (the book's).
package enum ChapterRenamer {
    package static let standard = "Chapter {number}"

    package static let presets = [
        "Chapter {number}", "Chapter {number}: {name}", "{number}. {name}", "Chapter {number} of {count}",
        "{number}/{count}", "Part {number}", "{title}, Chapter {number}", "{title} {number}: {name}",
    ]

    package static let placeholders: [(label: String, placeholder: String)] = [
        ("Chapter Number", "{number}"), ("Chapter Count", "{count}"), ("Chapter Name", "{name}"), ("Book Title", "{title}"),
    ]

    /// The name a pattern gives. Read in one pass, so a placeholder inside a name put in (a
    /// chapter called "{count}") stays as it is; an unknown {word} is kept as typed.
    package static func name(format: String, number: Int, count: Int, name: String, title: String, options: RenameOptions) -> String {
        func digits(_ n: Int) -> String {
            let plain = String(n)
            guard options.padNumbers, n >= 0 else { return plain }
            return String(repeating: "0", count: max(0, options.digits - plain.count)) + plain
        }
        var out = ""
        var rest = Substring(format)
        while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
            out += rest[..<open]
            switch rest[rest.index(after: open)..<close] {
            case "number": out += digits(number)
            case "count": out += digits(count)
            case "name": out += name
            case "title": out += title.isEmpty ? "Untitled" : title
            default: out += rest[open...close]
            }
            rest = rest[rest.index(after: close)...]
        }
        return out + rest
    }

    /// The name without the title after its heading: "Chapter 2: It was a cold morning" becomes
    /// "Chapter 2". Find Chapters names chapters so when the reader seems to say titles; in a book
    /// whose chapters have none, the words after the colon are the text's first sentence. A name
    /// with no colon, or nothing before it, stays as it is.
    package static func withoutSubtitle(_ name: String) -> String {
        guard let colon = name.range(of: ": ") ?? name.range(of: "：") else { return name }
        let heading = name[..<colon.lowerBound].trimmingCharacters(in: .whitespaces)
        return heading.isEmpty ? name : heading
    }

    /// A pattern from an earlier version, which used codes (%c#, %cc, %cn, %bt), with
    /// placeholders instead.
    package static func fromEarlierCodes(_ format: String) -> String {
        [("%c#", "{number}"), ("%cc", "{count}"), ("%cn", "{name}"), ("%bt", "{title}")]
            .reduce(format) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }
}

/// How much room creating audiobooks needs on one disk. Parts are written one after another; each is
/// finished by rewriting it with its index at the front (so players can start it at once), and
/// for that moment the part is on the disk twice. So a disk needs every finished file plus the
/// largest part once more, and a little to spare.
package enum SpaceNeeded {
    package static let spare: Int64 = 50_000_000

    /// One book's share: its estimated size, and the size of its largest part.
    package static func book(totalBytes: Int64, parts: [PartPlan]) -> (total: Int64, largestPart: Int64) {
        let seconds = parts.reduce(0) { $0 + $1.duration }
        guard seconds > 0 else { return (totalBytes, totalBytes) }
        let longest = parts.map(\.duration).max() ?? 0
        return (totalBytes, Int64((Double(totalBytes) * longest / seconds).rounded(.up)))
    }

    /// Books going to one disk: all their files, the largest part of any of them once more,
    /// and the spare.
    package static func onDisk(_ books: [(total: Int64, largestPart: Int64)]) -> Int64 {
        books.reduce(0) { $0 + $1.total } + (books.map(\.largestPart).max() ?? 0) + spare
    }
}
