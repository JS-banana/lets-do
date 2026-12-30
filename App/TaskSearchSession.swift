import Foundation
import Observation

/// Owned by one MainView. The app's shared selection only changes on an explicit open.
@MainActor @Observable
final class TaskSearchSession {
    private struct Position {
        var query = ""
        var scope = TaskSearch.Scope.all
        var selection: UUID?
        var index = 0
        var anchor: CGFloat?
    }

    let focus = TaskSearchFocus()
    private(set) var isPresented = false
    private(set) var hits: [TaskSearch.Hit] = []
    private(set) var isSearching = false
    private(set) var firstCompleted: UUID?
    private var position = Position()
    private var returnPoint: Position?
    @ObservationIgnored private weak var inspectedSession: TaskEditSession?
    private var recent: [UUID] = []
    @ObservationIgnored private var library: UUID?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var work: Task<Void, Never>?

    var query: String { position.query }
    var scope: TaskSearch.Scope { position.scope }
    var selection: UUID? { position.selection }
    var anchor: CGFloat? { position.anchor }

    // Capture where the opened row was in the viewport, including pointer opens
    // that differ from the keyboard selection. Scrolling must not redraw the list.
    @ObservationIgnored private var visibleRows: [UUID: CGFloat] = [:]

    func record(_ id: UUID, at fraction: CGFloat?) {
        if isPresented { visibleRows[id] = fraction }
    }

    func isVisible(_ id: UUID) -> Bool {
        guard let fraction = visibleRows[id] else { return false }
        return (-0.01...1.01).contains(fraction)
    }

    func present(in model: AppModel) {
        guard model.loaded else { return }
        if isPresented { focus.input(selectAll: true); return }
        if library != model.libraryID { reset() }
        library = model.libraryID
        focus.remember()
        isPresented = true
        refresh(in: model)
    }

    func update(query: String, in model: AppModel) {
        guard isPresented, query != position.query else { return }
        position = Position(query: query, scope: scope)
        refresh(in: model)
    }

    func update(scope: TaskSearch.Scope, in model: AppModel) {
        guard isPresented else { return }
        if scope != position.scope {
            position.scope = scope
            position.anchor = nil
            refresh(in: model)
        }
        focus.input()
    }

    func refresh(in model: AppModel) {
        guard isPresented else { return }
        guard model.loaded, model.libraryID == library else { reset(); return }
        work?.cancel()
        generation = model.snapshotGeneration
        isSearching = true
        let snapshot = model.tasks
        let request = position
        work = Task.detached(priority: .userInitiated) { [weak self, weak model, recent] in
            let hits = TaskSearch.results(in: snapshot, query: request.query, scope: request.scope, recent: recent)
            guard !Task.isCancelled else { return }
            await self?.receive(hits, in: model)
        }
    }

    private func receive(_ results: [TaskSearch.Hit], in model: AppModel?) {
        guard !Task.isCancelled, isPresented, let model else { return }
        guard model.loaded, model.libraryID == library else { reset(); return }
        guard model.snapshotGeneration == generation else {
            refresh(in: model)
            return
        }
        hits = results
        firstCompleted = hits.first { $0.group == .completed }?.id
        let index = hits.firstIndex { $0.id == position.selection } ?? min(position.index, hits.count - 1)
        position.index = max(0, index)
        position.selection = hits.isEmpty ? nil : hits[index].id
        isSearching = false
        work = nil
    }

    func move(by step: Int) {
        guard !isSearching, !hits.isEmpty else { return }
        position.index = max(0, min(hits.count - 1, position.index + step))
        position.selection = hits[position.index].id
        position.anchor = nil
    }

    func canOpen(_ id: UUID, in model: AppModel) -> Bool {
        guard isPresented, !isSearching, model.loaded, model.libraryID == library,
              generation == model.snapshotGeneration, hits.contains(where: { $0.id == id }),
              let task = model.tasks.first(where: { $0.id == id }) else { return false }
        return scope.includes(task)
    }

    func opened(_ session: TaskEditSession) {
        let id = session.taskID
        position.selection = id
        position.index = hits.firstIndex { $0.id == id } ?? 0
        position.anchor = visibleRows[id].map { min(1, max(0, $0)) }
        returnPoint = position
        inspectedSession = session
        if scope != .trash {
            recent.removeAll { $0 == id }
            recent.insert(id, at: 0)
            recent = Array(recent.prefix(4))
        }
        dismiss()
    }

    func canReturn(from session: TaskEditSession) -> Bool {
        returnPoint != nil && inspectedSession === session
    }

    func forgetReturn() {
        inspectedSession = nil
        returnPoint = nil
    }

    func resume(in model: AppModel) {
        guard let returnPoint, model.libraryID == library else { return }
        position = returnPoint
        forgetReturn()
        isPresented = true
        refresh(in: model)
    }

    func dismiss(restoreFocus: Bool = false) {
        work?.cancel()
        work = nil
        isPresented = false
        isSearching = false
        hits = []
        firstCompleted = nil
        visibleRows.removeAll()
        position = Position()
        focus.finish(restore: restoreFocus)
    }

    func reset() {
        dismiss()
        forgetReturn()
        recent.removeAll()
        library = nil
    }
}
