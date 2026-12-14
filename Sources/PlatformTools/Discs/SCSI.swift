import Foundation
import AudiobookCore

/// The way commands reach a CD drive. On Linux it is the kernel's generic SCSI interface
/// (`SGTransport`); the tests script one.
package protocol SCSITransport: Sendable {
    /// Sends a command and returns what the drive sent back (at most `count` bytes). Throws
    /// `SCSIFailure` when the drive refuses or doesn't answer within `timeout` seconds.
    func send(_ cdb: [UInt8], read count: Int, timeout: Double) throws -> Data
}

/// A command the drive refused, with what it said of why (its "sense").
package struct SCSIFailure: LocalizedError, Hashable, Sendable {
    /// The kind of trouble (2: not ready, 3: the disc can't be read, 5: command not known …).
    package var key: UInt8
    /// The drive's own code for it, and that code's finer point.
    package var code: UInt8
    package var qualifier: UInt8
    private var words: String?

    /// From the sense bytes a drive returns, in either of the two layouts.
    package init(sense: [UInt8]) {
        (key, code, qualifier) = (0, 0, 0)
        guard let first = sense.first else { words = "The drive didn't answer."; return }
        if first & 0x7F >= 0x72 {
            guard sense.count >= 4 else { return }
            (key, code, qualifier) = (sense[1] & 0x0F, sense[2], sense[3])
        } else {
            guard sense.count >= 3 else { return }
            key = sense[2] & 0x0F
            if sense.count >= 14 { (code, qualifier) = (sense[12], sense[13]) }
        }
    }

    /// Trouble that isn't the drive's own word (no answer in time, an answer that makes no sense).
    package init(_ words: String) {
        (key, code, qualifier) = (0, 0, 0)
        self.words = words
    }

    package var noDisc: Bool { key == 2 && code == 0x3A }

    package var errorDescription: String? {
        if let words { return words }
        switch (key, code) {
        case (2, 0x3A): return "There is no disc in the drive."
        case (2, 0x04): return "The drive is getting ready. Try again in a moment."
        case (2, _): return "The drive isn't ready."
        case (3, _): return "The disc couldn't be read at this place (the drive reports a read error)."
        case (4, _): return "The drive reports a fault of its own."
        case (5, 0x20), (5, 0x24): return "The drive doesn't know this command."
        case (5, 0x64): return "This isn't an audio track."
        case (5, 0x53): return "The drive is holding the disc: its tray is locked."
        case (5, _): return "The drive refused the command."
        case (6, _): return "The disc was changed."
        default: return String(format: "The drive reported an error (%X/%02X/%02X).", key, code, qualifier)
        }
    }
}

