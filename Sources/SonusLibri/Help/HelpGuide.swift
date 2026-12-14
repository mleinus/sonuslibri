import Foundation

/// The user guide (docs/guide), read for help inside the app: each page cut into its `##`
/// sections, with only the Mac's parts. The guide marks the other system's parts itself: a
/// heading ending "(web page)", a paragraph or list item starting "On the web page", a table
/// row whose first cell says "(web page)", and a "Web page" column. Pictures are left out; the
/// panel is too narrow for them. The web page reads the same files the same way
/// (web/src/lib/guide.ts).
struct HelpGuide {
    struct Section: Identifiable, Hashable {
        /// "library.md#cards-and-the-list", as the guide's own links name it.
        let id: String
        let page: String
        let title: String
        let blocks: [Block]
        /// Every heading's anchor in the section, to find the section a link points into.
        let anchors: [String]
        /// The words, without markup, for search.
        let text: String
    }

    enum Block: Hashable {
        case heading(String, anchor: String)
        case paragraph(String)
        case list([String], numbered: Bool)
        /// A table's rows as a name and what is said about it; with more than two columns the
        /// other columns are said with their headers.
        case options([Option])
        case code(String)

        func mapText(_ change: (String) -> String) -> Block {
            switch self {
            case .heading: self
            case .paragraph(let text): .paragraph(change(text))
            case .list(let items, let numbered): .list(items.map(change), numbered: numbered)
            case .options(let rows): .options(rows.map { Option(name: change($0.name), about: $0.about.map(change)) })
            case .code: self
            }
        }
    }

    struct Option: Hashable {
        let name: String
        let about: [String]
    }

    struct Page: Identifiable, Hashable {
        let id: String
        let title: String
        let sections: [Section]
    }

    struct Hit: Identifiable, Hashable {
        var id: String { section.id }
        let section: Section
        let snippet: String
    }

    /// The pages in the guide's own order. software.md (what SonusLibri is built with) is not
    /// about using it.
    static let pageFiles = ["README.md", "library.md", "adding-and-reviewing.md", "cds.md", "chapters.md", "metadata.md",
                            "making-audiobooks.md", "settings.md", "shortcuts.md", "addons.md", "troubleshooting.md"]
    /// Sections that are not for this program's users: the guide's table of contents, writing
    /// plugins, and running the web page's server.
    static let leftOut: Set<String> = ["README.md#mac-app-or-linux", "README.md#pages", "addons.md#writing-your-own", "troubleshooting.md#the-web-page-and-docker"]

    let pages: [Page]

    var sections: [Section] { pages.flatMap(\.sections) }

    func section(_ id: String) -> Section? {
        let (file, anchor) = Self.split(id)
        guard let page = pages.first(where: { $0.id == file }) else { return nil }
        guard let anchor else { return page.sections.first }
        return page.sections.first { $0.anchors.contains(anchor) }
    }

    /// The section of a page with this title, the way Settings names its tabs.
    func section(page file: String, titled title: String) -> Section? {
        pages.first { $0.id == file }?.sections.first { $0.title.caseInsensitiveCompare(title) == .orderedSame }
    }

    func page(of section: Section) -> Page? { pages.first { $0.id == section.page } }

