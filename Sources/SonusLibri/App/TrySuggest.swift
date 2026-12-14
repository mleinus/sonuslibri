import Foundation
import AudiobookCore

/// `--try-suggest <language> <transcript file>`: for each line (the words heard at the start of
/// a book), finds the announcement, searches every Find Book Info catalogue the way the app does
/// after hearing a book's start (BookSuggestion), and prints the book it would suggest.
/// Checks the matching against the real catalogues without opening a window.
@MainActor
enum TrySuggest {
    static func run(_ args: [String]) -> Int32 {
        guard let i = args.firstIndex(of: "--try-suggest"), i + 2 < args.count else { print("Give a language and a transcript file."); return 2 }
        let language = args[i + 1], path = args[i + 2]
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { print("Can't read \(path)."); return 1 }
        let catalogues = Plugins.registry.plugins((any BookInfoProvider).self)
        return waitForWork {
            for (n, line) in text.split(separator: "\n", omittingEmptySubsequences: false).dropLast(text.hasSuffix("\n") ? 1 : 0).enumerated() {
                guard let heard = OpeningSpotter.opening(in: TryListen.heardWords(line), before: nil, language: language),
                      let title = heard.title else {
                    print("\(n + 1)\tno title heard")
                    continue
                }
                var answer = "no match"
                for (q, query) in BookSuggestion.queries(title: title, authors: heard.authors).enumerated() {
                    let found = await BookLookup.search(query, in: catalogues)
                    for problem in found.problems { print("\(n + 1)\t  \(problem)") }
                    if let best = BookSuggestion.best(title: title, authors: heard.authors, narrators: heard.narrators, among: found.results,
                                                      least: q == 0 ? BookSuggestion.closeTitle : BookSuggestion.closeTitleByAuthor) {
                        answer = "\(BookSuggestion.bookTitle(best.title)) — \(BookSuggestion.bookAuthor(best.author))\(best.narrator.map { ", read by \($0)" } ?? "") (\(best.source); asked “\(query)”)"
                        break
                    }
                }
                print("\(n + 1)\t\(title) / \(heard.author)\t→ \(answer)")
                // The shop limits how often it is asked; a pause cut short means stopping.
                do { try await Task.sleep(for: .seconds(1)) } catch { return 1 }
            }
            return 0
        }
    }
}
