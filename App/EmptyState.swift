import SwiftUI

/// Empty pages and lists share one illustration: the page's symbol on a faint theme-colored
/// blob with a few drifting dots. The symbol moves once when it appears and again on hover,
/// never in a loop. Reduce Motion keeps every part still.
struct EmptyState<Actions: View>: View {
    enum Motion { case bounce, drop, breathe, wiggle, swing }

    let symbol: String
    var motion = Motion.bounce
    let title: String
    let message: String
    /// Small stars instead of dots, for a page whose work is done.
    var sparkles = false
    /// The calendar lists use a smaller version inside their drawer.
    var compact = false
    @ViewBuilder var actions: Actions

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appTheme) private var theme
    @Environment(\.taskTypeface) private var typeface
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var trigger = 0

    var body: some View {
        VStack(spacing: compact ? 10 : 14) {
            illustration
            VStack(spacing: 5) {
                Text(title)
                    .font(typeface.navigation(size: compact ? 14 : 17, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(message)
                    .font(compact ? .callout : .body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            actions
        }
        .frame(maxWidth: 360)
        .accessibilityElement(children: .contain)
        .task(id: symbol) {
            // Wait for the page crossfade so the motion is seen.
            guard (try? await Task.sleep(for: .milliseconds(220))) != nil else { return }
            play()
        }
    }

    private var size: CGFloat { compact ? 28 : 40 }

    private func play() {
        if !reduceMotion { trigger += 1 }
    }

    private var illustration: some View {
        let accent = theme.accentText(colorScheme)
        let dark = colorScheme == .dark
        return ZStack {
            EmptyStateBlob()
                .fill(theme.accent.opacity(dark ? 0.20 : 0.10))
                .frame(width: size * 2.15, height: size * 1.85)
            ForEach(Self.dots.indices, id: \.self) { index in
                let dot = Self.dots[index]
                Group {
                    if sparkles {
                        Image(systemName: "sparkle")
                            .font(.system(size: dot.diameter * 1.7, weight: .medium))
                            .symbolEffect(.bounce, value: trigger)
                    } else {
                        Circle().frame(width: dot.diameter, height: dot.diameter)
                    }
                }
                .foregroundStyle(accent.opacity(sparkles ? 0.8 : (dark ? 0.5 : 0.38)))
                .modifier(Drift(period: dot.period, active: !reduceMotion))
                .offset(x: dot.x * size, y: dot.y * size)
            }
            symbolImage(accent)
        }
        .frame(width: size * 2.7, height: size * 2.2)
        .contentShape(Rectangle())
        .onHover { if $0 { play() } }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func symbolImage(_ accent: Color) -> some View {
        let image = Image(systemName: symbol)
            .font(.system(size: size, weight: .light))
            .foregroundStyle(accent)
        switch motion {
        case .bounce: image.symbolEffect(.bounce, value: trigger)
        case .drop: image.symbolEffect(.bounce.down, value: trigger)
        case .breathe:
            if #available(macOS 15.0, *) { image.symbolEffect(.breathe, value: trigger) }
            else { image.symbolEffect(.bounce, value: trigger) }
        case .wiggle:
            if #available(macOS 15.0, *) { image.symbolEffect(.wiggle, value: trigger) }
            else { image.symbolEffect(.bounce, value: trigger) }
        case .swing:
            if #available(macOS 15.0, *) { image.symbolEffect(.wiggle.clockwise, value: trigger) }
            else { image.symbolEffect(.bounce, value: trigger) }
        }
    }

    /// Positions are in units of the symbol size from its center.
    private static var dots: [(x: CGFloat, y: CGFloat, diameter: CGFloat, period: Double)] {
        [(-1.08, -0.52, 6, 2.6), (1.02, -0.74, 4.5, 3.1), (0.9, 0.72, 5.5, 2.8)]
    }
}

extension EmptyState where Actions == EmptyView {
    init(symbol: String, motion: Motion = .bounce, title: String, message: String,
         sparkles: Bool = false, compact: Bool = false) {
        self.init(symbol: symbol, motion: motion, title: title, message: message,
                  sparkles: sparkles, compact: compact) { EmptyView() }
    }
}

/// A slow vertical drift that never stops while the view is shown.
private struct Drift: ViewModifier {
    let period: Double
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.phaseAnimator([false, true]) { view, up in
                view.offset(y: up ? -3 : 3)
            } animation: { _ in .easeInOut(duration: period) }
        } else {
            content
        }
    }
}

private struct EmptyStateBlob: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        var path = Path()
        path.move(to: point(0.50, 0.02))
        path.addCurve(to: point(0.97, 0.42), control1: point(0.78, 0.00), control2: point(0.99, 0.18))
        path.addCurve(to: point(0.58, 0.97), control1: point(0.95, 0.70), control2: point(0.82, 0.95))
        path.addCurve(to: point(0.06, 0.66), control1: point(0.33, 0.99), control2: point(0.10, 0.88))
        path.addCurve(to: point(0.50, 0.02), control1: point(0.01, 0.38), control2: point(0.22, 0.04))
        path.closeSubpath()
        return path
    }
}
