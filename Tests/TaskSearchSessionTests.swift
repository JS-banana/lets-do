import AppKit
import Darwin
import XCTest
@testable import LetsDo

@MainActor
final class TaskSearchSessionTests: XCTestCase {
    private func withLibrary(_ test: (AppModel, TaskStore) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try TaskStore(directory: folder)
        defer { try? store.close() }
        for title in ["A", "B", "C", "D", "E"] {
            try store.createTask(id: UUID(), title: title, body: "笔记 " + title)
        }
        let model = AppModel()
        try model.attach(store: store)
        try await test(model, store)
    }

    private func settle(_ search: TaskSearchSession) async throws {
        let end = ContinuousClock.now + .seconds(2)
        while search.isSearching && .now < end { try await Task.sleep(for: .milliseconds(1)) }
        XCTAssertFalse(search.isSearching)
    }

    func testReplacementCancellationAndSnapshotValidationAreWindowLocal() async throws {
        try await withLibrary { model, store in
            // Drive the snapshot changes explicitly, without replaying background Core Data notifications.
            store.onChange = nil
            let a = TaskSearchSession(), b = TaskSearchSession()
            a.present(in: model)
            b.present(in: model)
            a.update(query: "A", in: model)
            b.update(query: "B", in: model)
            a.update(query: "笔记", in: model)
            try await settle(a)
            try await settle(b)
            XCTAssertEqual(a.hits.count, 5)
            XCTAssertEqual(b.hits.map(\.title.text), ["B"])
            XCTAssertNil(model.selection)
            a.move(by: -1)
            XCTAssertEqual(a.selection, a.hits.first?.id)
            a.move(by: 1)
            let id = try XCTUnwrap(a.selection)
            let successor = a.hits[2].id
            XCTAssertTrue(a.canOpen(id, in: model))
            a.refresh(in: model)
            model.tasks.removeAll { $0.id == id }
            XCTAssertFalse(a.canOpen(id, in: model))
            try await settle(a)
            XCTAssertEqual(a.selection, successor)
            a.move(by: 100)
            XCTAssertEqual(a.selection, a.hits.last?.id)
            b.update(query: "笔记", in: model)
            b.dismiss()
            try await Task.sleep(for: .milliseconds(8))
            XCTAssertTrue(b.hits.isEmpty)
            XCTAssertEqual(b.query, "")
            XCTAssertEqual(a.query, "笔记")
            let previous = model.libraryID
            try model.attach(store: store)
            XCTAssertNotEqual(previous, model.libraryID)
            XCTAssertFalse(a.canOpen(successor, in: model))
            a.refresh(in: model)
            XCTAssertFalse(a.isPresented)
            XCTAssertTrue(a.hits.isEmpty)
        }
    }

    func testReturnUsesLatestSnapshotAndRecentItemsUseOnlyIDs() async throws {
        try await withLibrary { model, store in
            let search = TaskSearchSession()
            let second = model.tasks[1]
            search.present(in: model)
            search.update(query: "笔记", in: model)
            try await settle(search)
            search.move(by: 1)
            search.record(second.id, at: 0.7)
            model.selection = second.id
            let editor = try XCTUnwrap(model.editSession)
            search.opened(editor)
            XCTAssertTrue(search.canReturn(from: editor))
            XCTAssertTrue(search.hits.isEmpty)
            XCTAssertTrue(editor.close(in: model))
            search.resume(in: model)
            try await settle(search)
            XCTAssertEqual(search.selection, second.id)
            XCTAssertEqual(search.anchor, 0.7)
            search.dismiss()
            for task in model.tasks {
                search.present(in: model)
                search.update(query: "笔记", in: model)
                try await settle(search)
                model.selection = task.id
                search.opened(try XCTUnwrap(model.editSession))
                search.forgetReturn()
                model.selection = nil
            }
            search.present(in: model)
            try await settle(search)
            XCTAssertEqual(search.hits.map(\.id), Array(model.tasks.reversed().prefix(4).map(\.id)))
            search.update(scope: .trash, in: model)
            try await settle(search)
            XCTAssertTrue(search.hits.isEmpty)
            search.dismiss()
            try model.attach(store: store)
            search.present(in: model)
            try await settle(search)
            XCTAssertTrue(search.hits.isEmpty)
            XCTAssertEqual(search.scope, .all)
        }
    }

