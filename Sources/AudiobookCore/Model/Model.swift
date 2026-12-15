import Foundation
import Synchronization

/// One audio file of a book: added to the library, or ripped from a CD.
package struct AudioFile: Codable, Identifiable, Hashable {
    package var id = UUID()
    package var name: String
    /// File name inside the package's Imported folder.
    package var storedName: String
    package var duration: Double
    package var formatID: UInt32
    package var formatDescriptionCount: Int
    package var bitRate: Double
    package var channels: Int
    package var sampleRate: Double
    package var originalPath: String?
    /// Where this piece starts inside the stored file when one file holds several chapters
    /// (its own chapter marks, or chapter times from a catalogue). nil means the file's start.
    package var clipStart: Double? = nil
    /// True when a stereo file carries the same sound in both channels (mono recorded as
    /// stereo), false when it is real stereo; nil when not checked.
    package var monoContent: Bool? = nil
    /// The CD it was imported from, in a set of discs.
    package var disc: Int? = nil
    /// The disc's track it holds, for a file per track: the track the disc's report names.
    package var track: Int? = nil
    /// That CD's table-of-contents key (`DiscTOC.key`): a disc counts as in the library while
    /// files carrying its key are, so removing its tracks lets it be ripped again.
    package var discKey: String? = nil
    /// The chapter headings heard in the whole stored file while its disc was ripped, for Find
    /// Chapters; nil when it hasn't been heard. Pieces of the file share it.
    package var heard: HeardInFile? = nil
    /// How loud the whole stored file is (#11), for levelling; nil when not measured. Pieces
    /// of the file share it.
    package var loudness: Loudness? = nil

    package var startInFile: Double { clipStart ?? 0 }
    /// The channels the sound really uses: a stereo file with the same sound in both is mono.
    package var effectiveChannels: Int { monoContent == true ? 1 : channels }
    /// Apple Lossless, FLAC or uncompressed audio: an exact copy with no bit rate of its own.
    package var isLossless: Bool { [AudioFormat.appleLossless, AudioFormat.linearPCM, AudioFormat.flac].contains(formatID) }

    /// "Stereo", "Mono" or "Stereo and mono" for a set of files, by the sound they carry.
    package static func channelSummary(_ files: [AudioFile]) -> String {
        let kinds = Set(files.map { $0.effectiveChannels >= 2 })
        if kinds.count > 1 { return "Stereo and mono" }
        return kinds.first == true ? "Stereo" : "Mono"
    }

    package var isAAC: Bool { formatID == AudioFormat.aac }
    package var isHEAAC: Bool { formatID == AudioFormat.heAAC || formatID == AudioFormat.heAACv2 }

    package var formatSummary: String {
        var parts: [String] = [Self.formatName(formatID)]
        if bitRate > 0 { parts.append("\(Int((bitRate / 1000).rounded())) Kbps") }
        parts.append(channelWord)
        if sampleRate > 0 { parts.append("\(Self.kHz(sampleRate)) kHz") }
        return parts.joined(separator: ", ")
    }

    /// "Mono", "Stereo", "Mono in stereo" (both channels the same) or "6 channels".
    package var channelWord: String {
        channels == 1 ? "Mono" : (channels == 2 ? (monoContent == true ? "Mono in stereo" : "Stereo") : "\(channels) channels")
    }

    /// One line for several files (a disc, a book, a selection), shown beside the play controls:
    /// "MPEG-4 Audio · 64 Kbps · Stereo · 44.1 kHz", with ranges when the files differ
    /// ("96–128 Kbps", "Mono and Stereo", "22.05/44.1 kHz").
    package static func formatLine(_ files: [AudioFile]) -> String {
        guard !files.isEmpty else { return "" }
        let names = Set(files.map { formatName($0.formatID) })
        var parts = [names.count == 1 ? names.first ?? "Audio" : "Mixed formats"]
        let rates = files.map(\.bitRate).filter { $0 > 0 }.map { Int(($0 / 1000).rounded()) }
        if let low = rates.min(), let high = rates.max() { parts.append(low == high ? "\(low) Kbps" : "\(low)–\(high) Kbps") }
        let order = ["Mono", "Mono in stereo", "Stereo"]
        parts.append(Set(files.map(\.channelWord)).sorted { (order.firstIndex(of: $0) ?? 9, $0) < (order.firstIndex(of: $1) ?? 9, $1) }
            .joined(separator: " and "))
        let sampleRates = Set(files.map(\.sampleRate).filter { $0 > 0 }).sorted()
        if !sampleRates.isEmpty { parts.append(sampleRates.map(kHz).joined(separator: "/") + " kHz") }
        return parts.joined(separator: " · ")
    }

    package static func kHz(_ rate: Double) -> String {
        let k = rate / 1000
        return k == k.rounded() ? String(Int(k)) : String(format: "%g", k)
    }

    package static func formatName(_ id: UInt32) -> String {
        switch id {
        case AudioFormat.aac: return "MPEG-4 Audio"
        case AudioFormat.heAAC, AudioFormat.heAACv2: return "MPEG-4 HE-AAC Audio"
        case AudioFormat.mp3: return "MPEG Layer 3 Audio"
        case AudioFormat.appleLossless: return "Apple Lossless"
        case AudioFormat.linearPCM: return "PCM Audio"
        case AudioFormat.flac: return "FLAC Audio"
        case AudioFormat.opus: return "Opus Audio"
        default: return "Audio"
        }
    }

    package init(id: UUID = UUID(), name: String, storedName: String, duration: Double, formatID: UInt32, formatDescriptionCount: Int, bitRate: Double, channels: Int, sampleRate: Double, originalPath: String? = nil, clipStart: Double? = nil, monoContent: Bool? = nil, disc: Int? = nil) {
        self.id = id
        self.name = name
        self.storedName = storedName
        self.duration = duration
        self.formatID = formatID
        self.formatDescriptionCount = formatDescriptionCount
        self.bitRate = bitRate
        self.channels = channels
        self.sampleRate = sampleRate
        self.originalPath = originalPath
        self.clipStart = clipStart
        self.monoContent = monoContent
        self.disc = disc
    }
}

package struct Chapter: Codable, Identifiable, Hashable {
    package var id = UUID()
    package var name: String
    package var files: [AudioFile]
    /// File name inside the package's Images folder.
    package var artName: String?

    package var duration: Double { files.reduce(0) { $0 + $1.duration } }
    /// The CD the chapter's audio came from, when it was imported from a set of discs.
    package var disc: Int? { files.first?.disc }

    package init(id: UUID = UUID(), name: String, files: [AudioFile], artName: String? = nil) {
        self.id = id
        self.name = name
        self.files = files
        self.artName = artName
    }
}

