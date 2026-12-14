import Foundation
import AudiobookCore
import AudiobookEngine
import PlatformMac

/// `--try-language [--seconds n] [--from n] [--all] <audio files…>`: hears a short stretch of
/// each file in every language whose speech model is on this Mac (`--all`: every language, which
/// downloads models), and prints how long each took, how many words it heard, and how sure the
/// system's language recogniser is that the words are that language, judged by the rule the
/// app's own guess uses (`ChapterListener.fit`). A trial of telling a
/// book's language from its sound, since the transcriber must be told the language.
enum TryLanguage {
    static func run(_ args: [String]) -> Int32 {
        guard let i = args.firstIndex(of: "--try-language") else { return 2 }
        var rest = Array(args[(i + 1)...])
        func number(_ flag: String, _ fallback: Double) -> Double {
            guard let at = rest.firstIndex(of: flag), at + 1 < rest.count, let value = Double(rest[at + 1]) else { return fallback }
            rest.removeSubrange(at...(at + 1))
            return value
        }
        let seconds = number("--seconds", 25), from = number("--from", 60)
        let all = rest.contains("--all")
        rest.removeAll { $0 == "--all" }
        let urls = AudioProbe.expand(rest.map { URL(fileURLWithPath: $0) })
        return waitForWork {
            let languages = await ChapterListener.languages().filter { all || $0.installed }
            print("\(languages.count) languages to try: \(languages.map(\.id).joined(separator: ", "))")
            for url in urls {
                let length = (try? await AudioProbe.probe(url).duration) ?? 0
                let start = min(from, max(0, length - seconds))
                print("\n\(url.lastPathComponent): \(Int(seconds)) s from \(Format.clock(start))")
                var best: (id: String, score: Double)?
                let began = Date()
                for language in languages {
                    let t = Date()
                    do {
                        let words = try await ChapterListener.transcribe(url, name: url.lastPathComponent, locale: language.locale,
                                                                         range: (start, seconds)) { _ in }
                        let text = words.map(\.text).joined(separator: " ")
                        let fit = ChapterListener.fit(words, to: language)
                        if fit.counts, fit.score > (best?.score ?? 0) { best = (language.id, fit.score) }
                        print(String(format: "  %-8@ %5.1f s  %3d words  %3.0f %% sure  score %5.1f%@  %@", language.id as NSString,
                                     Date().timeIntervalSince(t), words.count, fit.sure * 100, fit.score,
                                     (fit.counts ? "" : " (too few or unsure)") as NSString, String(text.prefix(70)) as NSString))
                    } catch {
                        print(String(format: "  %-8@ %5.1f s  failed: %@", language.id as NSString, Date().timeIntervalSince(t),
                                     error.localizedDescription as NSString))
                    }
                }
                print(String(format: "  -> %@ (all languages: %.1f s)", (best?.id ?? "no match") as NSString, Date().timeIntervalSince(began)))
            }
            return 0
        }
    }
}