    func testScopeChangePreservesSelectionAndReturnRefreshesAfterRemoval() async throws {
        try await withLibrary { model, store in
            let search = TaskSearchSession()
            let ids = Array(model.tasks.prefix(3).map(\.id))
            for id in ids { try store.setBookmarked(id: id, bookmarked: true) }
            search.present(in: model)
            search.update(query: "笔记", in: model)
            try await settle(search)
            let middle = try XCTUnwrap(search.hits.firstIndex { $0.id == ids[1] })
            search.move(by: middle)
            search.update(scope: .projects, in: model)
            try await settle(search)
            XCTAssertEqual(search.selection, ids[1])
            XCTAssertEqual(search.query, "笔记")
            XCTAssertEqual(search.hits.count, 3)
            let old = search.hits.map(\.id)
            let index = try XCTUnwrap(old.firstIndex(of: ids[1]))
            model.selection = ids[1]
            let editor = try XCTUnwrap(model.editSession)
            search.opened(editor)
            try store.setBookmarked(id: ids[1], bookmarked: false)
            XCTAssertTrue(editor.close(in: model))
            search.resume(in: model)
            try await settle(search)
            XCTAssertEqual(search.scope, .projects)
            XCTAssertEqual(search.hits.map(\.id), old.filter { $0 != ids[1] })
            XCTAssertEqual(search.selection, search.hits[min(index, 1)].id)
            search.update(query: "", in: model)
            try await settle(search)
            XCTAssertEqual(search.scope, .projects)
            XCTAssertTrue(search.hits.isEmpty)
        }
    }

    func testUnreadableSnapshotDropsOldHitAndLeavesItsDraftAlone() async throws {
        try await withLibrary { model, store in
            store.onChange = nil
            let task = model.tasks[0]
            model.selection = task.id
            let editor = try XCTUnwrap(model.editSession)
            editor.edit(TaskWriting(title: task.title, body: "本机草稿"), in: task)
            let drafts = try store.drafts()
            let search = TaskSearchSession()
            search.present(in: model)
            search.update(query: task.title, in: model)
            try await settle(search)
            XCTAssertTrue(search.canOpen(task.id, in: model))
            model.tasks.removeAll { $0.id == task.id }
            XCTAssertFalse(search.canOpen(task.id, in: model))
            search.refresh(in: model)
            try await settle(search)
            XCTAssertTrue(search.hits.isEmpty)
            XCTAssertTrue(editor.close(in: model))
            XCTAssertEqual(try store.drafts(), drafts)
            XCTAssertEqual(try store.snapshots().first { $0.id == task.id }, task)
        }
    }

    func testMarkedTextHasPriorityOverSearchCommands() {
        let search = TaskSearchSession()
        var opened = false
        let input = TaskSearchField(session: search, change: { _ in }, open: { opened = true })
        let delegate = input.makeCoordinator()
        let field = NSTextField()
        let editor = NSTextView()
        editor.setMarkedText("qi", selectedRange: NSRange(location: 2, length: 0),
                             replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(editor.hasMarkedText())
        for command in [#selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveUp(_:)),
                        #selector(NSResponder.insertNewline(_:))] {
            XCTAssertFalse(delegate.control(field, textView: editor, doCommandBy: command))
        }
        XCTAssertFalse(opened)
        editor.unmarkText()
        XCTAssertTrue(delegate.control(field, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        XCTAssertTrue(opened)
    }

    func testClosingCannotLoseInputWhenCommitOrDraftWriteFails() async throws {
        try await withLibrary { model, store in
            let task = model.tasks[0]
            model.selection = task.id
            let session = try XCTUnwrap(model.editSession)
            let changed = TaskWriting(title: task.title, body: "修改内容")
            session.edit(changed, in: task)
            let lock = open(store.directory.appendingPathComponent("write.lock").path, O_RDWR)
            defer { Darwin.close(lock) }
            XCTAssertEqual(flock(lock, LOCK_EX | LOCK_NB), 0)
            XCTAssertFalse(session.close(in: model))
            XCTAssertTrue(model.editSession === session)
            XCTAssertEqual(try store.drafts().first?.body, changed.body)
            XCTAssertEqual(flock(lock, LOCK_UN), 0)
            XCTAssertTrue(session.close(in: model))
            XCTAssertNil(model.editSession)
            XCTAssertTrue(try store.drafts().isEmpty)
            XCTAssertEqual(model.tasks.first { $0.id == task.id }?.revisions.count, 2)
            model.selection = task.id
            let again = try XCTUnwrap(model.editSession)
            let oversized = TaskWriting(title: String(repeating: "a", count: 8193), body: changed.body)
            again.edit(oversized, in: task)
            XCTAssertFalse(again.close(in: model))
            XCTAssertTrue(model.editSession === again)
            XCTAssertEqual(again.writing, oversized)
            XCTAssertNotNil(again.error)
        }
    }

    func testLegacyUndecidedAndEmptyTitlesStayInDrafts() async throws {
        try await withLibrary { model, store in
            for (task, title) in zip(model.tasks, ["旧标题", ""]) {
                if !title.isEmpty {
                    try store.saveDraft(LocalDraft(formatVersion: 1, id: UUID(), taskID: task.id, kind: .editor,
                                                   title: title, body: "新内容", parentIDs: [], updatedAt: .now))
                }
                model.selection = task.id
                let session = try XCTUnwrap(model.editSession)
                if title.isEmpty { session.edit(TaskWriting(title: "", body: "新内容"), in: task) }
                XCTAssertEqual(session.needsTitleChoice, !title.isEmpty)
                XCTAssertTrue(session.close(in: model))
                XCTAssertNil(model.selection)
                XCTAssertEqual(try store.drafts().first { $0.taskID == task.id }?.title, title)
                XCTAssertEqual(try store.snapshots().first { $0.id == task.id }, task)
            }
        }
    }
}
