/// The program's version, the same for the Mac app and the Docker image: Linux has no
/// Info.plist to read it from. Resources/Info.plist says the same; `make test` checks it.
/// Shown as "1.1 (3)": a fix raises only the build, a small feature the second number, a big
/// change the first; the build always goes up by one, never back.
package enum AppVersion {
    package static let current = "1.10"
    package static let build = 31
    /// The version as people see it, with its build: the Mac's About window shows the same.
    package static var shown: String { "\(current) (\(build))" }
}
