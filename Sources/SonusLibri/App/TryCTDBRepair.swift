import Foundation
import AudiobookCore
import CDPlugins
import MacPlugins

/// `--try-ctdb-repair <folder>`: the tracks as read in `folder` ("1 Audio Track.aiff", …) of
/// the disc in the drive, compared with the CUETools database; prints whether the rip's
/// syndromes agree with the database's, then damages a copy of one track and repairs it.
enum TryCTDBRepair {
    static func run(_ args: [String]) -> Int32 {
        guard let i = args.firstIndex(of: "--try-ctdb-repair"), i + 1 < args.count else {
            print("usage: --try-ctdb-repair <folder of tracks>")
            return 1
        }
        let folder = URL(fileURLWithPath: args[i + 1])
        let reader = MacDiscReader()
        guard let cd = reader.audioDiscs().first, let toc = reader.tableOfContents(of: cd) else {
            print("No audio CD with a readable table of contents in the drive.")
            return 1
        }
        var sources: [Int: URL] = [:]
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] {
            if let n = Int(name.split(separator: " ").first ?? "") { sources[n] = folder.appendingPathComponent(name) }
        }
        print("\(toc.trackCount) tracks, \(sources.count) files, toc \(CTDB.tocString(toc))")
        return waitForWork {
            do {
                let entries = try await CTDB.lookUp(toc)
                for e in entries { print("entry \(e.id): confidence \(e.confidence), npar \(e.npar ?? 0), parity \(e.parityPath ?? "-"), syndrome \(e.syndrome?.prefix(24) ?? "-")…") }
                let stream = try DiscStream(toc: toc, sources: sources)
                guard let found = try CTDB.compare(stream, with: entries, preferring: nil) else { print("no match"); return 1 }
                print("offset \(found.offset), whole disc \(found.wholeDisc.map(String.init) ?? "no"), differing \(found.differing)")
                let started = Date()
                guard let ours = try CTDBRepair.syndromes(frameCount: toc.streamFrames, read: { try stream.frames($0.lowerBound + found.offset ..< $0.upperBound + found.offset) }) else { print("no syndromes"); return 1 }
                print("syndromes in \(String(format: "%.1f", Date().timeIntervalSince(started))) s; column 0: \(ours.values.prefix(8).map { String($0, radix: 16) })")
                for e in entries {
                    guard let b64 = e.syndrome, let data = Data(base64Encoded: b64), let npar = e.npar,
                          let theirs = CTDBRepair.syndromes(from: data, npar: min(npar, 16), columns: 1) else { continue }
                    print("entry \(e.id) column 0: \(theirs.values.prefix(8).map { String($0, radix: 16) }) — \(Array(ours.values.prefix(theirs.npar)) == theirs.values ? "AGREES" : "differs")")
                }
                // Damage a copy of track 5: a stretch of `rows` strides' worth and some loose
                // samples, then let the check put it right.
                for (label, rows) in [("small damage", 2.5), ("too much damage", 6.0)] {
                    let work = FileManager.default.temporaryDirectory.appendingPathComponent("try-ctdb-\(UUID().uuidString)")
                    try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
                    defer { try? FileManager.default.removeItem(at: work) }
                    let original = try CDAudioFile(sources[5]!)
                    let good = try original.frames(from: 0, count: original.frameCount)
                    var bad = good
                    let from = 100_000, count = Int(Double(CTDB.margin) * rows)
                    for f in from ..< from + count { bad[f] ^= 0x0003_0005 }
                    for f in [5, 400_000, original.frameCount - 9000] { bad[f] = 0 }
                    let damaged = work.appendingPathComponent("5 damaged.wav")
                    try CDAudioFile.writeWAV(bad, to: damaged)
                    var mixed = sources
                    mixed[5] = damaged
                    let tracks = mixed.keys.sorted().map { RippedDisc.Track(number: $0, source: mixed[$0]!) }
                    let t0 = Date()
                    let report = await CTDBCheck().check(RippedDisc(toc: toc, tracks: tracks, repairFolder: work))
                    print("\(label): \(report.note ?? "-") [\(String(format: "%.1f", Date().timeIntervalSince(t0))) s]")
                    for p in report.problems { print("  problem: \(p.message.prefix(60))…") }
                    if let url = report.repaired[5] {
                        let mended = try CDAudioFile(url)
                        let same = try mended.frames(from: 0, count: mended.frameCount) == good
                        print("  repaired track 5 is \(same ? "IDENTICAL to" : "DIFFERENT from") the good one")
                    }
                }
                return 0
            } catch {
                print("failed: \(error.localizedDescription)")
                return 1
            }
        }
    }
}