/// The details Find Book Info can copy from a catalogue.
package enum BookField: String, CaseIterable, Identifiable, Codable {
    case title = "Title", author = "Author", narrator = "Narrator", series = "Series", genres = "Genres", year = "Year"
    case language = "Language"
    case description = "Description", cover = "Cover", chapters = "Chapters"
    package var id: String { rawValue }
}

/// A detail copied from a catalogue: where from, and the value it set.
package struct FoundDetail: Codable, Hashable {
    package var source: String
    package var value: String

    package init(source: String, value: String) {
        self.source = source
        self.value = value
    }
}

extension Book {
    /// The detail's current value in the comparable form Find Book Info records.
    package func detailValue(_ field: BookField) -> String {
        switch field {
        case .title: return metadata.title
        case .author: return metadata.author
        case .narrator: return metadata.narratedBy
        case .series: return metadata.seriesLine
        case .genres: return metadata.genre
        case .year: return metadata.year.map(String.init) ?? ""
        case .language: return metadata.language ?? ""
        case .description: return metadata.description
        case .cover: return coverArtName ?? ""
        case .chapters: return chapters.map(\.name).joined(separator: "\n")
        }
    }

    /// Notes where each detail came from (a catalogue, or Find Chapters), with the value it
    /// holds now, so the detail shows as found there until it is changed. Part of the edit
    /// that set the details, so one Undo takes both back.
    package mutating func recordSources(_ sources: [BookField: String]) {
        guard !sources.isEmpty else { return }
        var found = metadata.detailSources ?? [:]
        for (field, source) in sources { found[field.rawValue] = FoundDetail(source: source, value: detailValue(field)) }
        metadata.detailSources = found
    }
}

extension LibraryData {
    /// The current book's `Book.detailValue`.
    package func detailValue(_ field: BookField) -> String { book.detailValue(field) }

    /// The current book's `Book.recordSources`.
    package mutating func recordSources(_ sources: [BookField: String]) { book.recordSources(sources) }

    /// Sources of the details that still hold the value a catalogue gave them, grouped by
    /// catalogue in the order fields are listed: [("AudioSilo", [.title, .author]), ...].
    package var foundDetails: [(source: String, fields: [BookField])] {
        guard let found = metadata.detailSources else { return [] }
        var groups: [(source: String, fields: [BookField])] = []
        for field in BookField.allCases {
            guard let detail = found[field.rawValue], detail.value == detailValue(field), !detail.value.isEmpty else { continue }
            if let i = groups.firstIndex(where: { $0.source == detail.source }) {
                groups[i].fields.append(field)
            } else {
                groups.append((detail.source, [field]))
            }
        }
        return groups
    }
}

package struct Metadata: Codable, Hashable {
    package var title = ""
    package var author = ""
    package var genre = "Audiobooks"
    package var narratedBy = ""
    package var date: Date?
    package var copyright = ""
    package var comments = ""
    package var description = ""
    package var lyrics = ""
    package var encodedBy = ""
    package var encodedWith = Metadata.defaultEncodedWith
    /// Unabridged or abridged, when known (written as a free-form iTunes ABRIDGED tag).
    package var edition: Edition?
    /// Which catalogue each detail was copied from by Find Book Info, with the value it set,
    /// so a detail edited afterwards no longer claims its source. Not written to the book.
    package var detailSources: [String: FoundDetail]?
    /// Series the book belongs to and its place in it ("1", "2.5"). Stored optional so
    /// books saved before series existed still open.
    package var seriesName: String?
    package var seriesNumber: String?
    /// How many books the series has ("6" in Book 3 of 6).
    package var seriesCount: String?
    /// The language the book is read in, as a code like "en" or "fi" (see BookLanguage).
    package var language: String?
    /// The ISBNs of the book's edition (its CD set first, then others found), as thirteen
    /// digits: Choose Cover finds covers by them. Not written to the audiobook.
    package var isbns: [String]?

    package var series: String {
        get { seriesName ?? "" }
        set { seriesName = newValue.trimmingCharacters(in: .whitespaces).isEmpty ? nil : newValue }
    }

    package var seriesPosition: String {
        get { seriesNumber ?? "" }
        set { seriesNumber = newValue.trimmingCharacters(in: .whitespaces).isEmpty ? nil : newValue }
    }

    package var seriesTotal: String {
        get { seriesCount ?? "" }
        set { seriesCount = newValue.trimmingCharacters(in: .whitespaces).isEmpty ? nil : newValue }
    }

    /// "The Tidewright Cycle, Book 3 of 5" (or without the count, or just the series name).
    package var seriesLine: String {
        Metadata.seriesLine(name: series, number: seriesPosition, total: seriesTotal)
    }

    package static func seriesLine(name: String, number: String, total: String) -> String {
        let name = name.trimmingCharacters(in: .whitespaces), number = number.trimmingCharacters(in: .whitespaces)
        let total = total.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return "" }
        if number.isEmpty { return name }
        return total.isEmpty ? "\(name), Book \(number)" : "\(name), Book \(number) of \(total)"
    }

    /// The genre field holds one or more genres separated by commas; the window shows each as a tag.
    package var genres: [String] {
        get { genre.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        set {
            var seen = Set<String>()
            genre = newValue.map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
                .joined(separator: ", ")
        }
    }

    /// Genres that only say "this is spoken word" (or are a tagger's default, like ID3's
    /// "Blues"): real genres replace them, and they add nothing to a book's genres.
    package static let placeholderGenres: Set<String> = ["audiobook", "audiobooks", "audio book", "speech", "spoken word",
                                                         "books & spoken", "other", "blues"]

    package static func isPlaceholderGenre(_ genre: String) -> Bool {
        placeholderGenres.contains(genre.trimmingCharacters(in: .whitespaces).lowercased())
    }

    /// The book's genres without the placeholders.
    package var realGenres: [String] { genres.filter { !Self.isPlaceholderGenre($0) } }

    /// The year of `date`. Setting it dates the book midday on 1 January of that year (midday,
    /// so no time zone moves it into another year); nil clears the date.
    package var year: Int? {
        get { date.map { Calendar(identifier: .gregorian).component(.year, from: $0) } }
        set { date = newValue.flatMap { Calendar(identifier: .gregorian).date(from: DateComponents(year: $0, month: 1, day: 1, hour: 12)) } }
    }

    package static let suggestedGenres = ["Fiction", "Non-Fiction", "Fantasy", "Science Fiction", "Mystery", "Thriller",
                                  "Romance", "Horror", "Historical Fiction", "Biography", "Memoir", "History",
                                  "Self-Help", "Business", "Science", "Children's", "Young Adult", "Classics",
                                  "Poetry", "Comedy", "Religion & Spirituality", "Health & Wellness"]

    /// "Encoded with" starts as the app's name, version and system version.
    package static var defaultEncodedWith: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let app = AppVersion.current
        #if os(macOS)
        let system = "macOS"
        #elseif os(Windows)
        let system = "Windows"
        #else
        let system = "Linux"
        #endif
        return "SonusLibri \(app), \(system) \(v.majorVersion).\(v.minorVersion)"
    }

    package init(title: String = "", author: String = "", genre: String = "Audiobooks", narratedBy: String = "", date: Date? = nil, copyright: String = "", comments: String = "", description: String = "", lyrics: String = "", encodedBy: String = "", encodedWith: String = Metadata.defaultEncodedWith, edition: Edition? = nil, detailSources: [String: FoundDetail]? = nil, seriesName: String? = nil, seriesNumber: String? = nil, seriesCount: String? = nil, language: String? = nil) {
        self.title = title
        self.author = author
        self.genre = genre
        self.narratedBy = narratedBy
        self.date = date
        self.copyright = copyright
        self.comments = comments
        self.description = description
        self.lyrics = lyrics
        self.encodedBy = encodedBy
        self.encodedWith = encodedWith
        self.edition = edition
        self.detailSources = detailSources
        self.seriesName = seriesName
        self.seriesNumber = seriesNumber
        self.seriesCount = seriesCount
        self.language = language
    }
}

