import SwiftUI
import WidgetKit

struct TaskEntry: TimelineEntry, Sendable {
    let date: Date
    let tasks: [CalendarTask]
    let namespace: String
    let message: String
    var unavailable = false
    var isPreview = false

    static func preview(at date: Date = .now) -> TaskEntry {
        TaskEntry(date: date, tasks: CalendarTask.gallerySamples(on: Day(date: date, timeZone: .current)),
                  namespace: "", message: "", isPreview: true)
    }
}

struct TaskProvider: TimelineProvider {
    func placeholder(in context: Context) -> TaskEntry {
        .preview()
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (TaskEntry) -> Void) {
        if context.isPreview { completion(placeholder(in: context)) }
        else { getTimeline(in: context) { completion($0.entries[0]) } }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<TaskEntry>) -> Void) {
        if context.isPreview {
            completion(Timeline(entries: [.preview()], policy: .never))
            return
        }
        Task { @MainActor in
            do {
                let session = try StoreSession.forExtension()
                let store = try TaskStore(directory: session.directory(), isExtension: true, session: session)
                defer { try? store.close() }
                let read = try store.readableSnapshots()
                let tasks = read.tasks.filter { $0.deletedAt == nil }.map(CalendarTask.init(widgetTask:))
                store.record("widget.timeline", outcome: "read-local")
                let now = Date()
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = .current
                let dates = [now] + (1...7).compactMap {
                    calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: now))
                }
                let entries = dates.map {
                    // Skipped tasks must not read as an empty day.
                    TaskEntry(date: $0, tasks: tasks, namespace: session.namespace,
                              message: read.unreadableCount > 0 ? "\(read.unreadableCount) 条任务暂不可读 · 打开应用查看" : "")
                }
                completion(Timeline(entries: entries, policy: .atEnd))
            } catch {
                let entry = TaskEntry(date: Date(), tasks: [], namespace: "", message: "打开 Let’s Do 后继续查看任务", unavailable: true)
                completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(900))))
            }
        }
    }
}

struct TaskWidgetView: View {
    let entry: TaskEntry
    var mode: CalendarWidgetMode = .today
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        WidgetCalendarView(date: entry.date, tasks: entry.tasks, mode: mode, family: family,
                           message: entry.message, unavailable: entry.unavailable, storeNamespace: entry.namespace,
                           isPreview: entry.isPreview)
            .allowsHitTesting(!entry.isPreview)
            .containerBackground(for: .widget) { AppStyle.surface(colorScheme) }
    }
}

struct TodayTasksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LetsDoToday", provider: TaskProvider()) { TaskWidgetView(entry: $0) }
            .configurationDisplayName("今天的任务")
            .description("查看今天和此前未完成的任务，直接勾选完成，或快速记下新的待办。")
            .contentMarginsDisabled()
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct WeekPlanWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LetsDoWeek", provider: TaskProvider()) { TaskWidgetView(entry: $0, mode: .week) }
            .configurationDisplayName("本周计划")
            .description("查看周一至周日的安排和本周尚未完成的任务，点击日期打开当天清单。")
            .contentMarginsDisabled()
            .supportedFamilies([.systemMedium, .systemLarge, .systemExtraLarge])
    }
}

struct MonthPlanWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LetsDoMonth", provider: TaskProvider()) { TaskWidgetView(entry: $0, mode: .month) }
            .configurationDisplayName("月历总览")
            .description("查看整月的任务分布，点击日期继续安排。")
            .contentMarginsDisabled()
            .supportedFamilies([.systemLarge, .systemExtraLarge])
    }
}

@main
struct TodoWidgets: WidgetBundle {
    var body: some Widget {
        TodayTasksWidget()
        WeekPlanWidget()
        MonthPlanWidget()
    }
}
