import Foundation
import AudiobookCore
import PlatformMac

/// `--try-pauses <file> [--pause 2.0] [--chapter 5]`: measures a file's pauses (#9) and prints
/// the chapter starts Find Chapters from Pauses would suggest. When the file has chapter marks
/// of its own, says how many of them a suggested start falls within 3 seconds of, to tune the
/// defaults on real books. Reads the file only.
enum TryPauses {
    static func run(_ args: [String]) -> Int32 {
        guard let i = args.firstIndex(of: "--try-pauses"), i + 1 < args.count else {
            print("Usage: --try-pauses <file> [--pause seconds] [--chapter minutes]")
            return 1
        }
        let url = URL(fileURLWithPath: args[i + 1])
        func value(_ flag: String, _ fallback: Double) -> Double {
            args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? Double(args[$0 + 1]) : nil } ?? fallback
        }
        let shortestChapter = value("--chapter", 5) * 60
        return waitForWork {
            do {
                let probed = try await AudioProbe.probe(url)
                let started = Date()
                let levels = try await AudioLevels.levels(of: url, cancel: nil)
                let pauses = PauseFinder.joined(PauseFinder.pauses(levels: levels, offset: 0))
                let shortestPause = args.contains("--pause") ? value("--pause", 2) : PauseFinder.suggestedShortestPause(pauses, bookLength: probed.duration)
                print("Shortest pause: \(shortestPause) s")
                let starts = PauseFinder.chapterStarts(pauses, bookLength: probed.duration, shortestPause: shortestPause, shortestChapter: shortestChapter)
                print("\(url.lastPathComponent): \(Format.clock(probed.duration)), measured in \(Int(Date().timeIntervalSince(started))) s; "
                      + "voice at \(Int(PauseFinder.voiceLevel(levels) ?? 0)) dBFS, \(pauses.count) pauses over \(PauseFinder.shortestKept) s")
                if args.contains("--list") {
                    print("Longest pauses: " + pauses.map(\.duration).sorted(by: >).prefix(90).map { String(format: "%.1f", $0) }.joined(separator: " "))
                }
                let own = probed.chapters.map(\.start).filter { $0 > 1 }
                for p in starts {
                    let hit = own.contains { abs($0 - p.chapterStart) <= 3 }
                    print("  \(Format.clock(p.chapterStart))  \(String(format: "%.1f", p.duration)) s pause" + (own.isEmpty ? "" : hit ? "  = a chapter mark" : ""))
                }
                if !own.isEmpty {
                    let found = own.filter { mark in starts.contains { abs(mark - $0.chapterStart) <= 3 } }.count
                    print("\(starts.count + 1) chapters suggested; the file has \(own.count + 1). \(found) of its \(own.count) chapter starts found.")
                    let lengths = own.compactMap { mark in pauses.first { abs($0.chapterStart - mark) <= 3 }?.duration }
                    print("Pauses at its chapter starts: " + lengths.map { String(format: "%.1f", $0) }.joined(separator: " "))
                }
                return 0
            } catch {
                print("Couldn't measure: \(error.localizedDescription)")
                return 1
            }
        }
    }
}