package enum Edition: String, Codable, CaseIterable, Identifiable {
    case unabridged = "Unabridged"
    case abridged = "Abridged"
    package var id: String { rawValue }
}

/// A choice kept by its name in `book.json` and in settings. Earlier versions kept some choices
/// as numbers; those are still read.
package protocol StoredChoice: RawRepresentable, CaseIterable, Codable, Hashable, Identifiable, Sendable where RawValue == String {
    /// What earlier versions kept as a number, by that number.
    static var earlierNumbers: [Int: Self] { get }
    /// Used for a value this version doesn't know.
    static var unknown: Self { get }
}

extension StoredChoice {
    package var id: String { rawValue }

    package static func read(from decoder: Decoder) throws -> Self {
        let value = try decoder.singleValueContainer()
        if let name = try? value.decode(String.self) { return Self(rawValue: name) ?? unknown }
        if let number = try? value.decode(Int.self) { return earlierNumbers[number] ?? unknown }
        return unknown
    }

    /// A choice from a settings value (a name, or an earlier version's number).
    package static func read(stored: Any?) -> Self? {
        if let name = stored as? String { return Self(rawValue: name) }
        if let number = stored as? Int { return earlierNumbers[number] }
        return nil
    }
}

package enum AudioEncoder: String, StoredChoice {
    case aac
    case heAAC = "he-aac"

    package static let earlierNumbers: [Int: AudioEncoder] = [0: .aac, 10: .heAAC]
    package static let unknown = AudioEncoder.aac
    package init(from decoder: Decoder) throws { self = try Self.read(from: decoder) }

    package var title: String { self == .aac ? "AAC" : "HE-AAC" }
    package var formatID: UInt32 { self == .aac ? AudioFormat.aac : AudioFormat.heAAC }
}

/// Quality choices, made for spoken word. Same as Source (the default) keeps the files' own
/// quality; Stereo and Mono are AAC at 44.1 kHz, full quality for a voice; the smaller ones are
/// HE-AAC, which keeps speech clear at half the size; Custom is whatever the person sets.
package enum QualityPreset: String, StoredChoice {
    case source
    case stereo
    case stereoSmall = "stereo-small"
    case stereoLong = "stereo-long"
    case mono
    case monoSmall = "mono-small"
    case monoLong = "mono-long"
    case music
    case custom

    package static let earlierNumbers: [Int: QualityPreset] =
        [40: .source, 0: .stereo, 12: .stereo, 22: .stereoSmall, 10: .mono, 20: .monoSmall, 30: .custom]
    package static let unknown = QualityPreset.custom
    package init(from decoder: Decoder) throws { self = try Self.read(from: decoder) }

    package static var menuOrder: [QualityPreset] { [.source, .stereo, .stereoSmall, .stereoLong, .mono, .monoSmall, .monoLong, .music, .custom] }

    /// The name alone ("Mono"); menus show `menuTitle`, with the numbers.
    package var title: String {
        switch self {
        case .source: return "Same as Source"
        case .stereo: return "Stereo"
        case .stereoSmall: return "Stereo, Smaller Files"
        case .stereoLong: return "Stereo, Long Books"
        case .mono: return "Mono"
        case .monoSmall: return "Mono, Smaller Files"
        case .monoLong: return "Mono, Long Books"
        case .music: return "Music"
        case .custom: return "Custom…"
        }
    }

    /// "Mono · 64 Kbps · 44.1 kHz": the name with the bit rate and sample rate it makes.
    package var menuTitle: String {
        guard let s = settings else { return title }
        return "\(title) · \(s.dataRate / 1000) Kbps · \(AudioFile.kHz(s.sampleRate)) kHz"
    }

    /// What a fixed choice is made with; nil for Same as Source and Custom. The Long Books
    /// choices are at 32 kHz, which a voice doesn't miss: a part can then be 18.5 hours instead
    /// of 13.5 (see `AudiobookOptions.maximumPartSeconds`).
    package var settings: (encoder: AudioEncoder, dataRate: Int, channels: Int, sampleRate: Double)? {
        switch self {
        case .stereo: return (.aac, 96_000, 2, 44_100)
        case .stereoSmall: return (.heAAC, 48_000, 2, 44_100)
        case .stereoLong: return (.aac, 80_000, 2, 32_000)
        case .mono: return (.aac, 64_000, 1, 44_100)
        case .monoSmall: return (.heAAC, 32_000, 1, 44_100)
        case .monoLong: return (.aac, 48_000, 1, 32_000)
        // Music CDs (the Audiobook / Music switch): AAC as music shops sell it.
        case .music: return (.aac, 256_000, 2, 44_100)
        case .source, .custom: return nil
        }
    }

    package var isStereo: Bool { settings?.channels == 2 }
    package var isMono: Bool { settings?.channels == 1 }
}

package enum OutputFormat: String, StoredChoice {
    case m4a
    case m4b

    package static let earlierNumbers: [Int: OutputFormat] = [0: .m4a, 10: .m4b]
    package static let unknown = OutputFormat.m4b
    package init(from decoder: Decoder) throws { self = try Self.read(from: decoder) }

    package var title: String { self == .m4b ? "Audiobook (.m4b)" : "Music (.m4a)" }
    package var fileExtension: String { rawValue }
}

