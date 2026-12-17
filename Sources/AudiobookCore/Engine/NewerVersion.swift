import Foundation

/// A version of the program newer than this one, read from the project's latest release on GitHub.
package struct NewerVersion: Codable, Equatable, Sendable {
    /// "1.11 (32)", as `AppVersion.shown` writes it; without the build when the release doesn't say it.
    package var version: String
    /// The release's page: what is new, the download and how to update.
    package var page: URL

    /// GitHub forwards this address when the repository is renamed, and the page shown is the
    /// one its answer names, so a version with the old name still finds the new place.
    package static let latest = URL(string: "https://api.github.com/repos/mleinus/sonuslibri/releases/latest")!

    /// The release in GitHub's answer; nil when it isn't newer than `current` (`build`) or
    /// can't be read. A release is titled "SonusLibri 1.11 (32)". The build alone decides, as it
    /// always goes up; a title without one is judged by its tag ("v1.11").
    package init?(release answer: Data, current: String = AppVersion.current, build: Int = AppVersion.build) {
        struct Release: Decodable {
            var name: String?
            var tag_name: String
            var html_url: URL
        }
        guard let release = try? JSONDecoder().decode(Release.self, from: answer),
              release.html_url.scheme == "https", release.html_url.host() == "github.com" else { return nil }
        if let titled = (release.name ?? "").firstMatch(of: /([0-9]+(?:\.[0-9]+)*) \(([0-9]+)\)/), let itsBuild = Int(titled.2) {
            guard itsBuild > build else { return nil }
            version = "\(titled.1) (\(itsBuild))"
        } else {
            let tagged = String(release.tag_name.drop { $0 == "v" })
            let its = Self.numbers(tagged), ours = Self.numbers(current)
            guard !its.isEmpty, ours.lexicographicallyPrecedes(its) else { return nil }
            version = tagged
        }
        page = release.html_url
    }

    package init(version: String, page: URL) {
        self.version = version
        self.page = page
    }

    /// "1.10" as [1, 10], so that it comes after 1.9; empty for anything else.
    private static func numbers(_ version: String) -> [Int] {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        return parts.contains(nil) ? [] : parts.compactMap { $0 }
    }
}
