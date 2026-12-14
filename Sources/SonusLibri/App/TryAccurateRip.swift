import Foundation
import AudiobookCore
import CDPlugins
import MacPlugins

/// `--try-accuraterip [--tracks 1,2,3 | --all] [--careful] [--from-volume]`: reads tracks of the disc in the drive (with
/// the macOS reader, or the careful one), then checks them with AccurateRip and prints what it
/// found, the drive's offset as AccurateRip lists it and as worked out from the disc. Checks the
/// AccurateRip plugin and the readers on a real disc without importing anything.
enum TryAccurateRip {
    static func run(_ args: [String]) -> Int32 {
        let reader: any DiscReader = args.contains("--careful")
            ? Plugins.registry.plugins((any DiscReader).self).first { $0.id == "careful-disc-reader" } ?? MacDiscReader()
            : MacDiscReader()
        guard let cd = reader.audioDiscs().first, let toc = reader.tableOfContents(of: cd) else {
            print("No audio CD with a readable table of contents in the drive.")
            return 1
        }
        let wanted = args.firstIndex(of: "--tracks").flatMap { i in i + 1 < args.count ? args[i + 1] : nil }
            .map { $0.split(separator: ",").compactMap { Int($0) } } ?? [1, 2, 3]
        let drive = reader.driveName(of: cd)
        print("\(cd.name): \(toc.trackCount) tracks, drive \(drive ?? "unknown"), reader \(reader.name)")
        print("AccurateRip: \(AccurateRip.url(toc)?.absoluteString ?? "-")")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("try-accuraterip-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        return waitForWork {
            var tracks: [RippedDisc.Track] = []
            // `--from-volume`: the track files macOS shows, as they are, without reading them again.
            if args.contains("--from-volume") {
                tracks = cd.tracks.filter { args.contains("--all") || wanted.contains($0.number) }
                    .map { RippedDisc.Track(number: $0.number, source: $0.url) }
            }
            for number in wanted where !args.contains("--from-volume") {
                guard let track = cd.tracks.first(where: { $0.number == number }) else { continue }
                let started = Date()
                do {
                    let source = try await reader.readTrack(track, of: cd, into: folder, cancel: nil) { _ in }
                    tracks.append(RippedDisc.Track(number: number, source: source))
                    print("read track \(number) in \(Int(Date().timeIntervalSince(started))) s")
                } catch {
                    print("track \(number): \(error.localizedDescription)")
                }
            }
            let disc = RippedDisc(toc: toc, drive: drive, tracks: tracks)
            if let drive { print("listed offset: \(await AccurateRipCheck.listedOffset(of: drive).map(String.init) ?? "not listed")") }
            if let entries = try? await AccurateRip.lookUp(toc),
               let stream = try? DiscStream(toc: toc, sources: Dictionary(tracks.map { ($0.number, $0.source) }, uniquingKeysWith: { a, _ in a })) {
                print("entries: \(entries.count); offset worked out from the disc: \(AccurateRipCheck.detectOffset(stream, entries).map(String.init) ?? "none")")
            }
            for checker in Plugins.registry.enabled((any RipChecker).self) {
                let report = await checker.check(disc)
                print("\(checker.name): \(report.note ?? "-")")
                for p in report.problems { print("  \(p.message)") }
            }
            return 0
        }
    }
}
