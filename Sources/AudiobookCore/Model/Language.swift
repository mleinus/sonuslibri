import Foundation

/// The language a book is read in, kept as a short language code ("en", "es", "fi") and shown
/// by name.
package enum BookLanguage {
    /// Shown first in the menu: languages audiobooks are most often made in.
    package static let common = ["en", "es", "fi", "sv", "no", "da", "de", "fr", "it", "pt", "nl", "pl", "ru", "ja", "zh"]

    /// Every two-letter language the system knows by name, by name.
    package static let all: [String] = {
        let english = Locale(identifier: "en")
        return Locale.LanguageCode.isoLanguageCodes.map(\.identifier)
            .filter { $0.count == 2 && english.localizedString(forLanguageCode: $0) != nil }
            .sorted { name($0).localizedCaseInsensitiveCompare(name($1)) == .orderedAscending }
    }()

    /// A line of the Language menu.
    package enum MenuEntry: Equatable, Sendable {
        case notSet, line
        case language(String)
    }

    /// The Language menu: Not Set, the common languages (and the book's own when it isn't one
    /// of them), then every other language by name.
    package static func menu(current: String?) -> [MenuEntry] {
        let own = current.map { common.contains($0) ? [] : [$0] } ?? []
        return [.notSet, .line] + (common + own).map { .language($0) } + [.line]
            + all.filter { !common.contains($0) }.map { .language($0) }
    }

    /// "Finnish" in the person's own language.
    package static func name(_ code: String) -> String {
        Locale.current.localizedString(forLanguageCode: code) ?? code
    }

    /// "Finnish (suomi)": the name, and the language's name for itself when that differs.
    package static func label(_ code: String) -> String {
        let own = Locale(identifier: code).localizedString(forLanguageCode: code) ?? ""
        let shown = name(code)
        return own.isEmpty || own.caseInsensitiveCompare(shown) == .orderedSame ? shown : "\(shown) (\(own))"
    }

    /// The three-letter code MPEG-4 audio tracks carry ("fin"); nil when the system has none.
    package static func trackCode(_ code: String) -> String? {
        Locale.LanguageCode(code).identifier(.alpha3)
    }

    /// The language code for what tags and catalogues give: a code in two or three letters
    /// ("fi", "fin", "ger", "es-MX") or a name in English or in the language itself
    /// ("Finnish", "suomi", "español"). Nil when it isn't a language ("und", "zxx", "").
    package static func code(from raw: String?) -> String? {
        guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        let lower = text.lowercased()
        if ["und", "zxx", "mul", "mis", "xx", "unknown"].contains(lower) { return nil }
        if text.count <= 3 || text.contains("-") || text.contains("_"), text.allSatisfy({ $0.isLetter || $0 == "-" || $0 == "_" }) {
            if let base = Locale(identifier: text).language.languageCode {
                let code = base.identifier(.alpha2) ?? base.identifier
                if Locale(identifier: "en").localizedString(forLanguageCode: code) != nil { return code }
            }
        }
        return byName[lower]
    }

    private static let byName: [String: String] = {
        var names: [String: String] = [:]
        let english = Locale(identifier: "en")
        for language in Locale.LanguageCode.isoLanguageCodes {
            let code = language.identifier(.alpha2) ?? language.identifier
            for name in [english.localizedString(forLanguageCode: code),
                         Locale(identifier: code).localizedString(forLanguageCode: code)].compactMap({ $0?.lowercased() })
            where names[name] == nil || code.count == 2 {
                names[name] = code
            }
        }
        return names
    }()
}
