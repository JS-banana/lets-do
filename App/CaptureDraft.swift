import Foundation
import SwiftUI

/// The main sheet and quick window edit one recoverable capture draft.
@MainActor
final class CaptureDraft: ObservableObject {
    @Published var content = TaskWriting() {
        didSet {
            if content.title != oldValue.title || !content.hasText { recognizeTitleDate() }
            persist()
        }
    }
    @Published var plan = ScheduleForm() {
        didSet {
            if !restoring && !applyingTitleDate { explicitDate = true; dateFromTitle = false }
            persist()
        }
    }
    @Published private(set) var errorMessage: String?
    @Published private var defaultBookmark = false
    @Published private var bookmarkChoice: Bool?
    var bookmarked: Bool {
        get { bookmarkChoice ?? defaultBookmark }
        set { bookmarkChoice = newValue; persist() }
    }
    @Published var mainWindowID: UUID?
    /// Tracks when the standalone quick-capture window owns an empty draft's defaults so
    /// passive main-window navigation does not overwrite them before the user types.
    var quickWindowOpen = false
    private(set) var id = UUID()
    private weak var store: TaskStore?
    private var path: String?
    private var restoring = false
    private var explicitDate = false
    /// The plan was proposed by a date phrase in the title, not chosen by the user.
    private(set) var dateFromTitle = false
    /// The user declined title dates for this draft; cleared when the draft is emptied.
    private var titleDateIgnored = false
    private var applyingTitleDate = false
    /// The entry's own default plan, restored when the title no longer names a date.
    private var defaultSchedule: TaskSchedule = .none
    private var pendingEntry: (schedule: TaskSchedule, bookmarked: Bool)?
    var today: () -> Day = { Day(date: Date(), timeZone: .current) }

    func begin(schedule: TaskSchedule = .none, bookmarked: Bool = false) {
        guard store != nil else { pendingEntry = (schedule, bookmarked); return }
        defaultSchedule = schedule
        if !content.hasText { defaultBookmark = bookmarked }
        if !content.hasText && !explicitDate {
            plan = ScheduleForm(schedule: schedule)
            explicitDate = false
        }
    }

    /// Every entry proposes the date named in its title until the user picks one.
    /// Removing the phrase returns to the entry's own default.
    private func recognizeTitleDate() {
        guard !restoring else { return }
        if !content.hasText { titleDateIgnored = false }
        guard !titleDateIgnored, !explicitDate || dateFromTitle else { return }
        let recognized = TitleDate.schedule(in: content.title, today: today())
        guard recognized != nil || dateFromTitle else { return }
        applyingTitleDate = true
        defer { applyingTitleDate = false }
        let schedule = recognized ?? defaultSchedule
        if plan.schedule != schedule { plan = ScheduleForm(schedule: schedule) }
        dateFromTitle = recognized != nil
        explicitDate = dateFromTitle
        // The content observer persists right after, with the final plan and its source.
    }

    /// Returns to the entry's default plan and stops recognising dates until the draft is emptied.
    func ignoreTitleDate() {
        applyingTitleDate = true
        plan = ScheduleForm(schedule: defaultSchedule)
        dateFromTitle = false
        explicitDate = false
        titleDateIgnored = true
        applyingTitleDate = false
        persist()
    }

    /// Drafts of tasks in `skipping` stay on disk untouched: their task exists but cannot be read now.
    func attach(to store: TaskStore, tasks: [TaskSnapshot], skipping: Set<UUID> = []) {
        self.store = store
        if path != store.directory.path {
            restoring = true
            mainWindowID = nil
            path = store.directory.path
            content = TaskWriting(); plan = ScheduleForm(); id = UUID(); errorMessage = nil
            defaultBookmark = false; bookmarkChoice = nil
            explicitDate = false; dateFromTitle = false; titleDateIgnored = false
            do {
                for draft in try store.drafts().filter({ $0.kind == .capture }) {
                    if skipping.contains(draft.taskID) { continue }
                    if tasks.contains(where: { $0.id == draft.taskID }) { try store.removeDraft(id: draft.id) }
                    else {
                        id = draft.id
                        content = TaskWriting(title: draft.title, body: draft.body, formatting: draft.formatting)
                        plan = ScheduleForm(schedule: draft.captureSchedule ?? .none)
                        bookmarkChoice = draft.captureBookmarked ?? false
                        explicitDate = draft.captureSchedule != nil
                        dateFromTitle = draft.captureScheduleFromTitle == true
                        break
                    }
                }
            } catch { errorMessage = "草稿恢复失败，原文件保留：\(error.localizedDescription)" }
            restoring = false
        }
        if let entry = pendingEntry {
            pendingEntry = nil
            begin(schedule: entry.schedule, bookmarked: entry.bookmarked)
        }
    }

    func detach() {
        TaskWritingEditor.finishEditing()
        persist()
        store = nil
    }

    @discardableResult
    func persist() -> Bool {
        if restoring || applyingTitleDate { return true }
        guard let store else { return !content.hasText }
        do {
            if !content.hasText { try store.removeDraft(id: id); errorMessage = nil }
            else {
                try store.saveDraft(LocalDraft(formatVersion: 1, id: id, taskID: id, kind: .capture,
                    title: content.title, body: content.body, parentIDs: [], updatedAt: Date(),
                    captureSchedule: plan.schedule, formatting: content.formatting,
                    captureScheduleFromTitle: dateFromTitle ? true : nil, captureBookmarked: bookmarked ? true : nil))
                errorMessage = nil
            }
            return true
        } catch {
            errorMessage = "草稿未能保存：\(error.localizedDescription)"
            return false
        }
    }

