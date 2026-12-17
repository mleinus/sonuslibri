import Foundation
import Observation
import AudiobookCore
import AudiobookEngine

/// Something the engine asks the person, waiting for any open page to answer it.
struct Question: Encodable, Identifiable {
    struct Choice: Encodable {
        var id: String
        var label: String
        /// The choice throws something away: a page marks it so.
        var destructive = false
    }

    var id = UUID()
    /// "language", "sources" or "replace".
    var kind: String
    var title: String
    var message: String
    var choices: [Choice]
    var books: [UUID]
    /// The answer can be kept as the setting, so it isn't asked again.
    var canRemember = false
}

/// The front end for pages in browsers. Sounds and notifications are told to the pages, which
/// play and show them; the engine's questions wait, each until some page answers it. Work that
/// doesn't hang on the answer goes on meanwhile.
@MainActor @Observable
final class WebFrontEnd: FrontEnd {
    private(set) var questions: [Question] = []
    @ObservationIgnored private var answers: [UUID: (String, Bool) -> Void] = [:]
    @ObservationIgnored private weak var server: EngineServer?

    init(server: EngineServer) { self.server = server }

    /// Every notice goes to the pages: a page shows it only while it isn't being looked at,
    /// which only the page can tell.
    var isInFront: Bool { false }

    func play(sound name: String) { server?.events.tell("sound", ["name": name]) }
    func notify(title: String, body: String) { server?.events.tell("notice", ["title": title, "body": body]) }

    /// The web version has one place for audiobooks, chosen in setup; it never asks each time.
    func chooseOutputFolder() -> URL? { nil }

    private func ask(_ question: Question, answered: @escaping (String, Bool) -> Void) {
        questions.append(question)
        answers[question.id] = answered
    }

    /// Takes a page's answer. False when the question isn't waiting (answered from another
    /// page) or the choice isn't one of its own.
    enum Outcome { case taken, gone, notAChoice }

    func answer(_ id: UUID, choice: String, remember: Bool) -> Outcome {
        guard let question = questions.first(where: { $0.id == id }), let answered = answers[id] else { return .gone }
        guard question.choices.contains(where: { $0.id == choice }) else { return .notAChoice }
        questions.removeAll { $0.id == id }
        answers[id] = nil
        answered(choice, remember && question.canRemember)
        return .taken
    }

    func askLanguage(of books: [Book], in engine: LibraryEngine) async -> String? {
        guard let book = books.first else { return nil }
        let languages = await ChapterListener.languages()
        func codes(_ list: [ChapterListener.Language]) -> [String] {
            ChapterListener.codes(of: list).sorted { BookLanguage.name($0).localizedCaseInsensitiveCompare(BookLanguage.name($1)) == .orderedAscending }
        }
        let ready = codes(languages.filter(\.installed))
        let others = codes(languages).filter { !ready.contains($0) }
        let one = books.count == 1
        let question = Question(
            kind: "language",
            title: one ? "Which language is “\(book.displayTitle)” read in?" : "Which language are these \(books.count) books read in?",
            message: ready.isEmpty
                ? "Speech recognition has to be told the language to analyse the book for chapters."
                : "It doesn't sound like \(Format.either(ready.map(BookLanguage.name))), the language\(ready.count == 1 ? "" : "s") speech recognition is ready for."
                  + (one ? "" : " A book read in another language can be put right in its Language menu."),
            choices: (ready + others).map { Question.Choice(id: $0, label: BookLanguage.label($0)) } + [Question.Choice(id: "skip", label: "Don't Analyse")],
            books: books.map(\.id))
        let chosen: String = await withCheckedContinuation { continuation in
            ask(question) { choice, _ in continuation.resume(returning: choice) }
        }
        guard chosen != "skip" else {
            engine.status = StatusNote(text: one ? "“\(book.displayTitle)” wasn't analysed: no language chosen"
                                                 : "\(books.count) books weren't analysed: no language chosen")
            return nil
        }
        return chosen
    }

    func askToReplace(_ titles: [String], on server: String) async -> Bool {
        let words = LibraryEngine.replaceWords(titles, on: server)
        let question = Question(kind: "replace", title: words.title, message: words.message,
                                choices: [Question.Choice(id: "skip", label: words.skip),
                                          Question.Choice(id: "replace", label: words.replace, destructive: true)], books: [])
        return await withCheckedContinuation { continuation in
            ask(question) { choice, _ in continuation.resume(returning: choice == "replace") }
        }
    }

    func askAboutSources(_ books: [Book], originals: [String], in engine: LibraryEngine) {
        guard let book = books.first else { return }
        let one = books.count == 1
        var message = "\(one ? "The book stays" : "The books stay") in the library under Audiobooks. \(one ? "Its" : "Their") working audio in the library is cleared."
        if !originals.isEmpty {
            message += " You added \(OriginalFiles.placesSummary(of: originals, home: NSHomeDirectory())). Those can be removed now as well."
        }
        var choices = [Question.Choice(id: "clear", label: "Clear Working Audio")]
        if !originals.isEmpty { choices.append(Question.Choice(id: "clearAndTrash", label: "Clear and Remove Added Files", destructive: true)) }
        choices.append(Question.Choice(id: "keep", label: "Keep Everything"))
        let question = Question(
            kind: "sources",
            title: one ? "“\(book.displayTitle)” is made. Clear what it was made from?" : "\(books.count) audiobooks are made. Clear what they were made from?",
            message: message, choices: choices, books: books.map(\.id), canRemember: true)
        ask(question) { [weak engine] choice, remember in
            let cleanup: SourceCleanup = switch choice {
            case "clear": .removeFromLibrary
            case "clearAndTrash": .removeAndTrashOriginals
            default: .keep
            }
            if remember { AppSettings.shared.sourceCleanup = cleanup }
            switch cleanup {
            case .removeFromLibrary: engine?.clearSources(books, trashing: [])
            case .removeAndTrashOriginals: engine?.clearSources(books, trashing: originals)
            case .keep, .ask: break
            }
        }
    }
}
