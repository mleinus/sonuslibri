import Foundation
import Synchronization
import PlatformTools

/// A drive that answers from a script: each command is matched by its first bytes, and every
/// command sent is kept to look at.
final class ScriptedDrive: SCSITransport {
    private let answers: [(start: [UInt8], answer: Result<Data, SCSIFailure>)]
    private let commands = Mutex<[[UInt8]]>([])

    init(_ answers: [(start: [UInt8], answer: Result<Data, SCSIFailure>)]) { self.answers = answers }

    var sent: [[UInt8]] { commands.withLock { $0 } }

    func send(_ cdb: [UInt8], read count: Int, timeout: Double) throws -> Data {
        commands.withLock { $0.append(cdb) }
        guard let found = answers.first(where: { cdb.starts(with: $0.start) }) else {
            throw SCSIFailure(sense: [0x70, 0, 0x05, 0, 0, 0, 0, 10, 0, 0, 0, 0, 0x20, 0])
        }
        return Data(try found.answer.get().prefix(count))
    }

    static func bytes(_ hex: String) -> Data {
        var data = Data()
        var rest = Substring(hex)
        while rest.count >= 2 {
            data.append(UInt8(rest.prefix(2), radix: 16) ?? 0)
            rest = rest.dropFirst(2)
        }
        return data
    }

    // What an HL-DT-ST BD-RE AB12CD34 answered, with
    // an 18-track audio CD in it.
    static let inquiry = bytes("058005325b000000484c2d44542d535442442d52452020414231324344333420312e3033")
    static let tracks = bytes("009a011200100100000000000010020000005566001003000000a6d700100400000105d00010050000015ac7001006000001aebf001007000002028e"
        + "0010080000024e880010090000029ba000100a000002d56000100b0000031ff600100c000003624900100d0000039c9500100e000003dc5c00100f0000042aaf"
        + "0010100000047929001011000004c06a001012000004ff3b0010aa00000541e0")
    static let sessions = bytes("00e90101011000a000000000010000011000a100000000120000011000a2000000004c2345011000010000000000020001100002000000000435250110"
        + "000300000000091f2401100004000000000e37310110000500000000132d32011000060000000018201501100007000000001d121a011000080000000021253301"
        + "1000090000000026003e0110000a000000002911470110000b000000002d20280110000c000000003112450110000d000000003425440110000e00000000380f2d"
        + "0110000f000000003c2a470110001000000000410a3d0110001100000000450e020110001200000000483021")

    static let noDisc = SCSIFailure(sense: [0x70, 0, 0x02, 0, 0, 0, 0, 10, 0, 0, 0, 0, 0x3A, 0x01])

    /// A table of tracks as the drive gives it (READ TOC, format 0).
    static func tableOfTracks(_ tracks: [(number: Int, data: Bool, sector: Int)], end: Int) -> Data {
        var body = Data([UInt8(tracks.first?.number ?? 1), UInt8(tracks.last?.number ?? 1)])
        for track in tracks + [(number: 0xAA, data: tracks.last?.data ?? false, sector: end)] {
            body.append(contentsOf: [0, track.data ? 0x14 : 0x10, UInt8(track.number), 0])
            body.append(contentsOf: withUnsafeBytes(of: UInt32(track.sector).bigEndian) { Array($0) })
        }
        return Data([UInt8(body.count >> 8), UInt8(body.count & 0xFF)]) + body
    }

    /// The sessions' ends as the drive gives them (READ TOC, format 2): only the entries this
    /// program reads, each session's end counted from the lead-in.
    static func tableOfSessions(ends: [Int]) -> Data {
        var body = Data([1, UInt8(ends.count)])
        for (index, end) in ends.enumerated() {
            body.append(contentsOf: [UInt8(index + 1), 0x10, 0, 0xA2, 0, 0, 0, 0, UInt8(end / 75 / 60), UInt8(end / 75 % 60), UInt8(end % 75)])
        }
        return Data([UInt8(body.count >> 8), UInt8(body.count & 0xFF)]) + body
    }
}
