import Foundation
import AudiobookCore

/// Finishes an MPEG-4 audio file FFmpeg wrote, so it comes out as the Mac writes one: the tags
/// exactly as Core gave them (FFmpeg knows only some, and none of the free-form ones), the
/// language on the audio and chapter tracks, the Mac's file brand, and the index before the
/// sound so a player can start before it has the whole file. The sound itself is copied
/// untouched.
package enum MP4Editor {
    /// Writes `source` (as FFmpeg leaves it: the index, `moov`, after the sound) to `target`.
    /// Whatever tags the source had are replaced by `tags`. Throws `WriterError` and leaves
    /// nothing at `target` when the source isn't such a file.
    ///
    /// `pictures` are shown as the chapters play: one JPEG from each start for each duration,
    /// in a picture track the audio names as its chapters beside the track of their names.
    package static func finish(_ source: URL, to target: URL, tags: [Tag], language: String?, brand: String = "M4A ",
                               pictures: [(start: Double, duration: Double, jpeg: Data)] = [], made: Date = Date()) throws {
        let name = source.lastPathComponent
        guard let input = try? FileHandle(forReadingFrom: source) else {
            throw WriterError.cannotRead("“\(name)” can't be opened.")
        }
        defer { try? input.close() }
        let layout: Layout
        var moov: MP4Box
        do {
            layout = try Layout(input)
            try input.seek(toOffset: UInt64(layout.moov.offset))
            guard let bytes = try input.read(upToCount: layout.moov.size), bytes.count == layout.moov.size,
                  let box = try MP4Box.parse(bytes).first else { throw MP4Failure.damaged }
            moov = box
        } catch {
            throw WriterError.cannotRead("“\(name)” isn't an MPEG-4 file as FFmpeg writes one, and can't be finished.")
        }

        setTags(tags, in: &moov)
        if let language, let code = BookLanguage.trackCode(language), let packed = packedLanguage(code) {
            moov.each(["trak", "mdia"]) { mdia in setLanguage(packed, full: language, in: &mdia) }
        } else {
            moov.each(["trak", "mdia"]) { mdia in clearOldLanguage(in: &mdia) }
        }

        // The pictures go right after the sound, where the index was in the source: the places
        // the new track names are then moved along with the sound's.
        let pictureData = addPictures(pictures, to: &moov, at: layout.moov.offset)
        setTimes(made, in: &moov)

        var ftyp = Data(brand.utf8.prefix(4))
        ftyp.append(MP4Bytes.be32(0))
        for compatible in [brand, "isom", "mp42"] { ftyp.append(Data(compatible.utf8.prefix(4))) }
        let head = MP4Box("ftyp", payload: ftyp).serialized

        // The sound moves from after the old `ftyp` to after the new `ftyp` and index, so every
        // place the index names moves by the same amount. A place past four gigabytes needs the
        // long form of the table, which makes the index longer: then it is worked out again.
        var index = moov
        var shift = head.count + index.serialized.count - layout.soundStart
        if try !move(&index, by: shift, long: false) {
            index = moov
            _ = try move(&index, by: 0, long: true)
            shift = head.count + index.serialized.count - layout.soundStart
            index = moov
            _ = try move(&index, by: shift, long: true)
        }

        let partial = target.deletingLastPathComponent().appendingPathComponent(".\(target.lastPathComponent).finishing")
        try? FileManager.default.removeItem(at: partial)
        do {
            guard FileManager.default.createFile(atPath: partial.path, contents: nil) else { throw MP4Failure.damaged }
            let output = try FileHandle(forWritingTo: partial)
            defer { try? output.close() }
            try output.write(contentsOf: head)
            try output.write(contentsOf: index.serialized)
            try input.seek(toOffset: UInt64(layout.soundStart))
            var left = layout.moov.offset - layout.soundStart
            while left > 0 {
                guard let piece = try input.read(upToCount: min(left, 4 << 20)), !piece.isEmpty else { throw MP4Failure.damaged }
                try output.write(contentsOf: piece)
                left -= piece.count
            }
            if let pictureData { try output.write(contentsOf: pictureData) }
            try output.close()
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: partial, to: target)
        } catch {
            try? FileManager.default.removeItem(at: partial)
            throw WriterError.cannotWrite("“\(target.lastPathComponent)” couldn't be written: \(error.localizedDescription)")
        }
    }

    /// The tags of a finished file, in the order they are stored.
    package static func tags(in url: URL) throws -> [Tag] {
        let data = try Data(contentsOf: url)
        guard let moov = try MP4Box.parse(data).first(where: { $0.type == "moov" }) else { throw MP4Failure.damaged }
        var found: [Tag] = []
        for item in moov.child("udta")?.child("meta")?.child("ilst")?.children ?? [] {
            guard let data = item.child("data")?.payload, data.count >= 8 else { continue }
            let key: Tag.Key
            if item.type == "----" {
                guard let name = item.child("name")?.payload.dropFirst(4) else { continue }
                key = .freeform(String(decoding: name, as: UTF8.self))
            } else {
                key = .atom(item.type)
            }
            let value = Data(data.dropFirst(8))
            switch MP4Bytes.be32(data, data.startIndex) {
            case 1: found.append(Tag(key, .text(String(decoding: value, as: UTF8.self))))
            case 13: found.append(Tag(key, .jpeg(value)))
            case 21 where value.count == 1: found.append(Tag(key, .int8(Int8(bitPattern: value[value.startIndex]))))
            case 21 where value.count == 2:
                found.append(Tag(key, .int16(Int16(bitPattern: UInt16(value[value.startIndex]) << 8 | UInt16(value[value.startIndex + 1])))))
            default: found.append(Tag(key, .bytes(value)))
            }
        }
        return found
    }

    // MARK: The file's top level

    /// Where the pieces of a file are: `ftyp`, then the sound (and any padding), then `moov`
    /// as the last thing that matters.
    private struct Layout {
        var soundStart = 0
        var moov = (offset: 0, size: 0)

        init(_ file: FileHandle) throws {
            let length = Int(try file.seekToEnd())
            var at = 0
            var types: [String] = []
            while at < length {
                try file.seek(toOffset: UInt64(at))
                guard let head = try file.read(upToCount: 16), head.count >= 8 else { throw MP4Failure.damaged }
                var size = Int(MP4Bytes.be32(head, 0))
                if size == 1 {
                    guard head.count == 16, let long = Int(exactly: MP4Bytes.be64(head, 8)) else { throw MP4Failure.damaged }
                    size = long
                } else if size == 0 {
                    size = length - at
                }
                guard size >= 8, size <= length - at else { throw MP4Failure.damaged }
                let type = String(decoding: head[4..<8], as: UTF8.self)
                switch (types.count, type) {
                case (0, "ftyp"): soundStart = at + size
                case (0, _): throw MP4Failure.damaged
                case (_, "moov"):
                    guard moov.size == 0, types.contains("mdat") else { throw MP4Failure.damaged }
                    moov = (at, size)
                case (_, "mdat"), (_, "free"), (_, "skip"), (_, "wide"):
                    // Sound after the index would not be copied: FFmpeg never writes it so.
                    if moov.size != 0, type == "mdat" { throw MP4Failure.damaged }
                default: throw MP4Failure.damaged
                }
                types.append(type)
                at += size
            }
            // An index of more than half a gigabyte is no index.
            guard moov.size > 0, moov.size < 1 << 29 else { throw MP4Failure.damaged }
        }
    }

    // MARK: The index

    /// Adds `shift` to every place the index names (`stco`, or `co64` in its long form). False
    /// when a place no longer fits the short form and `long` wasn't asked for.
    private static func move(_ moov: inout MP4Box, by shift: Int, long: Bool) throws -> Bool {
        var fits = true
        try moov.each(["trak", "mdia", "minf", "stbl"]) { stbl in
            guard stbl.children != nil else { return }
            for i in stbl.children!.indices {
                let table = stbl.children![i]
                guard table.type == "stco" || table.type == "co64", table.payload.count >= 8 else { continue }
                let wide = table.type == "co64"
                let count = Int(MP4Bytes.be32(table.payload, table.payload.startIndex + 4))
                guard table.payload.count >= 8 + count * (wide ? 8 : 4) else { throw MP4Failure.damaged }
                var places: [UInt64] = []
                for n in 0..<count {
                    let at = table.payload.startIndex + 8 + n * (wide ? 8 : 4)
                    let old = wide ? MP4Bytes.be64(table.payload, at) : UInt64(MP4Bytes.be32(table.payload, at))
                    guard let new = UInt64(exactly: Int(old) + shift) else { throw MP4Failure.damaged }
                    places.append(new)
                }
                let needsLong = wide || long || places.contains { $0 > UInt64(UInt32.max) }
                if needsLong && !wide && !long { fits = false; return }
                var payload = Data(table.payload.prefix(8))
                for place in places { payload.append(needsLong ? MP4Bytes.be64(place) : MP4Bytes.be32(UInt32(place))) }
                stbl.children![i] = MP4Box(needsLong ? "co64" : "stco", payload: payload)
            }
        }
        return fits
    }

    /// Makes the index's tag list exactly `tags`, in their order.
    private static func setTags(_ tags: [Tag], in moov: inout MP4Box) {
        func data(_ kind: UInt32, _ value: Data) -> MP4Box {
            MP4Box("data", payload: MP4Bytes.be32(kind) + MP4Bytes.be32(0) + value)
        }
        let items: [MP4Box] = tags.map { tag in
            let value: MP4Box = switch tag.value {
            case .text(let text): data(1, Data(text.utf8))
            case .jpeg(let picture): data(13, picture)
            case .int8(let n): data(21, Data([UInt8(bitPattern: n)]))
            case .int16(let n): data(21, Data([UInt8(truncatingIfNeeded: n >> 8), UInt8(truncatingIfNeeded: n)]))
            case .bytes(let bytes): data(0, bytes)
            }
            switch tag.key {
            case .atom(let name):
                // Core names atoms as AVFoundation does, with "@" for the "©" most begin with.
                return MP4Box(String(name.replacingOccurrences(of: "@", with: "\u{00A9}").prefix(4)), children: [value])
            case .freeform(let name):
                return MP4Box("----", children: [
                    MP4Box("mean", payload: MP4Bytes.be32(0) + Data("com.apple.iTunes".utf8)),
                    MP4Box("name", payload: MP4Bytes.be32(0) + Data(name.utf8)),
                    value
                ])
            }
        }
        let list = MP4Box("ilst", children: items)
        // What says the list holds iTunes-style tags.
        let handler = MP4Box("hdlr", payload: MP4Bytes.be32(0) + MP4Bytes.be32(0) + Data("mdir".utf8) + Data("appl".utf8) + Data(count: 9))
        var udta = moov.child("udta") ?? MP4Box("udta", children: [])
        var meta = udta.child("meta") ?? MP4Box("meta", payload: MP4Bytes.be32(0), children: [handler])
        meta.children = (meta.children ?? []).filter { $0.type != "ilst" } + [list]
        udta.children = (udta.children ?? []).filter { $0.type != "meta" } + [meta]
        moov.children = (moov.children ?? []).filter { $0.type != "udta" } + [udta]
    }

    // MARK: Chapter pictures

    /// Adds a track of JPEG pictures to the index, one for each chapter, and names it in the
    /// audio track's chapter list. Returns the box of picture data to write at `place`, or nil
    /// when there is nothing to add (no pictures, none of them a JPEG, or an index it can't follow).
    private static func addPictures(_ pictures: [(start: Double, duration: Double, jpeg: Data)], to moov: inout MP4Box, at place: Int) -> Data? {
        let shown = pictures.filter { FFmpegPictures.shape(of: $0.jpeg)?.kind == .jpeg }
        guard let first = shown.first, let size = FFmpegPictures.shape(of: first.jpeg),
              shown.reduce(0, { $0 + $1.jpeg.count }) < 1 << 31,
              let header = moov.children?.firstIndex(where: { $0.type == "mvhd" }),
              let audio = moov.children?.firstIndex(where: { handler(of: $0) == "soun" }) else { return nil }
        // The movie's header: its time scale, and the number the next track gets.
        var movie = moov.children![header].payload
        guard let version = movie.first, movie.count >= (version == 1 ? 112 : 100) else { return nil }
        let movieScale = Int(MP4Bytes.be32(movie, movie.startIndex + (version == 1 ? 20 : 12)))
        let next = movie.endIndex - 4
        let id = MP4Bytes.be32(movie, next)
        movie.replaceSubrange(next..<(next + 4), with: MP4Bytes.be32(id + 1))
        moov.children![header].payload = movie

        // Each picture stays up until the next one's start, in thousandths of a second as the
        // Mac counts chapters; the first is up from the very beginning.
        var lengths: [UInt32] = []
        for (index, picture) in shown.enumerated() {
            let start = index == 0 ? 0 : Int((picture.start * 1000).rounded())
            let end = index + 1 < shown.count ? Int((shown[index + 1].start * 1000).rounded()) : Int(((picture.start + picture.duration) * 1000).rounded())
            lengths.append(UInt32(max(1, end - start)))
        }
        let total = lengths.reduce(0) { $0 + Int($1) }

        func full(_ type: String, flags: UInt32 = 0, _ payload: Data) -> MP4Box { MP4Box(type, payload: MP4Bytes.be32(flags) + payload) }
        func be16(_ value: Int) -> Data { Data([UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)]) }
        func be32(_ value: Int) -> Data { MP4Bytes.be32(UInt32(truncatingIfNeeded: value)) }
        var unturned = Data()
        for cell in [0x0001_0000, 0, 0, 0, 0x0001_0000, 0, 0, 0, 0x4000_0000] { unturned.append(be32(cell)) }

        // In the movie but not played by itself, as the Mac marks it.
        var head = Data(count: 8)
        head.append(MP4Bytes.be32(id))
        head.append(Data(count: 4))
        head.append(be32(total * movieScale / 1000))
        head.append(Data(count: 16))
        head.append(unturned)
        head.append(be32(size.width << 16))
        head.append(be32(size.height << 16))
        let trackHeader = full("tkhd", flags: 2, head)
        var media = Data(count: 8)
        media.append(be32(1000))
        media.append(be32(total))
        // No language ("und").
        media.append(Data([0x55, 0xC4, 0, 0]))
        let mediaHeader = full("mdhd", media)
        var handles = Data(count: 4)
        handles.append(Data("vide".utf8))
        handles.append(Data(count: 12))
        handles.append(Data("Chapter pictures".utf8))
        handles.append(0)
        let mediaHandler = full("hdlr", handles)
        // A QuickTime picture description: JPEG, the first picture's size, 72 dots an inch,
        // one picture a sample, full colour.
        var entry = Data(count: 6)
        entry.append(be16(1))
        entry.append(Data(count: 16))
        entry.append(be16(size.width))
        entry.append(be16(size.height))
        entry.append(be32(0x0048_0000))
        entry.append(be32(0x0048_0000))
        entry.append(Data(count: 4))
        entry.append(be16(1))
        entry.append(Data(count: 32))
        entry.append(be16(24))
        entry.append(be16(0xFFFF))
        let description = MP4Box("jpeg", payload: entry)
        var times = Data(), sizes = Data(), places = Data()
        var at = place + 8
        for (picture, length) in zip(shown, lengths) {
            times.append(be32(1))
            times.append(MP4Bytes.be32(length))
            sizes.append(be32(picture.jpeg.count))
            places.append(MP4Bytes.be64(UInt64(at)))
            at += picture.jpeg.count
        }
        let table = MP4Box("stbl", children: [
            full("stsd", be32(1) + description.serialized),
            full("stts", be32(shown.count) + times),
            full("stsc", Data([0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1])),
            full("stsz", Data(count: 4) + be32(shown.count) + sizes),
            full("co64", be32(shown.count) + places)
        ])
        let dataInThisFile = MP4Box("dinf", children: [full("dref", be32(1) + full("url ", flags: 1, Data()).serialized)])
        let track = MP4Box("trak", children: [trackHeader, MP4Box("mdia", children: [
            mediaHeader, mediaHandler,
            MP4Box("minf", children: [full("vmhd", flags: 1, Data(count: 8)), dataInThisFile, table])
        ])])

        // The audio track's chapter list (`tref/chap`) gets the new track's number.
        var named = (try? MP4Box.parse(moov.children![audio].child("tref")?.payload ?? Data())) ?? []
        if let chapters = named.firstIndex(where: { $0.type == "chap" }) {
            named[chapters].payload.append(MP4Bytes.be32(id))
        } else {
            named.append(MP4Box("chap", payload: MP4Bytes.be32(id)))
        }
        let references = MP4Box("tref", payload: named.reduce(Data()) { $0 + $1.serialized })
        if let existing = moov.children![audio].children?.firstIndex(where: { $0.type == "tref" }) {
            moov.children![audio].children![existing] = references
        } else {
            moov.children![audio].children?.append(references)
        }
        // After the last track, before the tags.
        let after = (moov.children!.lastIndex { $0.type == "trak" } ?? audio) + 1
        moov.children!.insert(track, at: after)

        var data = MP4Bytes.be32(UInt32(at - place)) + Data("mdat".utf8)
        for picture in shown { data.append(picture.jpeg) }
        return data
    }

    /// What kind of track this is ("soun", "text", "vide"), from its handler.
    private static func handler(of track: MP4Box) -> String? {
        guard track.type == "trak", let handler = track.child("mdia")?.child("hdlr")?.payload, handler.count >= 12 else { return nil }
        return String(decoding: handler[(handler.startIndex + 8)..<(handler.startIndex + 12)], as: UTF8.self)
    }

    /// A three-letter language code as a track header holds it: three five-bit letters.
    private static func packedLanguage(_ code: String) -> UInt16? {
        let letters = Array(code.lowercased().utf8)
        guard letters.count == 3, letters.allSatisfy({ (0x61...0x7A).contains($0) }) else { return nil }
        return letters.reduce(UInt16(0)) { $0 << 5 | UInt16($1 - 0x60) }
    }

    /// Where a media header keeps its language: after the version, two times, the time scale
    /// and the length, in 32 or 64 bits.
    private static func languagePlace(in header: Data) -> Int? {
        guard let version = header.first else { return nil }
        let place = header.startIndex + (version == 1 ? 32 : 20)
        return header.count >= place - header.startIndex + 2 ? place : nil
    }

    /// A book with no language says "undetermined" on every track. FFmpeg gives the chapters'
    /// track one of the old Macintosh codes (below 0x400), whose zero reads as English.
    private static func clearOldLanguage(in mdia: inout MP4Box) {
        guard let at = mdia.children?.firstIndex(where: { $0.type == "mdhd" }) else { return }
        var header = mdia.children![at].payload
        guard let place = languagePlace(in: header), UInt16(header[place]) << 8 | UInt16(header[place + 1]) < 0x400,
              let undetermined = packedLanguage("und") else { return }
        header[place] = UInt8(undetermined >> 8)
        header[place + 1] = UInt8(undetermined & 0xFF)
        mdia.children![at].payload = header
    }

    /// When the file was made, in the film's, each track's and each media's header (FFmpeg
    /// leaves them empty): seconds since 1904, after the version, as made and as last changed.
    private static func setTimes(_ made: Date, in moov: inout MP4Box) {
        let seconds = UInt64(max(0, made.timeIntervalSince1970) + 2_082_844_800)
        func stamp(_ box: inout MP4Box) {
            var header = box.payload
            guard let version = header.first else { return }
            let time = version == 1 ? MP4Bytes.be64(seconds) : MP4Bytes.be32(UInt32(truncatingIfNeeded: seconds))
            let start = header.startIndex + 4
            guard header.count >= 4 + time.count * 2 else { return }
            header.replaceSubrange(start..<(start + time.count * 2), with: time + time)
            box.payload = header
        }
        moov.each(["mvhd"]) { stamp(&$0) }
        moov.each(["trak", "tkhd"]) { stamp(&$0) }
        moov.each(["trak", "mdia", "mdhd"]) { stamp(&$0) }
    }

    /// Marks a sound or text track's language: the packed code in its header, and the full tag
    /// ("fi", "pt-BR") in an `elng` box after it.
    private static func setLanguage(_ packed: UInt16, full: String, in mdia: inout MP4Box) {
        guard let handler = mdia.child("hdlr")?.payload, handler.count >= 12,
              ["soun", "text", "sbtl"].contains(String(decoding: handler[(handler.startIndex + 8)..<(handler.startIndex + 12)], as: UTF8.self)),
              let at = mdia.children?.firstIndex(where: { $0.type == "mdhd" }) else { return }
        var header = mdia.children![at].payload
        guard let place = languagePlace(in: header) else { return }
        header[place] = UInt8(packed >> 8)
        header[place + 1] = UInt8(packed & 0xFF)
        mdia.children![at].payload = header
        mdia.children!.removeAll { $0.type == "elng" }
        mdia.children!.insert(MP4Box("elng", payload: MP4Bytes.be32(0) + Data(full.utf8) + Data([0])), at: at + 1)
    }
}
