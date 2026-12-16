import Foundation

/// The status display's line for the plugin at work, when the app shows one.
package enum PluginLine {
    /// Set by the app around a plugin's work. It reaches the work's own child tasks, not a
    /// detached one, and what is said after the work has ended is shown nowhere.
    @TaskLocal package static var show: (@Sendable (_ text: String, _ fraction: Double?) -> Void)?

    /// Longer than the display shows; a plugin may send any text.
    private static let longest = 120

    /// What a plugin says, as one line of sensible length.
    static func fit(_ text: String) -> String {
        String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(longest))
    }

    /// Between 0 and 1; nil for what isn't a number.
    static func fit(_ fraction: Double?) -> Double? {
        guard let fraction, !fraction.isNaN else { return nil }
        return min(max(fraction, 0), 1)
    }
}

extension AudiobookPlugin {
    /// Says in the status display what this plugin is doing: "Sending part 3 of 8". The app puts
    /// the plugin's name with it, and a bar when there is a `fraction` (0…1). Call it as often
    /// as there is news, from any thread; the line goes when the plugin's work ends.
    package func showStatus(_ text: String, fraction: Double? = nil) {
        PluginLine.show?(PluginLine.fit(text), PluginLine.fit(fraction))
    }
}
