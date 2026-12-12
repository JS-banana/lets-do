import Foundation

/// Both rectangles use the workspace coordinate space, including the adjacent week list.
/// Horizontal scrolling moves the content rectangle but leaves the viewport in place.
struct WeekBoardLayout {
    var viewport = CGRect.zero
    var content = CGRect.zero

    func day(at point: CGPoint, in week: Day) -> Day? {
        guard viewport.contains(point), content.contains(point), content.width > 0,
              let monday = week.weekStart else { return nil }
        let column = Int((point.x - content.minX) / (content.width / 7))
        guard (0..<7).contains(column), let day = monday.addingIfPossible(days: column),
              day.supportsCalendarGrid else { return nil }
        return day
    }
}

/// Resolve dates once per task. A cross-day item gets a single bar above
/// the columns, even if only one day of its range falls inside this week.
struct WeekBoardTasks<Item: ScheduledTask> {
    private(set) var spanning: [UUID: Item] = [:]
    private var columns: [Day: [Item]] = [:]

    init(_ tasks: [Item], days: [Day], timeZone: TimeZone) {
        guard let first = days.first, let last = days.last else { return }
        for task in tasks {
            guard let range = task.schedule.dayRange(in: timeZone),
                  range.lowerBound <= last, range.upperBound > first else { continue }
            if range.lowerBound.addingIfPossible(days: 1) == range.upperBound {
                columns[range.lowerBound, default: []].append(task)
            } else {
                spanning[task.id] = task
            }
        }
    }

    func tasks(on day: Day) -> [Item] {
        columns[day, default: []].sorted(by: Item.scheduledOrder)
    }
}
