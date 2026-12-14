import SwiftUI

/// The smallest a control may be to click: 20 pt each way, the Mac's minimum.
enum ClickTarget {
    static let minimum: CGFloat = 20
}

extension View {
    /// Room to click around something small (a link's text, a little symbol), without drawing
    /// it any bigger. Goes on a button's label, which is what a click is tested against.
    func clickTarget() -> some View {
        frame(minWidth: ClickTarget.minimum, minHeight: ClickTarget.minimum).contentShape(.rect)
    }
}

/// A link in a line of text ("Find", "Other Matches…"): tinted words with room to click. The
/// system's link and borderless buttons are only as tall as their text, 14 pt at the small size.
struct LinkTargetStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Link(configuration: configuration) }

    private struct Link: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .foregroundStyle(isEnabled ? AnyShapeStyle(.linkText) : AnyShapeStyle(.tertiary))
                .opacity(configuration.isPressed ? 0.55 : 1)
                .clickTarget()
        }
    }
}

extension ButtonStyle where Self == LinkTargetStyle {
    static var linkTarget: LinkTargetStyle { LinkTargetStyle() }
}

extension Font {
    /// Second lines people read to decide or act on (a card's series and chapters, a result's
    /// author and year, a sheet's explanation): 11 pt. `.caption`, the Mac's 10 pt minimum, is
    /// left for footnotes and the toolbar's status display.
    static let detail: Font = .subheadline
}
