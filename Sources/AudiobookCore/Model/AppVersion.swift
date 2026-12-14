/// The program's version, the same for the Mac app and the Linux server: Linux has no
/// Info.plist to read it from. Resources/Info.plist says the same; `make test` checks it.
package enum AppVersion {
    package static let current = "1.1"
}
