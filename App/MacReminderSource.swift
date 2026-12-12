@preconcurrency import EventKit
import Foundation

enum ReminderDue: Codable, Equatable, Sendable {
    case day(Day)
    case time(Date, timeZoneID: String)

    var components: DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        switch self {
        case let .day(day):
            calendar.timeZone = .gmt
            var result = calendar.dateComponents([.year, .month, .day], from: day.date(in: .gmt))
            result.calendar = calendar
            return result
        case let .time(date, zone):
            calendar.timeZone = TimeZone(identifier: zone) ?? .current
            var result = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            result.calendar = calendar
            result.timeZone = calendar.timeZone
            return result
        }
    }
}

struct ReminderPatch {
    var title: String?
    // An absent patch preserves the deadline; a present nil clears it.
    var due: ReminderDue??
    var completed: Bool?
    var marker: URL?

    var isEmpty: Bool { title == nil && due == nil && completed == nil && marker == nil }
}

struct MacReminderScope: Codable, Hashable, Sendable {
    let sourceID: String
    let listID: String
}

struct MacReminderList: Identifiable, Equatable, Sendable {
    let scope: MacReminderScope
    let title: String
    let sourceTitle: String
    var id: String { scope.listID }
}

struct MacReminderCandidate: Identifiable, Equatable, Sendable {
    let id: String
    let externalID: String
    let scope: MacReminderScope
    let title: String
    let notes: String
    let completed: Bool
    var dueLabel: String? = nil
    var marker: URL? = nil

    var dueDay: Day?
    var recurring = false
    var requiresManualImport: Bool { marker != nil || recurring }
    var canAutoImport: Bool {
        !requiresManualImport && (try? TaskStore.validTitle(title)) != nil && notes.utf8.count <= 1_000_000
    }

    static func dueLabel(for components: DateComponents?) -> String? {
        guard let components, let year = components.year, let month = components.month, let day = components.day else { return nil }
        let date = String(format: "%04d-%02d-%02d", year, month, day)
        guard let hour = components.hour else { return date }
        let clock = String(format: "%02d:%02d", hour, components.minute ?? 0)
        let zone = components.timeZone
        return [date, clock, zone?.identifier].compactMap { $0 }.joined(separator: " ")
    }
}

@MainActor
protocol MacReminderSource {
    var authorized: Bool { get }
    var canRequestPermission: Bool { get }
    func requestAccess() async throws
    func lists() -> [MacReminderList]
    func reminders(in scope: MacReminderScope, includingCompleted: Bool) async throws -> [MacReminderCandidate]
    func current(_ id: String) -> MacReminderCandidate?
    func create(title: String, due: ReminderDue?, marker: URL, in scope: MacReminderScope) throws -> MacReminderCandidate
    func update(_ localID: String, expecting scope: MacReminderScope, marker: URL?, externalID: String,
                _ patch: ReminderPatch) throws -> MacReminderCandidate
    func remove(_ localID: String, expecting scope: MacReminderScope, marker: URL, externalID: String) throws
}