    /// Sections with every word of the query, those with it in their title first.
    func search(_ query: String) -> [Hit] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        let found = sections.filter { section in
            let text = (section.title + " " + section.text).lowercased()
            return words.allSatisfy { text.contains($0) }
        }
        let titled = { (s: Section) in words.allSatisfy { s.title.lowercased().contains($0) } }
        let inTitle = found.filter(titled)
        let rest = found.filter { !titled($0) }
        return (inTitle + rest).map { Hit(section: $0, snippet: Self.snippet(of: $0.text, around: words[0])) }
    }

    static func snippet(of text: String, around word: String) -> String {
        guard let range = text.range(of: word, options: .caseInsensitive) else { return String(text.prefix(110)) }
        // From the first whole word before it, up to the last whole word after it.
        var start = text.index(range.lowerBound, offsetBy: -45, limitedBy: text.startIndex) ?? text.startIndex
        if start > text.startIndex, let space = text[start...].firstIndex(of: " "), space < range.lowerBound { start = text.index(after: space) }
        var end = text.index(range.upperBound, offsetBy: 75, limitedBy: text.endIndex) ?? text.endIndex
        if end < text.endIndex, let space = text[range.upperBound..<end].lastIndex(of: " ") { end = space }
        let words = text[start..<end].trimmingCharacters(in: .whitespaces)
        return (start > text.startIndex ? "…" : "") + words + (end < text.endIndex ? "…" : "")
    }

    // MARK: Reading

    /// The guide in the app's Resources/Guide folder (`make app` puts it there).
    static let bundled: HelpGuide? = {
        guard let folder = Bundle.main.resourceURL?.appendingPathComponent("Guide", isDirectory: true) else { return nil }
        let texts = pageFiles.compactMap { file in
            (try? String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8)).map { (file, $0) }
        }
        return texts.isEmpty ? nil : HelpGuide(texts)
    }()

    init(_ texts: [(file: String, text: String)]) {
        let files = Set(texts.map(\.file))
        let read = HelpGuide(pages: texts.map { Self.read($0.text, file: $0.file, files: files) }.filter { !$0.sections.isEmpty })
        // A link to a part of the guide that is only the web page's keeps its words only.
        pages = read.pages.map { page in
            Page(id: page.id, title: page.title, sections: page.sections.map { section in
                Section(id: section.id, page: section.page, title: section.title,
                        blocks: section.blocks.map { $0.mapText { read.unlinkingMissing($0) } }, anchors: section.anchors, text: section.text)
            })
        }
    }

    private init(pages: [Page]) { self.pages = pages }

    private func unlinkingMissing(_ text: String) -> String {
        text.replacing(#/\[([^\]]*)\]\(help:([^)\s]*)\)/#) { match in
            section(String(match.2)) == nil ? String(match.1) : String(match.0)
        }
    }

    static func split(_ id: String) -> (file: String, anchor: String?) {
        let parts = id.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        return (parts.first ?? id, parts.count > 1 ? parts[1] : nil)
    }

    /// GitHub's anchor for a heading: lower case, without punctuation, spaces as hyphens.
    static func anchor(_ heading: String) -> String {
        let plain = heading.replacing(#/\[([^\]]*)\]\([^)]*\)/#) { String($0.1) }.lowercased()
        let kept = plain.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" || $0 == " " }
        return String(String.UnicodeScalarView(kept)).replacingOccurrences(of: " ", with: "-")
    }

    private enum Platform { case mine, other, both }

    /// Whose a heading is, and its words without the marker.
    private static func heading(_ text: String) -> (String, Platform) {
        if text.hasSuffix("(Mac)") { return (String(text.dropLast(5)).trimmingCharacters(in: .whitespaces), .mine) }
        if text.hasSuffix("(web page)") { return (String(text.dropLast(10)).trimmingCharacters(in: .whitespaces), .other) }
        return (text, .both)
    }

    /// The Mac's part of a paragraph, list item or table cell. One that opens on the web page or
    /// Linux ("On the web page…", "The web page…", "On Linux…", "In Docker…") is left out whole,
    /// a sentence inside one that does so alone. So is an aside such as "(on the web page, …)" or
    /// "(web page: …)"; "On the Mac," is not needed on the Mac. "**A** (Mac) or **B** (web page)"
    /// keeps A; a sentence still naming something "(web page)" is left out.
    static func own(_ text: String) -> String? {
        let others = ["On the web page", "**On the web page**", "The web page", "On Linux", "On **Linux**", "**On Linux**",
                      "The Linux", "In Docker"]
        if others.contains(where: text.hasPrefix) { return nil }
        let kept = sentences(text).compactMap { sentence -> String? in
            if others.contains(where: sentence.hasPrefix) { return nil }
            var said = sentence
                .replacing(#/\s*\((?:on the web page|on Linux|on the Linux server|in Docker|web page:|[^()]*\son the web page)(?:[^()]|\([^()]*\))*\)/#, with: "")
                .replacing(#/;\s*web page: [^)]*/#, with: "")
                .replacing(#/\s*\(Mac\)\s*,?\s*(?:or|and|\/)\s+.*?\(web page\)/#, with: "")
            if said.contains("(web page)") { return nil }
            said = said.replacingOccurrences(of: " (Mac)", with: "").replacingOccurrences(of: "(Mac)", with: "")
            for lead in ["On the Mac, ", "**On the Mac**, ", "On the Mac: ", "On the Mac "] where said.hasPrefix(lead) && !said.dropFirst(lead.count).hasPrefix("and ") {
                let rest = said.dropFirst(lead.count)
                said = rest.prefix(1).uppercased() + rest.dropFirst()
            }
            return said.replacing(#/([:;(]\s*)on the Mac, /#) { String($0.1) }
        }
        return kept.isEmpty ? nil : kept.joined(separator: " ")
    }

    /// A paragraph cut after each full stop, question or exclamation mark that a new sentence follows.
    static func sentences(_ text: String) -> [String] {
        var found: [String] = []
        var start = text.startIndex
        for end in text.matches(of: #/[.!?][)”"*]*\s+(?=[A-Z*“"\[])/#) {
            found.append(String(text[start..<end.range.upperBound]).trimmingCharacters(in: .whitespaces))
            start = end.range.upperBound
        }
        found.append(String(text[start...]).trimmingCharacters(in: .whitespaces))
        return found.filter { !$0.isEmpty }
    }

    private static func read(_ text: String, file: String, files: Set<String>) -> Page {
        var title = file
        var sections: [Section] = []
        // The section being read: its heading, anchors and blocks.
        var current: (title: String, anchor: String?, anchors: [String], blocks: [Block])? = nil
        var paragraph: [String] = []
        var list: (items: [String], numbered: Bool)? = nil
        var table: [String] = []
        var code: [String]? = nil
        // Inside a heading of the other system's, down to the next heading as high as it.
        var skippingBelow: Int? = nil

        func inline(_ text: String) -> String { Self.inline(text, file: file, files: files) }

        // After "On the web page:" left out, the list or table it leads into goes too.
        var otherLeadIn = false

        func flush() {
            if !paragraph.isEmpty {
                let said = paragraph.joined(separator: " ")
                if let kept = own(said) { current?.blocks.append(.paragraph(inline(kept))); otherLeadIn = false }
                else { otherLeadIn = said.hasSuffix(":") }
                paragraph = []
            }
            if let items = list {
                let kept = items.items.compactMap(own).map(inline)
                if !kept.isEmpty, !otherLeadIn { current?.blocks.append(.list(kept, numbered: items.numbered)) }
                list = nil
                otherLeadIn = false
            }
            if !table.isEmpty {
                if !otherLeadIn, let options = options(table) { current?.blocks.append(.options(options)) }
                table = []
                otherLeadIn = false
            }
        }

        func options(_ lines: [String]) -> [Option]? {
            func cells(_ line: String) -> [String] {
                var row = line.trimmingCharacters(in: .whitespaces)
                if row.hasPrefix("|") { row.removeFirst() }
                if row.hasSuffix("|") { row.removeLast() }
                return row.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            }
            guard lines.count > 2 else { return nil }
            let header = cells(lines[0])
            // The other system's columns go; a table of pictures goes whole.
            let keep = header.indices.filter { i in
                !["web page", "linux", "docker"].contains { header[i].lowercased().contains($0) }
            }
            var rows: [Option] = []
            for line in lines.dropFirst(2) {
                let row = cells(line)
                let kept = keep.map { $0 < row.count ? stripPictures(row[$0]) : "" }
                guard let first = kept.first, !kept.allSatisfy(\.isEmpty), let name = own(first) else { continue }
                let others = Array(keep.dropFirst())
                let about: [String] = zip(others, kept.dropFirst()).compactMap { column, cell in
                    guard let said = own(cell), !said.isEmpty else { return nil }
                    let label = header[column].replacingOccurrences(of: " on the Mac", with: "")
                    return others.count > 1 ? inline("**\(label):** \(said)") : inline(said)
                }
                rows.append(Option(name: inline(name), about: about))
            }
            return rows.isEmpty ? nil : rows
        }

        func close() {
            flush()
            guard let section = current else { return }
            let id = "\(file)#\(section.anchor ?? "")"
            if !leftOut.contains(id), !section.blocks.isEmpty {
                sections.append(Section(id: section.anchor == nil ? file : id, page: file, title: section.title, blocks: section.blocks,
                                        anchors: section.anchors, text: plainText(section.blocks)))
            }
            current = nil
        }

        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if var lines = code {
                if line.hasPrefix("```") { flush(); if skippingBelow == nil { current?.blocks.append(.code(lines.joined(separator: "\n"))) }; code = nil }
                else { lines.append(line); code = lines }
                continue
            }
            if let match = line.wholeMatch(of: #/(#{1,6})\s+(.*?)\s*/#) {
                let level = match.1.count
                let words = String(match.2)
                // The guide's front page is where help starts.
                if level == 1 { title = file == "README.md" ? "Getting Started" : words; continue }
                flush()
                otherLeadIn = false
                if let below = skippingBelow, level > below { continue }
                skippingBelow = nil
                let (shown, platform) = heading(words)
                if platform == .other { skippingBelow = level; continue }
                if level == 2 {
                    close()
                    current = (shown, anchor(words), [anchor(words)], [])
                } else {
                    if current == nil { current = (title, nil, [], []) }
                    current?.anchors.append(anchor(words))
                    current?.blocks.append(.heading(shown, anchor: anchor(words)))
                }
                continue
            }
            if skippingBelow != nil { continue }
            if current == nil, !line.trimmingCharacters(in: .whitespaces).isEmpty { current = (title, nil, [], []) }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") { flush(); code = []; continue }
            if trimmed.isEmpty { flush(); continue }
            if trimmed.hasPrefix("<!--") || trimmed.hasPrefix("![") { flush(); continue }
            if trimmed.hasPrefix("|") {
                if !paragraph.isEmpty || list != nil { let rows = table; flush(); table = rows }
                table.append(trimmed)
                continue
            }
            if !table.isEmpty { flush() }
            if let item = trimmed.wholeMatch(of: #/(?:[-*]|\d+\.)\s+(.*)/#) {
                if !paragraph.isEmpty { flush() }
                let numbered = trimmed.first?.isNumber == true
                if list == nil { list = ([], numbered) }
                list?.items.append(String(item.1))
                continue
            }
            if var items = list, line.hasPrefix("  ") {
                items.items[items.items.count - 1] += " " + trimmed
                list = items
                continue
            }
            if list != nil { flush() }
            paragraph.append(trimmed.hasPrefix(">") ? String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces) : trimmed)
        }
        close()
        return Page(id: file, title: title, sections: sections)
    }

    private static func stripPictures(_ text: String) -> String {
        text.replacing(#/!\[[^\]]*\]\([^)]*\)/#, with: "").trimmingCharacters(in: .whitespaces)
    }

    /// Markdown for one line of help: links to the guide become `help:` links the panel follows,
    /// links on the web stay, and links elsewhere (the setup and plugin documents) keep only
    /// their words.
    static func inline(_ text: String, file: String, files: Set<String>) -> String {
        stripPictures(text).replacing(#/\[([^\]]*)\]\(([^)\s]*)\)/#) { match in
            let words = String(match.1), target = String(match.2)
            if target.hasPrefix("http://") || target.hasPrefix("https://") { return "[\(words)](\(target))" }
            let (page, anchor) = split(target)
            let into = page.isEmpty ? file : page
            guard files.contains(into) else { return words }
            return "[\(words)](help:\(into)\(anchor.map { "#\($0)" } ?? ""))"
        }
    }

    /// The blocks' words without markup.
    private static func plainText(_ blocks: [Block]) -> String {
        func plain(_ text: String) -> String {
            text.replacing(#/\[([^\]]*)\]\([^)]*\)/#) { String($0.1) }
                .replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
        }
        return blocks.map { block -> String in
            switch block {
            case .heading(let text, _): return plain(text)
            case .paragraph(let text): return plain(text)
            case .list(let items, _): return items.map(plain).joined(separator: " ")
            case .options(let rows): return rows.map { plain($0.name) + " " + $0.about.map(plain).joined(separator: " ") }.joined(separator: " ")
            case .code(let text): return text
            }
        }.joined(separator: " ")
    }
}
