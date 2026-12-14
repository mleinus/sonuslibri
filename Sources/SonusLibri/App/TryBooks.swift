import Foundation
import AudiobookCore
import PlatformMac

/// `--try-books <folders or files…>`: reads what adding them would read (tags and lengths; nothing
/// is copied) and prints the books Add Files would make of them, with each book's folders.
enum TryBooks {
    static func run(_ args: [String]) -> Int32 {
        guard let i = args.firstIndex(of: "--try-books"), i + 1 < args.count else { print("Give folders or audio files."); return 2 }
        let urls = args[(i + 1)...].map { URL(fileURLWithPath: $0) }
        return waitForWork {
            let found = LibraryDocument.audioFiles(in: urls)
            var added: [AddedFile] = []
            var folders: [UUID: String] = [:]
            for item in found.files {
                guard let probe = try? await AudioProbe.probe(item.url) else { print("can't read \(item.url.path)"); continue }
                let chapters = await AudioProbe.libraryChapters(of: item.url, probed: probe, stored: item.url, storedName: item.url.path,
                                                                originalPath: item.url.path, rules: AppSettings.shared.addingRules)
                for file in chapters.flatMap(\.files) { folders[file.id] = item.url.deletingLastPathComponent().lastPathComponent }
                added.append(AddedFile(source: item.source, chapters: chapters, tags: probe.tags))
            }
            let books = BookGrouping.group(added)
            print("\(found.files.count) audio file(s)\(found.copies > 0 ? ", \(found.copies) identical copies left out" : ""): \(books.count) book(s)")
            for book in books {
                let files = book.chapters.flatMap(\.files)
                var seen: [String] = []
                for file in files { if let folder = folders[file.id], !seen.contains(folder) { seen.append(folder) } }
                let hours = files.reduce(0) { $0 + $1.duration } / 3600
                print("• \(book.name ?? "(no folder)") — \(files.count) files, \(String(format: "%.1f", hours)) h"
                      + (book.tags.album.map { ", album “\($0)”" } ?? "") + (book.tags.artist.map { ", by \($0)" } ?? ""))
                print("    " + seen.joined(separator: " · "))
            }
            return 0
        }
    }
}
