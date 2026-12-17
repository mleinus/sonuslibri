import Foundation
import Synchronization
import Testing
import AudiobookCore
import AudiobookEngine
import CataloguePlugins

/// A newer version is told from the project's latest release on GitHub.
@MainActor @Suite struct NewerVersions {
    nonisolated static func release(_ title: String?, tag: String = "v1.9", page: String = "https://github.com/mleinus/sonuslibri/releases/tag/v1.9") -> Data {
        var release: [String: Any] = ["tag_name": tag, "html_url": page]
        if let title { release["name"] = title }
        return try! JSONSerialization.data(withJSONObject: release)
    }

    private func newer(_ answer: Data) -> String? { NewerVersion(release: answer, current: "1.9", build: 30)?.version }

    @Test func theBuildDecides() {
        #expect(newer(Self.release("SonusLibri 2.2 (43)", tag: "v2.2")) == "2.2 (43)")
        #expect(newer(Self.release("SonusLibri 1.9 (31)")) == "1.9 (31)", "a fix raises only the build")
        #expect(newer(Self.release("SonusLibri 1.9 (30)")) == nil)
        #expect(newer(Self.release("SonusLibri 1.6 (22)", tag: "v1.6")) == nil)
        #expect(newer(Self.release("Another Name 3.0 (60)", tag: "v3.0")) == "3.0 (60)", "the program may be renamed")
    }

    @Test func aTitleWithoutABuildIsJudgedByItsTag() {
        #expect(newer(Self.release("Winter release", tag: "v1.10")) == "1.10", "1.10 comes after 1.9")
        #expect(newer(Self.release(nil, tag: "v2.0")) == "2.0")
        #expect(newer(Self.release("", tag: "v1.9")) == nil)
        #expect(newer(Self.release("", tag: "nightly")) == nil)
    }

    @Test func anAnswerThatIsNoReleaseOnGitHubIsNothing() {
        #expect(newer(Data("<html>".utf8)) == nil && newer(Data("{}".utf8)) == nil)
        #expect(newer(Self.release("SonusLibri 2.2 (43)", page: "https://example.com/get")) == nil)
        #expect(newer(Self.release("SonusLibri 2.2 (43)", page: "http://github.com/mleinus/sonuslibri")) == nil)
    }
}

@MainActor @Suite struct CheckingForUpdates {
    /// GitHub as the tests have it: what it answers, and how often it was asked.
    private final class GitHub: Sendable {
        private let state = Mutex<(answer: Data?, asked: Int)>((nil, 0))
        var asked: Int { state.withLock { $0.asked } }
        func answers(_ data: Data?) { state.withLock { $0.answer = data } }
        func ask() throws -> Data {
            try state.withLock {
                $0.asked += 1
                guard let answer = $0.answer else { throw URLError(.notConnectedToInternet) }
                return answer
            }
        }
    }

    private let gitHub = GitHub()
    private let settings = AppSettings(store: MemorySettingsStore(), registry: PluginRegistry([OpenLibraryPlugin()]))
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private func watch() -> UpdateWatch { UpdateWatch(settings: settings) { [gitHub] in try gitHub.ask() } }

    @Test func itAsksOnceADayAndSoonerAfterNoAnswer() async {
        let updates = watch()
        await updates.checkIfDue(now: start)
        #expect(gitHub.asked == 1 && updates.newer == nil, "no answer says nothing")
        await updates.checkIfDue(now: start + 3599)
        #expect(gitHub.asked == 1)
        gitHub.answers(NewerVersions.release("SonusLibri 99.0 (9999)"))
        await updates.checkIfDue(now: start + 3600)
        #expect(gitHub.asked == 2 && updates.newer?.version == "99.0 (9999)")
        await updates.checkIfDue(now: start + 3600 + 24 * 3600 - 1)
        #expect(gitHub.asked == 2)
        gitHub.answers(nil)
        await updates.checkIfDue(now: start + 3600 + 24 * 3600)
        #expect(gitHub.asked == 3 && updates.newer != nil, "what was found stays when GitHub can't be reached")
    }

    @Test func turnedOffItAsksNothingAndShowsNothing() async {
        gitHub.answers(NewerVersions.release("SonusLibri 99.0 (9999)"))
        let updates = watch()
        settings.checkForUpdates = false
        await updates.checkIfDue(now: start)
        #expect(gitHub.asked == 0 && updates.newer == nil)
        settings.checkForUpdates = true
        await updates.checkIfDue(now: start)
        #expect(gitHub.asked == 1 && updates.newer != nil)
        settings.checkForUpdates = false
        #expect(updates.newer == nil, "the notice goes at once")
    }
}
