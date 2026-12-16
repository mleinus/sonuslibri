import Foundation

/// How a service this program works with is doing (Audiobookshelf, a SonusLibri server), as
/// its icon in the toolbar shows it.
package struct ServiceStatus: Codable, Equatable, Identifiable, Sendable {
    package enum Standing: String, Codable, Sendable {
        /// Not asked yet.
        case checking
        case up
        /// Not there now, which is nothing wrong: another computer that sleeps or is off.
        case away
        /// Something for the person to look at.
        case trouble
    }

    package var id: String
    package var name: String
    package var standing: Standing
    /// The standing in a few words: "Connected", "Not answering".
    package var words: String
    /// What else there is to know, as a sentence without its full stop; may be empty.
    package var detail: String
    /// False when it was asked and nothing came back.
    package var answering = true
    /// When it last answered, as far as this run of the program knows.
    package var lastSeen: Date?

    package init(id: String, name: String, standing: Standing = .checking, words: String = "Not checked yet", detail: String = "", lastSeen: Date? = nil) {
        self.id = id
        self.name = name
        self.standing = standing
        self.words = words
        self.detail = detail
        self.lastSeen = lastSeen
    }

    /// The standing as one line; for one that doesn't answer, when it last did.
    package func said(at now: Date = Date(), locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        guard !answering, let lastSeen else { return words }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: timeZone).hour().minute()
        if !calendar.isDate(lastSeen, inSameDayAs: now) { style = style.day().month(.abbreviated) }
        return "\(words) · last seen \(lastSeen.formatted(style))"
    }

    /// Words that went on from others ("it refused the connection.") as a line of their own.
    package static func line(_ words: String) -> String {
        let words = words.hasSuffix(".") ? String(words.dropLast()) : words
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}
