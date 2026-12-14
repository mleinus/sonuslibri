import Foundation
import AudiobookCore
import CDPlugins

/// `--try-earlier-rip <folder>`: finds the earlier CD rips in a folder (#18) by their cue
/// sheets and logs, and for each prints its disc number, table of contents and IDs, the log's
/// verdict and, for a lossless rip, what the rip checks (AccurateRip, the CUETools database)
/// find in its files. Checks a real rip without adding anything to a library.
enum TryEarlierRip {
    static func run(_ args: [String]) -> Int32 {
        guard let i = args.firstIndex(of: "--try-earlier-rip"), i + 1 < args.count else {
            print("Usage: --try-earlier-rip <folder>")
            return 1
        }
        let folder = URL(fileURLWithPath: args[i + 1])
        return waitForWork {
            let rips = EarlierRip.find(among: AudioProbe.expand([folder]))
            guard !rips.isEmpty else {
                print("No cue sheets or rip logs beside audio files in \(folder.path).")
                return 1
            }
            for rip in rips {
                var seconds: [Double] = []
                var files: [AudioFile] = []
                for url in rip.files {
                    guard let probed = try? await AudioProbe.probe(url) else { continue }
                    seconds.append(probed.duration)
                    files.append(AudioFile(probed: probed, name: url.lastPathComponent, storedName: url.path))
                }
                print("\(rip.files[0].deletingLastPathComponent().lastPathComponent): \(rip.files.count) file(s), disc \(rip.discNumber.map(String.init) ?? "not numbered")"
                      + (rip.isOneFile ? ", one file for the disc" : ""))
                guard seconds.count == rip.files.count, let toc = rip.toc(fileSeconds: seconds) else {
                    print("  no table of contents")
                    continue
                }
                print("  table from the \(rip.log?.toc != nil ? "log" : "cue sheet"): \(toc.trackCount) tracks, MusicBrainz \(toc.musicBrainzID), CDDB \(toc.cddbID)"
                      + (rip.cue?.discID.map { " (the cue sheet says \($0.lowercased()))" } ?? ""))
                if let log = rip.log { print("  " + log.summary) }
                guard EarlierRipAudio.checkable(files) else {
                    print("  not lossless CD audio: the rip checks can't read it")
                    continue
                }
                let cut = FileManager.default.temporaryDirectory.appendingPathComponent("try-earlier-\(UUID().uuidString)", isDirectory: true)
                defer { try? FileManager.default.removeItem(at: cut) }
                do {
                    let tracks = try await EarlierRipAudio.tracks(of: rip.files, toc: toc, skip: rip.leadingFrames, into: cut, cancel: CancelFlag())
                    let disc = RippedDisc(toc: toc, tracks: tracks, corrected: true)
                    for checker in Plugins.registry.enabled((any RipChecker).self) {
                        let report = await checker.check(disc)
                        if let note = report.note { print("  " + note) }
                        for problem in report.problems { print("    \(problem.message)") }
                    }
                } catch {
                    print("  couldn't be checked: \(error.localizedDescription)")
                }
            }
            return 0
        }
    }
}
