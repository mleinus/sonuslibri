import Foundation

package enum AudioProbeError: LocalizedError {
    case noAudio(String)
    case protected(String)
    package var errorDescription: String? {
        switch self {
        case .noAudio(let n): return "\"\(n)\" doesn't contain audio that can be read."
        case .protected(let n): return "\"\(n)\" is protected (for example an Audible .aa/.aax file) and can't be added."
        }
    }
}

package struct ProbedAudio {
    package var title: String?
    package var duration: Double
    package var formatID: UInt32
    package var formatDescriptionCount: Int
    package var bitRate: Double
    package var channels: Int
    package var sampleRate: Double
    package var artwork: Data?
    package var tags = BookTags()
    /// Chapter marks stored in the file itself.
    package var chapters: [SourceChapter] = []

    package init(title: String? = nil, duration: Double, formatID: UInt32, formatDescriptionCount: Int, bitRate: Double, channels: Int, sampleRate: Double, artwork: Data? = nil, tags: BookTags = BookTags(), chapters: [SourceChapter] = []) {
        self.title = title
        self.duration = duration
        self.formatID = formatID
        self.formatDescriptionCount = formatDescriptionCount
        self.bitRate = bitRate
        self.channels = channels
        self.sampleRate = sampleRate
        self.artwork = artwork
        self.tags = tags
        self.chapters = chapters
    }
}

/// A named chapter at a time on a timeline (inside one file, or across the whole book).
package struct SourceChapter: Hashable, Sendable, Codable {
    package var title: String
    package var start: Double
    package var duration: Double

    package init(title: String, start: Double, duration: Double) {
        self.title = title
        self.start = start
        self.duration = duration
    }
}