@MainActor
final class SystemReminderSource: MacReminderSource {
    private let events = EKEventStore()
    var authorized: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }
    var canRequestPermission: Bool { EKEventStore.authorizationStatus(for: .reminder) == .notDetermined }

    func requestAccess() async throws {
        let _: Bool = try await withCheckedThrowingContinuation { continuation in
            events.requestFullAccessToReminders { @Sendable granted, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: granted) }
            }
        }
    }

    func lists() -> [MacReminderList] {
        events.calendars(for: .reminder).compactMap { calendar -> MacReminderList? in
            guard calendar.allowsContentModifications, let scope = Self.scope(calendar),
                  let source = calendar.source else { return nil }
            return MacReminderList(scope: scope, title: calendar.title, sourceTitle: source.title)
        }.sorted {
            ($0.sourceTitle, $0.title, $0.id) < ($1.sourceTitle, $1.title, $1.id)
        }
    }

    private nonisolated static func scope(_ calendar: EKCalendar) -> MacReminderScope? {
        guard let source = calendar.source else { return nil }
        return MacReminderScope(sourceID: source.sourceIdentifier, listID: calendar.calendarIdentifier)
    }

    private nonisolated static func candidate(_ reminder: EKReminder) -> MacReminderCandidate? {
        guard let calendar = reminder.calendar, let listScope = scope(calendar) else { return nil }
        let components = reminder.dueDateComponents
        var dueDay: Day?
        if let y = components?.year, let m = components?.month, let d = components?.day {
            dueDay = try? Day(String(format: "%04d-%02d-%02d", y, m, d))
        }
        return MacReminderCandidate(id: reminder.calendarItemIdentifier,
                                    externalID: reminder.calendarItemExternalIdentifier ?? "",
                                    scope: listScope, title: reminder.title ?? "",
                                    notes: reminder.notes ?? "", completed: reminder.isCompleted,
                                    dueLabel: MacReminderCandidate.dueLabel(for: components), marker: reminder.url,
                                    dueDay: dueDay, recurring: reminder.hasRecurrenceRules)
    }

    func current(_ id: String) -> MacReminderCandidate? {
        guard authorized, let reminder = events.calendarItem(withIdentifier: id) as? EKReminder else { return nil }
        return Self.candidate(reminder)
    }

    private func writableCalendar(_ scope: MacReminderScope) throws -> EKCalendar {
        guard authorized, let list = events.calendar(withIdentifier: scope.listID),
              list.allowsContentModifications, Self.scope(list) == scope else {
            throw AppError.unavailable("提醒事项清单不可用，请重新选择。")
        }
        return list
    }

    func create(title: String, due: ReminderDue?, marker: URL, in scope: MacReminderScope) throws -> MacReminderCandidate {
        let list = try writableCalendar(scope)
        let reminder = EKReminder(eventStore: events)
        reminder.calendar = list
        reminder.title = title
        reminder.url = marker
        reminder.dueDateComponents = due?.components
        try events.save(reminder, commit: true)
        guard let saved = Self.candidate(reminder) else { throw AppError.unavailable("发送状态待核对。") }
        return saved
    }

    private func checkedReminder(_ localID: String, scope: MacReminderScope, marker: URL?,
                                 externalID: String) throws -> EKReminder? {
        _ = try writableCalendar(scope)
        guard let item = events.calendarItem(withIdentifier: localID) else { return nil }
        guard let reminder = item as? EKReminder, let list = reminder.calendar,
              list.allowsContentModifications, Self.scope(list) == scope, reminder.url == marker,
              !externalID.isEmpty, reminder.calendarItemExternalIdentifier == externalID else {
            throw AppError.unavailable("提醒事项身份已变化，请刷新核对。")
        }
        return reminder
    }

    func update(_ localID: String, expecting scope: MacReminderScope, marker: URL?, externalID: String,
                _ patch: ReminderPatch) throws -> MacReminderCandidate {
        guard let reminder = try checkedReminder(localID, scope: scope, marker: marker, externalID: externalID),
              !reminder.hasRecurrenceRules else {
            throw AppError.unavailable("原提醒已变化，请刷新核对。")
        }
        if let title = patch.title { reminder.title = title }
        if let due = patch.due { reminder.dueDateComponents = due?.components }
        if let completed = patch.completed { reminder.isCompleted = completed }
        if let marker = patch.marker { reminder.url = marker }
        try events.save(reminder, commit: true)
        guard let saved = Self.candidate(reminder) else { throw AppError.unavailable("提醒事项更新待核对。") }
        return saved
    }

    func remove(_ localID: String, expecting scope: MacReminderScope, marker: URL, externalID: String) throws {
        guard let reminder = try checkedReminder(localID, scope: scope, marker: marker, externalID: externalID) else {
            // EventKit can change local identifiers during a full sync.
            let stillPresent = events.calendarItems(withExternalIdentifier: externalID).contains { item in
                guard let list = item.calendar else { return false }
                return Self.scope(list) == scope && item.url == marker
            }
            if stillPresent { throw AppError.unavailable("提醒事项标识已更新，请刷新核对。") }
            return
        }
        guard !reminder.hasRecurrenceRules else { throw AppError.unavailable("原提醒已成为重复提醒，已保留原系列。") }
        try events.remove(reminder, commit: true)
    }

    func reminders(in scope: MacReminderScope, includingCompleted: Bool) async throws -> [MacReminderCandidate] {
        let list = try writableCalendar(scope)
        let predicate = includingCompleted ? events.predicateForReminders(in: [list]) :
            events.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: [list])
        return try await withCheckedThrowingContinuation { continuation in
            events.fetchReminders(matching: predicate) { @Sendable reminders in
                guard let reminders else {
                    continuation.resume(throwing: AppError.unavailable("读取提醒事项失败，请稍后刷新。"))
                    return
                }
                continuation.resume(returning: reminders.compactMap(Self.candidate))
            }
        }
    }
}
