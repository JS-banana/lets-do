import SwiftUI

struct MonthGridMetrics {
    let rowHeight: CGFloat

    init(height: CGFloat, weeks: Int) {
        rowHeight = max(0, height) / CGFloat(max(1, weeks))
    }

    var headerHeight: CGFloat { rowHeight < 76 ? 28 : 30 }
    private var available: CGFloat { max(0, rowHeight - headerHeight - 2) }
    var laneCount: Int { Int(available / 19) }
    var laneHeight: CGFloat { min(22, available / CGFloat(max(1, laneCount))) }
}

/// A week can straddle two months. Show its pending tasks in both overviews without
/// placing them on a particular day or changing the schedule.
struct MonthPendingWeeks {
    let counts: [Day: Int]
    var total: Int { counts.values.reduce(0, +) }

    init<Item: ScheduledTask>(month: Day, tasks: [Item]) {
        let prefix = month.rawValue.prefix(7)
        var result: [Day: Int] = [:]
        var seen = Set<UUID>()
        for task in tasks where !task.isCompleted {
            guard case .week(let monday) = task.schedule,
                  let sunday = monday.addingIfPossible(days: 6),
                  monday.rawValue.prefix(7) == prefix || sunday.rawValue.prefix(7) == prefix,
                  seen.insert(task.id).inserted else { continue }
            result[monday, default: 0] += 1
        }
        counts = result
    }

    /// Switching back to month view should keep the month that opened the list.
    static func focusDay(for monday: Day, selectedDay: Day) -> Day {
        if selectedDay.weekStart == monday { return selectedDay }
        if selectedDay.rawValue.prefix(7) == monday.rawValue.prefix(7) { return monday }
        return (try? Day(String(selectedDay.rawValue.prefix(7)) + "-01")) ?? selectedDay
    }
}

struct MonthView: View {
    static let weekdayHeaderHeight: CGFloat = 32
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appTheme) private var theme
    @Binding var selectedDay: Day
    let create: (Day) -> Void
    let inspectDay: (Day) -> Void
    let openTask: (UUID) -> Void

    var body: some View {
        let active = model.active
        let tasks = Dictionary(uniqueKeysWithValues: active.map { ($0.id, $0) })
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { day in
                    Text("周" + day)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: Self.weekdayHeaderHeight)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("星期一至星期日")

            GeometryReader { geometry in
                let layout = MonthLayout.make(month: selectedDay, tasks: active, timeZone: .current,
                                              prioritizeUnfinished: true) { weeks in
                    MonthGridMetrics(height: geometry.size.height, weeks: weeks).laneCount
                }
                let metrics = MonthGridMetrics(height: geometry.size.height, weeks: layout.days.count / 7)
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    MonthGrid(model: model, selectedDay: $selectedDay, create: create, inspectDay: inspectDay, openTask: openTask,
                              today: Day(date: context.date, timeZone: .current), layout: layout, tasks: tasks,
                              columnWidth: geometry.size.width / 7, metrics: metrics)
                }
            }
            .background(theme.surface(colorScheme))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 18)
        .accessibilityIdentifier("monthCalendar")
    }

    static func shiftedMonth(from day: Day, by offset: Int) -> Day? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard let date = calendar.date(byAdding: .month, value: offset, to: day.date(in: .gmt)),
              let year = calendar.dateComponents([.year], from: date).year, (1...9999).contains(year),
              calendar.component(.era, from: date) == 1 else { return nil }
        let result = Day(date: date, timeZone: .gmt)
        return result.supportsCalendarGrid ? result : nil
    }
}

