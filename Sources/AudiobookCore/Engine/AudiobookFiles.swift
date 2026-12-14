import Foundation

/// Naming and tagging the files a book is made into: part names, safe file names, and the
/// iTunes-style tags each part carries. Making the files is the app's AudiobookCreator.
package enum AudiobookFiles {
    /// A part's name: with One File per Chapter, a part is named after its chapter (when Settings says so;
    /// "Chapter, Part 2" for a piece of a long chapter); otherwise a book in one part is named
    /// after its title, and parts of a longer one "Title, Part 2".
    package nonisolated static func partName(plan: PartPlan, count: Int, book: Book, style: PartStyle,
                                             names: PerChapterPartNames) -> String {
        let title = book.metadata.title.isEmpty ? "Untitled" : book.metadata.title
        if style == .perChapter, names == .chapterName, let index = plan.perChapterIndex {
            let chapter = book.chapters.filter { !$0.files.isEmpty }[index].name
            return plan.chunk > 0 ? "\(chapter), Part \(plan.chunk)" : chapter
        }
        return count == 1 ? title : "\(title), Part \(plan.index + 1)"
    }

    /// A part's file name, without its extension: named after its chapter as its title is, for
    /// One File per Chapter when Settings says so; otherwise by the file name pattern (#213).
    package nonisolated static func fileName(plan: PartPlan, count: Int, book: Book, style: PartStyle,
                                             names: PerChapterPartNames, pattern: String) -> String {
        if style == .perChapter, names == .chapterName, plan.perChapterIndex != nil {
            return partName(plan: plan, count: count, book: book, style: style, names: names)
        }
        return NamePattern.fileName(pattern, for: book.metadata, part: count > 1 ? plan.index + 1 : nil)
    }

    package nonisolated static func safeFileName(_ name: String) -> String {
        let bad = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = name.components(separatedBy: bad).joined(separator: "-").trimmingCharacters(in: .whitespaces)
        // "." and ".." name the folder itself and the one above it, not a folder of their own.
        return String((cleaned.isEmpty || cleaned.allSatisfy { $0 == "." } ? "Untitled" : cleaned).prefix(200))
    }

    /// JPEG quality of the cover and chapter pictures in the files.
    package nonisolated static let coverQuality = 0.85
    /// JPEG quality of the pictures the library keeps (`PictureSize`). Higher than the files':
    /// a kept picture is the one the files' pictures are made from.
    package nonisolated static let keptPictureQuality = 0.9

    // MARK: Tags

    /// The tags each part carries: the part's and book's names, the people, the part's number,
    /// the date, genre and series, the descriptions and notes, the language and edition, the
    /// media kind and the cover. Empty details are left out. `coverJPEG` is the cover already
    /// made into a JPEG.
    package nonisolated static func metadataItems(metadata m: Metadata, partTitle: String, part: Int, of count: Int,
                                                  coverJPEG: Data?, format: OutputFormat,
                                                  authorSlot: TagSlot, narratorSlot: TagSlot) -> [Tag] {
        var items: [Tag] = []
        func text(_ atom: String, _ value: String) {
            let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { items.append(Tag(.atom(atom), .text(value))) }
        }
        text(TagAtom.songName, partTitle)
        text(TagAtom.album, m.title.isEmpty ? "Untitled" : m.title)
        text(authorSlot.atom, m.author)
        text(narratorSlot.atom, m.narratedBy)
        items.append(Tag(.atom(TagAtom.trackNumber), .bytes(trackNumber(part, of: count))))
        if let date = m.date { text(TagAtom.releaseDate, releaseDate(date)) }
        text(TagAtom.genre, m.genre)
        items += seriesItems(m)
        text(TagAtom.description, shortDescription(m.description))
        text(TagAtom.longDescription, m.description)
        text(TagAtom.copyright, m.copyright)
        text(TagAtom.comment, m.comments)
        text(TagAtom.lyrics, m.lyrics)
        text(TagAtom.encodedBy, m.encodedBy)
        text(TagAtom.encodingTool, m.encodedWith)
        // Free-form iTunes tags, as audiobook libraries read them; the audio track also carries
        // the language code (AudioWriter).
        if let language = m.language { items.append(languageTag(language)) }
        if let edition = m.edition { items.append(Tag(.freeform("ABRIDGED"), .text(edition.rawValue))) }
        items.append(Tag(.atom(TagAtom.mediaKind), .int8(mediaKind(format))))
        if let coverJPEG { items.append(Tag(.atom(TagAtom.coverArt), .jpeg(coverJPEG))) }
        return items
    }

    /// The track number atom: two 16-bit big-endian numbers, the part and the count, between
    /// two zero padding fields.
    package nonisolated static func trackNumber(_ part: Int, of count: Int) -> Data {
        let p = UInt16(clamping: part), c = UInt16(clamping: count)
        return Data([0, 0, UInt8(p >> 8), UInt8(p & 0xff), UInt8(c >> 8), UInt8(c & 0xff), 0, 0])
    }

    /// The short description players show in lists (the desc atom holds up to 255 characters):
    /// the description as it is when it fits, else cut at a word with "…". The full text goes
    /// in the long description.
    package nonisolated static func shortDescription(_ text: String) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > 255 else { return text }
        let head = text.prefix(254)
        let cut = head.lastIndex(where: \.isWhitespace).map { head[..<$0] } ?? head
        return cut.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)) + "…"
    }

    /// The free-form LANGUAGE tag: the language's English name ("Finnish").
    package nonisolated static func languageTag(_ code: String) -> Tag {
        Tag(.freeform("LANGUAGE"), .text(Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code))
    }

    /// Series tags in the forms audiobook players and libraries read: the iTunes movement name,
    /// number and count (©mvn, ©mvi, ©mvc — the "3 of 6"), grouping "Series, Book 3 of 6" (©grp),
    /// and free-form SERIES, SERIES-PART and SERIES-TOTAL.
    package nonisolated static func seriesItems(_ m: Metadata) -> [Tag] {
        let name = m.series.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return [] }
        let number = m.seriesPosition.trimmingCharacters(in: .whitespaces)
        let total = m.seriesTotal.trimmingCharacters(in: .whitespaces)
        var items = [Tag(.atom(TagAtom.movementName), .text(name))]
        if let whole = Int16(number) { items.append(Tag(.atom(TagAtom.movementNumber), .int16(whole))) }
        if let count = Int16(total) { items.append(Tag(.atom(TagAtom.movementCount), .int16(count))) }
        items.append(Tag(.atom(TagAtom.grouping), .text(m.seriesLine)))
        items.append(Tag(.freeform("SERIES"), .text(name)))
        if !number.isEmpty { items.append(Tag(.freeform("SERIES-PART"), .text(number))) }
        if !total.isEmpty { items.append(Tag(.freeform("SERIES-TOTAL"), .text(total))) }
        return items
    }

    /// The release date as ISO 8601 ("2008-03-07T12:00:00Z"); noon, so no time zone moves it
    /// to another day.
    package nonisolated static func releaseDate(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return releaseDate(year: c.year ?? 2000, month: c.month ?? 1, day: c.day ?? 1)
    }

    package nonisolated static func releaseDate(year: Int, month: Int, day: Int) -> String {
        String(format: "%04d-%02d-%02dT12:00:00Z", year, month, day)
    }

    /// The media kind atom (stik): 2 is Audiobook, 0 is Music.
    package nonisolated static func mediaKind(_ format: OutputFormat) -> Int8 { format == .m4b ? 2 : 0 }
}
