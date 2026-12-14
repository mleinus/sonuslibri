import Foundation
import AudiobookCore
import PlatformMac

/// `--try-create <output folder> [--parts N] [--style files|chapters|equal|perchapter] [--level] <audio files…>`:
/// creates a book from files with the same planning, part writer and file naming the window
/// uses (no cover or chapter pictures), printing each part. Without `--parts` the book's length chooses how many,
/// as in the window. Used to check audiobooks made from real files.
enum TryCreate {
    static func run(_ args: [String]) -> Int32 {
        guard let i = args.firstIndex(of: "--try-create"), i + 1 < args.count else { return 2 }
        var rest = Array(args[(i + 1)...])
        let out = URL(fileURLWithPath: rest.removeFirst())
        var options = AudiobookOptions()
        if let p = rest.firstIndex(of: "--parts"), p + 1 < rest.count, let count = Int(rest[p + 1]), count > 0 {
            options.partCount = count
            rest.removeSubrange(p...(p + 1))
        }
        if let s = rest.firstIndex(of: "--style"), s + 1 < rest.count {
            options.partStyle = ["files": .betweenFiles, "chapters": .betweenChapters, "equal": .equalLength,
                                 "perchapter": .perChapter][rest[s + 1]] ?? .betweenFiles
            rest.removeSubrange(s...(s + 1))
        }
        // `--one-part`: everything in one file, past the part-length cap, to check how long a
        // single M4B can be.
        let onePart = rest.contains("--one-part")
        rest.removeAll { $0 == "--one-part" }
        // `--level`: levels the volume (#11): each file is measured first, and each part
        // measured again once written, to show where it ended up.
        options.levelVolume = rest.contains("--level")
        rest.removeAll { $0 == "--level" }
        let urls = AudioProbe.expand(rest.map { URL(fileURLWithPath: $0) })
        return waitForWork {
            do {
                try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
                var chapters: [Chapter] = []
                for url in urls {
                    let p = try await AudioProbe.probe(url)
                    var added = await AudioProbe.libraryChapters(of: url, probed: p, stored: url, storedName: url.path,
                                                                 originalPath: nil, rules: AppSettings.shared.addingRules)
                    if options.levelVolume == true {
                        let started = Date()
                        let l = try await LoudnessMeasure.loudness(of: url, sampleRate: p.sampleRate, channels: p.channels, cancel: nil)
                        for c in added.indices { for f in added[c].files.indices { added[c].files[f].loudness = l } }
                        print(String(format: "loudness %@: %.1f LUFS, peak %.1f dB, gain %+.1f dB (measured in %.1f s)", url.lastPathComponent,
                                     l.lufs, l.peak, l.levellingGain, Date().timeIntervalSince(started)))
                    }
                    chapters += added
                    print("file \(url.lastPathComponent): \(added.first?.files.first?.formatSummary ?? ""), \(Format.clock(p.duration))")
                }
                var meta = Metadata()
                meta.title = "Try Create"
                let book = Book(metadata: meta, chapters: chapters, audiobookOptions: options)
                let audio = options.audio.resolved(for: chapters.flatMap(\.files))
                let passthrough = book.joinsUnchanged
                let plans = onePart ? PartPlanner.whole(chapters: chapters) : book.plannedParts
                print("\(plans.count) part(s), \(passthrough ? "pass through" : audio.numbersSummary)")
                let settings = AppSettings.shared
                for plan in plans {
                    let name = AudiobookFiles.partName(plan: plan, count: plans.count, book: book, style: options.partStyle,
                                                       names: settings.perChapterPartNames)
                    let writer = AudiobookCreator.partWriter(plan, name: name, of: plans.count, book: book, imported: out,
                                                             coverJPEG: nil, chapterImages: [:], passthrough: passthrough,
                                                             authorSlot: settings.authorSlot, narratorSlot: settings.narratorSlot)
                    let started = Date()
                    let dest = try await AudiobookCreator.write(writer, name: name, format: options.format, into: out)
                    let written = try await AudioProbe.probe(dest)
                    if options.levelVolume == true {
                        let l = try await LoudnessMeasure.loudness(of: dest, sampleRate: written.sampleRate, channels: written.channels, cancel: nil)
                        print(String(format: "part %d loudness: %.1f LUFS, peak %.1f dB", plan.index + 1, l.lufs, l.peak))
                    }
                    let length = written.duration, marks = written.chapters
                    let size = (try? FileManager.default.attributesOfItem(atPath: dest.path)[.size] as? Int) ?? 0
                    print("part \(plan.index + 1) \"\(dest.lastPathComponent)\": planned \(Format.clock(plan.duration)), written \(Format.clock(length)) in \(Int(Date().timeIntervalSince(started))) s, "
                          + "\(size / 1_000_000) MB, \(marks.count) chapters, last \"\(marks.last?.title ?? "-")\" at \(Format.clock(marks.last?.start ?? 0))")
                }
            } catch {
                print("FAILED: \(error.localizedDescription) [\(error)]")
                return 1
            }
            return 0
        }
    }
}
