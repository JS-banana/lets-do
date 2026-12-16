import AppKit
import CoreText
import SwiftUI

enum AppAppearance: String {
    case system, light, dark

    static let preference = "AppAppearance"

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum AppTheme: String, CaseIterable, Equatable, Sendable {
    case indigo, warmPaper, pine, dusk, slate

    static let preference = "AppTheme"
    static let defaultTheme = AppTheme.indigo

    var label: String {
        switch self {
        case .indigo: "默认"
        case .warmPaper: "暖纸"
        case .pine: "松雾"
        case .dusk: "暮霞"
        case .slate: "石墨"
        }
    }

    var accent: Color {
        switch self {
        case .indigo: AppStyle.accent
        case .warmPaper: Color(red: 0.71, green: 0.35, blue: 0.18)
        case .pine: Color(red: 0.11, green: 0.48, blue: 0.44)
        case .dusk: Color(red: 0.68, green: 0.24, blue: 0.44)
        case .slate: Color(red: 0.25, green: 0.35, blue: 0.49)
        }
    }

    var secondaryAccent: Color {
        switch self {
        case .indigo: AppStyle.teal
        case .warmPaper: Color(red: 0.34, green: 0.52, blue: 0.32)
        case .pine: Color(red: 0.20, green: 0.47, blue: 0.66)
        case .dusk: Color(red: 0.42, green: 0.38, blue: 0.72)
        case .slate: Color(red: 0.24, green: 0.49, blue: 0.54)
        }
    }

    func scheduleAccent(_ schedule: TaskSchedule) -> Color {
        if case .allDay = schedule { return secondaryAccent }
        return accent
    }

    /// Accent-colored text and tints. In light mode the accent is darkened by a fifth so text stays
    /// above 4.5:1 even on the accent's own hover and selection tint (up to about 14%).
    func accentText(_ scheme: ColorScheme) -> Color {
        guard scheme == .dark else {
            guard let darker = NSColor(accent).blended(withFraction: 0.2, of: .black) else { return accent }
            return Color(nsColor: darker)
        }
        switch self {
        case .indigo: return Color(red: 0.70, green: 0.66, blue: 1.0)
        case .warmPaper: return Color(red: 0.94, green: 0.64, blue: 0.45)
        case .pine: return Color(red: 0.45, green: 0.83, blue: 0.77)
        case .dusk: return Color(red: 0.95, green: 0.62, blue: 0.75)
        case .slate: return Color(red: 0.66, green: 0.77, blue: 0.90)
        }
    }

    func canvas(_ scheme: ColorScheme) -> Color {
        switch (self, scheme) {
        case (.indigo, .dark): Color(red: 0.090, green: 0.100, blue: 0.120)
        case (.indigo, _): Color(red: 0.975, green: 0.975, blue: 0.980)
        case (.warmPaper, .dark): Color(red: 0.114, green: 0.104, blue: 0.097)
        case (.warmPaper, _): Color(red: 0.974, green: 0.960, blue: 0.937)
        case (.pine, .dark): Color(red: 0.086, green: 0.108, blue: 0.106)
        case (.pine, _): Color(red: 0.958, green: 0.976, blue: 0.972)
        case (.dusk, .dark): Color(red: 0.112, green: 0.096, blue: 0.107)
        case (.dusk, _): Color(red: 0.980, green: 0.968, blue: 0.974)
        case (.slate, .dark): Color(red: 0.094, green: 0.100, blue: 0.110)
        case (.slate, _): Color(red: 0.964, green: 0.968, blue: 0.974)
        }
    }

    /// Cards, calendar cells and the quick entry bar. Light surfaces sit between the canvas and
    /// white and keep a little of the theme's tint, so they read as paper rather than bare white.
    func surface(_ scheme: ColorScheme) -> Color {
        switch (self, scheme) {
        case (.indigo, .dark): Color(red: 0.130, green: 0.140, blue: 0.170)
        case (.indigo, _): Color(red: 0.990, green: 0.990, blue: 0.998)
        case (.warmPaper, .dark): Color(red: 0.158, green: 0.146, blue: 0.136)
        case (.warmPaper, _): Color(red: 0.993, green: 0.982, blue: 0.962)
        case (.pine, .dark): Color(red: 0.125, green: 0.153, blue: 0.149)
        case (.pine, _): Color(red: 0.980, green: 0.992, blue: 0.987)
        case (.dusk, .dark): Color(red: 0.156, green: 0.136, blue: 0.149)
        case (.dusk, _): Color(red: 0.995, green: 0.982, blue: 0.987)
        case (.slate, .dark): Color(red: 0.136, green: 0.144, blue: 0.158)
        case (.slate, _): Color(red: 0.982, green: 0.986, blue: 0.993)
        }
    }

    func dotTint(_ scheme: ColorScheme) -> Color {
        switch (self, scheme) {
        case (.warmPaper, .dark): Color(red: 0.92, green: 0.78, blue: 0.64).opacity(0.11)
        case (.warmPaper, _): Color(red: 0.45, green: 0.30, blue: 0.18).opacity(0.15)
        case (_, .dark): accentText(.dark).opacity(0.11)
        case (_, _): accent.opacity(0.135)
        }
    }
}

enum CanvasBackdrop: String, CaseIterable, Equatable, Sendable {
    case plain, glow, dots

