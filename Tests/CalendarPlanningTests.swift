import XCTest
@testable import LetsDo

final class CalendarPlanningTests: XCTestCase {
    func testWeekBoardSeparatesSpansAndOrdersTimedTasksAcrossTheDSTFold() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let monday = try Day("2026-10-26")
        let days = (0..<7).map { monday.adding(days: $0) }
        let sunday = days[6]
        func item(_ schedule: TaskSchedule) -> CalendarTask {
            CalendarTask(id: UUID(), title: "拍摄", schedule: schedule, isCompleted: false)
        }
        func timed(_ minutes: Double) -> CalendarTask {
            let start = sunday.date(in: zone).addingTimeInterval(minutes * 60)
            return item(.timed(start: start, end: start.addingTimeInterval(600), timeZoneID: zone.identifier))
        }
        let first = timed(90), repeated = timed(150), day = item(.singleDay(sunday))
        let prior = item(.allDay(start: monday.adding(days: -3), endExclusive: days[1]))
        let next = item(.allDay(start: sunday, endExclusive: sunday.adding(days: 3)))
        let outside = item(.allDay(start: monday.adding(days: -2), endExclusive: monday))
        let board = WeekBoardTasks([repeated, prior, outside, first, day, next, item(.week(start: monday)),
                                    item(.none), item(.singleDay(sunday.adding(days: 1)))], days: days, timeZone: zone)
        XCTAssertEqual(Set(board.spanning.keys), [prior.id, next.id])
        XCTAssertEqual(board.tasks(on: sunday).map(\.id), [day.id, first.id, repeated.id])
        XCTAssertTrue(days.dropLast().allSatisfy { board.tasks(on: $0).isEmpty })
        XCTAssertTrue(board.tasks(on: sunday.adding(days: 1)).isEmpty)
    }

    func testWeekDropUsesVisibleColumnsAndRejectsTheDrawerAndOutsideRows() throws {
        let selected = try Day("2026-12-12")
        let viewport = CGRect(x: 20, y: 45, width: 400, height: 500)
        let initial = WeekBoardLayout(viewport: viewport, content: CGRect(x: 20, y: 45, width: 700, height: 800))
        XCTAssertEqual(initial.day(at: CGPoint(x: 20, y: 45), in: selected), try Day("2026-12-07"))
        XCTAssertEqual(initial.day(at: CGPoint(x: 120, y: 46), in: selected), try Day("2026-12-08"))
        XCTAssertNil(initial.day(at: CGPoint(x: 421, y: 180), in: selected))
        let scrolled = WeekBoardLayout(viewport: viewport, content: initial.content.offsetBy(dx: -300, dy: -150))
        XCTAssertEqual(scrolled.day(at: CGPoint(x: 398, y: 520), in: selected), try Day("2026-12-13"))
        XCTAssertNil(scrolled.day(at: CGPoint(x: 15, y: 180), in: selected))
        XCTAssertNil(scrolled.day(at: CGPoint(x: 390, y: 550), in: selected))
        XCTAssertNil(WeekBoardLayout().day(at: .zero, in: selected))
    }

    func testMonthGridFitsEveryWeekAndKeepsRoomForTheDayHeader() throws {
        for (date, expectedWeeks) in [("2021-02-01", 4), ("2026-12-12", 5), ("2027-05-01", 6)] {
            for height: CGFloat in [0, 250, 418, 456, 698, 1_014] {
                let layout = MonthLayout.make(month: try Day(date), tasks: [CalendarTask](), timeZone: .gmt,
                                              prioritizeUnfinished: true) { weeks in
                    XCTAssertEqual(weeks, expectedWeeks)
                    let metrics = MonthGridMetrics(height: height, weeks: weeks)
                    XCTAssertEqual(metrics.rowHeight * CGFloat(weeks), height, accuracy: 0.01)
                    if metrics.laneCount > 0 {
                        let bottom = metrics.headerHeight + CGFloat(metrics.laneCount) * metrics.laneHeight
                        XCTAssertGreaterThanOrEqual(metrics.laneHeight, 19)
                        XCTAssertLessThanOrEqual(bottom, metrics.rowHeight)
                    }
                    return metrics.laneCount
                }
                XCTAssertEqual(layout.days.count, expectedWeeks * 7)
                if height == 0 { XCTAssertEqual(layout.visibleLaneCount, 0) }
                if height >= 418 { XCTAssertGreaterThanOrEqual(layout.visibleLaneCount, 2) }
                if height >= 698 { XCTAssertGreaterThan(layout.visibleLaneCount, 2) }
            }
        }
        XCTAssertEqual(MonthGridMetrics(height: 658, weeks: 5).laneCount, 5)
    }

    func testMonthPendingWeeksIncludeBoundaryWeeksAndOnlyDistinctOpenWeekPlans() throws {
        let first = try Day("2026-11-30"), last = try Day("2026-12-28")
        func task(_ day: Day, done: Bool = false) -> CalendarTask {
            CalendarTask(id: UUID(), title: "待安排", schedule: .week(start: day), isCompleted: done)
        }
        let repeated = task(first)
        let tasks = [repeated, repeated, task(first, done: true), task(last), task(last),
                     task(first.adding(days: -7)), task(last.adding(days: 7)),
                     CalendarTask(id: UUID(), title: "有日期", schedule: .singleDay(last), isCompleted: false)]
        let pending = MonthPendingWeeks(month: try Day("2026-12-12"), tasks: tasks)
        XCTAssertEqual(pending.counts, [first: 1, last: 2])
        XCTAssertEqual(pending.total, 3)
        XCTAssertEqual(MonthPendingWeeks(month: try Day("2027-01-01"), tasks: tasks).counts[last], 2)
        XCTAssertEqual(MonthPendingWeeks.focusDay(for: first, selectedDay: try Day("2026-12-12")), try Day("2026-12-01"))
        XCTAssertEqual(MonthPendingWeeks.focusDay(for: last, selectedDay: try Day("2027-01-03")), try Day("2027-01-03"))
        XCTAssertEqual(MonthPendingWeeks.focusDay(for: last, selectedDay: try Day("2026-12-12")), last)
    }

    func testMonthOverviewShowsOpenTasksBeforeCompletedAndCountsOnlyHiddenDates() throws {
        let friday = try Day("2026-12-11")
        let saturday = friday.adding(days: 1)
        let sunday = saturday.adding(days: 1)
        let done = CalendarTask(id: UUID(), title: "已完成", schedule: .allDay(start: friday, endExclusive: sunday), isCompleted: true)
        let open = CalendarTask(id: UUID(), title: "未完成", schedule: .singleDay(saturday), isCompleted: false)
        let pending = CalendarTask(id: UUID(), title: "本周待安排", schedule: .week(start: try XCTUnwrap(friday.weekStart)), isCompleted: false)
        let tasks = [done, open, open, pending]
        let layout = MonthLayout.make(month: saturday, tasks: tasks, timeZone: .current, prioritizeUnfinished: true) { _ in 1 }
        XCTAssertEqual(layout.segments.filter { $0.lane == 0 }.map(\.taskID), [open.id])
        XCTAssertEqual(layout.hiddenCounts[friday], 1)
        XCTAssertEqual(layout.hiddenCounts[saturday], 1)
        XCTAssertEqual(layout.hiddenCounts[sunday], 0)
        let roomy = MonthLayout.make(month: saturday, tasks: tasks, timeZone: .current, prioritizeUnfinished: true) { _ in 2 }
        XCTAssertEqual(roomy.segments.map(\.id), layout.segments.map(\.id))
        XCTAssertTrue(roomy.hiddenCounts.values.allSatisfy { $0 == 0 })
        let widget = MonthLayout.make(month: saturday, tasks: tasks, timeZone: .current, visibleLaneCount: 1)
        XCTAssertEqual(widget.segments.first?.taskID, done.id)
        XCTAssertEqual(widget.hiddenCounts[friday], 0)
    }

    @MainActor
    func testMonthNavigationRetainsDayAndStopsAtGridBoundaries() throws {
        XCTAssertEqual(MonthView.shiftedMonth(from: try Day("2026-12-12"), by: 1), try Day("2027-01-12"))
        XCTAssertEqual(MonthView.shiftedMonth(from: try Day("2024-01-31"), by: 1), try Day("2024-02-29"))
        XCTAssertEqual(MonthView.shiftedMonth(from: try Day("2026-03-31"), by: -1), try Day("2026-02-28"))
        XCTAssertNil(MonthView.shiftedMonth(from: try Day("0001-02-01"), by: -1))
        XCTAssertNil(MonthView.shiftedMonth(from: try Day("9999-11-30"), by: 1))
    }

    func testDateFormRejectsUnrepresentableExclusiveEndWithoutOverflow() throws {
        var form = ScheduleForm()
        form.placement = .day
        form.start = try Day("9999-12-31").date(in: .current)
        form.end = form.start
        XCTAssertNotNil(form.error)
        XCTAssertThrowsError(try form.schedule.validated())
        form.start = try Day("9999-12-30").date(in: .current)
        form.end = form.start
        XCTAssertNil(form.error)
        XCTAssertEqual(form.schedule, .allDay(start: try Day("9999-12-30"), endExclusive: try Day("9999-12-31")))
    }

    func testWeeklyPlanHasNoDayOccupancyAndCanBeAssignedWithoutDuplicating() throws {
        let monday = try Day("2026-10-26")
        let plan = TaskSchedule.week(start: monday)
        XCTAssertEqual(try plan.validated(), plan)
        XCTAssertNil(plan.dayRange(in: .current))
        XCTAssertEqual(try JSONDecoder().decode(TaskSchedule.self, from: JSONEncoder().encode(plan)), plan)
        let task = CalendarTask(id: UUID(), title: "本周要做", schedule: plan, isCompleted: false)
        let layout = MonthLayout.make(month: monday, tasks: [task], timeZone: .current)
        XCTAssertTrue(layout.segments.isEmpty)
        XCTAssertTrue(layout.hiddenCounts.values.allSatisfy { $0 == 0 })
        let friday = try Day("2026-10-30")
        XCTAssertEqual(try plan.moved(to: friday, displayTimeZone: .current),
                       .allDay(start: friday, endExclusive: friday.adding(days: 1)))
        XCTAssertThrowsError(try TaskSchedule.week(start: monday.adding(days: 1)).validated())
        XCTAssertThrowsError(try TaskSchedule.week(start: Day("9999-12-27")).validated())
        let lowerBound = try Day("0001-01-01")
        XCTAssertNil(lowerBound.weekStart)
        XCTAssertThrowsError(try TaskSchedule.week(start: lowerBound).validated())
        XCTAssertNotNil(ScheduleForm(schedule: .week(start: lowerBound)).error)
    }

    func testWeeklyPlanUsesMondayAcrossYearAndScheduleFormPreservesIt() throws {
        let day = try Day("2027-01-01")
        XCTAssertEqual(day.weekStart, try Day("2026-12-28"))
        let plan = TaskSchedule.week(start: try XCTUnwrap(day.weekStart))
        let form = ScheduleForm(schedule: plan)
        XCTAssertTrue(form.enabled)
        XCTAssertTrue(form.weekly)
        XCTAssertNil(form.error)
        XCTAssertEqual(form.schedule, plan)
    }

    func testDesktopRoutesRoundTripAndRejectMalformedInput() throws {
        let day = try Day("2026-10-31")
        let monday = try XCTUnwrap(day.weekStart)
        let destinations: [AppDestination] = [.weekList(monday, .previousWeeks), .weekList(monday, .pending), .today, .todo, .task(UUID()), .calendar(day, .week), .calendar(day, .month), .calendar(day, .agenda),
            .capture(.none), .capture(.week(start: try XCTUnwrap(day.weekStart))),
            .capture(.allDay(start: day, endExclusive: day.adding(days: 1)))]
        for destination in destinations { XCTAssertEqual(AppDestination(url: destination.url), destination) }
        let scheme = AppDestination.scheme
        XCTAssertEqual(AppDestination.todo.url.path, "/todo")
        for text in ["https://capture", "\(scheme)://open/nope", "\(scheme)://open/today?date=bad",
                     "\(scheme)://open/todo?date=bad", "\(scheme)://task/not-a-uuid", "\(scheme)://calendar/2026-02-30",
                     "\(scheme)://calendar/2026-10-31?view=unknown", "\(scheme)://calendar/2026-10-31?view",
                     "\(scheme)://calendar/2026-10-31?view=previous-weeks", "\(scheme)://calendar/2026-10-31?view=pending",
                     "\(scheme)://calendar/2026-10-26?view=pending&view=previous-weeks",
                     "\(scheme)://capture?day=9999-12-31", "\(scheme)://capture?week=9999-12-31",
                     "\(scheme)://capture?week=0001-01-01", "\(scheme)://calendar/0001-01-01?view=month",
                     "\(scheme)://capture?day=2026-10-31&day=2026-11-01", "\(scheme)://capture?secret=anything",
                     "\(scheme)://user@capture", "\(scheme)://capture#anything"] {
            XCTAssertNil(AppDestination(url: try XCTUnwrap(URL(string: text))), text)
        }
    }

    func testScheduleFormShowsInclusiveEndAndRetainsTimedZone() throws {
        let first = try Day("2026-10-29"), end = try Day("2026-11-03")
        let schedule = TaskSchedule.allDay(start: first, endExclusive: end)
        var form = ScheduleForm(schedule: schedule)
        XCTAssertEqual(Day(date: form.end, timeZone: .current), try Day("2026-11-02"))
        XCTAssertEqual(form.schedule, schedule)
        form.end = first.adding(days: -1).date(in: .current)
        XCTAssertNotNil(form.error)
        XCTAssertThrowsError(try form.schedule.validated())
        let timed = TaskSchedule.timed(start: first.date(in: .gmt), end: first.date(in: .gmt).addingTimeInterval(3_600),
                                       timeZoneID: "Europe/Paris")
        XCTAssertEqual(ScheduleForm(schedule: timed).schedule, timed)
    }
    func testDateOnlyFormPreservesLegacyTimeUntilDatesAreChanged() throws {
        let first = try Day("2026-11-02")
        let start = first.date(in: .current).addingTimeInterval(14 * 3_600 + 30 * 60)
        let original = TaskSchedule.timed(start: start, end: start.addingTimeInterval(3_600), timeZoneID: "Asia/Singapore")
        var form = ScheduleForm(schedule: original)
        XCTAssertEqual(form.schedule, original)
        XCTAssertTrue(form.retainsExistingTime)
        form.start = first.adding(days: 2).date(in: .current)
        form.end = form.start
        XCTAssertEqual(form.schedule, .allDay(start: first.adding(days: 2), endExclusive: first.adding(days: 3)))
        XCTAssertFalse(form.retainsExistingTime)
    }

    func testDateOnlySingleDayDoesNotRequireASecondDate() throws {
        var form = ScheduleForm()
        form.placement = .day
        let day = try Day("2026-11-20")
        form.start = day.date(in: .current)
        XCTAssertEqual(form.schedule, .allDay(start: day, endExclusive: day.adding(days: 1)))
        XCTAssertNil(form.error)
        form.spansDays = true
        form.end = day.adding(days: -1).date(in: .current)
        XCTAssertNotNil(form.error)
        form.end = day.adding(days: 2).date(in: .current)
        XCTAssertEqual(form.schedule, .allDay(start: day, endExclusive: day.adding(days: 3)))
    }

    @MainActor
    func testExplicitTodayReplacesLegacyOvernightPlanWithoutChangingTaskOrNotes() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("TodayPlanning-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try TaskStore(directory: directory)
        defer { try? store.close() }
        let originalDay = try Day("2026-11-09"), today = try Day("2026-11-11")
        let originalStart = originalDay.date(in: .gmt).addingTimeInterval(23 * 3_600)
        let original = TaskSchedule.timed(start: originalStart, end: originalStart.addingTimeInterval(2 * 3_600),
                                          timeZoneID: TimeZone.gmt.identifier)
        let id = UUID()
        try store.createTask(id: id, title: "夜间任务", schedule: original, body: "保留备注")
        let before = try XCTUnwrap(store.snapshots().first)

        // The context menu and date popover use this same explicit single-day rule.
        try store.scheduleTask(id: id, schedule: .singleDay(today))
        let snapshots = try store.snapshots()
        let after = try XCTUnwrap(snapshots.first)
        XCTAssertEqual(snapshots.map(\.id), [id])
        XCTAssertEqual(after.revisions, before.revisions)
        XCTAssertEqual(after.schedule, .allDay(start: today, endExclusive: today.adding(days: 1)))
        let item = CalendarTask(id: id, title: after.title, schedule: after.schedule, isCompleted: false)
        XCTAssertEqual(TodayTasks([item], on: today, timeZone: .gmt).scheduled.map(\.id), [id])
        XCTAssertTrue(TodayTasks([item], on: today.adding(days: 1), timeZone: .gmt).scheduled.isEmpty)

        // Dragging is a move and continues to preserve the old two-hour span.
        let dragged = try original.moved(to: today, displayTimeZone: .gmt)
        XCTAssertTrue(try XCTUnwrap(dragged.dayRange(in: .gmt)).contains(today.adding(days: 1)))
        XCTAssertThrowsError(try TaskSchedule.singleDay(Day("9999-12-31")).validated())
    }

}
