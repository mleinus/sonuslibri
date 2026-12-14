import Foundation
import AudiobookCore
import AudiobookEngine
import PlatformMac

/// `--try-listen <language> [--starts] <audio files…>`: hears the files one after another as one
/// book with the window's Find Chapters by Listening, and prints the chapter headings found and
/// the chapters they would make. `--starts` hears only the first minute of each file; `--words`
/// also prints every word heard, with its time and the pause before it; `--as-ripped` hears each
/// file on its own, as each disc is heard while ripping, and puts the headings together after;
/// `--after-pauses` hears only each file's start and a while after its long pauses;
/// `--opening` hears only the stretch where the title, author and reader are said and prints
/// the words and what the app takes from them; `--opening-text <file>` does the same with words
/// heard before (one opening per line), without listening.
/// `--try-listen languages` lists the languages this Mac can listen to.
/// `--try-listen heard <book folders…>` listens to nothing: it prints the headings kept in each
/// book's `book.json` from when it was analysed, as Review puts them together now, and
/// the chapters they would make.
enum TryListen {
    /// A transcript line as words heard a third of a second apart, as they are said.
    static func heardWords(_ line: Substring) -> [HeardWord] {
        line.split(separator: " ").enumerated().map { n, word in HeardWord(String(word), start: Double(n) / 3, end: Double(n) / 3 + 0.3) }
    }

    private static func heardBefore(inFolders folders: [String]) -> Int32 {
        for folder in folders {
            // Read straight from the file: opening the folder as a library would make its staging folder.
            let url = URL(fileURLWithPath: folder)
            guard let data = try? Data(contentsOf: url.appendingPathComponent(Library.bookFile)),
                  let file = try? JSONDecoder().decode(BookFile.self, from: data) else { print("\(folder): no book.json to read."); return 1 }
            let book = Library.loaded(file.book, folder: url)
            guard let heard = ChapterSpotter.heardInBook(book.chapters) else { print("\(book.displayTitle): not every file is analysed."); continue }
            print("\(book.displayTitle): \(heard.headings.count) heading(s)")
            for chapter in heard.headings { print("  \(Format.clock(chapter.start))  \(chapter.title)") }
            let marks = ChapterSpotter.marks(heard.headings, bookLength: book.duration)
            print("  as chapters: \(Chapter.rechapter(book.chapters, marks: marks).map(\.name).joined(separator: " | "))")
        }
        return 0
    }

