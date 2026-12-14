import Foundation

/// What the player bar's position slider does with a new value. While it is dragged, only the
/// knob moves and the player seeks once when the drag ends, so audio doesn't stutter through
/// every point on the way. A change with no drag (arrow keys, VoiceOver's adjust) seeks at once.
package struct Scrubbing: Sendable {
    /// Where the knob is while it is dragged; nil when the player's own position is shown.
    package private(set) var dragging: Double?
    private var editing = false

    package init() {}

    /// The slider moved to `value`; returns where to seek now, if anywhere.
    package mutating func set(_ value: Double) -> Double? {
        guard editing else { return value }
        dragging = value
        return nil
    }

    /// A drag began or ended; returns where to seek when it ended after moving the knob.
    package mutating func editingChanged(_ editing: Bool) -> Double? {
        self.editing = editing
        guard !editing else { return nil }
        defer { dragging = nil }
        return dragging
    }
}
