import Combine
import Foundation

/// Windows showing the same selection share one edit buffer and one draft ID.
/// Only a committed revision advances the edit to a fresh ID.
@MainActor
final class TaskEditSession: ObservableObject {
    let taskID: UUID
    let store: TaskStore
    @Published private(set) var writing: TaskWriting
    @Published private(set) var needsTitleChoice = false
    @Published private(set) var otherDrafts: [LocalDraft] = []
    @Published private(set) var error: String?

    private var baseline: TaskWriting
    private var baselineParents: [UUID]
    private var parents: [UUID]
    private var draftID = UUID()
    private var committedSourceID: UUID?

    var changed: Bool { writing != baseline || Set(parents) != Set(baselineParents) }
    var titleChange: String? { TaskStore.titleChange(writing.title, from: baseline.title) }

    init(task: TaskSnapshot, store: TaskStore) {
        self.store = store
        taskID = task.id
        let note = task.currentNote
        let saved = TaskWriting(title: task.title, body: note?.body ?? "", formatting: note?.formatting)
        baseline = saved
        writing = saved
        baselineParents = note.map { [$0.id] } ?? []
        parents = baselineParents
        do {
            let drafts = try store.drafts().filter { $0.kind == .editor && $0.taskID == task.id }
            for draft in drafts {
                if draft.isCommitted(in: task) {
                    try? store.removeDraft(id: draft.id)
                } else {
                    otherDrafts.append(draft)
                }
            }
            if let draft = otherDrafts.first { load(draft, in: task) }
        } catch {
            self.error = "草稿恢复失败，原文件保留：\(error.localizedDescription)"
        }
    }

    func edit(_ value: TaskWriting, in task: TaskSnapshot) {
        if needsTitleChoice, TaskStore.titleChange(value.title, from: writing.title) != nil {
            baseline.title = task.title
            needsTitleChoice = false
        }
        writing = value
        persist(in: task)
    }

    func restore(_ revision: NoteRevision, in task: TaskSnapshot) -> Bool {
        guard task.id == taskID, task.deletedAt == nil, revision.taskID == taskID else { return false }
        let next = TaskWriting(title: writing.title, body: revision.body, formatting: revision.formatting)
        let heads = task.heads.map(\.id)
        // Replace this draft in place. Leaving the previous file behind would
        // replay discarded edits the next time the task opens.
        guard persist(next, parents: heads, in: task) else { return false }
        parents = heads
        writing = next
        return true
    }

    func switchDraft(to draft: LocalDraft, in task: TaskSnapshot) -> Bool {
        guard task.deletedAt == nil, draft.taskID == taskID, draft.kind == .editor,
              persist(in: task) else { return false }
        do {
            otherDrafts = try store.drafts().filter { $0.kind == .editor && $0.taskID == taskID && !$0.isCommitted(in: task) }
            guard let latest = otherDrafts.first(where: { $0.id == draft.id }) else {
                error = "这份草稿已变化，请重新选择。"
                return false
            }
            load(latest, in: task)
            return persist(in: task)
        } catch {
            self.error = "草稿读取失败：\(error.localizedDescription)"
            return false
        }
    }

    private func load(_ draft: LocalDraft, in task: TaskSnapshot) {
        // A surviving file whose revision ID was committed may still contain
        // a pending rename. Keep the title choice, never reuse that revision ID.
        let committed = task.revisions.contains { $0.id == draft.id }
        let title = committed
            ? (text: draft.title, baseline: task.title, needsChoice: TaskStore.titleChange(draft.title, from: task.title) != nil)
            : draft.editorTitle(current: task.title)
        writing = TaskWriting(title: title.text, body: draft.body, formatting: draft.formatting)
        baseline.title = title.baseline
        needsTitleChoice = title.needsChoice
        committedSourceID = committed ? draft.id : nil
        draftID = committed ? UUID() : draft.id
        parents = committed ? [draft.id] : draft.parentIDs
        otherDrafts.removeAll { $0.id == draft.id }
    }

    @discardableResult
    func persist(in task: TaskSnapshot) -> Bool {
        persist(writing, parents: parents, in: task)
    }

    private func persist(_ value: TaskWriting, parents: [UUID], in task: TaskSnapshot) -> Bool {
        guard task.id == taskID else { return false }
        do {
            let note = task.currentNote
            let unchanged = value == baseline && Set(parents) == Set(baselineParents)
            let matchesTask = value.title == task.title && value.body == (note?.body ?? "")
                && value.formatting == note?.formatting && Set(parents) == Set(note.map { [$0.id] } ?? [])
            if unchanged || matchesTask {
                try store.removeDraft(id: draftID)
            } else {
                try store.saveDraft(LocalDraft(formatVersion: 1, id: draftID, taskID: taskID, kind: .editor,
                                               title: value.title, body: value.body, parentIDs: parents, updatedAt: Date(),
                                               formatting: value.formatting, originalTitle: needsTitleChoice ? nil : baseline.title))
            }
            try retireCommittedSource()
            error = nil
            return true
        } catch {
            self.error = "草稿未能保存：\(error.localizedDescription)"
            return false
        }
    }

    /// A recovered file can be older than the revision that already owns its
    /// ID. Only retire it after a replacement is durable or the user reverted.
    private func retireCommittedSource() throws {
        guard let committedSourceID else { return }
        try store.removeDraft(id: committedSourceID)
        self.committedSourceID = nil
    }

    /// Empty titles, restored titles awaiting a decision and trashed tasks stay drafts.
    /// A failed transaction must veto navigation, even after a successful draft write.
    @discardableResult
    func commitIfChanged(in model: AppModel) -> Bool {
        guard model.loaded, model.store === store, changed, !needsTitleChoice, writing.hasTitle,
              let task = model.tasks.first(where: { $0.id == taskID }), task.deletedAt == nil else { return true }
        if model.perform({ _ in try commit(title: titleChange) }) { return true }
        persist(in: task)
        return false
    }

    func close(in model: AppModel) -> Bool {
        guard model.editSession === self else { return true }
        guard model.loaded, model.store === store else { return false }
        if let task = model.selected {
            guard persist(in: task), commitIfChanged(in: model) else { return false }
        } else if changed, let error {
            // A refresh can quarantine this record. Leave its on-disk draft alone,
            // and don't discard the buffer if the last draft write failed.
            model.error = error
            return false
        }
        model.selection = nil
        return true
    }

    func commit(title: String?) throws {
        let saved = try store.updateContent(id: taskID, title: title, revisionID: draftID,
                                            body: writing.body, formatting: writing.formatting, parentIDs: parents)
        // Preserve whitespace while editing so saving doesn't move the caret.
        let spelling = TaskStore.titleChange(writing.title, from: saved.title) == nil ? writing.title : saved.title
        writing = TaskWriting(title: spelling, body: saved.note?.body ?? "", formatting: saved.note?.formatting)
        parents = saved.note.map { [$0.id] } ?? []
        baseline = writing
        baselineParents = parents
        needsTitleChoice = false
        do {
            try store.removeDraft(id: draftID)
            try retireCommittedSource()
            error = nil
        } catch {
            self.error = "任务已保存，草稿清理失败，原文件保留。"
        }
        draftID = UUID()
    }
}
