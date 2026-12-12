import AppKit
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
struct TaskTypeface: Equatable {
    enum Family: String {
        case system, xiaolai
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
    static let xiaolaiName = ["Xiaolai", "Xiaolai-Regular"].first { NSFont(name: $0, size: 14) != nil }
    static let system = TaskTypeface(family: .system)

    private let name: String?
    let scope: Scope

    init(family: Family, scope: Scope = .titles, installedName: String? = Self.xiaolaiName) {
        name = family == .xiaolai ? installedName : nil
        self.scope = scope
    }

    var usesHandwritingInNotes: Bool { name != nil && scope != .titles }
    var usesHandwritingInNavigation: Bool { name != nil && scope == .workspace }

    func title(size: CGFloat = 14) -> Font {
        guard let name else { return .system(size: size) }
        return .custom(name, size: size + 1, relativeTo: .body)
    }

    func note(size: CGFloat = 14, fallback: Font = .body) -> Font {
        guard usesHandwritingInNotes, let name else { return fallback }
        return .custom(name, size: size + 1, relativeTo: .body)
    }

    func navigation(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        guard usesHandwritingInNavigation, let name else { return .system(size: size, weight: weight) }
        return .custom(name, size: size + 1, relativeTo: .body).weight(weight)
    }

    var editorTitle: NSFont {
        if let name, let font = NSFont(name: name, size: 20) { return font }
        return .systemFont(ofSize: 18, weight: .semibold)
    }

    func editorBody(bold: Bool = false) -> NSFont {
        if usesHandwritingInNotes, let name, let font = NSFont(name: name, size: 15) { return font }
        return .systemFont(ofSize: 14, weight: bold ? .bold : .regular)
    }

    /// Xiaolai has one weight. Negative stroke fills and slightly thickens the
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
