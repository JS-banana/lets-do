import SwiftUI

/// Shared motion levels. Every level takes the system Reduce Motion setting: hover feedback and
/// changes that move or reflow content update immediately, in-place changes keep a short fade,
/// and directional transitions fade in place. Views should use these instead of writing
/// durations or `.move` transitions directly.
enum AppMotion {
    /// Pointer hover highlights.
    static func hover(_ reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.14)
    }

    /// In-place changes: selection, focus, color, and controls appearing or disappearing.
    static func state(_ reduceMotion: Bool) -> Animation {
        reduceMotion ? fade : .snappy(duration: 0.22)
    }

    /// Changes that move or reflow content: drawers, list rows collapsing, page changes.
    static func layout(_ reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .smooth(duration: 0.28)
    }

    static func searchOffset(entered: Bool, reduceMotion: Bool) -> CGFloat {
        entered || reduceMotion ? 0 : -6
    }

    /// Enter and leave from an edge.
    static func slide(from edge: Edge, _ reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: edge).combined(with: .opacity)
    }

    /// The incoming page drifts in from the direction of travel while the outgoing page only fades,
    /// so the removal never depends on which way the user moved.
    static func page(forward: Bool, _ reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(insertion: .offset(x: forward ? 36 : -36).combined(with: .opacity), removal: .opacity)
    }

    private static let fade = Animation.easeOut(duration: 0.12)
}

/// Shows its content as a new page whenever `key` changes, such as the visible month or week.
/// Keys must sort in time order; a later key pages forward.
struct PagedContent<Content: View>: View {
    let key: String
    @ViewBuilder var content: Content
    @State private var shownKey: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // `shownKey` still holds the previous page while the new one is inserted.
        let forward = key >= (shownKey ?? key)
        ZStack {
            content
                .id(key)
                .transition(AppMotion.page(forward: forward, reduceMotion))
        }
        .clipped()
        .animation(AppMotion.layout(reduceMotion), value: key)
        .onChange(of: key, initial: true) { _, new in shownKey = new }
    }
}
