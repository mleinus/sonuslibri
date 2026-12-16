import SwiftUI

/// Keeps its content's size while a side panel slides open or shut, and lays it out once when
/// the panel has stopped: a grid of books laid out anew at every step of the slide is too much
/// work for the slide to stay smooth. While the person drags an edge the content follows along.
struct HeldStill<Content: View>: View {
    @ViewBuilder let content: Content
    /// The size the content is laid out in; nil until there is one.
    @ViewState private var held: CGSize?
    @ViewState private var settling: Task<Void, Never>?

    /// Longer than a step of the slide, too short to be seen as a wait after it.
    private static var pause: Duration { .milliseconds(50) }

    var body: some View {
        // Over a clear view, so that the size held is never one the window has to keep to.
        Color.clear
            .overlay(alignment: .topLeading) {
                content.frame(width: held?.width, height: held?.height)
            }
            .clipped()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                settling?.cancel()
                guard held != nil, !Self.follows(mouseDown: NSEvent.pressedMouseButtons != 0) else { return held = size }
                settling = Task {
                    guard (try? await Task.sleep(for: Self.pause)) != nil else { return }
                    held = size
                }
            }
    }

    /// Whether a new size is taken at once: with the mouse down an edge is being dragged;
    /// without, a panel is sliding.
    nonisolated static func follows(mouseDown: Bool) -> Bool { mouseDown }
}