    static let preference = "CanvasBackdrop"
    static let defaultBackdrop = CanvasBackdrop.glow

    /// `glow` keeps its stored value; each theme decides what its texture looks like.
    var label: String {
        switch self {
        case .plain: "纯净"
        case .glow: "质感"
        case .dots: "点阵"
        }
    }
}

/// Theme canvas, its texture and the optional dot grid. Only the workspace canvas is textured;
/// rows, the entry bar and calendar cells keep their plain surfaces.
struct WorkspaceCanvasBackground: View {
    var theme: AppTheme
    var backdrop: CanvasBackdrop
    var compact = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            theme.canvas(colorScheme)
            if backdrop != .plain {
                texture
            }
            if backdrop == .dots {
                dotGridOverlay
            }
        }
        .compositingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var texture: some View {
        let dark = colorScheme == .dark
        let factor: Double = backdrop == .dots ? 0.55 : 1.0
        switch theme {
        case .indigo:
            glow(top: theme.accent, opacity: (dark ? 0.12 : 0.068) * factor,
                 bottom: theme.secondaryAccent, opacity: (dark ? 0.065 : 0.040) * factor)
        case .warmPaper:
            let warm = Color(red: 0.86, green: 0.58, blue: 0.30)
            glow(top: warm, opacity: (dark ? 0.06 : 0.07) * factor,
                 bottom: warm, opacity: (dark ? 0.035 : 0.045) * factor)
            grain(.fiber, opacity: dark ? 0.06 : 0.085)
        case .pine:
            LinearGradient(
                stops: [
                    .init(color: theme.secondaryAccent.opacity((dark ? 0.10 : 0.075) * factor), location: 0),
                    .init(color: theme.accent.opacity((dark ? 0.035 : 0.025) * factor), location: 0.45),
                    .init(color: .clear, location: 0.8)
                ],
                startPoint: .top, endPoint: .bottom
            )
            grain(.fine, opacity: dark ? 0.04 : 0.06)
        case .dusk:
            let ember = Color(red: 0.93, green: 0.48, blue: 0.32)
            let sky = Color(red: 0.42, green: 0.44, blue: 0.80)
            LinearGradient(
                stops: [
                    .init(color: sky.opacity((dark ? 0.07 : 0.05) * factor), location: 0),
                    .init(color: .clear, location: 0.45),
                    .init(color: theme.accent.opacity((dark ? 0.04 : 0.03) * factor), location: 0.72),
                    .init(color: ember.opacity((dark ? 0.10 : 0.085) * factor), location: 1)
                ],
                startPoint: .top, endPoint: .bottom
            )
        case .slate:
            grain(.fine, opacity: dark ? 0.05 : 0.075)
        }
    }

    private func glow(top: Color, opacity topOpacity: Double, bottom: Color, opacity bottomOpacity: Double) -> some View {
        GeometryReader { proxy in
            let maxDimension = max(proxy.size.width, proxy.size.height)
            ZStack {
                RadialGradient(
                    colors: [top.opacity(topOpacity), .clear],
                    center: UnitPoint(x: 0.82, y: -0.08),
                    startRadius: 0,
                    endRadius: max(120, maxDimension * (compact ? 0.95 : 0.68))
                )
                RadialGradient(
                    colors: [bottom.opacity(bottomOpacity), .clear],
                    center: UnitPoint(x: 0.18, y: 1.05),
                    startRadius: 0,
                    endRadius: max(100, maxDimension * (compact ? 0.8 : 0.55))
                )
            }
        }
    }

    /// Light mode darkens with multiply; dark mode lifts with screen at a lower strength so the
    /// canvas does not turn muddy.
    private func grain(_ kind: CanvasGrain, opacity: Double) -> some View {
        Image(decorative: kind.tile(dark: colorScheme == .dark), scale: CanvasGrain.scale)
            .resizable(resizingMode: .tile)
            .blendMode(colorScheme == .dark ? .screen : .multiply)
            .opacity(opacity)
    }

