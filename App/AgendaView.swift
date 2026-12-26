import SwiftUI

struct TaskCompletionButton: View {
    let task: TaskSnapshot
    var compact = false
    let complete: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    var body: some View {
        Button(action: complete) {
            ZStack {
                if task.isCompleted {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(theme.accentText(colorScheme))
                } else {
                    Image(systemName: "circle")
                        .foregroundStyle(hovered ? theme.accentText(colorScheme) : Color.secondary)
                }
            }
            .font(.system(size: compact ? 15 : 18, weight: .light))
            .frame(width: compact ? 21 : 28, height: compact ? 22 : 32)
            .contentShape(Rectangle())
            .animation(AppMotion.state(reduceMotion), value: task.isCompleted)
        }
        .buttonStyle(.plain)
        .disabled(task.deletedAt != nil)
        .onHover { hovered = $0 }
        .help(task.isCompleted ? "设为未完成" : "完成任务")
        .accessibilityLabel(task.isCompleted ? "设为未完成：\(task.title)" : "完成：\(task.title)")
    }
}

struct TaskAgendaRow: View {
    let task: TaskSnapshot
    var selected = false
    var showSchedule = false
    var showBookmark = true
    var previewQuery = ""
    var previewLines = 1
    var trailingMeta: String?
    var reschedule: ((TaskSchedule) -> Bool)?
    let complete: () -> Void
    let open: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.taskTypeface) private var typeface
    @Environment(\.appTheme) private var theme
    @State private var hovered = false
    @State private var choosingDate = false
    @FocusState private var dateFocused: Bool

    private var scheduleLabel: String {
        task.schedule == .none ? "未安排" : AppStyle.scheduleLabel(task.schedule)
    }

    private var rowAccessibilityValue: String {
        guard let trailingMeta else { return scheduleLabel }
        return task.schedule == .none ? trailingMeta : "\(trailingMeta)，原安排\(scheduleLabel)"
    }

    private var notePreview: String? {
        guard let body = task.currentNote?.body, !body.isEmpty else { return nil }
        if previewLines > 1 {
            return TaskWritingText.previewSnippet(in: body, matching: previewQuery)
        }
        return TaskWritingText.previewLine(in: body, matching: previewQuery)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            TaskCompletionButton(task: task, complete: complete)
            Button(action: open) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(task.title).font(typeface.title())
                        .foregroundStyle(task.isCompleted ? .secondary : .primary)
                        .strikethrough(task.isCompleted)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if let notePreview {
                        Text(notePreview)
                            .font(typeface.note(size: 12, fallback: .callout))
                            .foregroundStyle(.secondary)
                            .lineSpacing(previewLines > 1 ? 2 : 0)
                            .lineLimit(previewLines > 1 ? previewLines : (reschedule == nil ? 2 : 1))
                    }
                    if task.heads.count > 1 {
                        Label("\(task.heads.count) 个正文分支", systemImage: "arrow.triangle.branch")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("打开任务：\(task.title)")
            .accessibilityValue(rowAccessibilityValue)
            .accessibilityIdentifier("day-task-\(task.id.uuidString)")

            if showBookmark && task.isBookmarked && !task.isCompleted && task.deletedAt == nil {
                Image(systemName: "flag.fill")
                    .font(.system(size: 11)).foregroundStyle(theme.accentText(colorScheme))
                    .frame(height: 32)
                    .help("项目").accessibilityLabel("项目")
            }
            if let reschedule {
                Button { choosingDate = true } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "calendar").accessibilityHidden(true)
                        if showSchedule { Text(scheduleLabel).lineLimit(2) }
                    }
                    .font(.callout)
                    .foregroundStyle(choosingDate || dateFocused ? theme.accentText(colorScheme) : Color.secondary)
                    .padding(.horizontal, 5)
                    .frame(minWidth: 28, minHeight: 32)
                    .opacity(showSchedule || hovered || choosingDate || dateFocused ? 1 : 0)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focused($dateFocused)
                .help("调整日期")
                .accessibilityLabel("调整日期：\(task.title)")
                .accessibilityValue(scheduleLabel)
                .accessibilityIdentifier("schedule-\(task.id.uuidString)")
                .popover(isPresented: $choosingDate) {
                    TaskDatePopover(schedule: task.schedule, apply: reschedule, close: { choosingDate = false })
                }
            } else if let trailingMeta {
                Text(trailingMeta).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    .frame(minHeight: 32)
            } else if showSchedule {
                Text(scheduleLabel).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    .frame(minHeight: 32)
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 6)
        .background {
            RoundedRectangle(cornerRadius: 8)
                .fill(selected || choosingDate ? theme.accent.opacity(0.10) : Color.primary.opacity(hovered ? 0.038 : 0))
        }
        .overlay(alignment: .bottom) {
            Divider().opacity(hovered || selected ? 0 : 0.48).padding(.leading, 42).padding(.trailing, 8)
        }
        .onHover { hovered = $0 }
    }
}
