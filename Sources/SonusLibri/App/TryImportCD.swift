import Foundation
import AudiobookCore
import CDPlugins

/// `--try-import-cd <library folder> [--tracks 2,3 | all] [--pause-after <seconds>] [--damage <track>]`: imports tracks of the disc in the drive into
/// the given (throwaway) library the way ⏺ Import does: read, encode, check, tidy up. Prints the
/// book's files, the status line and any alert. Checks the whole import path on a real disc
/// without the window. The careful reader for one run:
/// `-plugins.on '("careful-disc-reader")' -discReader careful-disc-reader`. `--damage` spoils
/// two strides of that track after it is read, as a scratch would, to see CTDB repair it.
enum TryImportCD {
    /// The chosen reader, with one track spoiled after reading.
    struct DamagingReader: DiscReader {
        let inner: any DiscReader
        let track: Int
        var id: String { inner.id }
        var name: String { inner.name + " (spoiling track \(track))" }
        var summary: String { inner.summary }
        var version: String { inner.version }
        var author: String { inner.author }
        var section: SettingsSection { inner.section }
        func audioDiscs() -> [AudioCD] { inner.audioDiscs() }
        func tableOfContents(of disc: AudioCD) -> DiscTOC? { inner.tableOfContents(of: disc) }
        func driveName(of disc: AudioCD) -> String? { inner.driveName(of: disc) }
        func eject(_ disc: AudioCD) throws { try inner.eject(disc) }
        func readTrack(_ t: CDTrack, of disc: AudioCD, into folder: URL, cancel: CancelFlag?,
                       progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
            let url = try await inner.readTrack(t, of: disc, into: folder, cancel: cancel, progress: progress)
            guard t.number == track else { return url }
            let file = try CDAudioFile(url)
            var frames = try file.frames(from: 0, count: file.frameCount)
            for f in 50_000 ..< min(frames.count, 50_000 + 2 * CTDB.margin) { frames[f] ^= 0x0101_0101 }
            let spoiled = folder.appendingPathComponent("spoiled \(t.number).wav")
            try CDAudioFile.writeWAV(frames, to: spoiled)
            print("spoiled track \(t.number): \(2 * CTDB.margin) frames")
            return spoiled
        }
    }

    static func run(_ args: [String]) -> Int32 {
        guard let i = args.firstIndex(of: "--try-import-cd"), i + 1 < args.count else { return 2 }
        let library = Library(root: URL(fileURLWithPath: args[i + 1], isDirectory: true))
        let doc = LibraryDocument(library: library)
        let damage = args.firstIndex(of: "--damage").flatMap { j in j + 1 < args.count ? Int(args[j + 1]) : nil }
        let reader: any DiscReader = damage.map { DamagingReader(inner: Plugins.discReader, track: $0) } ?? Plugins.discReader
        guard let cd = reader.audioDiscs().first else { print("No audio CD in the drive."); return 1 }
        let given = args.firstIndex(of: "--tracks").flatMap { j in j + 1 < args.count ? args[j + 1] : nil }
        let wanted = given == "all" ? Set(cd.tracks.map(\.number))
            : given.map { Set($0.split(separator: ",").compactMap { Int($0) }) } ?? [2]
        var settings = AudioSettings()
        settings.applyPreset(.mono)
        let plan = CDImport(tracks: cd.tracks.filter { wanted.contains($0.number) }, settings: settings,
                            title: "Try Import", author: "Test", disc: 1, discCount: 1, toc: reader.tableOfContents(of: cd))
        print("reading with \(reader.name), tracks \(wanted.sorted())")
        let started = Date()
        return waitForWork {
            var outcome: CDImportOutcome?
            doc.importCD(cd, plan, reader: reader) { outcome = $0 }
            // As quitting does: the rip stops where it is, to continue next time.
            if let i = args.firstIndex(of: "--pause-after"), i + 1 < args.count, let seconds = Double(args[i + 1]) {
                try? await Task.sleep(for: .seconds(seconds))
                doc.quitting = true
                for running in doc.running { running.canceled = true }
            }
            while outcome == nil { try? await Task.sleep(for: .milliseconds(200)) }
            print("done in \(Int(Date().timeIntervalSince(started))) s: \(outcome.map { "\($0)" } ?? "")")
            print("status: \(doc.status?.text ?? "-")")
            for book in doc.data.books { for (disc, check) in book.discChecks ?? [:] { print("disc \(disc) check: \(check)") } }
            if let alert = doc.alert { print("alert: \(alert.title): \(alert.message)") }
            for book in doc.data.books where !book.chapters.isEmpty {
                for file in book.chapters.flatMap(\.files) { print("file: \(file.storedName) \(Format.clock(file.duration)) \(file.formatSummary)") }
            }
            for paused in doc.pausedRips { print("paused: \(paused.label): \(paused.progress)") }
            let ripping = doc.ripsFolder
            print("ripping folder: \((try? FileManager.default.subpathsOfDirectory(atPath: ripping.path)) ?? [])")
            doc.closeLibrary()
            return 0
        }
    }
}