    private var dotGridOverlay: some View {
        let step: CGFloat = compact ? 14 : 22
        let diameter: CGFloat = compact ? 1.25 : 1.5
        let color = theme.dotTint(colorScheme)
        return Canvas(opaque: false, rendersAsynchronously: false) { context, size in
            let cols = Int(ceil(size.width / step))
            let rows = Int(ceil(size.height / step))
            var path = Path()
            for row in 0...rows {
                let y = CGFloat(row) * step + step * 0.5
                for col in 0...cols {
                    let x = CGFloat(col) * step + step * 0.5
                    path.addEllipse(in: CGRect(x: x - diameter * 0.5, y: y - diameter * 0.5, width: diameter, height: diameter))
                }
            }
            context.fill(path, with: .color(color))
        }
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .white.opacity(0.35), location: 0),
                    .init(color: .white, location: 0.14),
                    .init(color: .white, location: 0.86),
                    .init(color: .white.opacity(0.45), location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}

/// Procedural grain tiles, generated on first use with a fixed seed and tiled by Core Animation,
/// so the canvas never draws grain per frame and no image assets are shipped.
///
/// Each tile is an intensity map of sparse specks (and, for paper, short fibers). Light mode
/// multiplies the inverted map, dark mode screens the map itself. Sparse specks give visible grain
/// while shifting the average canvas color far less than uniform noise would.
enum CanvasGrain {
    case fine, fiber

    static let scale: CGFloat = 2

    func tile(dark: Bool) -> CGImage {
        switch (self, dark) {
        case (.fine, false): Self.fineLight
        case (.fine, true): Self.fineDark
        case (.fiber, false): Self.fiberLight
        case (.fiber, true): Self.fiberDark
        }
    }

    private static let fineMap = intensityMap(seed: 0x5EED_0001, fibers: 0)
    private static let fiberMap = intensityMap(seed: 0x5EED_0002, fibers: 360)
    private static let fineLight = image(fineMap, inverted: true)
    private static let fineDark = image(fineMap, inverted: false)
    private static let fiberLight = image(fiberMap, inverted: true)
    private static let fiberDark = image(fiberMap, inverted: false)

    private static let pixels = 512

    private static func intensityMap(seed: UInt64, fibers: Int) -> [UInt8] {
        var rng = SplitMix64(seed: seed)
        let size = pixels
        var map = [UInt8](repeating: 0, count: size * size)
        for index in map.indices {
            let speck = rng.unit() < 0.16
            let value = speck ? 0.3 + rng.unit() * 0.7 : rng.unit() * 0.08
            map[index] = UInt8(value * 255)
        }
        guard fibers > 0 else { return map }
        map.withUnsafeMutableBytes { bytes in
            let context = CGContext(
                data: bytes.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            )!
            let extent = CGFloat(size)
            context.setLineCap(.round)
            for _ in 0..<fibers {
                let start = CGPoint(x: rng.unit() * extent, y: rng.unit() * extent)
                let angle = rng.unit() * .pi * 2
                let length = 10 + rng.unit() * 36
                let bend = (rng.unit() - 0.5) * length * 0.6
                let end = CGPoint(x: start.x + cos(angle) * length, y: start.y + sin(angle) * length)
                let control = CGPoint(x: (start.x + end.x) / 2 - sin(angle) * bend,
                                      y: (start.y + end.y) / 2 + cos(angle) * bend)
                context.setStrokeColor(gray: 1, alpha: 0.15 + rng.unit() * 0.25)
                context.setLineWidth(0.7 + rng.unit() * 0.9)
                // Repeat across the edges so strands wrap and the tile has no seams.
                for dx in [-extent, 0, extent] {
                    for dy in [-extent, 0, extent] {
                        context.move(to: CGPoint(x: start.x + dx, y: start.y + dy))
                        context.addQuadCurve(to: CGPoint(x: end.x + dx, y: end.y + dy),
                                             control: CGPoint(x: control.x + dx, y: control.y + dy))
                    }
                }
                context.strokePath()
            }
        }
        return map
    }

    private static func image(_ map: [UInt8], inverted: Bool) -> CGImage {
        let bytes = inverted ? map.map { 255 - $0 } : map
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(
            width: pixels, height: pixels, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: pixels,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!
    }
}

private struct SplitMix64 {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Uniform value in [0, 1).
    mutating func unit() -> CGFloat {
        CGFloat(next() >> 11) / CGFloat(1 << 53)
    }
}

/// The stored family still uses the original key. Existing Xiaolai users start
/// with titles only, and switching back to System never discards the chosen scope.
struct TaskTypeface: Equatable, Sendable {
    enum Family: String {
        case system
        case handwriting = "xiaolai"
    }

    enum Scope: String, CaseIterable {
        case titles, content, workspace