    func save(using model: AppModel) -> Bool {
        TaskWritingEditor.finishEditing()
        let savedID = id
        guard model.create(title: content.title, id: savedID, schedule: plan.schedule,
                           body: content.body, formatting: content.formatting, bookmarked: bookmarked) else { return false }
        var cleanupMessage: String?
        do { try store?.removeDraft(id: savedID) }
        catch { cleanupMessage = "任务已保存；草稿清理失败，重启会按 UUID 核对。" }
        restoring = true
        content = TaskWriting(); plan = ScheduleForm(); id = UUID(); errorMessage = cleanupMessage
        defaultBookmark = false; bookmarkChoice = nil
        explicitDate = false; dateFromTitle = false; titleDateIgnored = false
        restoring = false
        return true
    }
}

/// Recognises a Chinese date phrase at the start or end of a capture title.
/// The title itself is never rewritten; the result only proposes a plan.
enum TitleDate {
    private static let weekdays: [(String, Int)] = [("一", 0), ("二", 1), ("三", 2), ("四", 3), ("五", 4), ("六", 5), ("日", 6), ("天", 6)]

    private enum Meaning {
        case offset(Int)
        case weekday(Int, week: Int?) // week nil: the next such day from today
        case weekend(nextWeek: Bool)  // this weekend includes today when today is Saturday or Sunday
        case wholeWeek(Int)
    }

    private static let phrases: [(String, Meaning)] = {
        var values: [(String, Meaning)] = [
            ("今天", .offset(0)), ("今日", .offset(0)), ("今晚", .offset(0)),
            ("明天", .offset(1)), ("明日", .offset(1)), ("明晚", .offset(1)),
            ("后天", .offset(2)), ("大后天", .offset(3)),
            ("本周", .wholeWeek(0)), ("这周", .wholeWeek(0)), ("下周", .wholeWeek(1)),
            ("周末", .weekend(nextWeek: false)), ("本周末", .weekend(nextWeek: false)),
            ("这周末", .weekend(nextWeek: false)), ("下周末", .weekend(nextWeek: true))
        ]
        for (prefix, week) in [("", nil), ("本", 0), ("这", 0), ("下", 1)] as [(String, Int?)] {
            for unit in ["周", "星期", "礼拜"] {
                for (name, index) in weekdays { values.append((prefix + unit + name, .weekday(index, week: week))) }
            }
        }
        return values.sorted { $0.0.count > $1.0.count }
    }()

    /// A phrase after one of these names another time ("上周五", "每周五", "下下周") that is not supported.
    private static let unsupportedLeads: Set<Character> = ["上", "每", "下", "隔"]
    private static let edges = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
    private static let leadingDate = try! NSRegularExpression(
        pattern: #"^(\d{1,2})(?:月(\d{1,2})(?!\d)[日号]?|/(\d{1,2})(?![\d/]))"#)
    private static let trailingDate = try! NSRegularExpression(
        pattern: #"(?<![\d/年])(\d{1,2})(?:月(\d{1,2})[日号]?|/(\d{1,2}))$"#)

    static func schedule(in title: String, today: Day) -> TaskSchedule? {
        let text = title.trimmingCharacters(in: edges)
        guard !text.isEmpty else { return nil }
        if let day = monthDay(in: text, today: today) { return .singleDay(day) }
        guard let meaning = phrase(in: text), let monday = today.weekStart else { return nil }
        switch meaning {
        case .offset(let days):
            return today.addingIfPossible(days: days).map { .singleDay($0) }
        case .wholeWeek(let weeks):
            return monday.addingIfPossible(days: 7 * weeks).map { .week(start: $0) }
        case .weekend(let nextWeek):
            guard let saturday = monday.addingIfPossible(days: nextWeek ? 12 : 5) else { return nil }
            return .singleDay(!nextWeek && today > saturday ? today : saturday)
        case .weekday(let index, let week):
            guard var day = monday.addingIfPossible(days: 7 * (week ?? 0) + index) else { return nil }
            if week == nil && day < today {
                guard let next = day.addingIfPossible(days: 7) else { return nil }
                day = next
            }
            return .singleDay(day)
        }
    }

    /// The longest phrase at either end. A phrase at the end led by an unsupported
    /// qualifier yields nothing rather than a shorter, wrong reading.
    private static func phrase(in text: String) -> Meaning? {
        for (phrase, meaning) in phrases {
            if text.hasPrefix(phrase) { return meaning }
            if text.hasSuffix(phrase) {
                let lead = text.dropLast(phrase.count).last
                return lead.map(unsupportedLeads.contains) == true ? nil : meaning
            }
        }
        return nil
    }

    /// "11月20日", "11月20" and "11/20" mean the next such date, this year or a later one.
    private static func monthDay(in text: String, today: Day) -> Day? {
        let range = NSRange(text.startIndex..., in: text)
        guard let match = leadingDate.firstMatch(in: text, range: range) ?? trailingDate.firstMatch(in: text, range: range)
        else { return nil }
        func number(_ group: Int) -> Int? {
            Range(match.range(at: group), in: text).flatMap { Int(text[$0]) }
        }
        guard let month = number(1), let date = number(2) ?? number(3),
              let year = Int(today.rawValue.prefix(4)) else { return nil }
        // February 29 waits for the next leap year; other invalid dates never match.
        for candidate in year...(year + 4) {
            guard let day = try? Day(String(format: "%04d-%02d-%02d", candidate, month, date)) else { continue }
            if day >= today { return day }
        }
        return nil
    }
}
