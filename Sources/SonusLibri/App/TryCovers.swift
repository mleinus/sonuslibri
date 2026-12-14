import Foundation
import AudiobookCore

/// `--try-covers <title> <author> [isbn…]`: asks every cover plugin that is on for the book's
/// covers, fetches and measures them, and prints them with the one the CD import would take.
enum TryCovers {
    static func run(_ args: [String]) -> Int32 {
        guard let i = args.firstIndex(of: "--try-covers"), i + 2 < args.count else { print("Give a title and an author."); return 2 }
        let query = CoverQuery(title: args[i + 1], author: args[i + 2], isbns: Array(args[(i + 3)...]).filter { !$0.hasPrefix("-") })
        return waitForWork(timeout: 120, onTimeout: 3) {
            let providers = Plugins.registry.enabled((any CoverProvider).self)
            print("asking \(providers.map(\.name).joined(separator: ", "))")
            let found = await CoverSearch.find(query, with: providers)
            let fetched = await CoverSearch.fetch(found)
            for f in fetched {
                let size = f.size.map { "\($0.width) × \($0.height)" } ?? "size unknown"
                print("\(f.candidate.source): \(size), \(f.data.count / 1024) KB\(f.candidate.note.isEmpty ? "" : " · \(f.candidate.note)")")
            }
            print("\(found.count - fetched.count) couldn't be fetched")
            if let best = CoverSearch.best(fetched) {
                print("best: \(best.candidate.source) \(best.size.map { "\($0.width) × \($0.height)" } ?? "")")
            }
            return fetched.isEmpty ? 1 : 0
        }
    }
}
