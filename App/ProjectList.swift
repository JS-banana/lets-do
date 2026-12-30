import Foundation

/// Filtering and ordering for the Projects page, Completed archive and Trash.
/// Projects remain regular tasks with an optional bookmark timestamp and stay visible in Todo.
enum ProjectList {
    static func open(in tasks: [TaskSnapshot], including finishing: Set<UUID> = []) -> [TaskSnapshot] {
        tasks.filter { task in
            task.deletedAt == nil && task.isBookmarked && (!task.isCompleted || finishing.contains(task.id))
        }
        .sorted(by: projectOrder)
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

    static func trash(in tasks: [TaskSnapshot]) -> [TaskSnapshot] {
        tasks.filter { $0.deletedAt != nil }.sorted(by: trashOrder)
    }

    private static func projectOrder(_ lhs: TaskSnapshot, _ rhs: TaskSnapshot) -> Bool {
        if lhs.bookmarkedAt == rhs.bookmarkedAt { return lhs.id.uuidString < rhs.id.uuidString }
        return (lhs.bookmarkedAt ?? .distantPast) > (rhs.bookmarkedAt ?? .distantPast)
    }

    private static func completedOrder(_ lhs: TaskSnapshot, _ rhs: TaskSnapshot) -> Bool {
        if lhs.completedAt == rhs.completedAt { return lhs.id.uuidString < rhs.id.uuidString }
        return (lhs.completedAt ?? .distantPast) > (rhs.completedAt ?? .distantPast)
    }

    private static func trashOrder(_ lhs: TaskSnapshot, _ rhs: TaskSnapshot) -> Bool {
        if lhs.deletedAt == rhs.deletedAt { return lhs.id.uuidString < rhs.id.uuidString }
        return (lhs.deletedAt ?? .distantPast) > (rhs.deletedAt ?? .distantPast)
    }
}
