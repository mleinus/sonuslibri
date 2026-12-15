import Foundation
import AudiobookCore
import AudiobookEngine

/// The careful reader for tests, off unless a test turns it on: it reads a track into a file of
/// its own and remembers which tracks it read, so a test can tell its readings from the drive's.
final class FakeCarefulReader: DiscReader, @unchecked Sendable {
    static let shared = FakeCarefulReader()
    let id = "fake-careful-reader", name = "Fake Careful Reader", summary = "Reads tracks carefully, for tests.", version = "1.0.0", author = "Tests"
    let section = SettingsSection.cds
    var onByDefault: Bool { false }
    var readsCarefully: Bool { true }
    var rereadsDoubtedTracks: Bool { lock.withLock { rereading } }
    private let lock = NSLock()
    private var rereading = true
    private var readNumbers: [Int] = []
    private var files: Set<String> = []

    /// The tracks read, in order, since the last `reset`.
    var reads: [Int] { lock.withLock { readNumbers } }
    /// Its setting: tracks the checks doubt after another reader read them are read again.
    var rereads: Bool {
        get { lock.withLock { rereading } }
        set { lock.withLock { rereading = newValue } }
    }

    func reset() { lock.withLock { rereading = true; readNumbers = []; files = [] } }

    /// Whether this reader made the file.
    func made(_ url: URL) -> Bool { lock.withLock { files.contains(url.standardizedFileURL.path) } }

    func audioDiscs() -> [AudioCD] { [] }
    func tableOfContents(of disc: AudioCD) -> DiscTOC? { nil }
    func eject(_ disc: AudioCD) throws {}

    func readTrack(_ track: CDTrack, of disc: AudioCD, into folder: URL, cancel: CancelFlag?,
                   progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        if cancel?.isSet == true { throw WriterError.canceled }
        let url = folder.appendingPathComponent(String(format: "Careful %02d.wav", track.number))
        try FakeDiscReader.second(at: url)
        lock.withLock {
            readNumbers.append(track.number)
            files.insert(url.standardizedFileURL.path)
        }
        progress(1)
        return url
    }
}

/// A rip check for tests, off unless a test turns it on: it doubts the tracks it is told to, as
/// AccurateRip doubts a track read wrong. A careful reading puts the doubt right, unless the
/// doubt is stubborn (the disc itself is damaged there).
final class FakeDoubtingCheck: RipChecker, @unchecked Sendable {
    static let shared = FakeDoubtingCheck()
    let id = "fake-doubting-check", name = "Fake Doubting Check", summary = "Doubts the tracks tests name.", version = "1.0.0", author = "Tests"
    let section = SettingsSection.cds
    var onByDefault: Bool { false }
    var service: String? { "Doubting Database" }
    private let lock = NSLock()
    private var tracks: Set<Int> = []
    private var always = false

    func doubt(_ tracks: Set<Int>, stubborn: Bool = false) {
        lock.withLock { self.tracks = tracks; always = stubborn }
    }

    func check(_ disc: RippedDisc) async -> RipReport {
        let (doubted, stubborn) = lock.withLock { (tracks, always) }
        let problems = disc.tracks.filter { doubted.contains($0.number) && (stubborn || !FakeCarefulReader.shared.made($0.source)) }.map { track in
            RipProblem(track: track.number, message: "Track \(track.number) is doubted"
                + (disc.carefullyRead.contains(track.number) ? ", though it was read carefully" : ""))
        }
        let doubtedNow = Set(problems.compactMap(\.track))
        return RipReport(problems: problems, note: "Doubting check: \(problems.count) doubted",
                         matched: Set(disc.tracks.map(\.number)).subtracting(doubtedNow))
    }
}
