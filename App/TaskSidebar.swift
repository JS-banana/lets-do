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

struct TaskSidebar: View {
    @Binding var destination: TaskDestination
    let reminders: MacReminders
    @EnvironmentObject private var updates: MacUpdates
    @Environment(\.taskTypeface) private var typeface
    @Environment(\.openSettings) private var openSettings

    private func sidebarSymbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 18))
            .imageScale(.medium)
            .frame(width: 24)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            List(selection: $destination) {
                ForEach([TaskDestination.today, .calendar, .todo], id: \.self) { item in
                    macSidebarRow(item)
                }
                Section {
                    ForEach([TaskDestination.completed, .trash], id: \.self) { item in
                        macSidebarRow(item)
                    }
                } header: {
                    Rectangle()
                        .fill(Color(nsColor: .separatorColor))
                        .frame(height: 0.5)
                        .frame(height: 12, alignment: .top)
                        .padding(.leading, 2)
                        .padding(.trailing, 14)
                        .selectionDisabled()
                        .accessibilityHidden(true)
                }
            }
            .listStyle(.sidebar)
            .padding(.vertical, 6)
            Divider().padding(.horizontal, 16)
            if updates.updateAvailable {
                Button { updates.check() } label: {
                    HStack(spacing: 8) {
                        sidebarSymbol("arrow.down.circle.fill")
                        Text(updates.checkTitle).font(.body.weight(.medium))
                    }
                    .foregroundStyle(.tint)
                    .padding(.horizontal, 18)
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!updates.canCheck)
                .help("查看更新内容并选择是否安装")
                .accessibilityIdentifier("showAvailableUpdate")
            }
            Button { openSettings() } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        sidebarSymbol("gearshape")
                        Text("设置").font(typeface.navigation(size: 16))
                        Spacer(minLength: 4)
                        Text("⌘,").font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                    MacReminderSettingsHint(reminders: reminders)
                        .padding(.leading, 32)
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
                .frame(minHeight: 54).contentShape(Rectangle())
            }.buttonStyle(.plain).help("设置 (⌘,)").accessibilityIdentifier("openSettings")
        }
    }

    private func macSidebarRow(_ item: TaskDestination) -> some View {
        Label {
            Text(item.rawValue)
                .font(typeface.navigation(size: 16, weight: destination == item ? .medium : .regular))
                .padding(.leading, 4)
        } icon: {
            if item.acceptsNewTasks || destination == item {
                sidebarSymbol(item.symbol)
            } else {
                sidebarSymbol(item.symbol).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
        .tag(item)
        .accessibilityIdentifier("nav-\(item)")
    }
}