/// How a book longer than the target length is split into files ("parts").
package enum PartStyle: String, StoredChoice {
    case betweenFiles = "files"
    case betweenChapters = "chapters"
    case equalLength = "equal"
    case perChapter = "per-chapter"

    package static let earlierNumbers: [Int: PartStyle] = [0: .betweenFiles, 5: .betweenChapters, 10: .equalLength, 20: .perChapter]
    package static let unknown = PartStyle.betweenFiles
    package init(from decoder: Decoder) throws { self = try Self.read(from: decoder) }

    package var title: String {
        switch self {
        case .betweenFiles: return "Split at File Ends"
        case .betweenChapters: return "Split at Chapter Ends"
        case .equalLength: return "Equal Parts"
        case .perChapter: return "One File per Chapter"
        }
    }

    /// Whether the number of parts is chosen (the Parts slider); One File per Chapter has a part per chapter.
    package var usesPartCount: Bool { self != .perChapter }

    /// Plain description shown under the menu in Audiobook Options.
    package var explanation: String {
        switch self {
        case .betweenFiles, .betweenChapters:
            let unit = self == .betweenChapters ? "chapter" : "file"
            return "The book is made into the number of parts chosen below, about the same length, each ending where a \(unit) "
                + "ends (16 hours in two parts: about 8 hours each). A \(unit) is only cut inside when it is half again as long as a part."
        case .equalLength:
            return "The book is made into the number of parts chosen below, all exactly the same length. "
                + "A part may start in the middle of a chapter."
        case .perChapter:
            return "Every chapter becomes a file of its own. A chapter too long for one file is cut into equal pieces."
        }
    }
}

/// Audio settings a book is built (or CDs are imported) with. Starts as Mono.
package struct AudioSettings: Codable, Hashable {
    package var preset: QualityPreset = .mono
    package var encoder: AudioEncoder = .aac
    package var dataRate: Int = 64_000
    package var channels: Int = 1
    package var sampleRate: Double = 44_100
    /// Join files that already have the right format without encoding them again.
    package var passthrough = true

    /// Takes a quality choice's encoder and numbers (Same as Source and Custom keep them).
    package mutating func applyPreset(_ p: QualityPreset) {
        preset = p
        guard let s = p.settings else { return }
        (encoder, dataRate, channels, sampleRate) = (s.encoder, s.dataRate, s.channels, s.sampleRate)
    }

    /// Whether these files can be joined as they are: they share one AAC format, of either kind
    /// for Same as Source. Any other quality only keeps files that already are that quality (its
    /// encoder, channels and sample rate, and a bit rate within an eighth of it); otherwise the
    /// book is made at the chosen quality, so choosing one always changes the book.
    package func canJoinUnchanged(_ files: [AudioFile]) -> Bool {
        if preset == .source { return AudioFile.canPassThrough(files, encoder: .aac) || AudioFile.canPassThrough(files, encoder: .heAAC) }
        return AudioFile.canPassThrough(files, encoder: encoder) && files.allSatisfy { f in
            f.channels == channels && f.sampleRate == sampleRate && abs(f.bitRate - Double(dataRate)) <= Double(dataRate) / 8
        }
    }

    /// Whether creating the audiobook joins these files as they are (pass through on, and they can be).
    package func passesThrough(_ files: [AudioFile]) -> Bool { passthrough && canJoinUnchanged(files) }

    /// The settings the audiobook is really made with. Same as Source takes the files' most channels (at most
    /// stereo; mono when stereo files carry the same sound twice), highest data rate and highest
    /// sample rate; lossless files (CDs ripped as Apple Lossless) count as the Stereo or Mono
    /// choice's rate. Then everything moves to what the encoder can make.
    package func resolved(for files: [AudioFile]) -> AudioSettings {
        guard preset == .source, !files.isEmpty else { return fittedToEncoder() }
        var r = self
        r.channels = min(2, max(1, files.map(\.effectiveChannels).max() ?? 1))
        let full = Double((r.channels == 2 ? QualityPreset.stereo : .mono).settings?.dataRate ?? 64_000)
        let wanted = files.map { $0.isLossless ? full : $0.bitRate }.max() ?? full
        let rates = (encoder == .heAAC ? Self.heDataRatesKbps : Self.dataRatesKbps).map { Double($0 * 1000) }
        r.dataRate = Int(Self.nearest(rates, to: wanted) ?? full)
        r.sampleRate = Self.nearest(Self.sampleRates, to: files.map(\.sampleRate).max() ?? 44_100) ?? 44_100
        return r.fittedToEncoder()
    }

    private static func nearest(_ values: [Double], to target: Double) -> Double? {
        values.min { abs($0 - target) < abs($1 - target) }
    }

    /// The same settings moved to what Apple's encoder can make. Each sample rate and channel
    /// count allows only some bit rates (AAC mono at 22.05 kHz: 16–64 Kbps; stereo at 44.1 kHz:
    /// 64–320 Kbps), and HE-AAC needs at least 16 kHz. Asking for anything else fails with
    /// "Cannot Encode Media", so the bit rate goes to the nearest allowed one and a sample rate
    /// the encoder can't take goes up to the next one it can.
    package func fittedToEncoder() -> AudioSettings {
        var r = self
        var rates = Self.encodableRates(r.encoder.formatID, sampleRate: r.sampleRate, channels: r.channels)
        if rates.isEmpty {
            for rate in Self.sampleRates where rate > r.sampleRate {
                let found = Self.encodableRates(r.encoder.formatID, sampleRate: rate, channels: r.channels)
                if !found.isEmpty { r.sampleRate = rate; rates = found; break }
            }
        }
        if !rates.isEmpty, !rates.contains(r.dataRate) {
            r.dataRate = rates.min { abs($0 - r.dataRate) < abs($1 - r.dataRate) } ?? r.dataRate
        }
        return r
    }

    /// Bit rates (bits per second) the system encoder offers for a format, sample rate and
    /// channel count, read from the encoder itself; empty when it can't encode that at all.
    package static func encodableRates(_ formatID: UInt32, sampleRate: Double, channels: Int) -> [Int] {
        let key = "\(formatID)-\(sampleRate)-\(channels)"
        if let known = EncoderRateCache.shared.get(key) { return known }
        let rates = Platform.audio.encodableBitRates(format: formatID, sampleRate: sampleRate, channels: channels)
        EncoderRateCache.shared.set(key, rates)
        return rates
    }

    package var summary: String {
        preset == .source ? "Same quality as the source files" : numbersSummary
    }

    /// "Match the disc" when importing a CD: Stereo for a stereo disc, Mono for a mono one.
    package func matchingDisc(stereo: Bool) -> AudioSettings {
        var r = self
        r.applyPreset(stereo ? .stereo : .mono)
        r.passthrough = false
        return r
    }

    /// Settings that make audio the same format as these files (AAC or HE-AAC, one channel
    /// count and sample rate), so a disc added to a set can be joined with the others without
    /// encoding again; nil when the files don't share one such format.
    package static func matching(_ files: [AudioFile]) -> AudioSettings? {
        guard let first = files.first else { return nil }
        let encoder: AudioEncoder
        if AudioFile.canPassThrough(files, encoder: .aac) { encoder = .aac }
        else if AudioFile.canPassThrough(files, encoder: .heAAC) { encoder = .heAAC }
        else { return nil }
        var r = AudioSettings(preset: .custom, encoder: encoder, channels: first.channels, sampleRate: first.sampleRate, passthrough: false)
        let rates = (encoder == .heAAC ? heDataRatesKbps : dataRatesKbps).map { Double($0 * 1000) }
        r.dataRate = Int(nearest(rates, to: files.map(\.bitRate).max() ?? 64_000) ?? 64_000)
        return r.fittedToEncoder()
    }

    package var numbersSummary: String {
        "\(dataRate / 1000) Kbps, \(channels == 1 ? "Mono" : "Stereo"), \(AudioFile.kHz(sampleRate)) kHz"
    }

    package static let dataRatesKbps = [16, 20, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320]
    package static let heDataRatesKbps = [16, 20, 24, 32, 40, 48, 56, 64, 80]
    package static let sampleRates: [Double] = [11_025, 22_050, 32_000, 44_100, 48_000]

    package init(preset: QualityPreset = .mono, encoder: AudioEncoder = .aac, dataRate: Int = 64_000, channels: Int = 1,
                 sampleRate: Double = 44_100, passthrough: Bool = true) {
        self.preset = preset
        self.encoder = encoder
        self.dataRate = dataRate
        self.channels = channels
        self.sampleRate = sampleRate
        self.passthrough = passthrough
    }

    private enum CodingKeys: String, CodingKey { case preset, encoder, dataRate, channels, sampleRate, passthrough }

    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let base = AudioSettings()
        preset = try c.decodeIfPresent(QualityPreset.self, forKey: .preset) ?? base.preset
        encoder = try c.decodeIfPresent(AudioEncoder.self, forKey: .encoder) ?? base.encoder
        dataRate = try c.decodeIfPresent(Int.self, forKey: .dataRate) ?? base.dataRate
        channels = try c.decodeIfPresent(Int.self, forKey: .channels) ?? base.channels
        sampleRate = try c.decodeIfPresent(Double.self, forKey: .sampleRate) ?? base.sampleRate
        passthrough = try c.decodeIfPresent(Bool.self, forKey: .passthrough) ?? base.passthrough
        // Settings saved under a choice that is made differently now keep their numbers and
        // show as Custom.
        if let s = preset.settings, s.encoder != encoder || s.dataRate != dataRate || s.channels != channels || s.sampleRate != sampleRate {
            preset = .custom
        }
    }
}

