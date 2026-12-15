import Foundation
import AudiobookCore
import AudiobookEngine

/// A disc drive for tests: discs are put in and taken out by the test, and each track read
/// is a second of silence as a WAV file, as a real reader hands tracks over.
final class FakeDiscReader: DiscReader, @unchecked Sendable {
    static let shared = FakeDiscReader()
    let id = "fake-disc-reader", name = "Fake Drive", summary = "Reads the discs tests put in.", version = "1.0.0", author = "Tests"
    let section = SettingsSection.cds
    private let lock = NSLock()
    private var discs: [AudioCD] = []
    private var out: [URL] = []
    private var watchers: [@Sendable (DiscChange) -> Void] = []
    private var tables: [URL: DiscTOC] = [:]
    private var readNumbers: [Int] = []
    private var heldTrack: Int?
    private var failingTrack: Int?
    private var waiting = false
    private var holdingTray: String?

    /// The tracks read, in order, since the drive was last emptied.
    var reads: [Int] { lock.withLock { readNumbers } }
    /// Reading stops at this track and waits there until it is let go (nil) or the rip is stopped.
    var holdAt: Int? {
        get { lock.withLock { heldTrack } }
        set { lock.withLock { heldTrack = newValue } }
    }
    /// Whether a reading is waiting at the held track now.
    var isHolding: Bool { lock.withLock { waiting } }
    /// This track can't be read: reading it fails, as a scratched spot does.
    var failAt: Int? {
        get { lock.withLock { failingTrack } }
        set { lock.withLock { failingTrack = newValue } }
    }

    /// Why the drive won't let go of a disc, when it won't.
    var wontEject: String? {
        get { lock.withLock { holdingTray } }
        set { lock.withLock { holdingTray = newValue } }
    }

    /// The discs ejected, in order.
    var ejected: [URL] { lock.withLock { out } }

    /// Puts a disc of so many tracks in the drive and says so to whoever watches (unless not
    /// `telling`: a disc the drive's watcher missed).
    @MainActor @discardableResult
    func insert(tracks count: Int, table seed: Int? = nil, telling: Bool = true) -> AudioCD {
        let url = URL(fileURLWithPath: "/fake-drive/Audio CD \(UUID().uuidString.prefix(6))", isDirectory: true)
        let tracks = (1...count).map { CDTrack(url: url.appendingPathComponent("\($0) Audio Track.aiff"), name: "Audio Track", number: $0) }
        let disc = AudioCD(url: url, name: "Audio CD", tracks: tracks)
        // A disc with a table of its own is a disc of its own: the same seed is the same disc again.
        let table = seed.map { seed in
            DiscTOC(firstTrack: 1, offsets: (0..<count).map { 150 + $0 * (20_000 + seed * 100) }, leadout: 150 + count * (20_000 + seed * 100))
        }
        let watching = lock.withLock { discs.append(disc); tables[url] = table; return watchers }
        if telling { for tell in watching { tell(.appeared(url)) } }
        return disc
    }

    @MainActor func removeAll() {
        let (gone, watching) = lock.withLock { let all = discs; discs = []; out = []; tables = [:]; readNumbers = []; heldTrack = nil; failingTrack = nil; waiting = false; holdingTray = nil; return (all, watchers) }
        for disc in gone { for tell in watching { tell(.gone(disc.url)) } }
    }

    func audioDiscs() -> [AudioCD] { lock.withLock { discs } }
    func tableOfContents(of disc: AudioCD) -> DiscTOC? { lock.withLock { tables[disc.url] } }
    func driveName(of disc: AudioCD) -> String? { "FAKE DRIVE 1.0" }
    func connectedDrives() -> [String] { ["FAKE DRIVE 1.0"] }

    func readTrack(_ track: CDTrack, of disc: AudioCD, into folder: URL, cancel: CancelFlag?,
                   progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        if cancel?.isSet == true { throw WriterError.canceled }
        lock.withLock { readNumbers.append(track.number) }
        while lock.withLock({ waiting = heldTrack == track.number; return waiting }) {
            if cancel?.isSet == true {
                lock.withLock { waiting = false }
                throw WriterError.canceled
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
        if failAt == track.number { throw WriterError.cannotRead("Track \(track.number) can't be read from the disc.") }
        let url = folder.appendingPathComponent(String(format: "Track %02d.wav", track.number))
        try Self.second(at: url)
        progress(1)
        return url
    }

    func start(of track: CDTrack, of disc: AudioCD, seconds: Double, into folder: URL) async throws -> URL? {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(String(format: "Start %02d.wav", track.number))
        try Self.second(at: url)
        return url
    }

    /// A second of silence as a 44.1 kHz 16-bit stereo WAV file, as a disc's track is handed over.
    static func second(at url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let frames = 44_100
        var wav = Data()
        func tag(_ s: String) { wav.append(contentsOf: Array(s.utf8)) }
        func le32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { wav.append(contentsOf: $0) } }
        func le16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { wav.append(contentsOf: $0) } }
        tag("RIFF"); le32(36 + frames * 4); tag("WAVE")
        tag("fmt "); le32(16); le16(1); le16(2); le32(44_100); le32(44_100 * 4); le16(4); le16(16)
        tag("data"); le32(frames * 4)
        wav.append(Data(count: frames * 4))
        try wav.write(to: url)
    }

    func eject(_ disc: AudioCD) throws {
        if let wontEject { throw MessageError(message: wontEject) }
        lock.withLock {
            discs.removeAll { $0.url == disc.url }
            out.append(disc.url)
        }
    }

    func watchDiscs(_ changed: @escaping @Sendable (DiscChange) -> Void) -> AnyObject? {
        lock.withLock { watchers.append(changed) }
        return nil
    }
}
