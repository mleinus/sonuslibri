import Foundation
import Synchronization
import Testing
import AudiobookCore
import PlatformTools

@Suite struct ReadingDiscsOnLinux {
    /// A folder standing in for /sys/block, with these block devices in it.
    static func blocks(_ names: [String]) throws -> URL {
        let folder = MadeAudio.folder.appendingPathComponent("sys-block-\(UUID().uuidString)", isDirectory: true)
        for name in names { try FileManager.default.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true) }
        return folder
    }

    /// Three tracks of 4, 5.33 and 2.67 seconds.
    static func disc(stereo: Bool = true, scratched: Set<Int> = [], present: Bool = true) -> ScriptedDisc {
        ScriptedDisc(tracks: [(1, false, 0), (2, false, 300), (3, false, 700)], end: 900, stereo: stereo, scratched: scratched, present: present)
    }

    static func reader(_ disc: ScriptedDisc?, others: [String] = [], interval: Double = 2) throws -> LinuxDiscReader {
        LinuxDiscReader(blocks: try blocks(["sda", "loop0", "sr0"] + others), interval: interval, askAccurateRip: false) { device in
            device == "/dev/sr0" ? disc : nil
        }
    }

    static func samples(ofWAV url: URL) throws -> Data {
        let data = try Data(contentsOf: url)
        return data.dropFirst(CarefulReadingHeader.bytes)
    }

    @Test func aDriveThatCannotBeOpenedSaysWhyAndWhatToDo() throws {
        // sr0 answers; sr1 is listed by the kernel but can't be opened, and has no device node here.
        let reader = try Self.reader(Self.disc(), others: ["sr1"])
        let states = reader.driveStates()
        #expect(states.map(\.device) == ["/dev/sr0", "/dev/sr1"])
        #expect(states[0].why == nil && states[0].name?.isEmpty == false)
        #expect(states[1].name == nil && states[1].why?.contains("--device /dev/sr1") == true)
        // A node that is there but closed to the account: the group is what is missing.
        let closed = LinuxDiscReader(blocks: try Self.blocks(["null"]).deletingLastPathComponent().appendingPathComponent("none"), askAccurateRip: false) { _ in nil }
        #expect(closed.driveStates().isEmpty, "no drives, nothing to say")
    }

    @Test func drivesAreListedFromSysBlock() throws {
        let reader = try Self.reader(Self.disc(), others: ["sr1", "nvme0n1"])
        #expect(reader.devices() == ["/dev/sr0", "/dev/sr1"])
        #expect(reader.connectedDrives() == ["HL-DT-ST BD-RE AB12CD34"], "the one that answers, named as the Mac names drives")
        #expect(LinuxDiscReader(blocks: URL(fileURLWithPath: "/no/such/folder")).devices().isEmpty)
    }

    @Test func aDiscInTheDriveIsOneAudioCDWithItsTracks() throws {
        let reader = try Self.reader(Self.disc())
        let discs = reader.audioDiscs()
        let disc = try #require(discs.first)
        #expect(discs.count == 1 && disc.url == URL(string: "cdda:///dev/sr0") && disc.ownName == nil)
        #expect(disc.tracks.map(\.number) == [1, 2, 3] && disc.tracks[2].url == URL(string: "cdda:///dev/sr0#3"))
        #expect(reader.tableOfContents(of: disc) == DiscTOC(firstTrack: 1, offsets: [150, 450, 850], leadout: 1050))
        #expect(reader.driveName(of: disc) == "HL-DT-ST BD-RE AB12CD34")
    }

    /// A drive that takes its time over every command once it is told to.
    final class SlowDrive: SCSITransport {
        let disc: ScriptedDisc
        let slow = Mutex(false)
        init(_ disc: ScriptedDisc) { self.disc = disc }
        func send(_ cdb: [UInt8], read count: Int, timeout: Double) throws -> Data {
            if slow.withLock({ $0 }) { Thread.sleep(forTimeInterval: 1) }
            return try disc.send(cdb, read: count, timeout: timeout)
        }
    }

    @Test func aBusyDriveDoesNotHoldUpWhoAsksWhatIsInIt() async throws {
        // The engine asks on its main thread; while someone watches the drives the answer is
        // what the watcher last saw, however long the drive takes over a command.
        let drive = SlowDrive(Self.disc())
        let reader = LinuxDiscReader(blocks: try Self.blocks(["sr0"]), interval: 0.05, askAccurateRip: false) { _ in drive }
        let seen = Mutex(0)
        let watch = reader.watchDiscs { _ in seen.withLock { $0 += 1 } }
        defer { withExtendedLifetime(watch) {} }
        try await Task.sleep(for: .milliseconds(300))
        drive.slow.withLock { $0 = true }
        let began = Date()
        let discs = reader.audioDiscs()
        let table = try #require(discs.first.flatMap { reader.tableOfContents(of: $0) })
        #expect(discs.count == 1 && table.offsets == [150, 450, 850])
        #expect(Date().timeIntervalSince(began) < 0.5, "the drive was asked on the caller's thread")
        // Taking the disc out is known as soon as the watcher has looked, and eject at once.
        try reader.eject(discs[0])
        #expect(reader.audioDiscs().isEmpty)
    }

    @Test func noDiscOrARefusingDriveGivesNoDiscsQuickly() throws {
        let began = Date()
        #expect(try Self.reader(Self.disc(present: false)).audioDiscs().isEmpty)
        #expect(try Self.reader(nil).audioDiscs().isEmpty, "a drive that can't be opened")
        let dataDisc = ScriptedDisc(tracks: [(1, true, 0)], end: 5000)
        #expect(try Self.reader(nil).tableOfContents(of: AudioCD(url: URL(string: "cdda:///dev/sr0")!, name: "", tracks: [])) == nil)
        let reader = LinuxDiscReader(blocks: try Self.blocks(["sr0"]), askAccurateRip: false) { _ in dataDisc }
        #expect(reader.audioDiscs().isEmpty, "a data disc is not an audio CD")
        #expect(Date().timeIntervalSince(began) < 5)
        // What isn't one of this reader's discs is turned down, not opened.
        let other = AudioCD(url: URL(fileURLWithPath: "/dev/sda"), name: "", tracks: [])
        #expect(reader.tableOfContents(of: other) == nil && reader.driveName(of: other) == nil)
        let odd = AudioCD(url: URL(string: "cdda:///etc/passwd")!, name: "", tracks: [])
        #expect(reader.tableOfContents(of: odd) == nil)
    }

    @Test func aTrackIsReadCarefullyIntoAWAV() async throws {
        // Sector 350 reads wrong the first time.
        let script = Self.disc(scratched: [350])
        let reader = try Self.reader(script)
        let disc = try #require(reader.audioDiscs().first)
        let folder = MadeAudio.folder.appendingPathComponent("rip-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = try await reader.readTrack(disc.tracks[1], of: disc, into: folder, cancel: nil, progress: { _ in })
        #expect(file.pathExtension == "wav")
        #expect(try Self.samples(ofWAV: file) == script.sound(300..<700), "the disc's own samples, the wrong reading put right")
        #expect(abs(try await FFmpegProbe.duration(of: file) - 400.0 / 75) < 0.001)
        let report = await reader.check(RippedDisc(toc: reader.tableOfContents(of: disc), tracks: [RippedDisc.Track(number: 2, source: file)]))
        #expect(report.problems.isEmpty && (report.note ?? "").contains("1 spot read again until right"), "got \(report.note ?? "nothing")")
    }

    /// The start of a track, read as it is (once, not carefully) to hear what the disc says
    /// before it is ripped.
    @Test func theStartOfATrackIsReadIntoAWAV() async throws {
        let script = Self.disc()
        let reader = try Self.reader(script)
        let disc = try #require(reader.audioDiscs().first)
        let folder = MadeAudio.folder.appendingPathComponent("start-\(UUID().uuidString)", isDirectory: true)
        let file = try #require(try await reader.start(of: disc.tracks[1], of: disc, seconds: 2, into: folder))
        #expect(try Self.samples(ofWAV: file) == script.sound(300..<450))
        #expect(abs(try await FFmpegProbe.duration(of: file) - 2) < 0.001)
        // A track shorter than asked for is read whole.
        let short = try #require(try await reader.start(of: disc.tracks[2], of: disc, seconds: 60, into: folder))
        #expect(try Self.samples(ofWAV: short) == script.sound(700..<900))
        #expect(try await reader.start(of: CDTrack(url: URL(string: "cdda:///dev/sr0#9")!, name: "", number: 9), of: disc, seconds: 2, into: folder) == nil)
    }

    @Test func readingReportsProgressAndStops() async throws {
        let reader = try Self.reader(Self.disc())
        let disc = try #require(reader.audioDiscs().first)
        let folder = MadeAudio.folder.appendingPathComponent("rip-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let seen = Mutex<[Double]>([])
        _ = try await reader.readTrack(disc.tracks[0], of: disc, into: folder, cancel: nil, progress: { value in seen.withLock { $0.append(value) } })
        let values = seen.withLock { $0 }
        #expect(values.last == 1 && values == values.sorted() && values.count > 4)
        let cancel = CancelFlag()
        cancel.set()
        await #expect(throws: WriterError.self) {
            _ = try await reader.readTrack(disc.tracks[2], of: disc, into: folder, cancel: cancel, progress: { _ in })
        }
        // A track the disc doesn't have.
        await #expect(throws: WriterError.self) {
            _ = try await reader.readTrack(CDTrack(url: URL(string: "cdda:///dev/sr0#9")!, name: "", number: 9), of: disc, into: folder, cancel: nil, progress: { _ in })
        }
    }

    @Test func watchDiscsTellsOfADiscGoingInAndOut() async throws {
        let script = Self.disc(present: false)
        let reader = try Self.reader(script, interval: 0.05)
        let seen = Mutex<[String]>([])
        // Long enough for a loaded machine, where one look at the drive has taken seconds.
        func wait(for count: Int) async {
            for _ in 0..<3000 where seen.withLock({ $0.count }) < count { try? await Task.sleep(for: .milliseconds(20)) }
        }
        var watch = reader.watchDiscs { change in
            switch change {
            case .appeared(let url): seen.withLock { $0.append("in \(url?.absoluteString ?? "?")") }
            case .gone(let url): seen.withLock { $0.append("out \(url?.absoluteString ?? "?")") }
            }
        }
        #expect(watch != nil)
        try await Task.sleep(for: .milliseconds(200))
        #expect(seen.withLock { $0 }.isEmpty, "nothing is told while nothing changes")
        script.present = true
        await wait(for: 1)
        script.present = false
        await wait(for: 2)
        #expect(seen.withLock { $0 } == ["in cdda:///dev/sr0", "out cdda:///dev/sr0"])
        // Let go of, it watches no more.
        watch = nil
        try await Task.sleep(for: .milliseconds(150))
        script.present = true
        try await Task.sleep(for: .milliseconds(250))
        #expect(seen.withLock { $0.count } == 2)
    }

    /// Every disc in a drive has the drive's address, so a disc swapped for another between two
    /// looks is told by its table: as the one going out and the other coming in.
    @Test func aDiscSwappedBetweenTwoLooksIsToldAsOutAndIn() async throws {
        let inDrive = Mutex(Self.disc())
        let reader = LinuxDiscReader(blocks: try Self.blocks(["sr0"]), interval: 0.05, askAccurateRip: false) { device in
            device == "/dev/sr0" ? inDrive.withLock { $0 } : nil
        }
        let seen = Mutex<[String]>([])
        let watch = reader.watchDiscs { change in
            switch change {
            case .appeared(let url): seen.withLock { $0.append("in \(url?.absoluteString ?? "?")") }
            case .gone(let url): seen.withLock { $0.append("out \(url?.absoluteString ?? "?")") }
            }
        }
        try await Task.sleep(for: .milliseconds(200))
        #expect(seen.withLock { $0 }.isEmpty, "nothing is told while the same disc stays in")
        inDrive.withLock { $0 = ScriptedDisc(tracks: [(1, false, 0), (2, false, 450)], end: 1200) }
        for _ in 0..<3000 where seen.withLock({ $0.count }) < 2 { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(seen.withLock { $0 } == ["out cdda:///dev/sr0", "in cdda:///dev/sr0"])
        withExtendedLifetime(watch) {}
    }

    @Test func ejectOpensTheTray() throws {
        let script = Self.disc()
        let reader = try Self.reader(script)
        try reader.eject(try #require(reader.audioDiscs().first))
        #expect(script.ejected && reader.audioDiscs().isEmpty)
    }

    /// Unlocking the tray is a command Linux passes on only from a drive opened for changes.
    @Test func ejectOpensTheDriveForChanges() throws {
        let script = Self.disc()
        let forChanges = Mutex<[String]>([])
        let reader = LinuxDiscReader(blocks: try Self.blocks(["sr0"]), askAccurateRip: false, open: { _ in script },
                                     openForChanges: { device in forChanges.withLock { $0.append(device) }; return script })
        let disc = try #require(reader.audioDiscs().first)
        #expect(forChanges.withLock { $0.isEmpty }, "looking at a disc changes nothing")
        try reader.eject(disc)
        #expect(forChanges.withLock { $0 } == ["/dev/sr0"] && script.ejected)
    }

    @Test func aDriveThatKeepsItsDiscSaysWhyOnce() throws {
        struct Locked: SCSITransport {
            func send(_ cdb: [UInt8], read count: Int, timeout: Double) throws -> Data {
                throw SCSIFailure(sense: [0x70, 0, 0x05, 0, 0, 0, 0, 10, 0, 0, 0, 0, 0x53, 0x02])
            }
        }
        let script = Self.disc()
        let reader = LinuxDiscReader(blocks: try Self.blocks(["sr0"]), askAccurateRip: false, open: { _ in script },
                                     openForChanges: { _ in Locked() })
        let disc = try #require(reader.audioDiscs().first)
        #expect { try reader.eject(disc) } throws: { $0.localizedDescription == "The drive is holding the disc: its tray is locked." }
    }

    @Test func theAudioEngineAnswersForATrackOnADisc() async throws {
        let engine = FFmpegAudioEngine(discs: try Self.reader(Self.disc()))
        let second = URL(string: "cdda:///dev/sr0#2")!
        #expect(abs(try await engine.duration(of: second) - 400.0 / 75) < 0.0001)
        let probed = try await engine.probe(second)
        #expect(probed.channels == 2 && probed.sampleRate == 44_100 && probed.formatID == AudioFormat.linearPCM)
        #expect(await engine.isTrueStereo(second, seconds: 10) == true)
        let mono = FFmpegAudioEngine(discs: try Self.reader(Self.disc(stereo: false)))
        #expect(await mono.isTrueStereo(second, seconds: 10) == false)
        // No disc, or no such track: it can't tell, and says so rather than guessing.
        let empty = FFmpegAudioEngine(discs: try Self.reader(Self.disc(present: false)))
        #expect(await empty.isTrueStereo(second, seconds: 10) == nil)
        await #expect(throws: (any Error).self) { _ = try await empty.duration(of: second) }
        await #expect(throws: (any Error).self) { _ = try await engine.duration(of: URL(string: "cdda:///dev/sr0#7")!) }
    }
}

/// The WAV header the careful reader writes before the samples.
enum CarefulReadingHeader {
    static let bytes = 44
}
