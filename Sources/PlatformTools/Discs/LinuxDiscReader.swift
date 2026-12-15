import Foundation
import Synchronization
import AudiobookCore
import CDPlugins

/// Reads audio CDs on Linux, straight from the drive (`/dev/sr0`) with the commands every CD
/// drive knows: nothing is mounted and no other program is needed. In a container the drive's
/// device is passed in. Every track is read carefully (twice, compared piece by piece), as the
/// Mac's careful reader does; AccurateRip can spare the second reading.
///
/// A disc here has no files: its address is `cdda:///dev/sr0` and a track's `cdda:///dev/sr0#3`.
package struct LinuxDiscReader: DiscReader, RipChecker {
    package static let scheme = "cdda"

    package let id = "linux-disc-reader"
    package let name = "CD Drive"
    package let summary = "Reads each track from the drive twice and compares, re-reading spots that differ."
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let section = SettingsSection.cds
    package let about = """
        Reads the disc itself, each track twice, comparing the readings a piece (a third of a \
        second) at a time. A piece that differs is read again, after reading elsewhere so the \
        drive can't answer from its cache, until two readings agree. Pieces that never agree are \
        kept as read most often and reported after the disc. A track AccurateRip confirms after \
        the first reading isn't read again. In Docker, pass the drive in (--device /dev/sr0).
        """
    package var settings: [PluginSetting] {
        [PluginSetting(key: "rereads", title: "Read a spot that differs up to",
                       help: "More tries help a damaged disc and take longer when a spot never reads the same.",
                       kind: .number(range: 2...40, step: 1, default: 10, unit: "more times")),
         PluginSetting(key: "trustAccurateRip", title: "Read a track only once when AccurateRip confirms it",
                       help: "A track whose checksum other people's rips agree on was read exactly; reading it again changes nothing.",
                       kind: .toggle(default: true))]
    }

    package var readsCarefully: Bool { true }

    /// Where the kernel lists block devices.
    let blocks: URL
    /// Seconds between two looks at the drives while watching.
    let interval: Double
    let askAccurateRip: Bool
    let open: @Sendable (String) -> (any SCSITransport)?
    /// Opens a drive to change its state (unlock and open its tray). Linux passes the unlock
    /// on only from a device opened for writing, unless the program has raw I/O rights, which
    /// a container doesn't.
    let openForChanges: @Sendable (String) -> (any SCSITransport)?
    /// What the watcher last saw in each drive, shared by every copy of this reader.
    private let known = Known()

    /// The defaults are the real thing; tests give a folder standing in for `/sys/block` and
    /// drives that answer from a script.
    package init(blocks: URL = URL(fileURLWithPath: "/sys/block"), interval: Double = 2, askAccurateRip: Bool = true,
                 open: (@Sendable (String) -> (any SCSITransport)?)? = nil,
                 openForChanges: (@Sendable (String) -> (any SCSITransport)?)? = nil) {
        self.blocks = blocks
        self.interval = interval
        self.askAccurateRip = askAccurateRip
        self.open = open ?? { device in
            #if os(Linux)
            return SGTransport(device: device)
            #else
            return nil
            #endif
        }
        self.openForChanges = openForChanges ?? open ?? { device in
            #if os(Linux)
            return SGTransport(device: device, forChanges: true)
            #else
            return nil
            #endif
        }
    }

    // MARK: Drives and discs

    /// Every optical drive's device ("/dev/sr0"): those the kernel lists, then those added in
    /// setup by their device.
    package func allDevices() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: blocks.path)) ?? []
        let listed = names.filter { $0.hasPrefix("sr") && $0.dropFirst(2).allSatisfy(\.isNumber) && $0.count > 2 }
            .sorted { (Int($0.dropFirst(2)) ?? 0) < (Int($1.dropFirst(2)) ?? 0) }
            .map { "/dev/\($0)" }
        return listed + DriveChoices.added().filter { !listed.contains($0) }
    }

    /// The drives in use: all of them, less those switched off in setup.
    package func devices() -> [String] {
        let off = DriveChoices.off()
        return allDevices().filter { !off.contains($0) }
    }

    private func drive(_ device: String) -> SCSIDrive? { open(device).map(SCSIDrive.init) }

    /// The device a disc or track address names, when it is one of the drives here: nothing
    /// else is ever opened, whatever an address says.
    private func device(of url: URL) -> String? {
        guard url.scheme == Self.scheme, devices().contains(url.path) else { return nil }
        return url.path
    }

    private static func address(_ device: String, track: Int? = nil) -> URL {
        URL(string: "\(scheme)://\(device)" + (track.map { "#\($0)" } ?? "")) ?? URL(fileURLWithPath: device)
    }

    /// Asks the drive what is in it. A slow or busy drive takes seconds over this (each command
    /// waits up to its own limit), so it is for a thread that may wait.
    @discardableResult
    private func look(in device: String) -> Known.Seen {
        var seen = Known.Seen()
        if let drive = drive(device), drive.isReady(), let toc = try? drive.tableOfContents() {
            let tracks = (toc.firstTrack...toc.lastTrack).map { CDTrack(url: Self.address(device, track: $0), name: "Audio Track", number: $0) }
            seen = Known.Seen(disc: AudioCD(url: Self.address(device), name: "Audio CD", tracks: tracks), toc: toc)
        }
        known.keep(seen, for: device)
        return seen
    }

    /// What is in a drive. While someone watches the drives this is what the watcher last saw,
    /// at most `interval` old, and the drive isn't asked: the engine asks on its main thread,
    /// which must not wait for a drive that is busy reading or slow to answer.
    private func seen(in device: String) -> Known.Seen { known.watched(device) ?? look(in: device) }

    package func audioDiscs() -> [AudioCD] { devices().compactMap { seen(in: $0).disc } }

    package func tableOfContents(of disc: AudioCD) -> DiscTOC? {
        guard let device = device(of: disc.url) else { return nil }
        return seen(in: device).toc
    }

    package func driveName(of disc: AudioCD) -> String? { device(of: disc.url).flatMap(driveName(device:)) }

    /// Maker and model with single spaces, as the Mac names a drive ("HL-DT-ST BD-RE AB12CD34"):
    /// the read offsets are looked up by it.
    private func driveName(device: String) -> String? {
        guard let named = try? drive(device)?.inquiry() else { return nil }
        return "\(named.vendor) \(named.product)".split(separator: " ").joined(separator: " ")
    }

    package func connectedDrives() -> [String] { devices().compactMap(driveName(device:)) }

    /// Each drive there is (switched off or not), with its name, or why the program can't use it and what to
    /// do about that. Asks the drives, so it is for a thread that may wait.
    package func driveStates() -> [(device: String, name: String?, why: String?)] {
        allDevices().map { device in
            if open(device) != nil { return (device, driveName(device: device), nil) }
            let node = FileManager.default.fileExists(atPath: device)
            return (device, nil, node
                ? "The account SonusLibri runs as may not open \(device). Add it to the group that owns the drive (usually cdrom; in Docker, --group-add with that group's number)."
                : "The computer has the drive \(device), but it isn't passed in to this container. Start the container with --device \(device).")
        }
    }

    package func eject(_ disc: AudioCD) throws {
        guard let device = device(of: disc.url), let drive = openForChanges(device).map(SCSIDrive.init) else {
            throw WriterError.cannotRead("The drive can't be reached.")
        }
        // Thrown as the drive worded it: those who ask say that the disc couldn't be ejected.
        try drive.eject()
        known.keep(Known.Seen(), for: device)
    }

    /// Looks at the drives every `interval` seconds and tells of a disc going in or out, for as
    /// long as the returned object is kept.
    package func watchDiscs(_ changed: @escaping @Sendable (DiscChange) -> Void) -> AnyObject? {
        let watch = Watch()
        // The thread holds only the flag: holding the watch itself would keep it forever.
        let kept = watch.kept
        let reader = self
        let known = known
        known.watchers(1)
        Thread.detachNewThread {
            defer { known.watchers(-1) }
            // Every disc in a drive has the drive's address, so each is known by its table too:
            // a disc swapped for another between two looks is told as one going and one coming.
            func discs() -> [String: URL] {
                var found: [String: URL] = [:]
                for device in reader.devices() {
                    let seen = reader.look(in: device)
                    if let url = seen.disc?.url { found[url.absoluteString + " " + (seen.toc?.key ?? "")] = url }
                }
                return found
            }
            var before = discs()
            while kept.isSet {
                Thread.sleep(forTimeInterval: reader.interval)
                guard kept.isSet else { return }
                let now = discs()
                // Looking takes a moment: what it found after the watch was let go is told to nobody.
                guard kept.isSet else { return }
                let came = now.filter { before[$0.key] == nil }.map(\.value)
                let went = before.filter { now[$0.key] == nil }.map(\.value)
                before = now
                guard !came.isEmpty || !went.isEmpty else { continue }
                Task { @MainActor in
                    for url in went.sorted(by: { $0.absoluteString < $1.absoluteString }) { changed(.gone(url)) }
                    for url in came.sorted(by: { $0.absoluteString < $1.absoluteString }) { changed(.appeared(url)) }
                }
            }
        }
        return watch
    }

    /// What was last seen in each drive, and whether anyone keeps looking.
    private final class Known: Sendable {
        struct Seen {
            var disc: AudioCD?
            var toc: DiscTOC?
        }

        private let state = Mutex<(seen: [String: Seen], watchers: Int)>(([:], 0))

        func keep(_ seen: Seen, for device: String) { state.withLock { $0.seen[device] = seen } }
        func watchers(_ change: Int) { state.withLock { $0.watchers += change } }
        /// What a watcher last saw there; nil when nobody watches or it hasn't looked yet.
        func watched(_ device: String) -> Seen? { state.withLock { $0.watchers > 0 ? $0.seen[device] : nil } }
    }

    /// Kept by whoever watches; once it is let go of, the looking stops.
    private final class Watch: Sendable {
        let kept = Flag()
        deinit { kept.clear() }
    }

    private final class Flag: Sendable {
        private let value = Mutex(true)
        var isSet: Bool { value.withLock { $0 } }
        func clear() { value.withLock { $0 = false } }
    }

    // MARK: Reading

    /// A drive's sectors for the careful reader, the drive's refusals in words.
    private struct Sectors: SectorReader {
        let drive: SCSIDrive

        func read(sector: Int, count: Int) throws -> Data {
            do { return try drive.readAudio(sector: sector, count: count) } catch {
                throw WriterError.cannotRead("Sectors \(sector)… can't be read: \(error.localizedDescription)")
            }
        }
    }

    /// What reading found in each track, by the file read, until the rip check reports it.
    private static let outcomes = Mutex<[String: (track: Int, outcome: CarefulReading.Outcome)]>([:])

    package func readTrack(_ track: CDTrack, of disc: AudioCD, into folder: URL, cancel: CancelFlag?,
                           progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard let device = device(of: disc.url), let drive = drive(device) else {
            throw WriterError.cannotRead("The drive can't be reached.")
        }
        let toc: DiscTOC
        do { toc = try drive.tableOfContents() } catch {
            throw WriterError.cannotRead("The disc's table of contents can't be read: \(error.localizedDescription)")
        }
        guard let sectors = toc.sectors(ofTrack: track.number) else {
            throw WriterError.cannotRead("Track \(track.number) isn't in the disc's table of contents.")
        }
        let reader = Sectors(drive: drive)
        let careful = CarefulReading(device: reader, discSectors: toc.readableSectors, rereads: Int(stored.number("rereads")))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let dest = folder.appendingPathComponent(String(format: "%02d.wav", track.number))
        let name = driveName(device: device)
        let trust = askAccurateRip && stored.bool("trustAccurateRip")
        // Reading waits on the drive: on a task of its own, apart from whoever asked.
        let outcome = try await Task.detached {
            try await careful.readTrack(sectors, to: dest, cancel: cancel, progress: progress) { file in
                guard trust else { return false }
                return await Self.confirmed(file, track: track.number, sectors: sectors, toc: toc, drive: name, reader: reader)
            }
        }.value
        Self.outcomes.withLock { $0[dest.path] = (track.number, outcome) }
        // Without the note the report would only leave out this track's spots after a pause.
        try? outcome.save(beside: dest)
        return dest
    }

    /// Whether AccurateRip has the track as first read: its checksums at the drive's read offset
    /// (the frames the offset moves past the track's end, or before its start, read from the disc).
    private static func confirmed(_ url: URL, track: Int, sectors: Range<Int>, toc: DiscTOC, drive: String?,
                                  reader: Sectors) async -> Bool {
        guard let entries = try? await AccurateRip.cachedLookUp(toc) else { return false }
        // The disc isn't fully read yet, so the offset can't be worked out from it here: only
        // a remembered or listed one is used (AccurateRipCheck.knownOffset).
        guard let offset = await AccurateRipCheck().knownOffset(of: drive),
              let file = try? CDAudioFile(url), var frames = try? file.frames(from: 0, count: file.frameCount) else { return false }
        if offset != 0 {
            let spare = (abs(offset) + AccurateRip.framesPerSector - 1) / AccurateRip.framesPerSector
            let from = offset > 0 ? sectors.upperBound : sectors.lowerBound - spare
            let inside = max(0, from) ..< min(toc.readableSectors, from + spare)
            var extra = [UInt32](repeating: 0, count: spare * AccurateRip.framesPerSector)
            if !inside.isEmpty, let data = try? reader.read(sector: inside.lowerBound, count: inside.count) {
                let at = (inside.lowerBound - from) * AccurateRip.framesPerSector
                data.withUnsafeBytes { raw in
                    for (k, frame) in raw.bindMemory(to: UInt32.self).enumerated() { extra[at + k] = frame }
                }
            }
            frames = AccurateRip.shifted(frames, by: offset, before: extra, after: extra)
        }
        let sums = AccurateRip.checksums(frames, isFirst: track == toc.firstTrack, isLast: track == toc.lastTrack)
        return AccurateRip.isAccurate(sums, track: track - toc.firstTrack, in: entries) != nil
    }

    /// After the disc: the spots that never read the same twice, and a word on how it went.
    /// Tracks read before the program last stopped (a paused rip) are reported from their notes.
    package func check(_ disc: RippedDisc) async -> RipReport {
        let read = Self.outcomes.withLock { all -> [(track: Int, outcome: CarefulReading.Outcome)] in
            disc.tracks.compactMap { track in
                all.removeValue(forKey: track.source.path)
                    ?? CarefulReading.Outcome.load(beside: track.source).map { (track.number, $0) }
            }
        }
        guard !read.isEmpty else { return RipReport() }
        let problems = read.filter { !$0.outcome.unstable.isEmpty }.map { item -> RipProblem in
            let spots = item.outcome.unstable
            let places = spots.prefix(4).map { Format.clock($0.start) }.joined(separator: ", ")
            return RipProblem(track: item.track, message: "Track \(item.track): \(spots.count == 1 ? "a spot" : "\(spots.count) spots") "
                + "never read the same twice (at \(places)\(spots.count > 4 ? " and more" : "")); it may click there. Cleaning the disc may help.",
                              severe: spots.count > 4,
                              short: "\(spots.count == 1 ? "a spot" : "\(spots.count) spots") never read the same twice")
        }
        let confirmed = read.filter(\.outcome.confirmedByAccurateRip).count
        let corrected = read.reduce(0) { $0 + $1.outcome.corrected }
        var parts: [String] = []
        if confirmed > 0 { parts.append("\(confirmed) of \(read.count) tracks confirmed by AccurateRip") }
        if read.count > confirmed {
            let rest = confirmed > 0 ? "the rest" : read.count == 1 ? "the track" : "every track"
            parts.append(problems.isEmpty ? "\(rest) read the same twice"
                         : "\(problems.count) of \(read.count - confirmed) with spots that never read the same")
        }
        if corrected > 0 { parts.append("\(corrected) \(corrected == 1 ? "spot" : "spots") read again until right") }
        return RipReport(problems: problems, note: "Careful reading: " + parts.joined(separator: ", "))
    }

    // MARK: What the audio engine asks of a track on a disc

    /// The track an address like `cdda:///dev/sr0#3` names: its drive, the disc's table and
    /// where the track is.
    private func track(at url: URL) -> (drive: SCSIDrive, sectors: Range<Int>)? {
        guard let device = device(of: url), let number = url.fragment.flatMap({ Int($0) }), let drive = drive(device),
              let sectors = (try? drive.tableOfContents())?.sectors(ofTrack: number) else { return nil }
        return (drive, sectors)
    }

    /// Read straight through, once: it is only heard, never kept.
    package func start(of track: CDTrack, of disc: AudioCD, seconds: Double, into folder: URL) async throws -> URL? {
        guard let (drive, sectors) = self.track(at: track.url) else { return nil }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let dest = folder.appendingPathComponent(String(format: "start-%02d.wav", track.number))
        let end = min(sectors.upperBound, sectors.lowerBound + Int(seconds * 75))
        // Reading waits on the drive: on a task of its own, apart from whoever asked.
        try await Task.detached {
            var sound = Data(capacity: (end - sectors.lowerBound) * CarefulReading.sectorBytes)
            var at = sectors.lowerBound
            while at < end {
                let count = min(CarefulReading.piece, end - at)
                sound.append(try drive.readAudio(sector: at, count: count))
                at += count
            }
            try (CarefulReading.wavHeader(dataBytes: sound.count) + sound).write(to: dest)
        }.value
        return dest
    }

    /// A track's length by the table of contents.
    func seconds(ofTrackAt url: URL) -> Double? {
        track(at: url).map { Double($0.sectors.count) / 75 }
    }

    /// Whether the track's two channels carry different sound, by the rule used for files:
    /// up to `seconds` from a quarter of the way in. Nil when the disc can't be read.
    func isTrueStereo(trackAt url: URL, seconds: Double) async -> Bool? {
        guard let (drive, sectors) = track(at: url) else { return nil }
        return await Task.detached { () -> Bool? in
            let length = Double(sectors.count) / 75
            let start = sectors.lowerBound + Int((length > seconds * 2 ? min(length * 0.25, 600) : 0) * 75)
            let end = min(sectors.upperBound, start + Int(seconds * 75))
            var difference = 0.0, total = 0.0
            var at = start
            while at < end {
                let count = min(CarefulReading.piece, end - at)
                guard let sound = try? drive.readAudio(sector: at, count: count) else { return nil }
                sound.withUnsafeBytes { raw in
                    let samples = raw.bindMemory(to: Int16.self)
                    var i = 0
                    while i + 1 < samples.count {
                        let l = Double(Int16(littleEndian: samples[i])) / 32_768, r = Double(Int16(littleEndian: samples[i + 1])) / 32_768
                        difference += (l - r) * (l - r)
                        total += l * l + r * r
                        i += 2
                    }
                }
                at += count
            }
            guard total > 1e-6 else { return nil }
            // Channels within -30 dB of each other count as the same sound.
            return difference / total > 0.001
        }.value
    }
}
