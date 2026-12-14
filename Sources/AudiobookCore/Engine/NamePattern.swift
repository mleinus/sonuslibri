import Foundation

/// The names of a made book's folders and files, from a pattern of tags chosen in Settings
/// (#213), such as `<author>/[<series>/][Book <series#> - ]<title>`. Each tag becomes the
/// book's detail; a "/" starts a folder inside the one before; text in [ ] is left out when a
/// tag in it has nothing. Each folder or file name is made safe on its own, so a detail with a
/// "/" in it stays one name and no pattern can reach outside the chosen folder.
package enum NamePattern {
    /// Author/Series/Book N - Title, the layout audiobook libraries read series from; Author/Title
    /// for a book in no series.
    package static let standardFolders = "<author>/[<series>/][Book <series#> - ]<title>"
    /// What a person who switched series folders off had before there were patterns.
    package static let authorAndTitle = "<author>/<title>"
    /// "Title", or "Title, Part 2" for a book made into several files.
    package static let standardFile = "<title>[, Part <part>]"

    /// How a pattern is written, for the person writing one.
    package static let howTo = "A / starts a folder inside the one before; text in [ ] is left out when a tag in it is empty. Leave a field empty for the standard names."

    /// Where a book in a series made into two files would go: the folders (when books get
    /// folders of their own) and the first file's name.
    package static func example(folders: String?, files: String) -> String {
        var m = Metadata()
        m.author = "Jane Doe"; m.title = "The Story"; m.series = "Saga"; m.seriesPosition = "2"
        m.narratedBy = "Lasse Kuusela"; m.year = 2024; m.genre = "Fantasy"
        let path = (folders.map { Self.folders($0, for: m) } ?? "")
        let file = fileName(files, for: m, part: 1) + ".m4b"
        return path.isEmpty ? file : path + "/" + file
    }

    /// Every tag, with its name for a menu.
    package static let tags: [(tag: String, name: String)] = [
        ("<author>", "Author"), ("<title>", "Title"), ("<series>", "Series"), ("<series#>", "Number in Series"),
        ("<narrator>", "Narrator"), ("<year>", "Year"), ("<genre>", "Genre"), ("<part>", "Part Number"),
    ]

    /// What each tag stands for in a book. The author and title always have something, so every
    /// book gets names of its own; the number in a series is nothing without a series. `part` is
    /// the file's number when the book is made into more than one.
    package static func values(of m: Metadata, part: Int? = nil) -> [String: String] {
        func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let author = trimmed(m.author), title = trimmed(m.title), series = trimmed(m.series)
        return [
            "author": author.isEmpty ? Book.unknownAuthor : author,
            "title": title.isEmpty ? "Untitled" : title,
            "series": series,
            "series#": series.isEmpty ? "" : trimmed(m.seriesPosition),
            "narrator": trimmed(m.narratedBy),
            "year": m.year.map(String.init) ?? "",
            "genre": trimmed(m.genre),
            "part": part.map(String.init) ?? "",
        ]
    }

    /// The folders a book goes in, outermost first, joined with "/"; "" when the pattern names
    /// none (then the book goes straight in the chosen folder).
    package static func folders(_ pattern: String, for m: Metadata) -> String {
        names(pattern, values: values(of: m)).joined(separator: "/")
    }

    /// A file's name without its extension. A book made into several files whose pattern has no
    /// `<part>` gets ", Part N" after it, so its files keep their order and don't take each
    /// other's names.
    package static func fileName(_ pattern: String, for m: Metadata, part: Int?) -> String {
        let values = values(of: m, part: part)
        let filled = names(pattern, values: values).joined(separator: " ")
        let name = filled.isEmpty ? AudiobookFiles.safeFileName(values["title"] ?? "") : filled
        guard let part, !pattern.lowercased().contains("<part>") else { return name }
        return "\(name), Part \(part)"
    }

    /// The pattern filled in, one safe name per folder level; levels left empty are dropped.
    static func names(_ pattern: String, values: [String: String]) -> [String] {
        var levels: [String] = [], level = ""
        func add(_ pieces: [Piece]) {
            for piece in pieces {
                switch piece {
                case .text(let text): level += text
                case .tag(let tag): level += values[tag] ?? ""
                case .slash: levels.append(level); level = ""
                case .optional(let inside):
                    let tags = inside.compactMap { if case .tag(let tag) = $0 { return tag } else { return nil } }
                    if tags.allSatisfy({ !(values[$0] ?? "").isEmpty }) { add(inside) }
                }
            }
        }
        add((try? parse(pattern)) ?? [])
        levels.append(level)
        return levels.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.map(AudiobookFiles.safeFileName)
    }

    /// Why a pattern can't be used, in words for the person; nil when it can. A file name
    /// pattern can't make folders, and a folder pattern can't number the files.
    package static func problem(in pattern: String, forFiles: Bool) -> String? {
        let pieces: [Piece]
        do { pieces = try parse(pattern) } catch let problem as Problem { return problem.words } catch { return "\(error)" }
        func flat(_ pieces: [Piece]) -> [Piece] { pieces.flatMap { if case .optional(let inside) = $0 { return inside } else { return [$0] } } }
        let all = flat(pieces)
        if forFiles, all.contains(where: { if case .slash = $0 { return true } else { return false } }) {
            return "A file name can't have a / in it; the folders are set in Folders."
        }
        if !forFiles, all.contains(where: { if case .tag("part") = $0 { return true } else { return false } }) {
            return "<part> numbers a book's files; it goes in File Names."
        }
        return nil
    }

    // MARK: Reading a pattern

    private indirect enum Piece {
        case text(String), tag(String), slash, optional([Piece])
    }

    private struct Problem: Error { var words: String }

    private static func parse(_ pattern: String) throws -> [Piece] {
        let known = Set(tags.map { String($0.tag.dropFirst().dropLast()) })
        var top: [Piece] = [], inside: [Piece]?
        var text = ""
        func put(_ piece: Piece) {
            if inside != nil { inside!.append(piece) } else { top.append(piece) }
        }
        func endText() { if !text.isEmpty { put(.text(text)); text = "" } }
        var rest = Substring(pattern)
        while let character = rest.first {
            rest = rest.dropFirst()
            switch character {
            case "<":
                guard let end = rest.firstIndex(of: ">") else { throw Problem(words: "A < has no > after it.") }
                let tag = rest[..<end].lowercased()
                guard known.contains(tag) else {
                    throw Problem(words: "<\(rest[..<end])> isn't a tag. The tags are \(tags.map(\.tag).joined(separator: ", ")).")
                }
                endText()
                put(.tag(tag))
                rest = rest[rest.index(after: end)...]
            case ">": throw Problem(words: "A > has no < before it.")
            case "/": endText(); put(.slash)
            case "[":
                guard inside == nil else { throw Problem(words: "A [ ] can't be inside another.") }
                endText()
                inside = []
            case "]":
                guard inside != nil else { throw Problem(words: "A ] has no [ before it.") }
                endText()
                top.append(.optional(inside ?? []))
                inside = nil
            default: text.append(character)
            }
        }
        guard inside == nil else { throw Problem(words: "A [ has no ] after it.") }
        endText()
        return top
    }
}