/// Encoder answers don't change while the app runs; asking once per combination is enough.
private final class EncoderRateCache: Sendable {
    static let shared = EncoderRateCache()
    private let rates = Mutex<[String: [Int]]>([:])

    func get(_ key: String) -> [Int]? { rates.withLock { $0[key] } }
    func set(_ key: String, _ value: [Int]) { rates.withLock { $0[key] = value } }
}

package struct AudiobookOptions: Codable, Hashable {
    /// New books keep the source files' quality.
    package var audio = AudioSettings(preset: .source)
    /// Only audiobooks (.m4b) are made for now (owner, December 2026): a book saved, ripped or
    /// set as music (.m4a) is made as an audiobook. What was saved stays in `savedFormat`, so
    /// music comes back by returning that here.
    package var format: OutputFormat {
        get { .m4b }
        set { savedFormat = newValue }
    }
    private var savedFormat: OutputFormat = .m4b
    package var partStyle: PartStyle = .betweenFiles
    /// How many files the book is made into, as chosen on the Parts slider; nil lets its length
    /// decide (`automaticPartCount`). Either way never fewer than the longest part every player
    /// can take allows (`partsToMake`). Kept per book: a new book starts automatic.
    package var partCount: Int?
    /// Level the volume (#11): every disc and file brought to one loudness when the book is
    /// created. nil follows Settings → Output (`levelByDefaultKey`); a book's own choice wins.
    package var levelVolume: Bool?

    private enum CodingKeys: String, CodingKey { case audio, savedFormat = "format", partStyle, partCount, levelVolume }

    /// Where Settings keeps whether books are levelled unless they say otherwise.
    package static let levelByDefaultKey = "levelVolume"

    /// Whether the book is levelled when it is created.
    package var levels: Bool { levelVolume ?? Platform.settings.bool(forKey: Self.levelByDefaultKey) }

    /// Whether creating joins these files as they are: not when levelling, which changes the
    /// sound and so encodes it again.
    package func passesThrough(_ files: [AudioFile]) -> Bool { !levels && audio.passesThrough(files) }

    /// Parts no shorter than this when choosing how many, so the slider's stops grow with the
    /// book: a 13 hour book goes up to 4 parts, a 30 hour one to 10.
    package static let shortestChosenPart = 3 * 3600.0
    /// Largest part file in bytes: 4 GB is where older players and FAT32 memory cards stop
    /// (32-bit file offsets); kept a little under.
    package static let maximumPartBytes = 3_900_000_000.0

    /// Sample rate the built parts will have: the sources' own when they pass through,
    /// otherwise the chosen one.
    package func outputSampleRate(for chapters: [Chapter]) -> Double {
        let files = chapters.flatMap(\.files)
        if passesThrough(files), files[0].sampleRate > 0 { return files[0].sampleRate }
        return audio.resolved(for: files).sampleRate
    }

    /// Bit rate the built parts will have: the sources' own when they pass through,
    /// otherwise the chosen one.
    package func outputBitRate(for chapters: [Chapter]) -> Double {
        let files = chapters.flatMap(\.files)
        if passesThrough(files) { return files.map(\.bitRate).max() ?? Double(audio.dataRate) }
        return Double(audio.resolved(for: files).dataRate)
    }

    /// About how large the finished audiobook will be, all parts together.
    package func estimatedBytes(for chapters: [Chapter]) -> Int64 {
        let files = chapters.flatMap(\.files)
        if passesThrough(files) { return files.reduce(0) { $0 + Int64($1.duration * $1.bitRate / 8) } }
        let seconds = files.reduce(0) { $0 + $1.duration }
        return Int64(seconds * Double(audio.resolved(for: files).dataRate) / 8)
    }

    private static let rememberedKey = "lastBuildOptions"

    /// New books start with the options last chosen in Audiobook Options (the defaults when none
    /// were, or they can't be read), except the number of parts: that belongs to one book, so a
    /// new book's length decides it.
    package static var remembered: AudiobookOptions {
        remembered(from: Platform.settings.data(forKey: rememberedKey))
    }

    /// The options a new book starts with, from what `remember()` saved.
    package static func remembered(from data: Data?) -> AudiobookOptions {
        guard let data, var options = try? JSONDecoder().decode(AudiobookOptions.self, from: data) else {
            return AudiobookOptions()
        }
        options.partCount = nil
        // Whether to level follows Settings for a new book, not the book chosen last.
        options.levelVolume = nil
        return options
    }

    package func remember() {
        if let data = try? JSONEncoder().encode(self) { Platform.settings.set(data, forKey: Self.rememberedKey) }
    }

    /// Longest part in seconds, in quarter hours, that every player can take:
    /// - at most Int32.max samples at the output rate: many Apple devices and older players
    ///   count samples in a signed 32-bit number, so 13.5 hours at 44.1 kHz (the exact limit is
    ///   13 h 31 min), 18.5 at 32 kHz, 27 at 22.05 kHz; the channels don't change it;
    /// - and under 4 GB (`maximumPartBytes`), which depends on the bit rate.
    /// Quarter hours, not whole hours: a 13-hour CD set at 44.1 kHz fits in one file (whole
    /// hours made the limit 13 h and split a set of 13 h 00 min 07 s in two).
    /// Current macOS plays longer files (a 30-hour, 44.1 kHz M4B was checked with TryCreate),
    /// but phones, older players and car stereos may not.
    package func maximumPartSeconds(for chapters: [Chapter]) -> Double {
        Self.maximumPartSeconds(sampleRate: outputSampleRate(for: chapters), bitRate: outputBitRate(for: chapters))
    }

    /// The same limit for a sample rate and bit rate, as quality menus show it.
    package static func maximumPartSeconds(sampleRate: Double, bitRate: Double) -> Double {
        let quarters = { (seconds: Double) in (seconds / 900).rounded(.towardZero) * 900 }
        let bySamples = quarters(Double(Int32.max) / max(sampleRate, 1))
        let bySize = quarters(maximumPartBytes * 8 / max(bitRate, 1))
        return max(3600, min(bySamples, bySize))
    }

    /// Longest part in hours every player can take (see `maximumPartSeconds`).
    package func maximumPartLength(for chapters: [Chapter]) -> Double {
        maximumPartSeconds(for: chapters) / 3600
    }

    /// How many parts a book of this length gets when none is chosen: one up to 14 hours, two up
    /// to 25, three up to 35, four up to 50, then one more for each 12.5 hours past that.
    package static func automaticPartCount(seconds: Double) -> Int {
        let hours = seconds / 3600
        switch hours {
        case ...14: return 1
        case ...25: return 2
        case ...35: return 3
        case ...50: return 4
        default: return 4 + Int(((hours - 50) / 12.5).rounded(.up))
        }
    }

    /// The fewest parts no longer than `longest` seconds.
    package static func fewestParts(seconds: Double, longest: Double) -> Int {
        max(1, Int((seconds / max(longest, 1) - 1e-9).rounded(.up)))
    }

    /// The most parts the slider offers: as many as the book has room for at three hours each
    /// (`shortestChosenPart`), never fewer than the automatic count or the fewest it needs.
    package static func mostParts(seconds: Double, longest: Double) -> Int {
        max(fewestParts(seconds: seconds, longest: longest), automaticPartCount(seconds: seconds), Int(seconds / shortestChosenPart))
    }

    /// The number of parts a book of `seconds` is made into: the count chosen, else the one its
    /// length gives, never fewer than parts of at most `longest` seconds need.
    package func partsToMake(seconds: Double, longest: Double) -> Int {
        let wanted = partCount ?? Self.automaticPartCount(seconds: seconds)
        return min(max(wanted, Self.fewestParts(seconds: seconds, longest: longest)), Self.mostParts(seconds: seconds, longest: longest))
    }

    package func partsToMake(for chapters: [Chapter]) -> Int {
        partsToMake(seconds: chapters.reduce(0) { $0 + $1.duration }, longest: maximumPartSeconds(for: chapters))
    }

    package init(format: OutputFormat = .m4b, partStyle: PartStyle = .betweenFiles, partCount: Int? = nil) {
        self.format = format
        self.partStyle = partStyle
        self.partCount = partCount
    }
}

