import Foundation
import AudiobookCore

// Example plugins, one per page of docs/plugins/: each is small, uses only AudiobookCore and
// Foundation (so it builds wherever Core does), and is off until switched on in
// Settings → General → Plugins. Copy one to start a plugin of your own.

/// The example plugins, for the app's plugin list.
package enum ExamplePlugins {
    package static let all: [any AudiobookPlugin] = [NumberChaptersTool(), ChapterListFile(), JSONFileCatalogue()]
}

// MARK: Book tool

/// Names a book's chapters "Chapter 1", "Chapter 2", … (or with another word, from another
/// number, padded or not). Audiobook ▸ Book Tools ▸ Number Chapters.
package struct NumberChaptersTool: BookTool {
    package init() {}
    package let id = "example.number-chapters"
    package let name = "Number Chapters (Example)"
    package let summary = "Names the open book's chapters Chapter 1, Chapter 2 and so on."
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let about = """
        An example book tool (docs/plugins/tools.md): Audiobook ▸ Book Tools ▸ Number Chapters names \
        the open book's chapters with a word and a number. The word, the first number and zero padding \
        are its settings, under General. Undo brings the old names back.
        """
    package let section = SettingsSection.general
    package let onByDefault = false
    package let menuTitle = "Number Chapters"

    package var settings: [PluginSetting] {
        [PluginSetting(key: "word", title: "Chapter word:", kind: .text(default: "Chapter", prompt: "Chapter")),
         PluginSetting(key: "start", title: "First number:", kind: .number(range: 0...999, step: 1, default: 1, unit: "")),
         PluginSetting(key: "pad", title: "Pad numbers with zeros (Chapter 01)", kind: .toggle(default: false))]
    }

    package func apply(to book: Book) async throws -> Book {
        let word = stored.string("word").trimmingCharacters(in: .whitespaces)
        let start = Int(stored.number("start"))
        let digits = stored.bool("pad") ? String(start + book.chapters.count - 1).count : 1
        var numbered = book
        for i in numbered.chapters.indices {
            let number = String(start + i)
            let padded = String(repeating: "0", count: max(0, digits - number.count)) + number
            numbered.chapters[i].name = word.isEmpty ? padded : "\(word) \(padded)"
        }
        return numbered
    }
}

// MARK: Output target

/// Writes the chapters of each finished file into a text file beside it ("Book.chapters.txt"),
/// in the format mp4chaps and many players read, or as OGM chapter lines.
package struct ChapterListFile: OutputTarget {
    package init() {}
    package let id = "example.chapter-list-file"
    package let name = "Chapter List File (Example)"
    package let summary = "Writes each finished file's chapters into a .chapters.txt beside it."
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let about = """
        An example output target (docs/plugins/audio.md): after an audiobook is created, it writes \
        the chapters of each file into a text file beside it, as "00:00:00.000 Title" lines (the \
        mp4chaps format) or as OGM chapter lines, chosen under Output.
        """
    package let section = SettingsSection.output
    package let onByDefault = false
    package let formats: Set<OutputFormat> = [.m4b, .m4a]

    package var settings: [PluginSetting] {
        [PluginSetting(key: "style", title: "Chapter list style:",
                       kind: .choice(options: [("simple", "00:00:00.000 Title (mp4chaps)"), ("ogm", "CHAPTER01= … (OGM)")],
                                     default: "simple"))]
    }

    package func deliver(_ files: [URL], format: OutputFormat, book: Metadata) async throws {
        let ogm = stored.string("style") == "ogm"
        for (i, file) in files.enumerated() {
            showStatus("Listing file \(i + 1) of \(files.count)", fraction: Double(i) / Double(files.count))
            let chapters = try await AudioProbe.probe(file).chapters
            let lines = chapters.enumerated().flatMap { i, chapter -> [String] in
                let time = Self.time(chapter.start)
                guard ogm else { return ["\(time) \(chapter.title)"] }
                let n = String(format: "%02d", i + 1)
                return ["CHAPTER\(n)=\(time)", "CHAPTER\(n)NAME=\(chapter.title)"]
            }
            let list = file.deletingPathExtension().appendingPathExtension("chapters.txt")
            try (lines.joined(separator: "\n") + "\n").write(to: list, atomically: true, encoding: .utf8)
        }
    }

    /// "01:02:03.450".
    package static func time(_ seconds: Double) -> String {
        let ms = Int((seconds * 1000).rounded())
        return String(format: "%02d:%02d:%02d.%03d", ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, ms % 1000)
    }
}

// MARK: Book information provider

/// A catalogue of your own: a JSON file listing books, searched by Find Book Info like the
/// online catalogues. The file is an array of objects with "title" and "author", and
/// optionally "narrator", "year", "description", "genres" (an array) and "cover" (a web
/// address or a file path).
package struct JSONFileCatalogue: BookInfoProvider {
    package init() {}
    package let id = "example.json-catalogue"
    package let name = "My Book List (Example)"
    package let summary = "Fetch Metadata also searches a JSON file of books you keep yourself."
    package let version = "1.0.0"
    package let author = PluginAuthor.app
    package let about = """
        An example catalogue (docs/plugins/books.md): Fetch Metadata searches a JSON file you keep, \
        an array of books with "title" and "author" and optionally "narrator", "year", \
        "description", "genres" and "cover". Choose the file under Metadata.
        """
    package let section = SettingsSection.bookInfo
    package let onByDefault = false
    package let offers: Set<BookField> = [.title, .author, .narrator, .year, .description, .genres, .cover]

    package var settings: [PluginSetting] {
        [PluginSetting(key: "file", title: "Book list file:", help: "The path of a JSON file: an array of books with title and author.",
                       kind: .text(default: "", prompt: "/Users/you/Documents/books.json"))]
    }

    struct Entry: Decodable {
        var title: String
        var author: String
        var narrator: String?
        var year: Int?
        var description: String?
        var genres: [String]?
        var cover: String?
    }

    package func search(_ query: String) async throws -> [BookResult] {
        let path = (stored.string("file") as NSString).expandingTildeInPath
        guard !path.isEmpty else { throw MessageError(message: "Choose the book list file in Settings → Metadata.") }
        let entries = try JSONDecoder().decode([Entry].self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        let words = query.lowercased().split(separator: " ").map(String.init)
        return entries.enumerated().compactMap { i, e in
            let text = "\(e.title) \(e.author) \(e.narrator ?? "")".lowercased()
            guard words.allSatisfy(text.contains) else { return nil }
            let cover = e.cover.flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0) : URL(string: $0) }
            return BookResult(id: "\(id)/\(i)", source: catalogue.rawValue, title: e.title, author: e.author,
                              narrator: e.narrator, year: e.year, genres: e.genres ?? [], description: e.description ?? "",
                              copyright: "", coverURL: cover, thumbnailURL: cover)
        }
    }
}
