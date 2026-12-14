import SwiftUI
import AppKit

/// Text colours that keep small text readable: at least 4.5:1 against the window in light and
/// in dark. The system's own orange and green are 2.3:1 and 2.2:1 on white, its secondary grey
/// 3.95:1 and its accent blue 4.0:1: fine for a symbol with a shape, too faint for 11 pt words.
enum TextColour {
    struct RGB: Equatable {
        var r, g, b: Double
        init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
    }

    /// A colour with a value for each appearance.
    struct Pair {
        let light, dark: RGB

        var color: Color {
            Color(nsColor: NSColor(name: nil) { appearance in
                let c = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
                return NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 1)
            })
        }
    }

    /// Something is missing or differs. Dark is the system's orange, which is strong enough there.
    static let warning = Pair(light: RGB(0.70, 0.32, 0.0), dark: RGB(1.0, 0.573, 0.188))
    /// Something is done. Dark is the system's green.
    static let done = Pair(light: RGB(0.07, 0.45, 0.17), dark: RGB(0.188, 0.82, 0.345))
    /// Something went wrong. Dark is the system's red.
    static let problem = Pair(light: RGB(0.78, 0.10, 0.10), dark: RGB(1.0, 0.26, 0.27))

    /// How much of the primary text colour a second line keeps. The system's secondary keeps
    /// less (3.95:1 on white).
    nonisolated static let secondaryStrength = 0.76
    /// The primary text colour's own strength over what is under it.
    private static let primaryStrength = 0.85

    /// What a second line comes out as on `background`: black ink (0) in light, white (1) in dark.
    static func secondary(on background: RGB, ink: Double) -> RGB {
        let a = primaryStrength * secondaryStrength
        return RGB(ink * a + background.r * (1 - a), ink * a + background.g * (1 - a), ink * a + background.b * (1 - a))
    }

    /// The contrast ratio of two colours (WCAG's relative luminance), 1 to 21.
    static func contrast(_ a: RGB, _ b: RGB) -> Double {
        func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        func luminance(_ c: RGB) -> Double { 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b) }
        let x = luminance(a), y = luminance(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}

/// Second lines: the primary text colour, lighter. Like `.secondary` it follows what it is on
/// (white on a selected row), which a fixed grey wouldn't.
struct SecondaryText: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
        HierarchicalShapeStyle.primary.opacity(TextColour.secondaryStrength)
    }
}

extension ShapeStyle where Self == SecondaryText {
    static var secondaryText: SecondaryText { SecondaryText() }
}

extension ShapeStyle where Self == Color {
    static var warningText: Color { TextColour.warning.color }
    static var doneText: Color { TextColour.done.color }
    static var problemText: Color { TextColour.problem.color }
    /// Words that are a link: the system's link colour (5.3:1 on white), not the accent (4.0:1).
    static var linkText: Color { Color(nsColor: .linkColor) }
}
