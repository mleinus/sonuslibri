import Foundation

// CDs ripped years ago with EAC, XLD or dBpoweramp, brought in as folders of files with the
// ripper's cue sheet and log (#18): the cue sheet and the log say which disc it was (its table
// of contents, so its IDs) and how the rip went.

/// Text a ripper wrote on whatever system it ran: EAC writes its logs in UTF-16 with a byte
/// order mark, older cue sheets are in the Windows code page.
package enum RipText {
    package static func decode(_ data: Data) -> String? {
        let head = [UInt8](data.prefix(2))
        let text: String?
        if head == [0xFF, 0xFE] {
            text = String(data: data, encoding: .utf16LittleEndian)
        } else if head == [0xFE, 0xFF] {
            text = String(data: data, encoding: .utf16BigEndian)
        } else {
            text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
                ?? String(data: data, encoding: .isoLatin1)
        }
        guard let text else { return nil }
        return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
    }

    package static func read(_ url: URL) -> String? {
        (try? Data(contentsOf: url)).flatMap(decode)
    }
}

/// A cue sheet: the disc's files and where each track starts in them.
package struct CueSheet: Equatable, Sendable {
    package struct Track: Equatable, Sendable {
        package var number: Int
        package var title: String?
        package var performer: String?
        /// Where the track starts in its file (INDEX 01), in CD frames (1/75 s).
        package var start: Int
        package var isAudio: Bool

        package init(number: Int, title: String? = nil, performer: String? = nil, start: Int, isAudio: Bool = true) {
            self.number = number
            self.title = title
            self.performer = performer
            self.start = start
            self.isAudio = isAudio
        }
    }

    package struct File: Equatable, Sendable {
        package var name: String
        package var tracks: [Track]

        package init(name: String, tracks: [Track]) {
            self.name = name
            self.tracks = tracks
        }
    }

    package var title: String?
    package var performer: String?
    package var catalog: String?
    /// The CDDB ID the ripper worked out (REM DISCID).
    package var discID: String?
    package var discNumber: Int?
    package var discCount: Int?
    package var year: Int?
    package var files: [File] = []

    package var audioTracks: [Track] { files.flatMap(\.tracks).filter(\.isAudio) }

    package init(files: [File] = []) {
        self.files = files
    }

    /// The words of a line, a quoted string being one word.
    private static func words(_ line: String) -> [String] {
        var words: [String] = []
        var current = ""
        var quoted = false
        var started = false
        for ch in line {
            if ch == "\"" {
                quoted.toggle()
                started = true
            } else if ch.isWhitespace, !quoted {
                if started { words.append(current) }
                current = ""
                started = false
            } else {
                current.append(ch)
                started = true
            }
        }
        if started { words.append(current) }
        return words
    }

    /// "04:41:47" (minutes, seconds, frames) in CD frames; nil for a time no disc has.
    package static func frames(_ time: String) -> Int? {
        let parts = time.split(separator: ":").map { Int($0) }
        guard parts.count == 3, let m = parts[0], let s = parts[1], let f = parts[2],
              (0..<1000).contains(m), (0..<60).contains(s), (0..<75).contains(f) else { return nil }
        return (m * 60 + s) * 75 + f
    }

    package static func parse(_ text: String) -> CueSheet? {
        var sheet = CueSheet()
        // The track being read: its file and place there. Its INDEX 01 can come after the next
        // FILE line (EAC's "gaps prepended" sheets put the pregap in the file before), and then
        // the track belongs to that file.
        var current: (file: Int, track: Int)?
        var hasStart = false
        for line in text.components(separatedBy: .newlines) {
            let w = words(line.trimmingCharacters(in: .whitespaces))
            guard let command = w.first?.uppercased() else { continue }
            let value = w.dropFirst().joined(separator: " ")
            switch command {
            case "REM":
                guard w.count >= 3 else { continue }
                let rest = w.dropFirst(2).joined(separator: " ")
                switch w[1].uppercased() {
                case "DISCNUMBER": sheet.discNumber = Int(rest).flatMap(DiscTOC.validTrack)
                case "TOTALDISCS": sheet.discCount = Int(rest).flatMap(DiscTOC.validTrack)
                case "DISCID": sheet.discID = rest
                case "DATE": sheet.year = Int(rest.prefix(4))
                default: break
                }
            case "TITLE", "PERFORMER":
                let text = value.isEmpty ? nil : value
                if let c = current {
                    if command == "TITLE" { sheet.files[c.file].tracks[c.track].title = text } else { sheet.files[c.file].tracks[c.track].performer = text }
                } else if command == "TITLE" {
                    sheet.title = text
                } else {
                    sheet.performer = text
                }
            case "CATALOG":
                sheet.catalog = w.count > 1 ? w[1] : nil
            case "FILE":
                guard w.count > 1 else { continue }
                sheet.files.append(File(name: w[1], tracks: []))
                if let c = current, !hasStart {
                    let track = sheet.files[c.file].tracks.remove(at: c.track)
                    sheet.files[sheet.files.count - 1].tracks.append(track)
                    current = (sheet.files.count - 1, 0)
                }
            case "TRACK":
                guard w.count > 1, let number = Int(w[1]).flatMap(DiscTOC.validTrack) else { continue }
                if sheet.files.isEmpty { sheet.files.append(File(name: "", tracks: [])) }
                let f = sheet.files.count - 1
                sheet.files[f].tracks.append(Track(number: number, start: 0, isAudio: w.count < 3 || w[2].uppercased() == "AUDIO"))
                current = (f, sheet.files[f].tracks.count - 1)
                hasStart = false
            case "INDEX":
                guard let c = current, w.count > 2, Int(w[1]) == 1, let at = frames(w[2]) else { continue }
                sheet.files[c.file].tracks[c.track].start = at
                hasStart = true
            default:
                break
            }
        }
        sheet.files.removeAll { $0.tracks.isEmpty }
        return sheet.audioTracks.isEmpty ? nil : sheet
    }

    /// The disc's table of contents from the sheet and each file's length in CD frames: the
    /// files lie back to back on the disc, the first track after the two-second lead-in.
    /// Exact for a lossless rip of the whole disc; a lossy one is near enough to look it up.
    package func toc(fileLengths: [Int]) -> DiscTOC? {
        guard fileLengths.count == files.count, let first = audioTracks.first else { return nil }
        var offsets: [Int] = []
        var fileStart = 0
        for (file, length) in zip(files, fileLengths) {
            offsets += file.tracks.filter(\.isAudio).map { 150 + fileStart + $0.start }
            fileStart += length
        }
        guard let last = offsets.last, 150 + fileStart > last else { return nil }
        return DiscTOC.checked(firstTrack: first.number, offsets: offsets, leadout: 150 + fileStart)
    }

    /// Where each track starts in a file, as chapter marks, for a disc ripped as one file.
    package func marks(inFile index: Int) -> [SourceChapter] {
        guard files.indices.contains(index) else { return [] }
        let tracks = files[index].tracks.filter(\.isAudio)
        return tracks.enumerated().map { i, track in
            let start = Double(track.start) / 75
            let end = i + 1 < tracks.count ? Double(tracks[i + 1].start) / 75 : start
            let title = track.title?.trimmingCharacters(in: .whitespaces) ?? ""
            return SourceChapter(title: title.isEmpty ? "Track \(track.number)" : title, start: start, duration: max(0, end - start))
        }
    }
}

