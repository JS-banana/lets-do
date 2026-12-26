import Foundation

/// Filtering and ordering for the Projects page, Completed archive and Trash.
/// Projects remain regular tasks with an optional bookmark timestamp and stay visible in Todo.
enum ProjectList {
    struct SearchResults: Equatable {
        let open: [TaskSnapshot]
        let completed: [TaskSnapshot]

        var totalCount: Int { open.count + completed.count }
        var isEmpty: Bool { open.isEmpty && completed.isEmpty }
    }

    static func open(in tasks: [TaskSnapshot], including finishing: Set<UUID> = []) -> [TaskSnapshot] {
        tasks.filter { task in
            task.deletedAt == nil && task.isBookmarked && (!task.isCompleted || finishing.contains(task.id))
        }
        .sorted(by: projectOrder)
    }

    static func search(in tasks: [TaskSnapshot], matching query: String) -> SearchResults {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return SearchResults(open: open(in: tasks), completed: [])
        }
        let matched = tasks.filter { task in
            guard task.deletedAt == nil, task.isBookmarked else { return false }
            return task.title.localizedStandardContains(trimmed)
                || task.currentNote?.body.localizedStandardContains(trimmed) == true
        }
        let openMatches = matched.filter { !$0.isCompleted }.sorted(by: projectOrder)
        let completedMatches = matched.filter(\.isCompleted).sorted(by: completedProjectOrder)
        return SearchResults(open: openMatches, completed: completedMatches)
    }

    static func todoOpen(in tasks: [TaskSnapshot], including finishing: Set<UUID> = []) -> [TaskSnapshot] {
        tasks.filter { task in
            task.deletedAt == nil && (!task.isCompleted || finishing.contains(task.id))
        }
    }

    static func completed(in tasks: [TaskSnapshot]) -> [TaskSnapshot] {
        tasks.filter { $0.deletedAt == nil && $0.isCompleted }
            .sorted(by: completedOrder)
    }

    static func trash(in tasks: [TaskSnapshot], matching query: String = "") -> [TaskSnapshot] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return tasks.filter { task in
            guard task.deletedAt != nil else { return false }
            return trimmed.isEmpty || task.title.localizedStandardContains(trimmed)
        }
        .sorted(by: trashOrder)
    }

    private static func projectOrder(_ lhs: TaskSnapshot, _ rhs: TaskSnapshot) -> Bool {
        if lhs.bookmarkedAt == rhs.bookmarkedAt { return lhs.id.uuidString < rhs.id.uuidString }
        return (lhs.bookmarkedAt ?? .distantPast) > (rhs.bookmarkedAt ?? .distantPast)
    }

    private static func completedOrder(_ lhs: TaskSnapshot, _ rhs: TaskSnapshot) -> Bool {
        if lhs.completedAt == rhs.completedAt { return lhs.id.uuidString < rhs.id.uuidString }
        return (lhs.completedAt ?? .distantPast) > (rhs.completedAt ?? .distantPast)
    }

    private static func completedProjectOrder(_ lhs: TaskSnapshot, _ rhs: TaskSnapshot) -> Bool {
        if lhs.completedAt != rhs.completedAt {
            return (lhs.completedAt ?? .distantPast) > (rhs.completedAt ?? .distantPast)
        }
        return projectOrder(lhs, rhs)
    }

    private static func trashOrder(_ lhs: TaskSnapshot, _ rhs: TaskSnapshot) -> Bool {
        if lhs.deletedAt == rhs.deletedAt { return lhs.id.uuidString < rhs.id.uuidString }
        return (lhs.deletedAt ?? .distantPast) > (rhs.deletedAt ?? .distantPast)
    }
}