extension AudioFile {
    /// Whether files can be joined into one track without encoding: each is the encoder's
    /// format with a single format description, and all share one sample rate and channel
    /// count (packets of one track must).
    package static func canPassThrough(_ files: [AudioFile], encoder: AudioEncoder) -> Bool {
        guard let first = files.first else { return false }
        return files.allSatisfy { f in
            f.formatDescriptionCount <= 1 && (encoder == .aac ? f.isAAC : f.isHEAAC)
                && f.sampleRate == first.sampleRate && f.channels == first.channels
        }
    }
}

/// How Rename Chapters names chapters: a pattern with placeholders (ChapterRenamer), the first
/// number, and whether numbers get leading zeros.
package struct RenameOptions: Codable, Hashable {
    package var format = ChapterRenamer.standard
    package var startNumber = 1
    package var padNumbers = false
    package var digits = 2

    package init(format: String = ChapterRenamer.standard, startNumber: Int = 1, padNumbers: Bool = false, digits: Int = 2) {
        self.format = format
        self.startNumber = startNumber
        self.padNumbers = padNumbers
        self.digits = digits
    }

    private enum CodingKeys: String, CodingKey { case format, startNumber, padNumbers, digits }

    /// Patterns saved by earlier versions, with their codes, are read as placeholders.
    package init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = ChapterRenamer.fromEarlierCodes(try c.decodeIfPresent(String.self, forKey: .format) ?? ChapterRenamer.standard)
        startNumber = try c.decodeIfPresent(Int.self, forKey: .startNumber) ?? 1
        padNumbers = try c.decodeIfPresent(Bool.self, forKey: .padNumbers) ?? false
        digits = try c.decodeIfPresent(Int.self, forKey: .digits) ?? 2
    }
}