/// A CD drive, by the commands every such drive knows (the MMC set).
package struct SCSIDrive: Sendable {
    let transport: any SCSITransport

    package init(_ transport: any SCSITransport) { self.transport = transport }

    /// Bytes of sound in a sector of 1/75 s: 588 stereo samples of 16 bits.
    package static let sectorBytes = 2352

    /// The drive's maker, model and firmware, as it names itself.
    package func inquiry() throws -> (vendor: String, product: String, revision: String) {
        let answer = try transport.send([0x12, 0, 0, 0, 36, 0], read: 36, timeout: 5)
        guard answer.count >= 36 else { throw SCSIFailure("The drive didn't say what it is.") }
        func text(_ range: Range<Int>) -> String {
            String(decoding: answer[(answer.startIndex + range.lowerBound)..<(answer.startIndex + range.upperBound)], as: UTF8.self)
                .trimmingCharacters(in: .whitespaces)
        }
        return (text(8..<16), text(16..<32), text(32..<36))
    }

    /// Whether there is a disc in and the drive has it spinning.
    package func isReady() -> Bool {
        (try? transport.send([0, 0, 0, 0, 0, 0], read: 0, timeout: 5)) != nil
    }

    /// The disc's audio tracks, counted from the lead-in as `DiscTOC` holds them. On an
    /// enhanced CD (audio, then a session with a data track) the data track and the disc's
    /// real end are marked, as the disc databases need them.
    package func tableOfContents() throws -> DiscTOC {
        let answer = [UInt8](try transport.send([0x43, 0x00, 0x00, 0, 0, 0, 0, 0x03, 0x24, 0], read: 804, timeout: 10))
        guard answer.count >= 4 else { throw SCSIFailure("The drive gave no table of contents.") }
        let length = min(answer.count, (Int(answer[0]) << 8 | Int(answer[1])) + 2)
        var tracks: [(number: Int, data: Bool, start: Int)] = []
        var end: Int?
        var at = 4
        while at + 8 <= length {
            // A drive counts sectors from the first it can read; the table counts from the
            // lead-in, two seconds (150 sectors) before.
            let start = Int(answer[at + 4]) << 24 | Int(answer[at + 5]) << 16 | Int(answer[at + 6]) << 8 | Int(answer[at + 7])
            if answer[at + 2] == 0xAA { end = start + 150 } else { tracks.append((Int(answer[at + 2]), answer[at + 1] & 0x04 != 0, start + 150)) }
            at += 8
        }
        tracks.sort { $0.number < $1.number }
        let audio = tracks.filter { !$0.data }
        guard let end, at == length, let first = audio.first, let last = audio.last else {
            throw SCSIFailure(tracks.isEmpty || end == nil ? "The drive gave no table of contents." : "This disc has no audio tracks.")
        }
        var toc = DiscTOC(firstTrack: first.number, offsets: audio.map(\.start), leadout: end)
        if let data = tracks.first(where: { $0.data && $0.number > last.number }) {
            toc.dataTrack = data.start
            toc.discLeadout = end
            // The audio ends where its session does; a drive that won't say is taken to have
            // the usual gap between the sessions.
            toc.leadout = (try? firstSessionEnd()) ?? data.start - DiscTOC.sessionGap
        }
        return toc
    }

    /// Where the first session ends, from the drive's full table (minutes, seconds and frames
    /// from the lead-in).
    private func firstSessionEnd() throws -> Int {
        let answer = [UInt8](try transport.send([0x43, 0x02, 0x02, 0, 0, 0, 0, 0x08, 0x00, 0], read: 2048, timeout: 10))
        guard answer.count >= 4 else { throw SCSIFailure("The drive gave no table of sessions.") }
        let length = min(answer.count, (Int(answer[0]) << 8 | Int(answer[1])) + 2)
        var at = 4
        while at + 11 <= length {
            if answer[at] == 1, answer[at + 3] == 0xA2 {
                return (Int(answer[at + 8]) * 60 + Int(answer[at + 9])) * 75 + Int(answer[at + 10])
            }
            at += 11
        }
        throw SCSIFailure("The drive gave no table of sessions.")
    }

    /// The sound of `count` sectors from `sector` (as the drive counts them, the first track
    /// usually at 0): 2,352 bytes a sector, 16-bit little-endian stereo.
    package func readAudio(sector: Int, count: Int) throws -> Data {
        guard sector >= 0, count > 0, count <= 0xFF_FFFF else { throw SCSIFailure("That isn't a place on a disc.") }
        let cdb: [UInt8] = [0xBE, 0x00, UInt8(sector >> 24 & 0xFF), UInt8(sector >> 16 & 0xFF), UInt8(sector >> 8 & 0xFF), UInt8(sector & 0xFF),
                            UInt8(count >> 16 & 0xFF), UInt8(count >> 8 & 0xFF), UInt8(count & 0xFF), 0x10, 0, 0]
        let sound = try transport.send(cdb, read: count * Self.sectorBytes, timeout: 60)
        guard sound.count == count * Self.sectorBytes else { throw SCSIFailure("The drive read less than it was asked for.") }
        return sound
    }

    /// Opens the tray, first letting go of the disc (a drive may hold it while it is read).
    package func eject() throws {
        _ = try? transport.send([0x1E, 0, 0, 0, 0, 0], read: 0, timeout: 5)
        _ = try transport.send([0x1B, 0, 0, 0, 0x02, 0], read: 0, timeout: 30)
    }
}
