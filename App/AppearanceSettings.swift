import AppKit
import SwiftUI

struct AppearanceSettings: View {
    @AppStorage(AppAppearance.preference) private var appearance = AppAppearance.system
    @AppStorage(TaskTypeface.preference) private var fontFamily = TaskTypeface.Family.system
    @AppStorage(TaskTypeface.scopePreference) private var fontScope = TaskTypeface.Scope.titles
    private let available = TaskTypeface.xiaolaiName != nil

    var body: some View {
        VStack(spacing: 0) {
            AppearancePreview(typeface: TaskTypeface(family: fontFamily, scope: fontScope))
                .padding(.horizontal, 20).padding(.top, 18)
            Form {
                Section {
                    choice("显示模式", id: "appearanceMode", selection: $appearance,
                           options: [("跟随系统", .system), ("浅色", .light), ("深色", .dark)])
                    choice("字体", id: "taskFontFamily", selection: $fontFamily,
                           options: [("系统字体", .system), ("小赖字体", .xiaolai)],
                           unavailable: available ? nil : .xiaolai)
                    if fontFamily == .xiaolai && available {
                        choice("应用范围", id: "handwritingScope", selection: $fontScope,
                               options: TaskTypeface.Scope.allCases.map { ($0.label, $0) })
                    }
                } footer: {
                    Text(hint).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var hint: String {
        guard available else { return "这台 Mac 未安装小赖字体，暂用系统字体显示。安装后请重新打开应用。" }
        guard fontFamily == .xiaolai else { return "选择小赖字体后，可以指定它用于哪些文字。" }
        switch fontScope {
        case .titles: return "只在任务标题中使用小赖，正文和导航保持系统字体。"
        case .content: return "任务标题、正文和摘要使用小赖，导航保持系统字体。"
        case .workspace: return "侧栏、页面标题和分组也使用小赖。日期、按钮、设置和小组件保持系统字体。"
        }
    }

    private func choice<Value: Hashable>(_ title: String, id: String, selection: Binding<Value>,
                                         options: [(String, Value)], unavailable: Value? = nil) -> some View {
        LabeledContent(title) {
            AppearanceSegments(title: title, id: id, selection: selection,
                               options: options, unavailable: unavailable)
                .frame(width: 390, height: 24)
        }
    }
}

/// A grouped macOS Form sizes a SwiftUI segmented picker to its labels. Use the
/// native control's equal distribution to keep the three rows on the same grid.
private struct AppearanceSegments<Value: Hashable>: NSViewRepresentable {
    let title: String
    let id: String
    @Binding var selection: Value
    let options: [(String, Value)]
    let unavailable: Value?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl(labels: options.map(\.0), trackingMode: .selectOne,
                                         target: context.coordinator, action: #selector(Coordinator.changed(_:)))
        control.segmentDistribution = .fillEqually
        control.selectedSegmentBezelColor = NSColor(AppStyle.accent)
        control.setAccessibilityLabel(title)
        control.setAccessibilityIdentifier(id)
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.parent = self
        for (index, option) in options.enumerated() {
            control.setEnabled(option.1 != unavailable, forSegment: index)
            if option.1 == selection { control.selectedSegment = index }
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: AppearanceSegments

        init(_ parent: AppearanceSegments) { self.parent = parent }

        @objc func changed(_ sender: NSSegmentedControl) {
            let index = sender.selectedSegment
            guard parent.options.indices.contains(index), sender.isEnabled(forSegment: index) else { return }
            parent.selection = parent.options[index].1
        }
    }
}

/// Use the same text roles as the workspace. The sample never contains user data.
private struct AppearancePreview: View {
    let typeface: TaskTypeface
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 4) {
                navigationItem("今天", symbol: "sun.max", selected: true)
                navigationItem("日历", symbol: "calendar")
                navigationItem("待办", symbol: "list.bullet")
            }
            .padding(.horizontal, 10)
            .frame(width: 128, height: 158)
            .background(Color.primary.opacity(scheme == .dark ? 0.055 : 0.045))
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("今天").font(typeface.navigation(size: 21, weight: .semibold))
                    Text(AppStyle.dayLabel(Day(date: .now, timeZone: .current)))
                        .font(.callout).foregroundStyle(.secondary)
                }
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "circle").font(.system(size: 17, weight: .light))
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("整理周末拍的照片").font(typeface.title())
                        Text("挑 3 张海边的照片，寄给朋友。")
                            .font(typeface.note(size: 12, fallback: .callout))
                            .foregroundStyle(.secondary)
                    }
                }
                Divider().padding(.leading, 27)
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 17))
                        .foregroundStyle(AppStyle.accentText(scheme))
                    Text("给阳台的薄荷浇水").font(typeface.title()).strikethrough().foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
        }
        .frame(height: 158)
        .background(AppStyle.surface(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("外观预览，今天，整理周末拍的照片。挑 3 张海边的照片，寄给朋友。")
        .accessibilityIdentifier("appearancePreview")
    }

    private func navigationItem(_ title: String, symbol: String, selected: Bool = false) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 16)).frame(width: 20)
                .foregroundStyle(selected ? Color.white : AppStyle.accentText(scheme))
            Text(title).font(typeface.navigation(size: 15, weight: selected ? .medium : .regular))
                .foregroundStyle(selected ? Color.white : Color.primary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).frame(height: 36)
        .background(selected ? AppStyle.accent : .clear, in: RoundedRectangle(cornerRadius: 8))
    }
}
