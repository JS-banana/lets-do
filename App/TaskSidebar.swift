import SwiftUI

enum TaskDestination: String {
    case today = "今天", calendar = "日历", todo = "待办", completed = "已完成", trash = "回收站"

    var symbol: String {
        switch self {
        case .today: "sun.max"
        case .calendar: "calendar"
        case .todo: "list.bullet"
        case .completed: "checkmark.circle"
        case .trash: "trash"
        }
    }

    var hasQuickEntry: Bool { self == .today || self == .todo }
    var acceptsNewTasks: Bool { hasQuickEntry || self == .calendar }
}

/// The native sidebar selection always draws in the system accent color, so rows draw their own
/// selection and follow the chosen theme like the rest of the workspace.
struct TaskSidebar: View {
    @Binding var destination: TaskDestination
    let reminders: MacReminders

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            List {
                ForEach([TaskDestination.today, .calendar, .todo], id: \.self) { item in
                    SidebarRow(item: item, selected: destination == item) { destination = item }
                }
                Section {
                    ForEach([TaskDestination.completed, .trash], id: \.self) { item in
                        SidebarRow(item: item, selected: destination == item) { destination = item }
                    }
                } header: {
                    Rectangle()
                        .fill(Color(nsColor: .separatorColor))
                        .frame(height: 0.5)
                        .frame(height: 12, alignment: .top)
                        .padding(.leading, 2)
                        .padding(.trailing, 14)
                        .accessibilityHidden(true)
                }
            }
            .listStyle(.sidebar)
            .padding(.top, 6)

            SidebarSettingsFooter(reminders: reminders)
        }
    }
}

private struct SidebarRow: View {
    let item: TaskDestination
    let selected: Bool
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
                    .font(typeface.navigation(size: 16, weight: selected ? .medium : .regular))
                    .foregroundStyle(Color.primary)
                    .padding(.leading, 4)
            } icon: {
                Image(systemName: item.symbol)
                    .font(.system(size: 18))
                    .imageScale(.medium)
                    .frame(width: 24)
                    .foregroundStyle(selected ? theme.accentText(colorScheme)
                                     : (item.acceptsNewTasks ? Color.primary : Color.secondary))
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
            .background {
                shape.fill(selected ? theme.accent.opacity(colorScheme == .dark ? 0.26 : 0.14)
                                    : Color.primary.opacity(hovered ? 0.05 : 0))
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovered)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: selected)
        .listRowInsets(EdgeInsets(top: 1, leading: 2, bottom: 1, trailing: 2))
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
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: settingsHovered)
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
