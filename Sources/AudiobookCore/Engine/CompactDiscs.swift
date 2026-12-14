import Foundation

/// An audio CD as macOS mounts it: a volume whose tracks appear as AIFF files.
package struct AudioCD: Identifiable, Hashable, Sendable {
    package var id: URL { url }
    package var url: URL
    package var name: String
    package var tracks: [CDTrack]

    /// The disc's own name, when it has one: macOS names a disc without CD-Text "Audio CD"
    /// ("Audio CD 1" with two in), which says nothing about the book.
    package var ownName: String? { name.lowercased().hasPrefix("audio cd") ? nil : name }

    /// The disc as shown: its own name, else "Audio CD".
    package var shownName: String { ownName ?? "Audio CD" }

    package init(url: URL, name: String, tracks: [CDTrack]) {
        self.url = url
        self.name = name
        self.tracks = tracks
    }
}

package struct CDTrack: Identifiable, Hashable, Sendable, Codable {
    package var id: URL { url }
    package var url: URL
    package var name: String
    package var number: Int
    package var include = true

    package init(url: URL, name: String, number: Int, include: Bool = true) {
        self.url = url
        self.name = name
        self.number = number
        self.include = include
    }
}

/// What to import from one CD, as chosen in the Import CD window.
package struct CDImport: Codable {
    package var tracks: [CDTrack]
    package var asSingleFile = false
    package var settings = AudioSettings()
    /// Rip as Apple Lossless instead of with `settings`.
    package var lossless = false
    package var stereo: Bool?
    /// The book it goes into; nil makes a new one.
    package var bookID: UUID?
    package var title = ""
    package var author = ""
    /// The reader, as typed or found (written into the book when given).
    package var narrator = ""
    /// Its place in the set of discs and how many the set has.
    package var disc = 1
    package var discCount: Int?
    package var match: DiscMatch?
    /// The disc's table of contents, when read: identifies the disc, and the rip checks
    /// compare the ripped tracks with it.
    package var toc: DiscTOC?
    package var discKey: String? { toc?.key }
    /// The library edition (CD set) chosen for the book: its reader, publisher, year, language,
    /// genres, description and cover go into the book's empty details as the disc comes in.
    package var edition: BookResult?
    /// The cover chosen for the book (the best the cover plugins found); else the edition's.
    package var coverURL: URL?
    /// Ripped as music (an album) rather than as an audiobook: the music settings are kept for
    /// the next disc, the files aren't tagged as audiobooks, and a new album is made into one
    /// M4A per track. Optional so plans saved in rip journals by earlier versions still read.
    package var music: Bool?
    package var isMusic: Bool { music == true }

    package init(tracks: [CDTrack], asSingleFile: Bool = false, settings: AudioSettings = AudioSettings(), lossless: Bool = false, stereo: Bool? = nil, bookID: UUID? = nil, title: String = "", author: String = "", narrator: String = "", disc: Int = 1, discCount: Int? = nil, match: DiscMatch? = nil, toc: DiscTOC? = nil, edition: BookResult? = nil, coverURL: URL? = nil, music: Bool = false) {
        self.tracks = tracks
        self.asSingleFile = asSingleFile
        self.settings = settings
        self.lossless = lossless
        self.stereo = stereo
        self.bookID = bookID
        self.title = title
        self.author = author
        self.narrator = narrator
        self.disc = disc
        self.discCount = discCount
        self.match = match
        self.toc = toc
        self.edition = edition
        self.coverURL = coverURL
        self.music = music ? true : nil
    }
}