/// How a disc's rip went, by the rip checks (AccurateRip, the length check, the careful reader)
/// and the tracks that couldn't be read: green when nothing was found, yellow for a few
/// doubtful tracks, red when tracks are missing or cut short or most of them disagree.
package struct DiscCheck: Codable, Hashable, Sendable {
    package enum Level: String, Codable, Sendable { case good, minor, severe }
    package var level: Level
    /// What was found, one line each; empty when the disc is good.
    package var notes: [String]
    /// For an earlier rip brought in from files (#18), what its ripper's log says
    /// ("EAC log: all 18 tracks accurately ripped (5 rips agree), no errors").
    package var ripLog: String?
    /// The tracks in doubt, as the disc's report and the tracks' marks show them; nil for a
    /// disc checked before there were these.
    package var tracks: [TrackCheck]?

    package init(level: Level, notes: [String] = [], ripLog: String? = nil, tracks: [TrackCheck]? = nil) {
        self.level = level
        self.notes = notes
        self.ripLog = ripLog
        self.tracks = tracks
    }

    /// The verdict from the problems found: tracks that couldn't be read or are cut short are
    /// severe; tracks that only disagree with other people's rips are minor, unless they are
    /// more than a third of the disc's tracks. `services` are the databases of other people's
    /// rips asked, in order, with the tracks each matched; `unread`, tracks that couldn't be
    /// read at all; `carefully`, the tracks read with the careful reader.
    package static func from(skipped: [String], problems: [RipProblem], trackCount: Int,
                             services: [(name: String, matched: Set<Int>)] = [], unread: Set<Int> = [],
                             carefully: Set<Int> = []) -> DiscCheck {
        let notes = skipped + problems.map(\.message)
        guard !notes.isEmpty else { return DiscCheck(level: .good) }
        let doubtful = Set(problems.compactMap(\.track)).count
        let severe = !skipped.isEmpty || problems.contains { $0.severe } || (trackCount > 0 && doubtful * 3 > trackCount)
        let numbers = Set(problems.compactMap(\.track)).union(unread).sorted()
        let tracks = numbers.map { number in
            let own = problems.filter { $0.track == number && $0.service == nil }
            let differing = Set(problems.filter { $0.track == number }.compactMap(\.service))
            return TrackCheck(
                track: number,
                services: services.map { service in
                    ServiceVerdict(service: service.name, verdict: differing.contains(service.name) ? .differs
                                   : service.matched.contains(number) ? .matches : .unknown)
                },
                found: (unread.contains(number) ? ["couldn't be read"] : []) + own.map { $0.short ?? $0.message },
                severe: unread.contains(number) || own.contains { $0.severe },
                carefully: carefully.contains(number))
        }
        return DiscCheck(level: severe ? .severe : .minor, notes: notes, tracks: tracks)
    }
}

/// A track in doubt after its disc was ripped: what each database of other people's rips said
/// of it, and what the disc's own reading found.
package struct TrackCheck: Codable, Hashable, Sendable {
    package var track: Int
    /// In the order the databases were asked.
    package var services: [ServiceVerdict]
    /// In a few words each ("0:02 shorter than on the disc", "couldn't be read").
    package var found: [String]
    /// Sound is missing, not only in doubt.
    package var severe: Bool
    /// Read with the careful reader already: only a cleaner disc can help it now.
    package var carefully: Bool

    package init(track: Int, services: [ServiceVerdict], found: [String], severe: Bool, carefully: Bool) {
        self.track = track
        self.services = services
        self.found = found
        self.severe = severe
        self.carefully = carefully
    }
}

/// What one database of other people's rips said of a track: it matches, it differs, or the
/// database has no rips of it to compare with (or wasn't reached).
package struct ServiceVerdict: Codable, Hashable, Sendable {
    package enum Verdict: String, Codable, Sendable { case matches, differs, unknown }
    package var service: String
    package var verdict: Verdict

    package init(service: String, verdict: Verdict) {
        self.service = service
        self.verdict = verdict
    }
}

/// One audiobook in the library: its files and chapters, details, cover and build settings,
/// kept in its folder's book.json.
package struct Book: Codable, Identifiable, Equatable {
    package var id = UUID()
    package var metadata = Metadata()
    package var coverArtName: String?
    package var chapters: [Chapter] = []
    package var audiobookOptions = AudiobookOptions.remembered
    /// The book's folder in the library (Author / Title), made when it is first written; each
    /// CD goes in a "CD n" folder inside it.
    package var folderName: String?
    /// How many CDs have been imported into the book.
    package var discsImported: Int?
    /// How many CDs the book's set has, as typed when importing ("of 30").
    package var discCount: Int?
    /// The chapter headings heard in the book were looked at and turned down: they aren't
    /// offered again until Find Chapters is asked for the book.
    package var headingsSetAside: Bool?
    /// When the book was last made into an audiobook, and the files that made.
    package var lastCreated: Date?
    package var createdFiles: [String]?
    /// What the book was when it was created (CreatedKey), to tell when it changed since.
    package var createdAs: CreatedKey?
    /// Each ripped disc's own length by its table of contents, in seconds, by disc number
    /// ("3"), to compare with what was ripped.
    package var discLengths: [String: Double]?
    /// What the rip checks found on each disc, by disc number: the disc's traffic light.
    package var discChecks: [String: DiscCheck]?
    /// What preparing the book found for it (a catalogue match, a chapter list), until reviewed.
    package var preparation: BookPreparation?

    /// The numbers of the CDs whose tracks are in the book. Discs can come in any order.
    package var importedDiscs: Set<Int> { Set(chapters.compactMap(\.disc)) }

    /// The discs of the set still to import, lowest first; empty when the set's size isn't known.
    package var missingDiscs: [Int] {
        guard let discCount, discCount > 0 else { return [] }
        let have = importedDiscs
        return (1...discCount).filter { !have.contains($0) }
    }

    /// The disc to expect next: the lowest missing one, or the one after the highest so far.
    package var nextDisc: Int { nextDisc(excluding: []) }

    /// The disc to expect next when discs `reserved` are being ripped in other drives (#16).
    package func nextDisc(excluding reserved: Set<Int>) -> Int {
        if let free = missingDiscs.first(where: { !reserved.contains($0) }) { return free }
        return (importedDiscs.union(reserved).max() ?? 0) + 1
    }

    /// How far the set is ripped (0…1), when its size is known and some discs are still to go.
    package var ripProgress: Double? {
        guard let discCount, discCount > 0, !missingDiscs.isEmpty else { return nil }
        return Double(discCount - missingDiscs.count) / Double(discCount)
    }

    /// "3 of 12 discs ripped; still to go: 1, 4–12" or "All 12 discs ripped"; nil when the set's
    /// size isn't known.
    package var discsRippedText: String? {
        guard let discCount, discCount > 0 else { return nil }
        let missing = missingDiscs
        return missing.isEmpty ? "All \(discCount) discs ripped"
            : "\(discCount - missing.count) of \(discCount) discs ripped; still to go: \(CDRip.discList(missing))"
    }

    /// The rip checks' verdict on a disc; nil for discs ripped before checks were kept.
    package func check(ofDisc disc: Int) -> DiscCheck? { discChecks?[String(disc)] }

    /// The disc's own length by its table of contents; nil when it wasn't recorded.
    package func length(ofDisc disc: Int) -> Double? { discLengths?[String(disc)] }

    /// The length of a disc's tracks in the book.
    package func rippedLength(ofDisc disc: Int) -> Double {
        chapters.filter { $0.disc == disc }.reduce(0) { $0 + $1.duration }
    }

    /// Some CDs of a set are in and more are expected (some are missing, or the size isn't known).
    /// The number of discs a catalogue's CD set gives the book: for a book of discs that has
    /// no count of its own, when the discs it has fit the set.
    package func discCountToFill(from match: BookResult) -> Int? {
        guard discCount == nil, let highest = importedDiscs.max(), let count = match.discCount, count >= highest else { return nil }
        return count
    }

    package var awaitsMoreDiscs: Bool {
        guard !importedDiscs.isEmpty else { return false }
        return discCount.map { _ in !missingDiscs.isEmpty } ?? true
    }

    package var duration: Double { chapters.reduce(0) { $0 + $1.duration } }
    package var fileCount: Int { chapters.reduce(0) { $0 + $1.files.count } }
    package var displayTitle: String { metadata.title.trimmingCharacters(in: .whitespaces).isEmpty ? "Untitled Book" : metadata.title }
    /// What a book without an author is shown and filed under.
    package static let unknownAuthor = "Unknown Author"
    package var displayAuthor: String {
        let author = metadata.author.trimmingCharacters(in: .whitespaces)
        return author.isEmpty ? Self.unknownAuthor : author
    }
    /// "Title — Author" for book lists.
    package var listTitle: String {
        let author = metadata.author.trimmingCharacters(in: .whitespaces)
        return author.isEmpty ? displayTitle : "\(displayTitle) — \(author)"
    }

    /// Keys in book.json; three keep the names earlier versions saved them under.
    private enum CodingKeys: String, CodingKey {
        case id, metadata, coverArtName, chapters, folderName, discsImported, discCount, discLengths, discChecks, createdAs, headingsSetAside, preparation
        case audiobookOptions = "buildOptions"
        case lastCreated = "lastBuilt"
        case createdFiles = "builtFiles"
    }

    package init(id: UUID = UUID(), metadata: Metadata = Metadata(), coverArtName: String? = nil, chapters: [Chapter] = [], audiobookOptions: AudiobookOptions = AudiobookOptions.remembered, folderName: String? = nil, discsImported: Int? = nil, discCount: Int? = nil, lastCreated: Date? = nil, createdFiles: [String]? = nil) {
        self.id = id
        self.metadata = metadata
        self.coverArtName = coverArtName
        self.chapters = chapters
        self.audiobookOptions = audiobookOptions
        self.folderName = folderName
        self.discsImported = discsImported
        self.discCount = discCount
        self.lastCreated = lastCreated
        self.createdFiles = createdFiles
    }
}

