import Foundation
import Synchronization
import PlatformTools

/// A drive with a disc of made-up sound in it: every sector's bytes follow from its number,
/// so what a reader wrote can be checked against what the disc "holds". Sectors can be made
/// to read wrong the first time, and the disc can be taken out and put back.
final class ScriptedDisc: SCSITransport {
    struct State {
        var present = true
        var firstReads: Set<Int> = []
        var reads = 0
        var ejected = false
    }

    let table: Data
    let stereo: Bool
    /// Sectors that read wrong the first time they are read.
    let scratched: Set<Int>
    private let state = Mutex(State())

    init(tracks: [(number: Int, data: Bool, sector: Int)], end: Int, stereo: Bool = true, scratched: Set<Int> = [], present: Bool = true) {
        table = ScriptedDrive.tableOfTracks(tracks, end: end)
        self.stereo = stereo
        self.scratched = scratched
        state.withLock { $0.present = present }
    }

    var present: Bool {
        get { state.withLock { $0.present } }
        set { state.withLock { $0.present = newValue } }
    }
    var reads: Int { state.withLock { $0.reads } }
    var ejected: Bool { state.withLock { $0.ejected } }

    /// What the disc holds in these sectors.
    func sound(_ sectors: Range<Int>) -> Data {
        var data = Data(capacity: sectors.count * 2352)
        for sector in sectors {
            for frame in 0..<588 {
                let left = Int16(truncatingIfNeeded: sector &* 311 &+ frame &* 37)
                let right = stereo ? Int16(truncatingIfNeeded: sector &* 173 &- frame &* 91) : left
                withUnsafeBytes(of: left.littleEndian) { data.append(contentsOf: $0) }
                withUnsafeBytes(of: right.littleEndian) { data.append(contentsOf: $0) }
            }
        }
        return data
    }

    func send(_ cdb: [UInt8], read count: Int, timeout: Double) throws -> Data {
        switch cdb.first {
        case 0x12:
            return ScriptedDrive.inquiry
        case 0x00:
            guard present else { throw ScriptedDrive.noDisc }
            return Data()
        case 0x43 where cdb[2] == 0:
            guard present else { throw ScriptedDrive.noDisc }
            return table
        case 0xBE:
            guard present else { throw ScriptedDrive.noDisc }
            let sector = cdb[2...5].reduce(0) { $0 << 8 | Int($1) }, sectors = cdb[6...8].reduce(0) { $0 << 8 | Int($1) }
            var data = sound(sector..<(sector + sectors))
            let wrong = state.withLock { state -> [Int] in
                state.reads += 1
                let fresh = scratched.filter { (sector..<(sector + sectors)).contains($0) && !state.firstReads.contains($0) }
                state.firstReads.formUnion(fresh)
                return Array(fresh)
            }
            for bad in wrong { data[(bad - sector) * 2352 + 100] ^= 0xFF }
            return data
        case 0x1E:
            return Data()
        case 0x1B:
            state.withLock { $0.ejected = true; $0.present = false }
            return Data()
        default:
            throw SCSIFailure(sense: [0x70, 0, 0x05, 0, 0, 0, 0, 10, 0, 0, 0, 0, 0x20, 0])
        }
    }
}
