import Foundation
import Testing
import AudiobookCore
import PlatformTools

@Suite struct DriveCommands {
    @Test func inquiryNamesTheDrive() throws {
        let script = ScriptedDrive([(start: [0x12], answer: .success(ScriptedDrive.inquiry))])
        let named = try SCSIDrive(script).inquiry()
        #expect(named.vendor == "HL-DT-ST" && named.product == "BD-RE  AB12CD34" && named.revision == "1.03")
        #expect(script.sent == [[0x12, 0, 0, 0, 36, 0]])
    }

    @Test func noDiscIsNotReady() throws {
        let empty = SCSIDrive(ScriptedDrive([(start: [0x00], answer: .failure(ScriptedDrive.noDisc)), (start: [0x43], answer: .failure(ScriptedDrive.noDisc))]))
        #expect(!empty.isReady())
        do {
            _ = try empty.tableOfContents()
            Issue.record("an empty drive gave a table of contents")
        } catch let failure as SCSIFailure {
            #expect(failure.noDisc && failure.localizedDescription == "There is no disc in the drive.")
        }
        #expect(SCSIDrive(ScriptedDrive([(start: [0x00], answer: .success(Data()))])).isReady())
    }

    @Test func aTableOfContentsBecomesADiscTOC() throws {
        let script = ScriptedDrive([(start: [0x43, 0x00], answer: .success(ScriptedDrive.tracks)), (start: [0x43, 0x02], answer: .success(ScriptedDrive.sessions))])
        let toc = try SCSIDrive(script).tableOfContents()
        #expect(toc.firstTrack == 1 && toc.trackCount == 18 && toc.offsets.first == 150 && toc.offsets[1] == 22_012)
        #expect(toc.leadout == 344_694 && toc.dataTrack == nil && toc.discLeadout == nil)
        // Worked out apart from this program, from the same answer, as MusicBrainz says to.
        #expect(toc.musicBrainzID == "agV1HHkB9pYUROPSNolgW6JBAM0-")
        #expect(abs((toc.seconds(ofTrack: 1) ?? 0) - 291.49) < 0.01, "4:51.37 as the drive's own listing has it")
    }

    @Test func anEnhancedCDsDataTrackIsMarked() throws {
        let tracks = ScriptedDrive.tableOfTracks([(1, false, 0), (2, false, 10_000), (3, false, 20_000), (4, true, 41_400)], end: 90_000)
        let both = SCSIDrive(ScriptedDrive([(start: [0x43, 0x00], answer: .success(tracks)),
                                            (start: [0x43, 0x02], answer: .success(ScriptedDrive.tableOfSessions(ends: [30_150, 90_150])))]))
        let expected = DiscTOC(firstTrack: 1, offsets: [150, 10_150, 20_150], leadout: 30_150, dataTrack: 41_550, discLeadout: 90_150)
        #expect(try both.tableOfContents() == expected)
        // A drive that won't list its sessions: the audio's end is worked out from the gap between them.
        let one = SCSIDrive(ScriptedDrive([(start: [0x43, 0x00], answer: .success(tracks))]))
        #expect(try one.tableOfContents() == expected)
    }

    @Test func aDataTrackBeforeTheAudioIsLeftOut() throws {
        let tracks = ScriptedDrive.tableOfTracks([(1, true, 0), (2, false, 10_000), (3, false, 20_000)], end: 30_000)
        let toc = try SCSIDrive(ScriptedDrive([(start: [0x43, 0x00], answer: .success(tracks))])).tableOfContents()
        #expect(toc == DiscTOC(firstTrack: 2, offsets: [10_150, 20_150], leadout: 30_150))
        let dataOnly = ScriptedDrive.tableOfTracks([(1, true, 0)], end: 30_000)
        #expect(throws: SCSIFailure.self) { try SCSIDrive(ScriptedDrive([(start: [0x43, 0x00], answer: .success(dataOnly))])).tableOfContents() }
        // An answer cut off in the middle of a track is no table at all.
        #expect(throws: SCSIFailure.self) { try SCSIDrive(ScriptedDrive([(start: [0x43, 0x00], answer: .success(ScriptedDrive.tracks.prefix(9)))])).tableOfContents() }
    }

    @Test func readAudioAsksForTheRightSectorsAndLength() throws {
        let script = ScriptedDrive([(start: [0xBE], answer: .success(Data(repeating: 7, count: 2352 * 2)))])
        let sound = try SCSIDrive(script).readAudio(sector: 1000, count: 2)
        #expect(sound.count == 4704)
        #expect(script.sent == [[0xBE, 0x00, 0, 0, 0x03, 0xE8, 0, 0, 2, 0x10, 0, 0]])
        // A drive that hands back less than it was asked for hasn't read the sectors.
        #expect(throws: SCSIFailure.self) { try SCSIDrive(script).readAudio(sector: 0, count: 3) }
    }

    @Test func aMediumErrorSaysSoInWords() throws {
        let scratched = SCSIFailure(sense: [0x70, 0, 0x03, 0, 0, 0, 0, 10, 0, 0, 0, 0, 0x11, 0x05])
        #expect(scratched.key == 3 && scratched.code == 0x11 && !scratched.noDisc)
        do {
            _ = try SCSIDrive(ScriptedDrive([(start: [0xBE], answer: .failure(scratched))])).readAudio(sector: 5, count: 1)
            Issue.record("a scratched sector was read")
        } catch let failure as SCSIFailure {
            #expect(failure.localizedDescription.contains("couldn't be read"), "got \(failure.localizedDescription)")
        }
        // The other way drives write what went wrong.
        let described = SCSIFailure(sense: [0x72, 0x02, 0x3A, 0x00, 0, 0, 0, 0])
        #expect(described.noDisc)
        #expect(SCSIFailure(sense: []).localizedDescription == "The drive didn't answer.")
    }

    @Test func aLockedTrayIsSaidInWords() {
        let locked = SCSIFailure(sense: [0x70, 0, 0x05, 0, 0, 0, 0, 10, 0, 0, 0, 0, 0x53, 0x02])
        #expect(locked.localizedDescription == "The drive is holding the disc: its tray is locked.")
    }

    @Test func ejectAllowsRemovalFirst() throws {
        let script = ScriptedDrive([(start: [0x1E], answer: .success(Data())), (start: [0x1B], answer: .success(Data()))])
        try SCSIDrive(script).eject()
        #expect(script.sent == [[0x1E, 0, 0, 0, 0, 0], [0x1B, 0, 0, 0, 0x02, 0]])
    }

    #if os(Linux)
    @Test func theKernelsCommandBlockIsTheSizeLinuxExpects() {
        #expect(SGTransport.headerSize == 88)
        #expect(SGTransport(device: "/dev/no-such-drive") == nil)
    }
    #endif
}