/// The library's books plus the settings shared by all of them, as the window works on them
/// (each book is kept in its own book.json, the shared settings in library.json). The
/// details, chapters, cover and options read and written here are the current book's.
package struct LibraryData {
    package var books: [Book] = [Book()] { didSet { if books.isEmpty { books = [Book()] } } }
    package var currentBook = 0
    package var importAudio = AudioSettings()
    package var renameOptions = RenameOptions()
    /// The disc information chosen for discs (see `LibraryState.discChoices`).
    package var discChoices: [String: String] = [:]

    package init(metadata: Metadata = Metadata(), coverArtName: String? = nil, chapters: [Chapter] = []) {
        books = [Book(metadata: metadata, coverArtName: coverArtName, chapters: chapters)]
    }

    package var current: Int { min(max(currentBook, 0), books.count - 1) }
    package var book: Book {
        get { books[current] }
        set { books[current] = newValue }
    }
    package var metadata: Metadata {
        get { books[current].metadata }
        set { books[current].metadata = newValue }
    }
    package var coverArtName: String? {
        get { books[current].coverArtName }
        set { books[current].coverArtName = newValue }
    }
    package var chapters: [Chapter] {
        get { books[current].chapters }
        set { books[current].chapters = newValue }
    }
    package var audiobookOptions: AudiobookOptions {
        get { books[current].audiobookOptions }
        set { books[current].audiobookOptions = newValue }
    }

    package var duration: Double { book.duration }
    package var fileCount: Int { book.fileCount }
    package var hasManyBooks: Bool { books.count > 1 }
    package var allChapters: [Chapter] { books.flatMap(\.chapters) }

    /// Stored files in two channels never checked for one voice twice (`AudioFile.monoContent`),
    /// each once: books adopted from the library folder before the check was made there.
    package var stereoFilesUnchecked: [String] {
        var seen = Set<String>()
        return allChapters.flatMap(\.files).filter { $0.channels == 2 && $0.monoContent == nil }
            .map(\.storedName).filter { seen.insert($0).inserted }
    }

    package func bookIndex(of id: UUID) -> Int? { books.firstIndex { $0.id == id } }
    /// The book holding a chapter or file (by id), or the book itself.
    package func bookIndex(containing id: UUID) -> Int? {
        books.firstIndex { b in b.id == id || b.chapters.contains { $0.id == id || $0.files.contains { $0.id == id } } }
    }
}

package enum Format {
    /// "1 chapter", "12 chapters": a count with its noun, made plural with an s.
    package static func counted(_ count: Int, _ noun: String) -> String {
        "\(count) \(noun)\(count == 1 ? "" : "s")"
    }

    /// "English", "English or Finnish", "English, Finnish or Swedish".
    package static func either(_ names: [String]) -> String {
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " or " + last
    }

    package static func longDuration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        var parts: [String] = []
        if h > 0 { parts.append("\(Format.counted(h, "hour"))") }
        if m > 0 { parts.append("\(Format.counted(m, "minute"))") }
        if s > 0 || parts.isEmpty { parts.append("\(Format.counted(s, "second"))") }
        return parts.joined(separator: ", ")
    }

    /// A length in hours and minutes: 773 → "12 h 53 min", 480 → "8 h", 45 → "45 min".
    package static func playTime(minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) min" }
        return m == 0 ? "\(h) h" : "\(h) h \(m) min"
    }

    /// `playTime` of seconds, rounded to the minute.
    package static func playTime(seconds: Double) -> String { playTime(minutes: Int((seconds / 60).rounded())) }

    package static func clock(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// Time left of a track, as players show it: "-3:37".
    package static func remaining(_ position: Double, of duration: Double) -> String {
        "-" + clock(max(0, duration - position))
    }

    package static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }
}

/// An error with a message ready to show.
package struct MessageError: LocalizedError {
    package var message: String
    package init(message: String) { self.message = message }
    package var errorDescription: String? { message }
}
