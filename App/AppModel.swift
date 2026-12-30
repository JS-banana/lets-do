import AppKit
import Combine
import Foundation
import WidgetKit
import EventKit

@MainActor
final class AppModel: ObservableObject {
    private(set) var libraryID = UUID()
    private(set) var snapshotGeneration = 0
    @Published var tasks: [TaskSnapshot] = [] {
        didSet { snapshotGeneration &+= 1 }
    }
    /// Tasks left out of `tasks` because a record could not be read; their records stay untouched.
    @Published private(set) var unreadableTasks = 0
    private(set) var unreadableIDs: Set<UUID> = []
    @Published var status = "正在打开任务库…"
    @Published var error: String?
    @Published private(set) var editSession: TaskEditSession?
    var selection: UUID? {
        get { editSession?.taskID }
        set {
            guard newValue != selection else { return }
            guard let store, let task = tasks.first(where: { $0.id == newValue }) else {
                editSession = nil
                return
            }
            editSession = TaskEditSession(task: task, store: store)
        }
    }
    @Published var storePath = ""
    @Published var loaded = false
    struct UndoFeedback: Identifiable, Equatable {
        enum Action: Equatable {
            case completion(previousCompletedAt: Date?, committedCompletedAt: Date?, committedUpdatedAt: Date?)
            case trash(deletedAt: Date, deadline: Date)

            var isTrash: Bool {
                if case .trash = self { return true }
                return false
            }
        }

        let id = UUID()
        let taskID: UUID
        let title: String
        let action: Action
        let storePath: String

        var description: String {
            switch action {
            case .completion(let previousCompletedAt, _, _):
                return (previousCompletedAt != nil ? "撤销设为未完成：" : "撤销完成：") + title
            case .trash:
                return "撤销删除：" + title
            }
        }

        func canUndo(in tasks: [TaskSnapshot], storePath: String, now: Date = Date()) -> Bool {
            guard self.storePath == storePath,
                  let task = tasks.first(where: { $0.id == taskID }) else { return false }
            switch action {
            case let .completion(_, committedCompletedAt, committedUpdatedAt):
                return task.deletedAt == nil
                    && TaskStore.sameTimestamp(task.completedAt, committedCompletedAt)
                    && (committedUpdatedAt.map { TaskStore.sameTimestamp(task.updatedAt, $0) } ?? true)
            case let .trash(deletedAt, deadline):
                return now <= deadline && TaskStore.sameTimestamp(task.deletedAt, deletedAt)
            }
        }

        @MainActor
        @discardableResult
        func apply(to store: TaskStore) throws -> Bool {
            switch action {
            case let .completion(previousCompletedAt, committedCompletedAt, committedUpdatedAt):
                return try store.undoCompletion(id: taskID, expectedCompletedAt: committedCompletedAt,
                                                expectedUpdatedAt: committedUpdatedAt,
                                                restoreCompletedAt: previousCompletedAt)
            case let .trash(deletedAt, deadline):
                return try store.undoMoveToTrash(id: taskID, expectedDeletedAt: deletedAt, notAfter: deadline)
            }
        }
    }
    @Published private(set) var undoFeedback: UndoFeedback?
    private var undoTimeout: Task<Void, Never>?
    var undoWindow: Duration = .seconds(8)
    let capture = CaptureDraft()
    let reminders: MacReminders
    private var reminderChanges: AnyCancellable?
    private let localChanges = PassthroughSubject<Void, Never>()
    private var localReminderChanges: AnyCancellable?
    private var lastReminderDigest: Int?

