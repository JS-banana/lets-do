import SwiftUI
import AppKit

struct TaskDetail: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var reminders: MacReminders
    let task: TaskSnapshot
    let dismissal: InspectorDismissal.Handle
    let returnToSearch: (() -> Void)?
    @Environment(TaskSearchSession.self) private var search: TaskSearchSession?
    @ObservedObject var session: TaskEditSession
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.taskTypeface) private var typeface
    @Environment(\.appTheme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var editor = TaskWritingEditorController()
    @State private var showingSchedule = false
    @State private var showingHistory = false
    @State private var showingReminderHandoff = false
    @State private var showingDraftTitleChoice = false

    init(model: AppModel, task: TaskSnapshot, session: TaskEditSession, dismissal: InspectorDismissal.Handle,
         returnToSearch: (() -> Void)? = nil) {
        self.model = model
        self.reminders = model.reminders
        self.task = task
        self.session = session
        self.dismissal = dismissal
        self.returnToSearch = returnToSearch
    }

    private var hasCurrentStore: Bool { model.loaded && model.store === session.store }

    private var editorBinding: Binding<TaskWriting> {
        Binding(get: { session.writing }, set: { value in
            guard hasCurrentStore else { return }
            session.edit(value, in: task)
        })
    }

    private var saveHint: String {
        guard session.changed, session.error == nil, !session.needsTitleChoice else { return "" }
        return session.writing.hasTitle ? "收起时自动保存" : "标题为空，仅保留草稿"
    }

    private var bookmark: Binding<Bool> {
        Binding(get: { task.isBookmarked }, set: { value in
            guard hasCurrentStore else { return }
            model.perform { try $0.setBookmarked(id: task.id, bookmarked: value) }
        })
    }

    private var taskActions: some View {
        TaskEditorMenu {
            Text("创建于\(task.createdAt.formatted(.dateTime.year().month().day().locale(Locale(identifier: "zh_CN"))))")
            if let deletedAt = task.deletedAt {
                Text("删除于\(deletedAt.formatted(.dateTime.year().month().day().locale(Locale(identifier: "zh_CN"))))")
                if task.schedule != .none {
                    Text("原安排：\(AppStyle.scheduleLabel(task.schedule))")
                }
            }
            Button("复制标题和正文", systemImage: "doc.on.doc") {
                TaskWritingEditor.finishEditing()
                let text = session.writing.plainTextForCopy
                guard !text.isEmpty else { return }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            .disabled(session.writing.plainTextForCopy.isEmpty)
            .accessibilityIdentifier("copyTaskText")
            if task.deletedAt == nil {
                Menu {
                    TemplateChoices(editor: editor)
                } label: {
                    Label("插入模板", systemImage: "doc.badge.plus")
                }
                .accessibilityIdentifier("briefTemplates")
                Button("立即保存", systemImage: "square.and.arrow.down", action: saveContent)
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!session.changed || (!session.writing.hasTitle && !session.needsTitleChoice))
                    .accessibilityIdentifier("contentSave")
            }
            Button("版本记录（\(task.revisions.count)）", systemImage: "clock.arrow.circlepath") {
                TaskWritingEditor.finishEditing()
                showingHistory = true
            }
            .disabled(task.revisions.isEmpty && session.otherDrafts.isEmpty)
            if task.deletedAt == nil {
                if !task.isCompleted && (!reminders.autoSync || reminders.handoffStatus(for: task.id) == .needsReview) {
                    Button(reminders.autoSync ? "提醒事项同步待核对…" : "发送到提醒事项…", systemImage: "checklist") {
                        TaskWritingEditor.finishEditing()
                        guard persistEditorDraft() else { return }
                        showingReminderHandoff = true
                    }
                }
                Divider()
                Button("移入回收站", systemImage: "trash", role: .destructive) {
                    TaskWritingEditor.finishEditing()
                    guard persistEditorDraft() else { return }
                    if model.moveToTrash(task) != nil { model.selection = nil }
                }
                .accessibilityIdentifier("trashTask")
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            TaskEditorHeader(closeLabel: "收起任务详情", closeID: "closeTaskDetail",
                             close: { _ = closeDetail() }) {
                if task.deletedAt == nil {
                    TaskCompletionButton(task: task) {
                        TaskWritingEditor.finishEditing()
                        guard persistEditorDraft(), session.commitIfChanged(in: model) else { return }
                        let current = model.tasks.first(where: { $0.id == task.id }) ?? task
                        model.toggleCompletion(current)
                    }
                    .accessibilityIdentifier("detailCompletion")
                    Divider().frame(height: 15)
                    TaskEditorDate(schedule: task.schedule, presented: $showingSchedule,
                                   identifier: "editSchedule") { schedule in
                        guard hasCurrentStore else { return false }
                        return model.perform { try $0.scheduleTask(id: task.id, schedule: schedule) }
                    }
                    Spacer(minLength: 0)
                    if !task.isCompleted {
                        TaskBookmarkButton(bookmarked: bookmark)
                    }
                } else {
                    Text("已移入回收站").font(.callout).foregroundStyle(.secondary)
                    Button("恢复任务") { model.perform { try $0.restoreTask(id: task.id) } }
                    Spacer(minLength: 0)
                }
                taskActions
            }
            if let returnToSearch {
                Button(action: returnToSearch) {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left").font(.caption.weight(.semibold))
                        Text("返回搜索结果").font(.callout)
                    }
                    .foregroundStyle(theme.accentText(colorScheme))
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("returnToSearch")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 22)
                .padding(.top, 4)
            }
            if session.needsTitleChoice && task.deletedAt == nil {
                Button("旧草稿标题有变化，选择保留的标题…", action: saveContent)
                    .font(.callout).buttonStyle(.borderless)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 10)
            }
            if let error = session.error {
                Text(error).font(.callout).foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20)
            }
            if task.heads.count > 1 || !session.otherDrafts.isEmpty {
                Button {
                    TaskWritingEditor.finishEditing()
                    showingHistory = true
                } label: {
                    Label(task.heads.count > 1 ? "有 \(task.heads.count) 个正文分支" : "查看其他本机草稿",
                          systemImage: "arrow.triangle.branch")
                }
                .font(.callout).buttonStyle(.borderless)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20)
            }

            TaskWritingEditor(content: editorBinding, editable: task.deletedAt == nil,
                              datePresented: showingSchedule, controller: editor,
                              status: saveHint, save: saveContent)
                .accessibilityIdentifier("detail-\(task.id.uuidString)")
        }
        .background(theme.surface(colorScheme))
        .background(InspectorDismissal(handle: dismissal, enabled: model.selection == task.id && !showingSchedule && !showingHistory
                                        && !showingReminderHandoff && !showingDraftTitleChoice) { closeDetail() })
        .sheet(isPresented: $showingReminderHandoff) {
            MacReminderHandoffView(reminders: model.reminders, task: task, isCurrent: { hasCurrentStore })
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .inactive, search?.isPresented != true, !showingHistory, !showingDraftTitleChoice, !showingReminderHandoff,
                  (NSApp.keyWindow?.firstResponder as? NSTextInputClient)?.hasMarkedText() != true else { return }
            session.commitIfChanged(in: model)
        }
        .onDisappear { session.commitIfChanged(in: model) }
        .sheet(isPresented: $showingHistory) { versionHistory }
        .confirmationDialog("旧草稿和当前任务的标题不同", isPresented: $showingDraftTitleChoice, titleVisibility: .visible) {
            Button("保留当前任务标题") { commitContent(title: nil) }
            if session.writing.hasTitle {
                Button("使用草稿标题") { commitContent(title: session.writing.title) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("当前任务：\(task.title)\n草稿：\(session.writing.title)")
        }
    }

    private var versionHistory: some View {
        let revisions = task.revisions.sorted {
            $0.createdAt == $1.createdAt ? $0.id.uuidString < $1.id.uuidString : $0.createdAt > $1.createdAt
        }
        let currentID = task.currentNote?.id
        let dateStyle = Date.FormatStyle.dateTime.year().month().day().hour().minute()
            .locale(Locale(identifier: "zh_CN"))
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("备注版本记录").font(.title3.weight(.semibold))
                    Text(task.title).font(typeface.title(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button("完成") { showingHistory = false }.keyboardShortcut(.cancelAction)
            }
            .padding(20)
            Divider()
            if let error = session.error {
                Text(error).font(.callout).foregroundStyle(.red).padding(.horizontal, 20)
            }
            WorkspaceScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if !session.otherDrafts.isEmpty {
                        Text("本机草稿").font(.headline)
                        ForEach(session.otherDrafts) { draft in
                            Button {
                                if hasCurrentStore, session.switchDraft(to: draft, in: task) { showingHistory = false }
                            } label: {
                                HStack {
                                    Text(draft.updatedAt.formatted(dateStyle))
                                    Text(draft.body.isEmpty ? draft.title : draft.body).lineLimit(1)
                                    .font(draft.body.isEmpty ? typeface.title(size: 13) : typeface.note(size: 13))
                                        .foregroundStyle(.secondary)
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right")
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(task.deletedAt != nil)
                        }
                        Divider()
                    }
                    ForEach(revisions) { revision in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(revision.createdAt.formatted(dateStyle)).foregroundStyle(.secondary)
                                if revision.id == currentID {
                                    Text("当前版本").foregroundStyle(theme.accentText(colorScheme))
                                }
                                Spacer()
                                if task.deletedAt == nil && (revision.id != currentID || session.changed || task.heads.count > 1) {
                                    Button("恢复此版本") {
                                        TaskWritingEditor.finishEditing()
                                        if hasCurrentStore, session.restore(revision, in: task) { showingHistory = false }
                                    }
                                    .buttonStyle(.borderless)
                                    .help("将此备注放入编辑器，保留历史版本")
                                }
                            }
                            .font(.callout)
                            if revision.body.isEmpty {
                                Text("没有备注").foregroundStyle(.secondary)
                            } else {
                                Text(TaskWritingText.preview(revision, typeface: typeface)).textSelection(.enabled)
                                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        if revision.id != revisions.last?.id { Divider() }
                    }
                }
                .padding(20).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: 460, height: 420)
        .background(theme.surface(colorScheme))
    }

    @discardableResult
    private func commitContent(title: String?) -> Bool {
        guard hasCurrentStore else { return false }
        return model.perform { _ in try session.commit(title: title) }
    }

    private func saveContent() {
        guard hasCurrentStore, task.deletedAt == nil, session.changed else { return }
        if session.needsTitleChoice {
            if TaskStore.titleChange(session.writing.title, from: task.title) == nil { commitContent(title: nil) }
            else { showingDraftTitleChoice = true }
            return
        }
        guard session.writing.hasTitle else { return }
        commitContent(title: session.titleChange)
    }

    @discardableResult
    private func closeDetail() -> Bool {
        guard model.editSession === session else { return true }
        TaskWritingEditor.finishEditing()
        return session.close(in: model)
    }

    @discardableResult
    private func persistEditorDraft() -> Bool {
        guard hasCurrentStore else { return false }
        return session.persist(in: model.tasks.first { $0.id == task.id } ?? task)
    }
}

/// Observe clicks without placing a transparent hit target over the workspace.
struct InspectorDismissal: NSViewRepresentable {
    /// Keyboard/menu navigation bypasses the outside-click monitor. Use the same
    /// close check without retaining the previous editor after switching tasks.
    final class Handle {
        weak var current: Coordinator?

        func closeIfNeeded() -> Bool {
            guard let current else { return true }
            return current.enabled && current.dismiss()
        }
    }

    @Environment(TaskSearchSession.self) private var search: TaskSearchSession?
    var handle: Handle?
    let enabled: Bool
    let dismiss: () -> Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        handle?.current = context.coordinator
        context.coordinator.handle = handle
        context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { [weak view, weak search, coordinator = context.coordinator] event in
            guard coordinator.enabled, let view, let window = view.window, event.window === window,
                  search?.isPresented != true else { return event }
            if event.type == .keyDown {
                guard event.keyCode == 53,
                      (window.firstResponder as? NSTextInputClient)?.hasMarkedText() != true else { return event }
                _ = coordinator.dismiss()
                return nil
            }
            guard search?.focus.isTrigger(event) != true,
                  !view.bounds.contains(view.convert(event.locationInWindow, from: nil)) else { return event }
            return coordinator.dismiss() ? event : nil
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.dismiss = dismiss
        context.coordinator.enabled = enabled
    }
    func makeCoordinator() -> Coordinator { Coordinator(enabled: enabled, dismiss: dismiss) }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
        coordinator.monitor = nil
        if coordinator.handle?.current === coordinator { coordinator.handle?.current = nil }
    }

    final class Coordinator {
        weak var handle: Handle?
        var dismiss: () -> Bool
        var enabled: Bool
        var monitor: Any?
        init(enabled: Bool, dismiss: @escaping () -> Bool) {
            self.enabled = enabled
            self.dismiss = dismiss
        }
    }
}
