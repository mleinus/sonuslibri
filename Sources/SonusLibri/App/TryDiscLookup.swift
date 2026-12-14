import Foundation
import AudiobookCore
import PlatformMac
import CDPlugins
import MacPlugins

/// `--try-disc-lookup [first last leadout offset…]`: looks a disc up on the services from
/// Settings and prints what each answered. Without numbers it uses MusicBrainz's documented
/// example disc. Checks the lookups without a CD in the drive.
@MainActor
enum TryDiscLookup {
    static func run(_ args: [String]) -> Int32 {
        guard let i = args.firstIndex(of: "--try-disc-lookup") else { return 2 }
        let numbers = args[(i + 1)...].compactMap { Int($0) }
        if args.contains("--cd") {
            // The disc in the drive, read as the CD import reads it: through the disc reader
            // Settings chose, its own table first, else one made from the track lengths.
            let reader = Plugins.discReader
            guard let cd = reader.audioDiscs().first else { print("No audio CD in the drive."); return 1 }
            let durations = waitForWork {
                var found: [Double] = []
                for t in cd.tracks { found.append((try? await AudioProbe.duration(of: t.url)) ?? 0) }
                return found
            }
            let fromLengths = DiscTOC.fromDurations(durations)
            print("\(cd.name): \(cd.tracks.count) tracks, read with \(reader.name)")
            // Both ways of reading the disc's layout, so a misread table shows as a mismatch.
            if let table = reader.tableOfContents(of: cd) {
                print("disc's own table:    \(table.tocQuery)")
                print("from track lengths:  \(fromLengths.tocQuery)")
                return lookUp(table)
            }
            print("no table from the reader; from track lengths: \(fromLengths.tocQuery)")
            return lookUp(fromLengths)
        }
        let toc = numbers.count >= 4
            ? DiscTOC(firstTrack: numbers[0], offsets: Array(numbers[3...]), leadout: numbers[2])
            : DiscTOC(firstTrack: 1, offsets: [150, 15363, 32314, 46592, 63414, 80489], leadout: 95462)
        return lookUp(toc)
    }

    /// Asks every service from Settings on its own (the app stops at the first that knows the
    /// disc), so each one is checked.
    private static func lookUp(_ toc: DiscTOC) -> Int32 {
        print("MusicBrainz disc ID \(toc.musicBrainzID), CDDB disc ID \(toc.cddbID)")
        print("TOC \(toc.tocQuery)")
        if let data = toc.dataTrack, let end = toc.discLeadout {
            print("enhanced CD: data track at \(data), disc ends at \(end); CDDB counts \(toc.cddbOffsets.count) tracks")
        }
        // The lookup reports progress on the main thread, so keep its run loop turning while waiting.
        let services = DiscDatabasesPlugin().services.map { var s = $0; s.enabled = true; return s }
        return waitForWork(timeout: 90, onTimeout: 3) {
            var found = false
            for service in services {
                let result = await DiscLookup.lookup(toc, services: [service])
                for a in result.attempts { print("\(a.service): \(a.outcome)") }
                for m in result.matches { print("  \(m.label): \(m.tracks.count) tracks, first \"\(m.tracks.first ?? "")\"") }
                found = found || !result.matches.isEmpty
            }
            return found ? 0 : 1
        }
    }
}
