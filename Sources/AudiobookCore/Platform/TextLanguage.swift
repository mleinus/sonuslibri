import Foundation

/// Telling which language a text is in: used on the words a speech recogniser heard, to pick
/// a file's language from its sound. The Mac's is the system's recogniser
/// (`MacTextLanguage`); `PlainTextLanguage` in PlatformTools works anywhere.
package protocol TextLanguage: Sendable {
    /// How sure it is that the text is in the language with this code ("fi", "en"), 0…1.
    func confidence(that text: String, is code: String) -> Double
}
