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
}

private struct TaskTypefaceKey: EnvironmentKey {
    static let defaultValue = TaskTypeface.system
}

extension EnvironmentValues {
    var taskTypeface: TaskTypeface {
        get { self[TaskTypefaceKey.self] }
        set { self[TaskTypefaceKey.self] = newValue }
    }
}