/// What a ripper's log says: the disc's table of contents, and how each track went.
package struct RipLog: Equatable, Sendable {
    /// "EAC", "XLD", "dBpoweramp", or "Rip" when the log doesn't say.
    package var tool: String
    package var toc: DiscTOC?
    /// Tracks the log calls accurately ripped (AccurateRip), with how many rips agree.
    package var accurate: [Int: Int] = [:]
    /// Tracks AccurateRip knows that didn't match.
    package var notAccurate: [Int] = []
    /// Tracks AccurateRip didn't know.
    package var notInDatabase: [Int] = []
    /// Tracks with read errors: suspicious positions, damaged sectors, test and copy differing.
    package var errorTracks: [Int] = []
    package var hadErrors = false
    package var noErrors = false

    package init(tool: String, toc: DiscTOC? = nil) {
        self.tool = tool
        self.toc = toc
    }

    private static func matches(_ line: String, _ pattern: String) -> Bool {
        line.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func number(_ line: String, _ pattern: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let m = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)), m.numberOfRanges > 1,
              let r = Range(m.range(at: 1), in: line) else { return nil }
        return Int(line[r])
    }

    package static func parse(_ text: String) -> RipLog? {
        let lines = text.components(separatedBy: .newlines)
        let head = lines.prefix(10).joined(separator: "\n")
        let tool: String
        if head.contains("Exact Audio Copy") || head.contains("EAC extraction logfile") {
            tool = "EAC"
        } else if head.contains("X Lossless Decoder") || head.contains("XLD") {
            tool = "XLD"
        } else if text.contains("dBpoweramp") {
            tool = "dBpoweramp"
        } else {
            tool = "Rip"
        }
        var log = RipLog(tool: tool, toc: toc(lines))
        var track: Int?
        var testCRC: [Int: String] = [:], copyCRC: [Int: String] = [:]
        var notAccurate = Set<Int>(), notInDatabase = Set<Int>(), errors = Set<Int>()
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if matches(line, #"^(there were errors|some inconsistencies found)"#) { log.hadErrors = true }
            if matches(line, #"^no errors occur+ed"#) { log.noErrors = true }
            // Lines about the whole disc end the track being read.
            if matches(line, #"^(all tracks|none of the tracks|no errors|there were errors|some inconsistencies|\d+ track\(s\)|end of status report|accuraterip summary|->all tracks|->\d+ track)"#) {
                track = nil
                continue
            }
            if let n = number(line, #"^track\s+(\d{1,2})\b"#) { track = n }
            guard let t = track else { continue }
            if matches(line, #"(?<!not )accurately ripped|accuraterip: accurate|:\s*ok\b.*(ar|confidence)"#), !matches(line, "not accurately") {
                log.accurate[t] = max(log.accurate[t] ?? 0, number(line, #"confidence\s*(\d+)"#) ?? 1)
            }
            if matches(line, #"cannot be verified as accurate|rip may not be accurate|not accurately ripped|accuraterip: inaccurate|:\s*ng\b"#) {
                notAccurate.insert(t)
            }
            if matches(line, #"not present in (the )?accuraterip|accuraterip: not in database|:\s*not found"#) { notInDatabase.insert(t) }
            if matches(line, #"suspicious position|(read error|damaged sectors|skipped \(treated as error\)|inconsistency in error sectors)\s*:\s*[1-9]"#) {
                errors.insert(t)
            }
            if let crc = line.range(of: #"(?<=test crc )[0-9a-f]{8}"#, options: [.regularExpression, .caseInsensitive]) { testCRC[t] = line[crc].uppercased() }
            if let crc = line.range(of: #"(?<=copy crc )[0-9a-f]{8}"#, options: [.regularExpression, .caseInsensitive]) { copyCRC[t] = line[crc].uppercased() }
        }
        for (t, test) in testCRC where copyCRC[t].map({ $0 != test }) == true { errors.insert(t) }
        log.notAccurate = notAccurate.subtracting(log.accurate.keys).sorted()
        log.notInDatabase = notInDatabase.subtracting(log.accurate.keys).subtracting(notAccurate).sorted()
        log.errorTracks = errors.sorted()
        let saidSomething = log.toc != nil || !log.accurate.isEmpty || !log.notAccurate.isEmpty || !log.notInDatabase.isEmpty
            || log.hadErrors || log.noErrors
        return saidSomething ? log : nil
    }

    /// The log's "TOC of the extracted CD" table (EAC, XLD): each track's start and end sector.
    /// On an enhanced CD the data track comes after the gap between the sessions.
    private static func toc(_ lines: [String]) -> DiscTOC? {
        guard let start = lines.firstIndex(where: { $0.range(of: "TOC of the extracted CD", options: .caseInsensitive) != nil }) else { return nil }
        let row = try? NSRegularExpression(pattern: #"^\s*(\d+)\s*\|\s*[\d:.]+\s*\|\s*[\d:.]+\s*\|\s*(\d+)\s*\|\s*(\d+)\s*$"#)
        var rows: [(track: Int, start: Int, end: Int)] = []
        for line in lines[(start + 1)...] {
            let range = NSRange(line.startIndex..., in: line)
            if let m = row?.firstMatch(in: line, range: range), m.numberOfRanges == 4,
               let a = Range(m.range(at: 1), in: line), let b = Range(m.range(at: 2), in: line), let c = Range(m.range(at: 3), in: line),
               let t = Int(line[a]), let s = Int(line[b]), let e = Int(line[c]) {
                rows.append((t, s, e))
            } else if !rows.isEmpty, !line.trimmingCharacters(in: .whitespaces).isEmpty {
                break
            }
        }
        guard let first = rows.first else { return nil }
        var audio = rows
        var data: (track: Int, start: Int, end: Int)?
        if let gap = rows.indices.dropFirst().first(where: { rows[$0].start - (rows[$0 - 1].end + 1) >= DiscTOC.sessionGap }) {
            audio = Array(rows[..<gap])
            data = rows[gap]
        }
        // A table out of order, or one no disc has, is left out rather than trusted.
        guard let last = audio.last, rows.allSatisfy({ $0.end >= $0.start && $0.end < DiscTOC.mostSectors }),
              var toc = DiscTOC.checked(firstTrack: first.track, offsets: audio.map { $0.start + 150 }, leadout: last.end + 1 + 150) else { return nil }
        if let data, let end = rows.last?.end, data.start + 150 > toc.leadout {
            toc.dataTrack = data.start + 150
            toc.discLeadout = end + 1 + 150
        }
        return toc
    }

    private var trackCount: Int {
        max(toc?.trackCount ?? 0, accurate.count + notAccurate.count + notInDatabase.count)
    }

    /// One line for the disc: "EAC log: all 18 tracks accurately ripped (5 rips agree), no errors".
    package var summary: String {
        var parts: [String] = []
        let count = trackCount
        if !accurate.isEmpty {
            let agree = accurate.values.min() ?? 1
            parts.append(accurate.count >= count
                ? "\(count == 1 ? "the track" : "all \(count) tracks") accurately ripped (\(agree == 1 ? "one rip agrees" : "\(agree) rips agree"))"
                : "\(accurate.count) of \(count) tracks accurately ripped")
        } else if !notAccurate.isEmpty {
            parts.append(notAccurate.count == 1 ? "track \(notAccurate[0]) not accurately ripped" : "\(notAccurate.count) tracks not accurately ripped")
        } else if !notInDatabase.isEmpty {
            parts.append("not in AccurateRip")
        }
        if !errorTracks.isEmpty {
            parts.append("read errors on \(errorTracks.count == 1 ? "track" : "tracks") \(CDRip.discList(errorTracks))")
        } else if hadErrors {
            parts.append("there were read errors")
        } else if noErrors {
            parts.append("no errors")
        }
        return "\(tool) log: " + (parts.isEmpty ? "read" : parts.joined(separator: ", "))
    }

    /// What the log says went wrong. Its AccurateRip results are left out when the app checks
    /// the files itself (`includeAccuracy` false): the app's own check says it then.
    package func problems(includeAccuracy: Bool) -> [RipProblem] {
        var found = errorTracks.map { t in
            RipProblem(track: t, message: "The \(tool) log says track \(t) had read errors: it may click or skip there.")
        }
        if found.isEmpty, hadErrors {
            found.append(RipProblem(track: nil, message: "The \(tool) log says there were read errors."))
        }
        if includeAccuracy {
            found += notAccurate.map { t in
                RipProblem(track: t, message: "The \(tool) log says track \(t) doesn't match AccurateRip: it may have read errors.")
            }
        }
        return found
    }
}

/// One disc of an earlier rip: its audio files in disc order, with the cue sheet and log
/// found beside them.
package struct EarlierRip: Sendable {
    package var files: [URL]
    package var cue: CueSheet?
    package var log: RipLog?
    /// The disc's number in its set: from the cue sheet, else a marker in the cue sheet's or
    /// the folder's name ("CD 2", "Disc 3"); nil when nothing says.
    package var discNumber: Int?

    package init(files: [URL], cue: CueSheet? = nil, log: RipLog? = nil, discNumber: Int? = nil) {
        self.files = files
        self.cue = cue
        self.log = log
        self.discNumber = discNumber
    }

    /// One file holding the whole disc, its tracks marked by the cue sheet.
    package var isOneFile: Bool { files.count == 1 && (cue?.audioTracks.count ?? 0) > 1 }

    /// The disc's table of contents: the log's (exact), else the cue sheet's with the files'
    /// lengths in seconds, in `files` order.
    package func toc(fileSeconds: [Double]) -> DiscTOC? {
        if let toc = log?.toc { return toc }
        return cue?.toc(fileLengths: fileSeconds.map { Int(($0 * 75).rounded()) })
    }

    /// Frames of the first file before the first track (audio hidden before track 1), which
    /// the table of contents doesn't count.
    package var leadingFrames: Int { (cue?.files.first?.tracks.first(where: \.isAudio)?.start ?? 0) * DiscTOC.framesPerSector }

    /// The earlier rips among audio files: in each folder holding them, every cue sheet is a
    /// disc of the files it names (matched by name, the extension aside, as rips are often
    /// converted after the sheet was written); a folder with a log and no cue sheet is one
    /// disc of all its audio files, in name order. Logs go with the cue sheet of the same name,
    /// else a folder's only log with its only disc. `listings` are the names in folders already
    /// read (`AudioProbe.Scan`); other folders are read here, so off the main thread.
    package static func find(among audio: [URL], listings: [String: [String]] = [:]) -> [EarlierRip] {
        var folders: [String: [URL]] = [:]
        var order: [String] = []
        for url in audio {
            let folder = url.deletingLastPathComponent().standardizedFileURL.path
            if folders[folder] == nil { order.append(folder) }
            folders[folder, default: []].append(url)
        }
        var rips: [EarlierRip] = []
        for folder in order {
            let dir = URL(fileURLWithPath: folder, isDirectory: true)
            let names = (listings[folder] ?? (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            let cues = names.filter { ($0 as NSString).pathExtension.lowercased() == "cue" }
            let logs = names.filter { ($0 as NSString).pathExtension.lowercased() == "log" }
            guard !cues.isEmpty || !logs.isEmpty else { continue }
            let files = (folders[folder] ?? []).sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            func base(_ name: String) -> String { (name as NSString).deletingPathExtension.lowercased() }
            func readLog(_ name: String) -> RipLog? { RipText.read(dir.appendingPathComponent(name)).flatMap(RipLog.parse) }
            func number(_ name: String) -> Int? {
                DiscMarker.find(in: (name as NSString).deletingPathExtension, last: false).flatMap { DiscTOC.validTrack($0.number) }
            }
            let folderNumber = number(dir.lastPathComponent)
            var found: [EarlierRip] = []
            for cueName in cues {
                guard let cue = RipText.read(dir.appendingPathComponent(cueName)).flatMap(CueSheet.parse) else { continue }
                let named = cue.files.compactMap { file -> URL? in
                    let wanted = base((file.name.replacingOccurrences(of: "\\", with: "/") as NSString).lastPathComponent)
                    return files.first { base($0.lastPathComponent) == wanted }
                }
                guard named.count == cue.files.count else { continue }
                let logName = logs.first { base($0) == base(cueName) } ?? (cues.count == 1 && logs.count == 1 ? logs[0] : nil)
                found.append(EarlierRip(files: named, cue: cue, log: logName.flatMap(readLog),
                                        discNumber: cue.discNumber ?? number(cueName) ?? (cues.count == 1 ? folderNumber : nil)))
            }
            if found.isEmpty, cues.isEmpty, logs.count == 1, let log = readLog(logs[0]) {
                found.append(EarlierRip(files: files, log: log, discNumber: folderNumber ?? number(logs[0])))
            }
            // A log whose table doesn't fit the files is about another disc; the files still
            // come in, as a disc of whatever the cue sheet says.
            for i in found.indices {
                guard let toc = found[i].log?.toc else { continue }
                let tracks = found[i].cue?.audioTracks.count ?? found[i].files.count
                if toc.trackCount != tracks { found[i].log?.toc = nil }
            }
            rips += found.filter { $0.cue != nil || $0.log?.toc != nil }
        }
        return rips
    }
}

/// An earlier rip's disc as it is added to a book: what the book keeps about it.
package struct AddedDisc: Sendable {
    /// Its number in the set when the rip says (`EarlierRip.discNumber`).
    package var number: Int?
    /// The set's size when the cue sheet says (REM TOTALDISCS).
    package var count: Int?
    /// Its length by its table of contents, in seconds.
    package var length: Double
    /// How the rip went (the log, the app's checks); nil when nothing could tell.
    package var check: DiscCheck?

    package init(number: Int?, count: Int? = nil, length: Double, check: DiscCheck? = nil) {
        self.number = number
        self.count = count
        self.length = length
        self.check = check
    }

    /// A number for each disc (by its key, in the order the discs come): its own, else the
    /// lowest not yet taken in the book or by the discs before it, so unnumbered folders of a
    /// set come in as CD 1, CD 2… in folder order.
    package static func numbers(for keys: [String], discs: [String: AddedDisc], taken: Set<Int>) -> [String: Int] {
        var used = taken.union(keys.compactMap { discs[$0]?.number })
        var numbers: [String: Int] = [:]
        for key in keys where numbers[key] == nil {
            if let own = discs[key]?.number {
                numbers[key] = own
                continue
            }
            var n = 1
            while used.contains(n) { n += 1 }
            used.insert(n)
            numbers[key] = n
        }
        return numbers
    }
}

extension DiscTOC {
    /// More sectors than any disc holds (over 900 minutes): a table past it is made up.
    package static let mostSectors = 4_000_000

    /// A track or disc number a CD can have (1–99); nil otherwise.
    package static func validTrack(_ n: Int) -> Int? { (1...99).contains(n) ? n : nil }

    /// A table read from a file, when it is one a disc can have: a track number 1–99 to start,
    /// at most 99 tracks, each starting after the one before, the lead-out after the last.
    package static func checked(firstTrack: Int, offsets: [Int], leadout: Int) -> DiscTOC? {
        guard validTrack(firstTrack) != nil, !offsets.isEmpty, firstTrack + offsets.count - 1 <= 99,
              let last = offsets.last, leadout > last, leadout < mostSectors, (offsets.first ?? 0) >= 0,
              zip(offsets, offsets.dropFirst()).allSatisfy({ $0 < $1 }) else { return nil }
        return DiscTOC(firstTrack: firstTrack, offsets: offsets, leadout: leadout)
    }
}
