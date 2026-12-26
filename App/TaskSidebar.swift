import SwiftUI

enum TaskDestination: String {
    case today = "今天", calendar = "日历", projects = "项目", todo = "待办", completed = "已完成", trash = "回收站"

    var symbol: String {
        switch self {
        case .today: "sun.max"
        case .calendar: "calendar"
        case .projects: "flag"
        case .todo: "list.bullet"
        case .completed: "checkmark.circle"
        case .trash: "trash"
        }
    }

    var hasQuickEntry: Bool { self == .today || self == .projects || self == .todo }
    var acceptsNewTasks: Bool { hasQuickEntry || self == .calendar }
}

/// The native sidebar selection always draws in the system accent color, so rows draw their own
/// selection and follow the chosen theme like the rest of the workspace. Rows sit in a plain stack
/// rather than a `List`, whose separately hosted rows would keep the selection from sliding.
struct TaskSidebar: View {
    @Binding var destination: TaskDestination
    let reminders: MacReminders
    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 2) {
                ForEach([TaskDestination.today, .calendar, .projects, .todo], id: \.self, content: row)
                Rectangle()
                    .fill(Color(nsColor: .separatorColor))
                    .frame(height: 0.5)
                    .padding(.horizontal, 2)
                    .padding(.vertical, 9)
                    .accessibilityHidden(true)
                ForEach([TaskDestination.completed, .trash], id: \.self, content: row)
            }
            .padding(.horizontal, 18)
            .padding(.top, 6)
            .animation(AppMotion.state(reduceMotion), value: destination)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("导航")

            Spacer(minLength: 0)
            SidebarSettingsFooter(reminders: reminders)
        }
    }

    private func row(_ item: TaskDestination) -> some View {
        SidebarRow(item: item, selected: destination == item, selection: selection) { destination = item }
    }
}

private struct SidebarRow: View {
    let item: TaskDestination
    let selected: Bool
    let selection: Namespace.ID
    let action: () -> Void
    @Environment(\.taskTypeface) private var typeface
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        Button(action: action) {
            Label {
                Text(item.rawValue)
                    .font(typeface.navigation(size: 17, weight: selected ? .medium : .regular))
                    .foregroundStyle(Color.primary)
                    .padding(.leading, 4)
            } icon: {
                Image(systemName: item.symbol)
                    .font(.system(size: 19))
                    .imageScale(.medium)
                    .frame(width: 24)
                    .foregroundStyle(selected ? theme.accentText(colorScheme)
                                     : (item.acceptsNewTasks ? Color.primary : Color.secondary))
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
            .background {
                shape.fill(Color.primary.opacity(hovered && !selected ? 0.05 : 0))
                if selected {
                    // With Reduce Motion each row keeps its own highlight, which fades in place.
                    shape.fill(theme.accent.opacity(colorScheme == .dark ? 0.26 : 0.14))
                        .matchedGeometryEffect(id: reduceMotion ? "selection-\(item)" : "selection", in: selection)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(AppMotion.hover(reduceMotion), value: hovered)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("nav-\(item)")
    }
}

private struct SidebarSettingsFooter: View {
    @ObservedObject var reminders: MacReminders
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settingsHovered = false

    private var hasAttention: Bool { reminders.syncAttention != nil }

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(height: 0.5)
                .padding(.horizontal, 14)
                .accessibilityHidden(true)

            HStack(spacing: 6) {
                Button { openSettings() } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 16, weight: .regular))
                            .foregroundStyle(Color.primary.opacity(settingsHovered || hasAttention ? 0.92 : 0.65))
                            .frame(width: 32, height: 32)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.primary.opacity(settingsHovered ? 0.075 : 0))
                            )
                        if hasAttention {
                            Circle()
                                .fill(Color.orange)
                                .frame(width: 7, height: 7)
                                .offset(x: -5, y: 5)
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { settingsHovered = $0 }
                .animation(AppMotion.hover(reduceMotion), value: settingsHovered)
                .help(reminders.syncAttention.map { "设置 (⌘,) · \($0)" } ?? "设置 (⌘,)")
                .accessibilityLabel(reminders.syncAttention.map { "设置，\($0)" } ?? "设置")
                .accessibilityIdentifier("openSettings")

                MacReminderSettingsHint(reminders: reminders, open: { openSettings() })
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.top, 5)
            .padding(.bottom, 7)
        }
    }
}
