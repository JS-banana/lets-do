import SwiftUI

/// A drag can start on a calendar task or on an item alongside the calendar.
@MainActor
final class WeekTaskDrag: ObservableObject {
    var layout = WeekBoardLayout()
    @Published private(set) var taskID: UUID?
    @Published private(set) var dropDay: Day?

    func gesture(for id: UUID, selectedDay: Binding<Day>, model: AppModel) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named("weekTaskBoard"))
            .onChanged { value in
                if self.taskID != id { self.taskID = id }
                let target = self.layout.day(at: value.location, in: selectedDay.wrappedValue)
                if self.dropDay != target { self.dropDay = target }
            }
            .onEnded { value in
                self.reset()
                guard let day = self.layout.day(at: value.location, in: selectedDay.wrappedValue),
                      model.active.contains(where: { $0.id == id }) else { return }
                selectedDay.wrappedValue = day
                model.move(id: id, to: day)
            }
    }

    func reset() {
        taskID = nil
        dropDay = nil
    }
}

struct WeekView: View {
    static let weekdayHeaderHeight: CGFloat = 68
    @ObservedObject var model: AppModel
    @ObservedObject var drag: WeekTaskDrag
    @Binding var selectedDay: Day
    let create: (Day) -> Void
    let inspectDay: (Day) -> Void
    let openTask: (UUID) -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.taskTypeface) private var typeface
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveredDay: Day?

    private var days: [Day] {
        (0..<7).compactMap { (selectedDay.weekStart ?? selectedDay).addingIfPossible(days: $0) }
    }

    var body: some View {
        taskBoard.onDisappear { drag.reset() }
    }

    private var taskBoard: some View {
        let weekDays = days
        let today = Day(date: .now, timeZone: .current)
        let board = WeekBoardTasks(model.active, days: weekDays, timeZone: .current)
        let layout = MonthLayout.make(month: selectedDay, tasks: Array(board.spanning.values),
                                      timeZone: .current, prioritizeUnfinished: false) { _ in board.spanning.count }
        let segments = layout.segments.filter { $0.weekStart == weekDays.first }
        let spanHeight = CGFloat((segments.map(\.lane).max() ?? -1) + 1) * 26
        return VStack(spacing: 0) {
            GeometryReader { geometry in
                let column = max(92, geometry.size.width / 7)
                WorkspaceScrollView([.horizontal, .vertical]) {
                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            ForEach(Array(weekDays.enumerated()), id: \.element) { index, day in
                                Button { selectDay(day) } label: {
                                    VStack(spacing: 6) {
                                        Text("周" + ["一", "二", "三", "四", "五", "六", "日"][index]).font(.caption).foregroundStyle(.secondary)
                                        Text(String(Int(day.rawValue.suffix(2))!)).font(.title2.weight(.medium))
                                            .frame(width: 34, height: 34)
                                            .foregroundStyle(day == today ? Color.white : .primary)
                                            .background {
                                                if day == today { Circle().fill(theme.accent) }
                                                else if day == selectedDay { Circle().stroke(theme.accent.opacity(0.5), lineWidth: 1) }
                                            }
                                    }.frame(width: column, height: Self.weekdayHeaderHeight)
                                        .background(dayFill(day))
                                        .overlay(alignment: .trailing) {
                                            if day != weekDays.last {
                                                Rectangle().fill(Color.secondary.opacity(0.18)).frame(width: 1)
                                            }
                                        }
                                }.buttonStyle(.plain).disabled(!day.supportsCalendarGrid)
                                    .accessibilityLabel(AppStyle.dayLabel(day) + (day == today ? "，今天" : ""))
                                    .onHover { updateHover(for: day, inside: $0) }
                                    .accessibilityHint("查看当天任务")
                                    .accessibilityAddTraits(day == selectedDay ? .isSelected : [])
                                    .accessibilityIdentifier("week-day-\(day.rawValue)")
                            }
                        }
                        HStack(alignment: .top, spacing: 0) {
                            ForEach(weekDays) { day in
                                let dayTasks = board.tasks(on: day)
                                VStack(alignment: .leading, spacing: 8) {
                                    ForEach(dayTasks) { task in planningTask(task, compact: column < 108) }
                                    Spacer(minLength: 24)
                                }
                                .padding(.horizontal, column < 108 ? 4 : 7).padding(.top, spanHeight + 8)
                                .frame(width: column, alignment: .topLeading)
                                .frame(minHeight: max(0, geometry.size.height - Self.weekdayHeaderHeight), alignment: .top)
                            }
                        }
                        .background {
                            HStack(spacing: 0) {
                                ForEach(weekDays) { day in
                                    MacCalendarDayBackground(day: day,
                                        fill: dayFill(day),
                                        identifier: "week-blank-\(day.rawValue)",
                                        hover: { updateHover(for: day, inside: $0) }) {
                                        selectedDay = day
                                        create(day)
                                    }.frame(width: column)
                                        .disabled(!day.supportsCalendarGrid)
                                        .overlay(alignment: .trailing) {
                                            if day != weekDays.last {
                                                Rectangle().fill(Color.secondary.opacity(0.18)).frame(width: 1)
                                                    .allowsHitTesting(false).accessibilityHidden(true)
                                            }
                                        }
                                }
                            }
                        }
                        .overlay(alignment: .topLeading) {
                            ZStack(alignment: .topLeading) {
                                ForEach(segments) { segment in
                                    if let task = board.spanning[segment.taskID] {
                                        Button { openTask(task.id) } label: {
                                            HStack(spacing: 4) {
                                                if segment.continuesBefore {
                                                    Image(systemName: "chevron.left").accessibilityHidden(true)
                                                }
                                                Text(task.title).font(typeface.title(size: 12)).lineLimit(1).strikethrough(task.isCompleted)
                                                Spacer(minLength: 0)
                                                if segment.continuesAfter {
                                                    Image(systemName: "chevron.right").accessibilityHidden(true)
                                                }
                                            }
                                            .font(.system(size: 12, weight: .medium)).padding(.horizontal, 7)
                                            .frame(width: max(1, column * CGFloat(segment.dayCount) - 6), height: 22, alignment: .leading)
                                            .background(theme.secondaryAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                                        }.buttonStyle(.plain)
                                            .accessibilityLabel("\(task.title)，跨日任务")
                                            .accessibilityHint("打开任务详情")
                                            .highPriorityGesture(drag.gesture(for: task.id, selectedDay: $selectedDay, model: model))
                                            .opacity(drag.taskID == task.id ? 0.5 : 1)
                                            .offset(x: column * CGFloat(segment.startColumn) + 3, y: CGFloat(segment.lane) * 26 + 2)
                                    }
                                }
                            }
                        }
                    }
                    .frame(width: column * CGFloat(weekDays.count))
                    .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("weekTaskBoard")) }) {
                        drag.layout.content = $0
                    }
                    .contentShape(Rectangle())
                    .animation(AppMotion.hover(reduceMotion), value: hoveredDay)
                    .dropDestination(for: String.self) { values, point in
                        guard let value = values.first,
                              let id = UUID(uuidString: value),
                              model.active.contains(where: { $0.id == id }) else { return false }
                        let location = CGPoint(
                            x: drag.layout.content.minX + point.x,
                            y: drag.layout.content.minY + point.y
                        )
                        guard let day = drag.layout.day(at: location, in: selectedDay) else { return false }
                        selectedDay = day
                        model.move(id: id, to: day)
                        return true
                    }
                }
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("weekTaskBoard")) }) {
                    drag.layout.viewport = $0
                }
            }
            .background(theme.surface(colorScheme))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 18)
        .accessibilityIdentifier("weekPlanner")
    }

    private func dayFill(_ day: Day) -> Color {
        if drag.dropDay == day { return theme.accent.opacity(colorScheme == .dark ? 0.26 : 0.16) }
        if hoveredDay == day { return MacCalendarDayBackground.highlight(in: colorScheme, theme: theme) }
        return theme.surface(colorScheme)
    }

    private func updateHover(for day: Day, inside: Bool) {
        if inside { hoveredDay = day }
        else if hoveredDay == day { hoveredDay = nil }
    }

    private func selectDay(_ day: Day) {
        selectedDay = day
        inspectDay(day)
    }

    private func planningTask(_ task: TaskSnapshot, compact: Bool) -> some View {
        HStack(alignment: .top, spacing: 4) {
            TaskCompletionButton(task: task, compact: true) { model.toggleCompletion(task) }
            Button { openTask(task.id) } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(task.title)
                        .font(typeface.title(size: compact ? 12 : 13))
                        .lineLimit(3)
                        .layoutPriority(1)
                        .strikethrough(task.isCompleted)
                        .foregroundStyle(task.isCompleted ? .secondary : .primary)
                    if !compact, let body = task.currentNote?.body,
                       !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(body.replacingOccurrences(of: "\n", with: " "))
                            .font(typeface.note(size: 11, fallback: .caption))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }.frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
                .help(task.title)
                .highPriorityGesture(drag.gesture(for: task.id, selectedDay: $selectedDay, model: model))
        }
        .padding(compact ? 4 : 7)
        .background(task.isCompleted ? Color.secondary.opacity(0.07) : theme.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .opacity(drag.taskID == task.id ? 0.5 : 1)
        .accessibilityIdentifier("plan-task-\(task.id)")
    }
}
