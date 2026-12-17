import Foundation
import AudiobookCore

/// What the engine needs from whoever shows it to a person: the Mac app's windows, the web
/// interface of the Linux program. The engine does the work; sounds, notifications and
/// questions go through here, so the engine has no window, sound or dialog of its own.
package protocol FrontEnd: AnyObject {
    /// The person has the program in front of them (no notification is needed to reach them).
    var isInFront: Bool { get }
    /// Plays one of the sounds chosen in Settings, by its name.
    func play(sound name: String)
    /// Tells a person who is away that something is ready.
    func notify(title: String, body: String)
    /// Asks which language books are read in when their sound fits none that can be told;
    /// nil when the person doesn't say.
    func askLanguage(of books: [Book], in engine: LibraryEngine) async -> String?
    /// Asks what becomes of the files made books were made from, and does what is answered.
    func askAboutSources(_ books: [Book], originals: [String], in engine: LibraryEngine)
    /// Asks whether audiobooks the server has already are to be replaced there (`replaceWords`).
    func askToReplace(_ titles: [String], on server: String) async -> Bool
    /// Asks where audiobooks are to be written, when Settings says to ask each time.
    func chooseOutputFolder() -> URL?
}

/// The front end of a program nobody is watching (tests, command-line modes): no sounds, no
/// notifications, and every question left unanswered.
package final class QuietFrontEnd: FrontEnd {
    package init() {}
    package var isInFront: Bool { true }
    package func play(sound name: String) {}
    package func notify(title: String, body: String) {}
    package func askLanguage(of books: [Book], in engine: LibraryEngine) async -> String? { nil }
    package func askAboutSources(_ books: [Book], originals: [String], in engine: LibraryEngine) {}
    package func askToReplace(_ titles: [String], on server: String) async -> Bool { false }
    package func chooseOutputFolder() -> URL? { nil }
}
