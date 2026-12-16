import SwiftUI

struct TaskEditorHeader<Actions: View>: View {
    let closeLabel: String
    let closeID: String
    let close: () -> Void
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(spacing: 8) {
            actions
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 26, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless).foregroundStyle(.secondary)
            .help(closeLabel).accessibilityLabel(closeLabel).accessibilityIdentifier(closeID)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        Divider().opacity(0.6)
    }
}

struct TaskBookmarkButton: View {
    @Binding var bookmarked: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appTheme) private var theme
    @State private var hovered = false

    var body: some View {
        let action = bookmarked ? "移出备选" : "加入备选"
        return Button { bookmarked.toggle() } label: {
            Image(systemName: bookmarked ? "bookmark.fill" : "bookmark")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(bookmarked || hovered ? theme.accentText(colorScheme) : Color.secondary)
                .frame(width: 26, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(action)
        .accessibilityLabel(action)
        .accessibilityAddTraits(bookmarked ? .isSelected : [])
        .accessibilityIdentifier("taskBookmark")
    }
}

struct TaskEditorMenu<Actions: View>: View {
    @ViewBuilder let actions: Actions

    var body: some View {
        Menu { actions } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary).frame(width: 26, height: 28)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .fixedSize().help("更多操作").accessibilityLabel("更多操作")
        .accessibilityIdentifier("taskMore")
    }
}

struct TemplateChoices: View {
    let editor: TaskWritingEditorController

    var body: some View {
        ForEach(BriefTemplate.allCases, id: \.self) { template in
            Button(template.rawValue) { editor.insert(template) }
        }
    }
}

struct TaskEditorSubmitButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.appTheme) private var theme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title).fontWeight(.medium)
                Text("⌘↩").font(.callout).opacity(0.85).accessibilityHidden(true)
            }.fixedSize()
        }
        .buttonStyle(.borderedProminent).tint(theme.accent)
        .controlSize(.regular)
        .keyboardShortcut(.return, modifiers: .command)
        .accessibilityLabel(title)
    }
}

struct TaskEditorDate: View {
    let schedule: TaskSchedule
    @Binding var presented: Bool
    let identifier: String
    var ignoreSuggestion: (() -> Void)?
    let apply: (TaskSchedule) -> Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appTheme) private var theme
    @State private var hovered = false

    var body: some View {
        let accent = theme.accentText(colorScheme)
        HStack(spacing: 6) {
            Button {
                TaskWritingEditor.finishEditing()
                presented = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "calendar").font(.system(size: 13))
                    Text(Self.label(for: schedule, today: Day(date: .now, timeZone: .current)))
                        .font(.callout.weight(.medium)).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
                }
                .foregroundStyle(schedule == .none && !hovered ? Color.secondary : accent)
                .padding(.horizontal, 4).frame(minHeight: 28)
                .background(accent.opacity(hovered || presented ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            .help("安排日期")
            .accessibilityIdentifier(identifier)
            .popover(isPresented: $presented) {
                TaskDatePopover(schedule: schedule, apply: apply, close: { presented = false })
            }
            if let ignoreSuggestion {
                Button("不按标题安排", systemImage: "xmark.circle.fill", action: ignoreSuggestion)
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                    .help("不按标题安排，恢复这个入口的默认日期")
                    .accessibilityIdentifier("ignoreEditorTitleDate")
            }
        }
    }

    static func label(for schedule: TaskSchedule, today: Day) -> String {
        if case .week(let monday) = schedule, monday == today.weekStart { return "本周待安排" }
        let label = AppStyle.scheduleLabel(schedule)
        guard let days = schedule.dayRange(in: .current),
              days.upperBound == days.lowerBound.addingIfPossible(days: 1) else { return label }
        if days.lowerBound == today { return "今天 · \(label)" }
        if days.lowerBound == today.addingIfPossible(days: 1) { return "明天 · \(label)" }
        return "\(label) · \(AppStyle.weekdayLabel(days.lowerBound))"
    }
}