/// Book details read from a file's own tags, used to fill in an empty title, author and so on.
package struct BookTags: Hashable {
    package var album: String?
    package var artist: String?
    package var albumArtist: String?
    package var composer: String?
    package var genres: [String] = []
    package var year: Int?
    package var series: String?
    package var seriesPart: String?
    package var seriesTotal: String?
    /// Language code from a LANGUAGE tag, an ID3 language frame or the audio track.
    package var language: String?
    /// The long description, else the short one.
    package var description: String?
    package var copyright: String?

    package var isEmpty: Bool {
        album == nil && artist == nil && albumArtist == nil && composer == nil && genres.isEmpty && year == nil && series == nil
    }

    /// "Series, Book 3", "Series #3", "Series 3", "Series - Book 3 of 6" or "Series Book 3/6" as
    /// name, number and count; text without a number is just the name.
    package static func parseSeries(_ raw: String) -> (name: String, part: String?, total: String?) {
        let text = raw.trimmingCharacters(in: .whitespaces)
        let pattern = #"^(.*?)[\s,;:\-–]*(?:(?:book|bk\.?|volume|vol\.?|part|#)\s*)?(\d+(?:\.\d+)?)(?:\s*(?:/|of)\s*(\d+))?\s*$"#
        if let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
           let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let nameRange = Range(m.range(at: 1), in: text), let partRange = Range(m.range(at: 2), in: text) {
            let name = text[nameRange].trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-–#"))
            let total = Range(m.range(at: 3), in: text).map { String(text[$0]) }
            if !name.isEmpty { return (name, String(text[partRange]), total) }
        }
        return (text, nil, nil)
    }

    /// "3/6" or "3 of 6" as number and count; "3" as just the number.
    package static func splitNumber(_ raw: String) -> (part: String?, total: String?) {
        let pieces = raw.lowercased().components(separatedBy: CharacterSet(charactersIn: "/")).flatMap { $0.components(separatedBy: " of ") }
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return (pieces.first, pieces.count > 1 ? pieces[1] : nil)
    }

    /// Genre tags that only say "this is spoken word" add nothing to a book's genres.
    package static func usefulGenres(_ raw: String) -> [String] {
        let cleaned = raw.replacingOccurrences(of: #"^\(\d+\)"#, with: "", options: .regularExpression)
        return cleaned.split(whereSeparator: { ",;/".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !Metadata.isPlaceholderGenre($0) && Int($0) == nil }
    }

    package init(album: String? = nil, artist: String? = nil, albumArtist: String? = nil, composer: String? = nil, genres: [String] = [], year: Int? = nil, series: String? = nil, seriesPart: String? = nil, seriesTotal: String? = nil, language: String? = nil, description: String? = nil, copyright: String? = nil) {
        self.description = description
        self.copyright = copyright
        self.album = album
        self.artist = artist
        self.albumArtist = albumArtist
        self.composer = composer
        self.genres = genres
        self.year = year
        self.series = series
        self.seriesPart = seriesPart
        self.seriesTotal = seriesTotal
        self.language = language
    }
}

package enum AudioProbe {
    package static let playlistExtensions: Set<String> = ["m3u", "m3u8", "pls"]

    package static let audioExtensions: Set<String> = ["mp3", "m4a", "m4b", "aac", "aif", "aiff", "aifc", "wav", "caf",
                                               "flac", "alac", "mp4", "3gp", "amr", "ac3", "opus"]

    package static func isAudio(_ url: URL) -> Bool {
        if audioExtensions.contains(url.pathExtension.lowercased()) { return true }
        return Platform.isInstalled && Platform.audio.readsAudio(extension: url.pathExtension)
    }

    /// What a look through added files and folders found.
    package struct Scan: Sendable {
        /// The audio files, each folder's in the order Finder sorts names.
        package var audio: [URL] = []
        /// The names in each folder read, by the folder's path: where `EarlierRip.find` looks
        /// for cue sheets and logs, so the folder isn't read a second time.
        package var listings: [String: [String]] = [:]
        /// The look was stopped before it was through.
        package var stopped = false
        /// The files found so far, by path: a file a folder holds and its playlist lists is one file.
        fileprivate var seen: Set<String> = []
    }

    /// Expands folders (sorted the way Finder sorts names) into audio file URLs.
    package static func expand(_ urls: [URL]) -> [URL] { scan(urls).audio }

    /// Looks through files and folders for audio. Each folder is read once, its entries' kind
    /// and size coming with the listing: asking about every file by its path is a trip to the
    /// server each on a network share, which is minutes for a library. `progress` hears the
    /// number of audio files found after each folder, and stops the look by answering false.
    package static func scan(_ urls: [URL], progress: ((Int) -> Bool)? = nil) -> Scan {
        var found = Scan()
        scan(urls, listed: false, into: &found, progress: progress)
        return found
    }

    /// What a folder's listing brings along for each entry (`BookGrouping.withoutCopies` reads
    /// the size).
    private static let listedKeys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]

    /// `listed` URLs come from a folder's listing and know what they are; a link is asked
    /// about, as what it points to counts.
    private static func scan(_ urls: [URL], listed: Bool, into found: inout Scan, progress: ((Int) -> Bool)?) {
        let fm = FileManager.default
        for url in urls {
            if found.stopped { return }
            let isFolder: Bool
            if listed, let known = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
               known.isSymbolicLink == false, let folder = known.isDirectory {
                isFolder = folder
            } else {
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
                isFolder = isDir.boolValue
            }
            if isFolder {
                let children = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: listedKeys,
                                                            options: [.skipsHiddenFiles])) ?? []
                found.listings[url.standardizedFileURL.path] = children.map(\.lastPathComponent)
                let sorted = children.sorted {
                    $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
                }
                scan(sorted, listed: true, into: &found, progress: progress)
                if !found.stopped, let progress, !progress(found.audio.count) { found.stopped = true }
            } else if playlistExtensions.contains(url.pathExtension.lowercased()) {
                scan(playlistEntries(url), listed: false, into: &found, progress: progress)
            } else if isAudio(url), found.seen.insert(url.standardizedFileURL.path).inserted {
                found.audio.append(url)
            }
        }
    }

    /// The files an M3U/M3U8 or PLS playlist lists, in order. Relative paths are relative to the
    /// playlist's folder; web addresses are skipped.
    package static func playlistEntries(_ playlist: URL) -> [URL] {
        guard let raw = try? Data(contentsOf: playlist) else { return [] }
        let text = String(data: raw, encoding: .utf8) ?? String(data: raw, encoding: .isoLatin1) ?? ""
        let folder = playlist.deletingLastPathComponent()
        let isPLS = playlist.pathExtension.lowercased() == "pls"
        var entries: [URL] = []
        for line in text.components(separatedBy: .newlines) {
            var item = line.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\u{FEFF}", with: "")
            if isPLS {
                guard item.lowercased().hasPrefix("file"), let eq = item.firstIndex(of: "=") else { continue }
                item = String(item[item.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            } else if item.isEmpty || item.hasPrefix("#") {
                continue
            }
            if let url = URL(string: item), let scheme = url.scheme?.lowercased() {
                if scheme == "file" { entries.append(url) }
                continue
            }
            let path = item.replacingOccurrences(of: "\\", with: "/")
            entries.append(path.hasPrefix("/") ? URL(fileURLWithPath: path) : folder.appendingPathComponent(path))
        }
        return entries.map(\.standardizedFileURL)
    }

    /// Length, format, tags, cover and chapter marks of an audio file, read by the platform.
    package static func probe(_ url: URL) async throws -> ProbedAudio {
        let ext = url.pathExtension.lowercased()
        if ext == "aa" || ext == "aax" { throw AudioProbeError.protected(url.lastPathComponent) }
        return try await Platform.audio.probe(url)
    }

    /// A file's length in seconds, without reading the rest of what `probe` reads.
    package static func duration(of url: URL) async throws -> Double {
        try await Platform.audio.duration(of: url)
    }

    /// Whether a file's two channels carry different sound (true stereo) or the same sound
    /// (mono recorded as stereo, as on many spoken-word CDs). nil when it can't tell.
    package static func isTrueStereo(_ url: URL, seconds: Double = 45) async -> Bool? {
        await Platform.audio.isTrueStereo(url, seconds: seconds)
    }
}
