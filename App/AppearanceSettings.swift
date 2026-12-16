import AppKit
import SwiftUI

struct AppearanceSettings: View {
    @AppStorage(AppAppearance.preference) private var appearance = AppAppearance.system
    @AppStorage(AppTheme.preference) private var theme = AppTheme.defaultTheme
    @AppStorage(CanvasBackdrop.preference) private var backdrop = CanvasBackdrop.defaultBackdrop
    @AppStorage(TaskTypeface.preference) private var fontFamily = TaskTypeface.defaultFamily
    @AppStorage(TaskTypeface.scopePreference) private var fontScope = TaskTypeface.Scope.titles
    private let available = TaskTypeface.handwritingDescriptor != nil

    var body: some View {
        VStack(spacing: 0) {
            AppearancePreview(
                typeface: TaskTypeface(family: fontFamily, scope: fontScope),
                theme: theme,
                backdrop: backdrop
            )
            .padding(.horizontal, 20).padding(.top, 18)
            Form {
                Section("外观") {
                    choice("显示模式", id: "appearanceMode", selection: $appearance,
                           options: [("跟随系统", .system), ("浅色", .light), ("深色", .dark)])
                    row("主题") {
                        ThemeSwatchPicker(selection: $theme)
                            .frame(width: 390, height: 28)
                    }
                    choice("画布", id: "canvasBackdrop", selection: $backdrop,
                           options: CanvasBackdrop.allCases.map { ($0.label, $0) })
                }
                Section {
                    choice("字体", id: "taskFontFamily", selection: $fontFamily,
                           options: [("系统字体", .system), ("手写体", .handwriting)],
                           unavailable: available ? nil : .handwriting)
                    if fontFamily == .handwriting && available {
                        choice("应用范围", id: "handwritingScope", selection: $fontScope,
                               options: TaskTypeface.Scope.allCases.map { ($0.label, $0) })
                    }
                } header: {
                    Text("字体")
                } footer: {
                    Text(hint).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var hint: String {
        guard available else { return "内置手写体加载失败，暂时使用系统字体。请重新打开应用再试。" }
        guard fontFamily == .handwriting else { return "手写体已内置，中英文自动搭配，无需安装。" }
        switch fontScope {
        case .titles: return "只在任务标题中使用手写体。"
        case .content: return "任务标题、正文和清单摘要使用手写体。"
        case .workspace: return "侧栏和分组标题也用手写体。日期、按钮和小组件保留系统字体。"
        }
    }

    private func choice<Value: Hashable>(_ title: String, id: String, selection: Binding<Value>,
                                         options: [(String, Value)], unavailable: Value? = nil) -> some View {
        row(title) {
            AppearanceSegments(title: title, id: id, selection: selection,
                               options: options, unavailable: unavailable, theme: theme)
                .frame(width: 390)
        }
    }

    /// The custom controls have no text baseline for `LabeledContent`, so center each row.
    private func row(_ title: String, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 12)
            control()
        }
    }
}

private struct ThemeSwatchPicker: View {
    @Binding var selection: AppTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 6) {
            ForEach(AppTheme.allCases, id: \.self) { option in
                ThemeSwatchButton(option: option, selected: selection == option) {
                    withAnimation(AppMotion.state(reduceMotion)) { selection = option }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("主题")
        .accessibilityIdentifier("appThemePicker")
    }
}

private struct ThemeSwatchButton: View {
    let option: AppTheme
    let selected: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var hovered = false

    var body: some View {
        let accent = option.accentText(scheme)
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        Button(action: action) {
            HStack(spacing: 5) {
                ZStack {
                    Circle()
                        .fill(option.canvas(scheme))
                        .frame(width: 14, height: 14)
                    Circle()
                        .fill(option.accent)
                        .frame(width: 8, height: 8)
                    Circle()
                        .strokeBorder(option.accent.opacity(scheme == .dark ? 0.75 : 0.45), lineWidth: 1)
                        .frame(width: 14, height: 14)
                }
                Text(option.label)
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? accent : Color.primary)
            }
            .frame(maxWidth: .infinity, minHeight: 28)
            .background(shape.fill(Color.primary.opacity(hovered && !selected ? 0.05 : 0)))
            .overlay {
                if selected { shape.strokeBorder(accent.opacity(0.8), lineWidth: 1.25) }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityLabel("主题：\(option.label)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("theme-\(option.rawValue)")
    }
}

/// Equal-width segments whose selection is a light theme tint with theme-colored text, so the
/// page does not stack several solid accent blocks. A grouped Form would size a SwiftUI
/// segmented picker to its labels.
private struct AppearanceSegments<Value: Hashable>: View {
    let title: String
    let id: String
    @Binding var selection: Value
    let options: [(String, Value)]
    let unavailable: Value?
    let theme: AppTheme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selectionSpace

    /// The light accents on their own tint fall short of 4.5:1 for 12.5 pt text, so darken them a little.
    private var selectedText: Color {
        guard scheme != .dark, let darker = NSColor(theme.accent).blended(withFraction: 0.25, of: .black) else {
            return theme.accentText(scheme)
        }
        return Color(nsColor: darker)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { index in
                let (label, value) = options[index]
                let selected = value == selection
                Button {
                    withAnimation(AppMotion.state(reduceMotion)) { selection = value }
                } label: {
                    Text(label)
                        .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? selectedText : Color.primary)
                        .frame(maxWidth: .infinity, minHeight: 24)
                        .background {
                            if selected {
                                shape.fill(theme.accent.opacity(scheme == .dark ? 0.26 : 0.13))
                                    .matchedGeometryEffect(id: reduceMotion ? "selection-\(index)" : "selection",
                                                           in: selectionSpace)
                            }
                        }
                        .contentShape(shape)
                }
                .buttonStyle(.plain)
                .disabled(value == unavailable)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Color.primary.opacity(scheme == .dark ? 0.07 : 0.045),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}

/// Use the same text roles as the workspace. The sample never contains user data.
private struct AppearancePreview: View {
    let typeface: TaskTypeface
    let theme: AppTheme
    let backdrop: CanvasBackdrop
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let accent = theme.accentText(scheme)
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                navigationItem("今天", symbol: "sun.max", selected: true)
                navigationItem("日历", symbol: "calendar")
                navigationItem("待办", symbol: "list.bullet")
                Spacer(minLength: 4)
                Divider().opacity(0.5).padding(.bottom, 4)
                Image(systemName: "gearshape")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 6)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(width: 124, height: 174)
            .background(Color.primary.opacity(scheme == .dark ? 0.055 : 0.045))
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("今天").font(typeface.navigation(size: 19, weight: .semibold))
                    Text(AppStyle.dayLabel(Day(date: .now, timeZone: .current)))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.bottom, 10)

                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: "circle").font(.system(size: 15, weight: .light))
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("整理周末的 City Walk 路线").font(typeface.title(size: 13))
                        Text("在地图上标出 3 家想去的咖啡店。")
                            .font(typeface.note(size: 11, fallback: .caption))
                            .foregroundStyle(.secondary)
                    }
                }
                Divider().padding(.leading, 24).padding(.vertical, 6)
                HStack(spacing: 9) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 15))
                        .foregroundStyle(accent)
                    Text("给阳台的薄荷浇水").font(typeface.title(size: 13)).strikethrough().foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accent)
                    Text("添加任务")
                        .font(typeface.title(size: 12))
                        .foregroundStyle(.secondary)
                        .offset(y: typeface.singleLineOpticalOffset(size: 12))
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary.opacity(0.75))
                }
                .padding(.horizontal, 9)
                .frame(height: 28)
                .background(theme.surface(scheme), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(accent.opacity(0.45), lineWidth: 1)
                }
                .shadow(color: accent.opacity(scheme == .dark ? 0.20 : 0.14), radius: 5, y: 1.5)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background {
                WorkspaceCanvasBackground(theme: theme, backdrop: backdrop, compact: true)
            }
        }
        .frame(height: 174)
        .background(theme.surface(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("外观预览，主题\(theme.label)，画布\(backdrop.label)，今天，整理周末的 City Walk 路线。")
        .accessibilityIdentifier("appearancePreview")
    }

    private func navigationItem(_ title: String, symbol: String, selected: Bool = false) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 14)).frame(width: 18)
                .foregroundStyle(selected ? theme.accentText(scheme) : Color.primary)
            Text(title).font(typeface.navigation(size: 14, weight: selected ? .medium : .regular))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 9).frame(height: 30)
        .background(selected ? theme.accent.opacity(scheme == .dark ? 0.26 : 0.14) : .clear,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}
