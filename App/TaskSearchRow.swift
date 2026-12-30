import SwiftUI

/// The entire row opens the original detail, including its read-only date and flag.
struct TaskSearchRow: View {
    let hit: TaskSearch.Hit
    let selected: Bool
    let open: () -> Void
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.taskTypeface) private var typeface
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovered = false

    private var date: String {
        if let deleted = hit.deletedAt { return (AppStyle.dayLabel(for: deleted) ?? "") + "已删除" }
        if let completed = hit.completedAt { return (AppStyle.dayLabel(for: completed) ?? "") + "已完成" }
        let today = Day(date: .now, timeZone: .current)
        switch hit.schedule {
        case .none: return "未安排"
        case .week(let start) where start == today.weekStart: return "本周待安排"
        case .allDay(let start, let end) where start == today && end == today.addingIfPossible(days: 1):
            return "今天"
        default: return AppStyle.scheduleLabel(hit.schedule)
        }
    }

    private var fill: Color {
        if selected { return theme.accent.opacity(scheme == .dark ? 0.34 : 0.13) }
        return Color.primary.opacity(hovered ? 0.055 : 0)
    }

    private var secondary: Color {
        Color.primary.opacity(contrast == .increased ? 1 : selected ? 0.88 : scheme == .dark ? 0.70 : 0.77)
    }

    var body: some View {
        let label = date
        Button(action: open) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        emphasized(hit.title)
                            .font(typeface.title(size: 17))
                            .fontWeight(selected ? .semibold : .regular)
                            .foregroundStyle(hit.completedAt != nil && !selected ? Color.primary.opacity(0.82) : .primary)
                            .lineLimit(hit.title.highlight != nil ? 2 : 1)
                            .offset(y: typeface.singleLineOpticalOffset(size: 17))
                        if hit.isBookmarked {
                            Image(systemName: "flag.fill").font(.system(size: 11))
                                .foregroundStyle(theme.accentText(scheme))
                                .accessibilityHidden(true)
                        }
                    }
                    if !hit.summary.text.isEmpty {
                        emphasized(hit.summary)
                            .font(typeface.note(size: 14, fallback: .system(size: 14)))
                            .foregroundStyle(secondary)
                            .lineLimit(1)
                            .offset(y: typeface.usesHandwritingInNotes ? typeface.singleLineOpticalOffset() : 0)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(label)
                    .font(.system(size: 13)).foregroundStyle(secondary)
                    .lineLimit(2).multilineTextAlignment(.trailing)
                    .frame(maxWidth: 145, alignment: .trailing)
                    .fixedSize(horizontal: true, vertical: true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(minHeight: hit.summary.text.isEmpty ? 46 : 69)
            .background(fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                if selected && contrast == .increased {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(theme.accentText(scheme), lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(AppMotion.hover(reduceMotion), value: hovered)
        .animation(AppMotion.state(reduceMotion), value: selected)
        .accessibilityLabel(hit.title.text + (hit.isBookmarked ? "，项目" : ""))
        .accessibilityValue([hit.summary.text, label].filter { !$0.isEmpty }.joined(separator: "，"))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("searchHit-\(hit.id)")
    }

    private func emphasized(_ fragment: TaskSearch.Fragment) -> Text {
        var string = AttributedString(fragment.text)
        if let range = fragment.highlight, let match = Range(range, in: string) {
            string[match].backgroundColor = theme.accent.opacity(scheme == .dark ? 0.50 : 0.27)
            string[match].foregroundColor = scheme == .dark ? Color.white : Color.primary
            string[match].inlinePresentationIntent = .stronglyEmphasized
        }
        return Text(string)
    }
}
