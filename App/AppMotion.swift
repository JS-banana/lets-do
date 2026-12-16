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

    /// Enter and leave from an edge.
    static func slide(from edge: Edge, _ reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: edge).combined(with: .opacity)
    }

    private static let fade = Animation.easeOut(duration: 0.12)
}
