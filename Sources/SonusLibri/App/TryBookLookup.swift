import Foundation
import AudiobookCore
import PlatformMac

/// `--try-book-lookup <search words>`: searches every Find Book Info catalogue on its own and
/// prints what each answered, with the details the first result gets when it is picked.
/// Checks the catalogues without opening a window.
@MainActor
enum TryBookLookup {
    static func run(_ args: [String]) -> Int32 {
        guard let i = args.firstIndex(of: "--try-book-lookup") else { return 2 }
        let query = args[(i + 1)...].filter { !$0.hasPrefix("--") }.joined(separator: " ")
        guard !query.isEmpty else { print("Give some search words."); return 2 }
        return waitForWork(timeout: 120, onTimeout: 3) {
            var found = false
            for provider in Plugins.registry.plugins((any BookInfoProvider).self) {
                let catalogue = provider.catalogue
                let (results, problems) = await BookLookup.search(query, in: [provider])
                for p in problems { print(p) }
                print("\(catalogue.rawValue): \(Format.counted(results.count, "result"))")
                for r in results.prefix(provider is any EditionFinder ? 10 : 3) {
                    print("  \(r.title) — \(r.author)\(r.year.map { " (\($0))" } ?? "")\(r.narrator.map { ", read by \($0)" } ?? "")"
                          + "\(r.edition.map { " [\($0)]" } ?? "")\(r.copyright.isEmpty ? "" : " \(r.copyright)")")
                }
                guard let first = results.first else { continue }
                found = true
                if let finder = provider as? any EditionFinder {
                    // The CD sets the CD import would offer for this book.
                    let sets = (try? await finder.findEditions(title: first.title, author: first.author)) ?? []
                    print("  CD sets of \(first.title): \(sets.count)")
                    for s in sets {
                        print("    \(s.edition ?? "?") · read by \(s.narrator ?? "?") · \(s.copyright) · ISBN \(s.isbn ?? "-")"
                              + " · cover \(s.coverURL?.absoluteString ?? "none") · genres \(s.genres)")
                    }
                }
                do {
                    let details = try await provider.details(for: first)
                    print("  details: \(details.description.count) characters of description, genres \(details.genres), "
                          + "series \(details.seriesLine.isEmpty ? "-" : details.seriesLine), language \(details.language ?? "-"), "
                          + "\(details.recordings.count) recordings, cover \(details.coverURL == nil ? "no" : "yes")")
                    if let rec = BookLookup.bestRecording(details.recordings, bookSeconds: 0), rec.chapterCount > 0 {
                        let chapters = try await provider.chapters(for: details, recording: rec.id)
                        print("  chapters of \(rec.label): \(chapters.count), first \"\(chapters.first?.title ?? "")\"")
                    }
                    if let url = details.coverURL {
                        let image = try await Web.data(from: url)
                        print("  cover: \(image.count / 1024) KB")
                    }
                } catch {
                    print("  details failed: \(error.localizedDescription)")
                }
            }
            return found ? 0 : 1
        }
    }
}