        var label: String {
            switch self {
            case .titles: "仅标题"
            case .content: "标题和正文"
            case .workspace: "标题、正文和导航"
            }
        }
    }

    static let preference = "TaskTitleTypeface"
    static let scopePreference = "XiaolaiScope"
    static let defaultFamily = Family.handwriting
    static let system = TaskTypeface(family: .system)
    let family: Family
    let scope: Scope

    init(family: Family, scope: Scope = .titles) {
        self.family = family
        self.scope = scope
    }

    // Record the initial scope once so switching families and relaunching preserves it.
    // Older installations with a family but no scope keep their titles-only behavior.
    static func preparePreferences(in defaults: UserDefaults) {
        guard defaults.object(forKey: preference) == nil, defaults.object(forKey: scopePreference) == nil else { return }
        defaults.set(Scope.workspace.rawValue, forKey: scopePreference)
    }
}

@MainActor
extension TaskTypeface {
    static let handwritingDescriptor = loadHandwriting(in: .main)

    // Bind to the packaged files even if a different version is installed.
    // Both contain Latin glyphs, so put Excalifont first and let Core Text
    // select Xiaolai for Chinese and the system fallback for emoji.
    static func loadHandwriting(in bundle: Bundle) -> NSFontDescriptor? {
        func descriptor(_ name: String, _ ext: String) -> NSFontDescriptor? {
            guard let url = bundle.url(forResource: name, withExtension: ext),
                  let faces = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
                  let face = faces.first else { return nil }
            return face as NSFontDescriptor
        }
        guard let latin = descriptor("Excalifont-Regular", "woff2"),
              let chinese = descriptor("Xiaolai-Regular", "ttf") else { return nil }
        return latin.addingAttributes([.cascadeList: [chinese]])
    }

    private var descriptor: NSFontDescriptor? {
        family == .handwriting ? Self.handwritingDescriptor : nil
    }

    var usesHandwritingInNotes: Bool { descriptor != nil && scope != .titles }
    var usesHandwritingInNavigation: Bool { descriptor != nil && scope == .workspace }

    private func handwriting(size: CGFloat) -> NSFont? {
        descriptor.flatMap { NSFont(descriptor: $0, size: size) }
    }

    func title(size: CGFloat = 14) -> Font {
        guard let font = handwriting(size: size + 1) else { return .system(size: size) }
        return Font(font as CTFont)
    }

    func note(size: CGFloat = 14, fallback: Font = .body) -> Font {
        guard usesHandwritingInNotes, let font = handwriting(size: size + 1) else { return fallback }
        return Font(font as CTFont)
    }

    func navigation(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        guard usesHandwritingInNavigation, let font = handwriting(size: size + 1) else {
            return .system(size: size, weight: weight)
        }
        return Font(font as CTFont).weight(weight)
    }

    var editorTitle: NSFont {
        handwriting(size: 20) ?? .systemFont(ofSize: 18, weight: .semibold)
    }

    func editorBody(bold: Bool = false) -> NSFont {
        if usesHandwritingInNotes, let font = handwriting(size: 15) { return font }
        return .systemFont(ofSize: 14, weight: bold ? .bold : .regular)
    }

    /// Both handwriting faces have one weight. Negative stroke fills and slightly thickens the
    /// glyphs. Only the existing body-relative bold spans are saved.
    func strokeWidth(bold: Bool) -> CGFloat {
        usesHandwritingInNotes && bold ? -2.5 : 0
    }

    /// Excalifont's deeper descender shifts cascaded Xiaolai glyphs upward inside single-line
    /// vertically centered controls. Offset optically only when handwriting is active.
    func singleLineOpticalOffset(size: CGFloat = 14) -> CGFloat {
        guard descriptor != nil else { return 0 }
        return round((size + 1) * 0.115 * 2) / 2
    }
}

private struct TaskTypefaceKey: EnvironmentKey {
    static let defaultValue = TaskTypeface.system
}

private struct AppThemeKey: EnvironmentKey {
    static let defaultValue = AppTheme.defaultTheme
}

private struct CanvasBackdropKey: EnvironmentKey {
    static let defaultValue = CanvasBackdrop.defaultBackdrop
}

extension EnvironmentValues {
    var taskTypeface: TaskTypeface {
        get { self[TaskTypefaceKey.self] }
        set { self[TaskTypefaceKey.self] = newValue }
    }

    var appTheme: AppTheme {
        get { self[AppThemeKey.self] }
        set { self[AppThemeKey.self] = newValue }
    }

    var canvasBackdrop: CanvasBackdrop {
        get { self[CanvasBackdropKey.self] }
        set { self[CanvasBackdropKey.self] = newValue }
    }
}
