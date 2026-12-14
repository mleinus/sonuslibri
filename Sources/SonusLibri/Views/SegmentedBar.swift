import SwiftUI

/// The app's bar of choices that switch one thing between a few views or modes (Authors /
/// Series / Readers, Audiobook / Music): one row with rounded ends, sunk into the window, in
/// which the chosen segment is a raised piece that slides to the next choice. No Liquid Glass:
/// the bar sits in the content, and glass is for the toolbar above it.
///
/// The system's segmented picker has no hover and no colours of its own per segment, so this
/// draws its own. VoiceOver reads it as a group named by `title` whose chosen button is
/// "selected"; the keyboard works as on the system's (Tab to the bar, arrows to choose).
struct SegmentedBar<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(value: Value, title: String)]
    /// Segments shown as a symbol, their title kept for VoiceOver and the tooltip.
    var symbols: [Value: String] = [:]
    /// Segments with a symbol before their title.
    var icons: [Value: String] = [:]
    /// Segments with a colour of their own: the chosen one's piece, text and symbol take it, and
    /// the others' text and symbol take it under the pointer (Run green, Pause orange, Clear red).
    var tints: [Value: Color] = [:]
    /// Segments that can't be chosen now.
    var unavailable: Set<Value> = []
    /// Segments that do something rather than stay chosen (Clear): the arrow keys pass them by.
    var momentary: Set<Value> = []

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Namespace private var segments
    @ViewState private var hovered: Value?

    init(_ title: String, selection: Binding<Value>, options: [(value: Value, title: String)]) {
        self.title = title
        _selection = selection
        self.options = options
    }

    var body: some View {
        EqualWidths {
            ForEach(options, id: \.value) { option in
                Button { choose(option.value) } label: {
                    // Sized by the heavier text, so choosing a segment doesn't change widths.
                    Group {
                        if let symbol = symbols[option.value] {
                            Image(systemName: symbol).accessibilityLabel(option.title).help(option.title)
                        } else {
                            HStack(spacing: 5) {
                                if let icon = icons[option.value] { Image(systemName: icon).imageScale(.small).accessibilityHidden(true) }
                                ZStack {
                                    Text(option.title).fontWeight(.semibold).hidden()
                                    Text(option.title).fontWeight(option.value == selection ? .semibold : .regular)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, symbols[option.value] == nil ? 14 : 10)
                    .frame(maxWidth: .infinity, minHeight: Self.height - 2 * Self.inset)
                    .contentShape(Capsule())
                }
                .buttonStyle(SegmentStyle(chosen: option.value == selection, hovered: option.value == hovered, tint: tints[option.value]))
                .disabled(unavailable.contains(option.value))
                .matchedGeometryEffect(id: option.value, in: segments)
                .accessibilityAddTraits(option.value == selection ? .isSelected : [])
                .onHover { inside in
                    if inside { hovered = option.value } else if hovered == option.value { hovered = nil }
                }
            }
        }
        .background {
            // The raised piece: a plain fill. Glass is the toolbar's; this bar sits in the content.
            Capsule()
                .fill(raisedFill)
                .overlay(Capsule().strokeBorder(.separator, lineWidth: 0.5))
                .shadow(color: .black.opacity(scheme == .dark ? 0.45 : 0.18), radius: 2, y: 1)
                .matchedGeometryEffect(id: selection, in: segments, isSource: false)
        }
        .padding(Self.inset)
        .background {
            // The track's sunken edge, drawn as a soft line inside it. A shape style's inner
            // shadow looks the same but took some 220 MB of graphics memory when the window opened.
            Capsule().fill(Color.primary.opacity(0.08))
                .overlay {
                    Capsule().stroke(Color.black.opacity(scheme == .dark ? 0.5 : 0.16), lineWidth: 1)
                        .blur(radius: 1.5).offset(y: 1)
                }
                .clipShape(Capsule())
        }
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.06)))
        .fixedSize()
        .opacity(isEnabled ? 1 : 0.45)
        .contentShape(.focusEffect, Capsule())
        .focusable(interactions: .activate)
        .onMoveCommand { direction in
            let forward: MoveCommandDirection = layoutDirection == .rightToLeft ? .left : .right
            let back: MoveCommandDirection = layoutDirection == .rightToLeft ? .right : .left
            let stays = options.map(\.value).filter { !momentary.contains($0) && !unavailable.contains($0) }
            guard let now = stays.firstIndex(of: selection) else { return }
            if direction == forward, now + 1 < stays.count { choose(stays[now + 1]) }
            if direction == back, now > 0 { choose(stays[now - 1]) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private static var height: CGFloat { 28 }
    private static var inset: CGFloat { 2 }

    /// The raised piece's fill: the system's control colour, which is right in both appearances
    /// and with Increase Contrast, a little stronger under the pointer.
    private var raisedFill: Color {
        let over = hovered == selection
        // A segment with a colour of its own gives the piece a gentle hue of it.
        if let tint = tints[selection] { return tint.opacity(over ? 0.38 : 0.3) }
        return Color(nsColor: .controlColor).opacity(over ? 1 : 0.85)
    }

    private func choose(_ value: Value) {
        guard value != selection else { return }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { selection = value }
    }
}

extension SegmentedBar {
    /// The bar with one of its looks set, for building it in a chain.
    func with<T>(_ look: WritableKeyPath<SegmentedBar, T>, _ value: T) -> SegmentedBar {
        var bar = self
        bar[keyPath: look] = value
        return bar
    }
}

extension SegmentedBar where Value: CaseIterable & Identifiable, Value.AllCases: RandomAccessCollection {
    /// A segment for every case of the type, named by `name`.
    init(_ title: String, selection: Binding<Value>, symbols: [Value: String] = [:], name: (Value) -> String) {
        self.init(title, selection: selection, options: Value.allCases.map { ($0, name($0)) })
        self.symbols = symbols
    }
}

/// One segment: the chosen one has the raised piece behind it; the others lighten under the
/// pointer and darken while pressed. With a colour of its own, a segment's text and symbol
/// take it when chosen or under the pointer, and the pointer leaves a gentle hue of it.
private struct SegmentStyle: ButtonStyle {
    let chosen: Bool
    let hovered: Bool
    var tint: Color?
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let lit = isEnabled && (chosen || hovered)
        return configuration.label
            .foregroundStyle(lit ? AnyShapeStyle(tint ?? .primary) : AnyShapeStyle(isEnabled ? .secondary : .tertiary))
            .background {
                if !chosen, isEnabled {
                    Capsule().fill((tint ?? .primary).opacity(configuration.isPressed ? (tint == nil ? 0.12 : 0.24) : hovered ? (tint == nil ? 0.06 : 0.14) : 0))
                }
            }
            .animation(.easeOut(duration: 0.12), value: hovered)
            .focusable(false)
    }
}

/// Lays its views out in a row, each as wide as the widest, as a segmented control does.
private struct EqualWidths: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let width = sizes.map(\.width).max() ?? 0
        return CGSize(width: width * CGFloat(subviews.count), height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let width = bounds.width / CGFloat(subviews.count)
        for (i, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + CGFloat(i) * width, y: bounds.minY),
                          proposal: ProposedViewSize(width: width, height: bounds.height))
        }
    }
}