    init(reminders: MacReminders = MacReminders()) {
        self.reminders = reminders
        reminders.deferredTrashTaskID = { [weak self] in
            guard let feedback = self?.undoFeedback, feedback.action.isTrash else { return nil }
            return feedback.taskID
        }
        localReminderChanges = localChanges
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] in
                Task { @MainActor in
                    guard let self, self.reminders.autoSync else { return }
                    await self.reminders.refreshIfConnected()
                }
            }
        reminderChanges = NotificationCenter.default.publisher(for: .EKEventStoreChanged)
            .debounce(for: .milliseconds(350), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor in await self?.reminders.refreshIfConnected() }
            }
    }
    private(set) var store: TaskStore?
    private var taskToOpen: UUID?
    private var waitingToOpenNoticeShown = false

    var selected: TaskSnapshot? { tasks.first { $0.id == selection } }
    var active: [TaskSnapshot] { tasks.filter { $0.deletedAt == nil } }

    func scheduled(on day: Day) -> [TaskSnapshot] {
        active.filter { $0.schedule.dayRange(in: .current)?.contains(day) == true }
            .sorted(by: TaskSnapshot.scheduledOrder)
    }

    func start() async {
        let previousPath = storePath
        let previousSelection = selection
        capture.detach()
        reminders.attach(nil)
        lastReminderDigest = nil
        clearUndoFeedback(flushDeferredTrash: false)
        loaded = false
        libraryID = UUID()
        tasks = []
        unreadableTasks = 0
        unreadableIDs = []
        selection = nil
        storePath = ""
        status = "正在打开任务库…"
        do {
            let blockedSession = StoreSession.isLocalBuild ? nil : try StoreSession.blockExtensions()
            try store?.close()
            store = nil
            // The blocked session prevents an old widget from committing an Intent during replacement.
            let retiringWidgets = blockedSession == nil ? [] : WidgetExtensionRecovery.retireReplacedProcesses()
            let session = try StoreSession.forMainApp(blockedSession: blockedSession)
            let directory = try session.directory()
            let opened = try TaskStore(directory: directory, session: StoreSession.isLocalBuild ? nil : session)
            try attach(store: opened, status: StoreSession.isLocalBuild ? "独立本地测试库" : "本机任务库",
                       previousPath: previousPath, previousSelection: previousSelection)
            Task { await reminders.refreshIfConnected(onActivation: NSApp.isActive) }
            if !retiringWidgets.isEmpty {
                await WidgetExtensionRecovery.waitForExit(retiringWidgets)
                guard store === opened else { return }
            }
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            try? store?.close()
            store = nil
            tasks = []
            unreadableTasks = 0
            unreadableIDs = []
            selection = nil
            storePath = ""
            self.error = "存储未打开：\(error.localizedDescription) 原库已保留。"
            status = "启动失败 · 没有删库重建"
        }
    }

    func attach(store opened: TaskStore, status: String = "本机任务库",
                previousPath: String? = nil, previousSelection: UUID? = nil) throws {
        clearUndoFeedback(flushDeferredTrash: false)
        lastReminderDigest = nil
        selection = nil
        opened.onChange = { [weak self] in self?.reload() }
        opened.onHistoryReadFailure = { [weak self] in self?.status = "本机历史读取失败；本机数据保留" }
        libraryID = UUID()
        store = opened
        storePath = opened.directory.path
        apply(try opened.startMainSession())
        if selection == nil, previousPath == storePath,
           let previousSelection, tasks.contains(where: { $0.id == previousSelection }) {
            selection = previousSelection
        }
        self.status = status
        loaded = true
        capture.attach(to: opened, tasks: tasks, skipping: unreadableIDs)
        reminders.attach(opened)
    }

    func openTask(id: UUID) {
        taskToOpen = id
        waitingToOpenNoticeShown = false
        if loaded { reload() }
    }

    @discardableResult
    func reload() -> Bool {
        do {
            guard let store else { return false }
            apply(try store.readableSnapshots())
            WidgetCenter.shared.reloadAllTimelines()
            return true
        } catch {
            // A transient read error does not mean the library became empty.
            self.error = error.localizedDescription
            return false
        }
    }

    private func apply(_ read: TaskStore.ReadableTasks) {
        tasks = read.tasks
        if let feedback = undoFeedback, !feedback.canUndo(in: tasks, storePath: storePath) {
            clearUndoFeedback(flushDeferredTrash: true)
        }
        var digest = Hasher()
        for task in tasks {
            digest.combine(task.id)
            digest.combine(task.title)
            digest.combine(task.isCompleted)
            digest.combine(task.deletedAt != nil)
            switch task.schedule {
            case .none: digest.combine(0)
            case let .week(start): digest.combine(1); digest.combine(start)
            case let .allDay(start, end): digest.combine(2); digest.combine(start); digest.combine(end)
            case let .timed(start, end, zone):
                digest.combine(3); digest.combine(start); digest.combine(end); digest.combine(zone)
            }
        }
        let nextDigest = digest.finalize()
        if lastReminderDigest != nextDigest {
            lastReminderDigest = nextDigest
            localChanges.send()
        }
        unreadableTasks = read.unreadableCount
        unreadableIDs = read.unreadableIDs
        if let id = taskToOpen {
            if tasks.contains(where: { $0.id == id }) {
                taskToOpen = nil
                selection = id
            } else if read.unreadableIDs.contains(id) {
                // Keep the request; the task opens once its records can be read again.
                if !waitingToOpenNoticeShown {
                    waitingToOpenNoticeShown = true
                    error = "这条任务暂时无法读取，原记录已保留；恢复后会自动打开。"
                }
            } else {
                taskToOpen = nil
                selection = nil
                error = "没有找到这条任务。请检查当前任务库。"
            }
        }
    }

    // Success describes the action; snapshot read errors are reported separately by reload().
    @discardableResult
    func perform(_ action: (TaskStore) throws -> Void) -> Bool {
        do {
            guard let store, loaded else { throw AppError.unavailable("存储尚未就绪，请稍后重试。") }
            // TaskStore synchronously publishes committed snapshots before returning.
            try action(store)
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    private var undoWindowSeconds: TimeInterval {
        Double(undoWindow.components.seconds) + Double(undoWindow.components.attoseconds) / 1e18
    }

    @discardableResult
    func toggleCompletion(_ task: TaskSnapshot) -> UndoFeedback? {
        var change: TaskStore.CompletionChange?
        guard perform({ change = try $0.toggleCompletionForUndo(id: task.id, completed: !task.isCompleted) }),
              let change else { return nil }
        // A completed task already has a unique `completedAt` timestamp; only a reopen
        // (nil `completedAt`) needs `updatedAt` to distinguish an external complete+reopen.
        let expectedUpdatedAt: Date? = change.committedCompletedAt == nil ? change.committedUpdatedAt : nil
        return recordUndo(taskID: task.id, title: task.title,
                          action: .completion(previousCompletedAt: change.previousCompletedAt,
                                              committedCompletedAt: change.committedCompletedAt,
                                              committedUpdatedAt: expectedUpdatedAt),
                          duration: undoWindow)
    }

    @discardableResult
    func moveToTrash(_ task: TaskSnapshot) -> UndoFeedback? {
        var deletedAt: Date?
        guard perform({ deletedAt = try $0.moveToTrash(id: task.id) }), let deletedAt else { return nil }
        let deadline = deletedAt.addingTimeInterval(undoWindowSeconds)
        let remaining = deadline.timeIntervalSinceNow
        guard remaining > 0 else {
            clearUndoFeedback(flushDeferredTrash: true)
            flushRemindersIfAutoSync()
            return nil
        }
        return recordUndo(taskID: task.id, title: task.title,
                          action: .trash(deletedAt: deletedAt, deadline: deadline),
                          duration: .seconds(remaining))
    }

    private func recordUndo(taskID: UUID, title: String, action: UndoFeedback.Action,
                            duration: Duration) -> UndoFeedback {
        clearUndoFeedback(flushDeferredTrash: true)
        let feedback = UndoFeedback(taskID: taskID, title: title, action: action, storePath: storePath)
        undoFeedback = feedback
        // The undo window belongs to the action, even if all main windows close.
        undoTimeout = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled, self?.undoFeedback?.id == feedback.id else { return }
            self?.clearUndoFeedback(flushDeferredTrash: true)
        }
        return feedback
    }

    private func flushRemindersIfAutoSync() {
        guard reminders.autoSync else { return }
        Task { @MainActor [weak self] in
            guard let self, self.reminders.autoSync else { return }
            await self.reminders.refreshIfConnected()
        }
    }

    private func clearUndoFeedback(flushDeferredTrash: Bool) {
        let previous = undoFeedback
        undoTimeout?.cancel()
        undoTimeout = nil
        undoFeedback = nil
        guard flushDeferredTrash, let previous, previous.action.isTrash,
              previous.storePath == storePath,
              tasks.first(where: { $0.id == previous.taskID })?.deletedAt != nil else { return }
        flushRemindersIfAutoSync()
    }

    func undoLastAction() {
        guard let feedback = undoFeedback, feedback.canUndo(in: tasks, storePath: storePath) else {
            clearUndoFeedback(flushDeferredTrash: true)
            return
        }
        var applied = false
        if perform({ applied = try feedback.apply(to: $0) }) {
            clearUndoFeedback(flushDeferredTrash: !applied)
        }
    }

    func create(title: String, id: UUID, schedule: TaskSchedule = .none,
                body: String = "", formatting: NoteFormatting? = nil, bookmarked: Bool = false) -> Bool {
        perform {
            try $0.createTask(id: id, title: title, schedule: schedule, body: body, formatting: formatting, bookmarked: bookmarked)
        }
    }

    func move(id: UUID, to day: Day) {
        guard let task = tasks.first(where: { $0.id == id }) else { return }
        perform { store in
            let schedule: TaskSchedule = task.schedule == .none ? .allDay(start: day, endExclusive: day.adding(days: 1))
                : try task.schedule.moved(to: day, displayTimeZone: .current)
            try store.scheduleTask(id: id, schedule: schedule)
        }
    }
}