    static func run(_ args: [String]) -> Int32 {
        guard let i = args.firstIndex(of: "--try-listen"), i + 1 < args.count else { print("Give a language, then audio files."); return 2 }
        var rest = Array(args[(i + 1)...])
        let code = rest.removeFirst()
        if code == "heard" { return heardBefore(inFolders: rest) }
        if let t = rest.firstIndex(of: "--opening-text"), t + 1 < rest.count {
            guard let text = try? String(contentsOfFile: rest[t + 1], encoding: .utf8) else { print("Can't read \(rest[t + 1])."); return 1 }
            // An empty line still answers, so each answer stays beside its line.
            for line in text.split(separator: "\n", omittingEmptySubsequences: false).dropLast(text.hasSuffix("\n") ? 1 : 0) {
                print(OpeningSpotter.opening(in: heardWords(line), before: nil, language: code).map(\.summary) ?? "nothing found")
            }
            return 0
        }
        let onlyStarts = rest.contains("--starts")
        let showWords = rest.contains("--words")
        let asRipped = rest.contains("--as-ripped")
        let afterPauses = rest.contains("--after-pauses")
        let openingOnly = rest.contains("--opening")
        rest.removeAll { $0 == "--starts" || $0 == "--words" || $0 == "--as-ripped" || $0 == "--opening" || $0 == "--after-pauses" }
        let urls = AudioProbe.expand(rest.map { URL(fileURLWithPath: $0) })
        return waitForWork {
            let languages = await ChapterListener.languages()
            if code == "languages" {
                for language in languages { print("\(language.id)\t\(language.name)\(language.installed ? "\t(on this Mac)" : "")") }
                print("\(languages.count) languages")
                return 0
            }
            guard let language = languages.first(where: { $0.id == code })
                    ?? ChapterListener.preferred(in: languages, bookLanguage: code).flatMap({ found in
                        found.locale.language.languageCode?.identifier == Locale(identifier: code).language.languageCode?.identifier ? found : nil
                    }) else {
                print("This Mac can't listen to \(code). Try --try-listen languages.")
                return 2
            }
            do {
                var pieces: [ChapterListener.Piece] = []
                var at = 0.0
                for url in urls {
                    let probe = try await AudioProbe.probe(url)
                    pieces.append(ChapterListener.Piece(url: url, name: url.lastPathComponent, startInFile: 0, duration: probe.duration, bookStart: at))
                    at += probe.duration
                }
                // `--guess`: what telling the language from the sound hears, in each language tried.
                if CommandLine.arguments.contains("--guess") {
                    for piece in pieces {
                        let guess = await ChapterListener.guessLanguage(of: piece.url, name: piece.name, duration: piece.duration) { start, tried, words, fit in
                            print("\(piece.name) at \(Format.clock(start)) as \(tried.name): "
                                  + (words.map { "\($0.count) words, sure \(String(format: "%.2f", fit?.sure ?? 0)), \(fit?.counts == true ? "counts" : "doesn't count")" } ?? "couldn't be heard"))
                            if let words { print("  “\(words.map(\.text).joined(separator: " "))”") }
                        }
                        print("\(piece.name) -> \(guess?.name ?? "no language told")\n")
                    }
                    return 0
                }
                if openingOnly {
                    for piece in pieces {
                        let words = try await ChapterListener.transcribe(piece.url, name: piece.name, locale: language.locale,
                                                                         range: (0, min(OpeningSpotter.seconds, piece.duration))) { _ in }
                        let heard = ChapterListener.heard(words, language: language)
                        let limit = min(heard.headings.first?.start ?? OpeningSpotter.seconds, OpeningSpotter.seconds)
                        print("\(piece.name), words before \(Format.clock(limit)):")
                        print("  “\(words.filter { $0.start < limit }.map(\.text).joined(separator: " "))”")
                        print("  -> \(heard.opening.map(\.summary) ?? "nothing found")\n")
                    }
                    return 0
                }
                if showWords {
                    for piece in pieces {
                        let words = try await ChapterListener.transcribe(piece.url, name: piece.name, locale: language.locale, range: nil) { _ in }
                        var end = 0.0
                        for word in words {
                            print(String(format: "  %7.2f  (+%.2f)  %@", piece.bookStart + word.start, word.start - end, word.text))
                            end = word.end
                        }
                    }
                }
                if asRipped {
                    let started = Date()
                    var chapters: [Chapter] = []
                    for piece in pieces {
                        var file = AudioFile(name: piece.name, storedName: piece.url.path, duration: piece.duration, formatID: 0,
                                             formatDescriptionCount: 1, bitRate: 0, channels: 1, sampleRate: 0)
                        let heard = try await ChapterListener.heard(in: piece.url, name: piece.name, language: language, afterPauses: afterPauses,
                                                                    start: chapters.isEmpty ? ListeningPlan.bookStart : ListeningPlan.fileStart)
                        print("heard “\(piece.name)” on its own: \(heard.headings.count) candidate(s)")
                        for heading in heard.headings { print("  \(heading.name(withSpokenTitle: true))") }
                        if let opening = heard.opening { print("  said at the start: \(opening.summary)\n  as heard: “\(opening.said)”") }
                        file.heard = heard
                        chapters.append(Chapter(name: piece.name, files: [file]))
                    }
                    let found = ChapterSpotter.tidied(ChapterSpotter.heardBefore(chapters, language: language.id).known, language: language.id)
                    print("as ripped, in \(Int(Date().timeIntervalSince(started))) s: \(found.count) heading(s)")
                    for chapter in found { print("  \(Format.clock(chapter.start))  \(chapter.title)  ← “\(chapter.heard)”") }
                    return 0
                }
                print("listening to \(pieces.count) file(s), \(Format.clock(at)), in \(language.name) (\(language.id))\(onlyStarts ? ", first minute of each" : "")")
                let started = Date()
                let printer = ProgressPrinter()
                let found = try await ChapterListener.findChapters(in: pieces, language: language, onlyStarts: onlyStarts, afterPauses: afterPauses) { progress in
                    printer.show(progress.message)
                } found: { found in
                    printer.found(found.chapters, since: started)
                }
                print("heard in \(Int(Date().timeIntervalSince(started))) s: \(found.count) heading(s)")
                for chapter in found { print("  \(Format.clock(chapter.start))  \(chapter.title)  ← “\(chapter.heard)”") }
                for mark in ChapterSpotter.marks(found, bookLength: at) {
                    print("chapter \(Format.clock(mark.start)) +\(Format.clock(mark.duration))  \(mark.title)")
                }
            } catch {
                print("FAILED: \(error.localizedDescription) [\(error)]")
                return 1
            }
            return 0
        }
    }
}

/// Prints each new progress message once.
private nonisolated final class ProgressPrinter: @unchecked Sendable {
    private let lock = NSLock()
    private var last = ""
    private var shown = Set<UUID>()

    /// Prints each heading once, when it is first found, with how long listening had taken.
    nonisolated func found(_ chapters: [HeardChapter], since started: Date) {
        lock.lock()
        defer { lock.unlock() }
        for chapter in chapters where shown.insert(chapter.id).inserted {
            print(String(format: "  found after %.1f s: ", Date().timeIntervalSince(started)) + "\(Format.clock(chapter.start))  \(chapter.title)")
        }
    }

    nonisolated func show(_ message: String) {
        lock.lock()
        defer { lock.unlock() }
        guard message != last, !message.contains(" · ") || !last.hasPrefix(message.components(separatedBy: " · ")[0]) else { return }
        last = message
        print(message)
    }
}
