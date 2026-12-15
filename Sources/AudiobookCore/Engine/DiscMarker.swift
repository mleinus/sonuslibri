import Foundation

/// The disc marker in an album or folder name: "CD 3", "CD03", "Disc 2 of 12", "Levy 4",
/// "Skiva 1 av 9", "(Disk 1)", in the languages disc sets are labelled in. One word list and
/// one number rule for the disc lookup's titles and for folder and file names.
package enum DiscMarker {
    private static let word = #"(?<![[:alpha:]])(?:cd|disc|disk|disque|disco|levy|skiva|platte)"#
    private static let number = #"[\s._#-]*(\d{1,3})(?:\s*(?:of|/|av|de|von|z)\s*(\d{1,3}))?(?!\d)"#
    /// Anywhere in the text: folder names put it first, last or in the middle.
    private static let anywhere = try! NSRegularExpression(pattern: word + number, options: .caseInsensitive)
    /// Last in the text, with the separators and brackets before and around it ("Saga, CD 3",
    /// "Book (Disc 2 of 9)"), and a full stop after it ("Book CD02."), as album titles carry it.
    private static let atEnd = try! NSRegularExpression(pattern: #"[\s,:;\-–]*[\(\[]?\s*"# + word + number + #"\s*[\)\]]?\.?\s*$"#,
                                                         options: .caseInsensitive)

    package struct Found {
        /// The marker, and with `last` the separators and brackets around it.
        package var range: Range<String.Index>
        package var number: Int
        package var count: Int?
    }

    /// The marker in `text`: only at its end when `last`, else the first anywhere in it.
    package static func find(in text: String, last: Bool) -> Found? {
        let re = last ? atEnd : anywhere
        guard let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(m.range, in: text),
              let n = Range(m.range(at: 1), in: text).flatMap({ Int(text[$0]) }) else { return nil }
        return Found(range: range, number: n, count: Range(m.range(at: 2), in: text).flatMap { Int(text[$0]) })
    }
}