/// Hovering and dragging only update this grid, without laying out the month's tasks again.
private struct MonthGrid: View {
    let model: AppModel
    @Binding var selectedDay: Day
    let create: (Day) -> Void
    let inspectDay: (Day) -> Void
    let openTask: (UUID) -> Void
    let today: Day
    let layout: MonthLayout
    let tasks: [UUID: TaskSnapshot]
    let columnWidth: CGFloat
    let metrics: MonthGridMetrics
    private var rowHeight: CGFloat { metrics.rowHeight }
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.taskTypeface) private var typeface
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveredDay: Day?
    @State private var dropDay: Day?
    @State private var draggingTaskID: UUID?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<(layout.days.count / 7), id: \.self) { week in
                weekRow(week)
            }
        }
        .coordinateSpace(name: "monthGrid")
        .dropDestination(for: String.self) { values, point in
            guard let value = values.first, let id = UUID(uuidString: value), tasks[id] != nil,
                  let day = day(at: point) else { return false }
            selectedDay = day
            model.move(id: id, to: day)
            return true
        }
    }

    private func weekRow(_ week: Int) -> some View {
        let days = layout.days[(week * 7)..<(week * 7 + 7)]
        let segments = layout.segments.filter { $0.weekStart == days.first && $0.lane < layout.visibleLaneCount }
        return ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                ForEach(days) { day in
                    dayCell(day, weekend: day >= days[week * 7 + 5])
                }
            }
            ForEach(segments) { segment in
                if let task = tasks[segment.taskID] { calendarSegment(segment, task: task) }
            }
        }
        .frame(height: rowHeight, alignment: .top)
    }

    private func calendarSegment(_ segment: MonthSegment, task: TaskSnapshot) -> some View {
        Button { openTask(task.id) } label: {
            HStack(spacing: 3) {
                if segment.continuesBefore {
                    Image(systemName: "chevron.left").font(.system(size: 8, weight: .semibold))
                }
                if task.isCompleted {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .semibold))
                }
                Text(task.title)
                    .font(typeface.title(size: 12))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if segment.continuesAfter {
                    Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold))
                }
            }
            .padding(.horizontal, 5)
            .frame(width: max(1, columnWidth * CGFloat(segment.dayCount) - 8), height: metrics.laneHeight - 2)
            .foregroundStyle(task.isCompleted ? Color.secondary : Color.primary)
            .background(
                task.isCompleted ? Color.secondary.opacity(0.08)
                    : theme.scheduleAccent(task.schedule).opacity(colorScheme == .dark ? 0.24 : 0.13),
                in: RoundedRectangle(cornerRadius: 4)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .highPriorityGesture(DragGesture(minimumDistance: 8, coordinateSpace: .named("monthGrid"))
            .onChanged { value in
                draggingTaskID = task.id
                dropDay = day(at: value.location)
            }
            .onEnded { value in
                draggingTaskID = nil
                dropDay = nil
                guard let day = day(at: value.location) else { return }
                selectedDay = day
                model.move(id: task.id, to: day)
            })
        .opacity(draggingTaskID == task.id ? 0.5 : 1)
        .help(task.title)
        .accessibilityLabel("\(task.title)，\(AppStyle.scheduleLabel(task.schedule))" + (task.isCompleted ? "，已完成" : ""))
        .accessibilityHint("打开任务详情")
        .accessibilityIdentifier("segment-\(task.id.uuidString)-\(segment.weekStart.rawValue)")
        .offset(x: columnWidth * CGFloat(segment.startColumn) + 4,
                y: metrics.headerHeight + metrics.laneHeight * CGFloat(segment.lane))
    }

    private func day(at point: CGPoint) -> Day? {
        guard columnWidth > 0, rowHeight > 0, point.x >= 0, point.y >= 0,
              point.x < columnWidth * 7, point.y < rowHeight * CGFloat(layout.days.count / 7) else { return nil }
        let index = Int(point.y / rowHeight) * 7 + Int(point.x / columnWidth)
        guard layout.days.indices.contains(index), layout.days[index].supportsCalendarGrid else { return nil }
        return layout.days[index]
    }

    private func dayCell(_ day: Day, weekend: Bool) -> some View {
        let isCurrentMonth = day.rawValue.prefix(7) == selectedDay.rawValue.prefix(7)
        let isSelected = day == selectedDay
        let isToday = day == today
        let hidden = layout.hiddenCounts[day] ?? 0
        let accent = theme.accent
        let accentText = theme.accentText(colorScheme)
        let dateLabel = AppStyle.dayLabel(day)
        let accessibilityText = dateLabel + "，" + AppStyle.weekdayLabel(day) + (isToday ? "，今天" : "")
        let cellFill = fill(day, currentMonth: isCurrentMonth, weekend: weekend)

        return HStack(spacing: 0) {
            dayHeaderButton(day: day, dateLabel: dateLabel, accessibilityText: accessibilityText,
                            isCurrentMonth: isCurrentMonth, isSelected: isSelected, isToday: isToday,
                            accent: accent, accentText: accentText)
            if hidden > 0 {
                Button { openDay(day) } label: {
                    Text("+\(hidden)").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .foregroundStyle(accentText)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 26, minHeight: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("还有 \(hidden) 项，查看当天全部任务")
                .accessibilityLabel("\(dateLabel)有\(hidden)个未显示任务")
                .accessibilityHint("打开当天完整任务")
                .accessibilityIdentifier("overflow-\(day.rawValue)")
            }
        }
        .frame(width: columnWidth, height: metrics.headerHeight)
        .onHover { updateHover(for: day, inside: $0) }
        .frame(height: rowHeight, alignment: .top)
        .background {
            MacCalendarDayBackground(day: day, fill: cellFill,
                                     identifier: "month-blank-\(day.rawValue)",
                                     hover: { updateHover(for: day, inside: $0) }) {
                selectedDay = day
                create(day)
            }
        }
        .disabled(!day.supportsCalendarGrid)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hoveredDay == day)
        .overlay { Rectangle().stroke(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 0.5).allowsHitTesting(false) }
    }

    private func dayHeaderButton(day: Day, dateLabel: String, accessibilityText: String,
                                 isCurrentMonth: Bool, isSelected: Bool, isToday: Bool,
                                 accent: Color, accentText: Color) -> some View {
        Button { openDay(day) } label: {
            Text(String(Int(day.rawValue.suffix(2))!))
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(isToday ? Color.white : (isCurrentMonth ? Color.primary : Color.secondary))
                .frame(width: 23, height: 23)
                .background {
                    if isToday { Circle().fill(accent) }
                    else if isSelected { Circle().strokeBorder(accentText, lineWidth: 1) }
                }
                .padding(.leading, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("查看当天任务")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help("查看\(dateLabel)的任务")
        .accessibilityIdentifier("day-\(day.rawValue)")
        .contextMenu { Button("在这一天新建任务") { selectedDay = day; create(day) } }
    }

    private func fill(_ day: Day, currentMonth: Bool, weekend: Bool) -> Color {
        if dropDay == day { return theme.accent.opacity(0.20) }
        if hoveredDay == day { return MacCalendarDayBackground.highlight(in: colorScheme, theme: theme) }
        if day == today { return theme.accent.opacity(colorScheme == .dark ? 0.12 : 0.045) }
        if !currentMonth { return Color.secondary.opacity(0.07) }
        return weekend ? Color.secondary.opacity(0.035) : theme.surface(colorScheme)
    }

    private func openDay(_ day: Day) {
        selectedDay = day
        inspectDay(day)
    }

    private func updateHover(for day: Day, inside: Bool) {
        if inside { hoveredDay = day }
        else if hoveredDay == day { hoveredDay = nil }
    }
}