/// Names, folders, order and tags for ripped CDs.
package enum CDRip {
    /// "CD 3", or "CD 03" in a set of ten or more, so folders sort in order.
    package static func discFolder(_ disc: Int, of count: Int?) -> String {
        let digits = max(1, String(max(count ?? 0, disc)).count)
        return "CD " + String(format: "%0\(digits)d", disc)
    }

    /// A disc's own track names are kept; the names macOS gives tracks of a disc without text
    /// ("Audio Track") become "Track 3", or "Disc 2, Track 3" in a set of discs.
    package static func trackName(_ name: String, track: Int, disc: Int, discs: Int?) -> String {
        let plain = name.trimmingCharacters(in: .whitespaces)
        let generic = plain.isEmpty || plain.lowercased() == "audio track"
            || plain.range(of: #"^(audio\s+)?track\s*\d*$"#, options: [.regularExpression, .caseInsensitive]) != nil
        guard generic else { return plain }
        return disc > 1 || (discs ?? 1) > 1 ? "Disc \(disc), Track \(track)" : "Track \(track)"
    }

    /// A name given by `trackName` to a track of a lone first disc ("Track 3") as it reads once
    /// the book turns out to be a set ("Disc 1, Track 3"); nil for any other name.
    package static func setTrackName(_ name: String, disc: Int) -> String? {
        guard let match = name.wholeMatch(of: #/Track (\d+)/#) else { return nil }
        return "Disc \(disc), Track \(match.1)"
    }

    /// "Disc 3 of 12", or "Disc 3" when the set's size isn't known.
    package static func discName(_ disc: Int, of count: Int?) -> String {
        "Disc \(disc)" + (count.map { " of \($0)" } ?? "")
    }

    /// "1, 3, 5–11": disc numbers with runs shortened.
    package static func discList(_ discs: [Int]) -> String {
        var parts: [String] = []
        var i = 0
        let sorted = discs.sorted()
        while i < sorted.count {
            var j = i
            while j + 1 < sorted.count, sorted[j + 1] == sorted[j] + 1 { j += 1 }
            parts.append(j - i >= 2 ? "\(sorted[i])–\(sorted[j])" : (i...j).map { String(sorted[$0]) }.joined(separator: ", "))
            i = j + 1
        }
        return parts.joined(separator: ", ")
    }

    /// Where a disc's chapters go in a book: before the first chapter from a later disc, so
    /// discs imported out of order still end up in order.
    package static func insertionIndex(disc: Int, in chapters: [Chapter]) -> Int {
        chapters.firstIndex { ($0.disc ?? 0) > disc } ?? chapters.count
    }

    /// The iTunes disc-number box: two empty bytes, then the disc and the count, two bytes each.
    package static func discData(_ disc: Int, of count: Int) -> Data {
        Data([0, 0, UInt8(disc >> 8 & 0xff), UInt8(disc & 0xff), UInt8(count >> 8 & 0xff), UInt8(count & 0xff)])
    }

    /// Tags each ripped file carries, so the rip folder makes sense on its own: the track
    /// name, the book as album, the author, track n of m, disc n of m and the language.
    package static func tags(track name: String, number: Int, of tracks: Int, title: String, author: String,
                     disc: Int, discs: Int?, language: String?, genre: String = "Audiobooks") -> [Tag] {
        var items: [Tag] = []
        func add(_ key: String, _ text: String) {
            if !text.isEmpty { items.append(Tag(.atom(key), .text(text))) }
        }
        add(TagAtom.songName, name)
        add(TagAtom.album, title)
        add(TagAtom.artist, author)
        add(TagAtom.albumArtist, author)
        add(TagAtom.genre, genre)
        items.append(Tag(.atom(TagAtom.trackNumber), .bytes(AudiobookFiles.trackNumber(number, of: tracks))))
        items.append(Tag(.atom(TagAtom.discNumber), .bytes(discData(disc, of: discs ?? 0))))
        if let language { items.append(AudiobookFiles.languageTag(language)) }
        return items
    }
}

/// How importing one CD ended.
package enum CDImportOutcome {
    /// Tracks went into the book; `skipped` lists the tracks that couldn't be read.
    case imported(book: UUID, skipped: [String])
    case failed
    case canceled
    /// Stopped by quitting: what was done is kept, and the rest is ripped when the disc goes
    /// back in.
    case paused
}
