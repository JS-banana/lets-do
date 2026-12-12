import Foundation

/// Filtering keeps the original tasks and their plans. TodoSections still places each
/// task in its normal date group and preserves the input order for unscheduled tasks.
enum TodoFilter: String, CaseIterable {
    case all = "全部"
    case bookmarked = "备选"

    static func hasBookmarks(in tasks: [TaskSnapshot]) -> Bool {
        tasks.contains { $0.isBookmarked && !$0.isCompleted && $0.deletedAt == nil }
    }

    func tasks(in tasks: [TaskSnapshot], matching query: String = "",
               including finishing: Set<UUID> = []) -> [TaskSnapshot] {
        let open = tasks.filter { task in
            guard task.deletedAt == nil, !task.isCompleted || finishing.contains(task.id),
                  self == .all || task.isBookmarked else { return false }
            return query.isEmpty || task.title.localizedStandardContains(query)
                || task.currentNote?.body.localizedStandardContains(query) == true
        }
        guard self == .bookmarked else { return open }
        return open.sorted {
            if $0.bookmarkedAt == $1.bookmarkedAt { return $0.id.uuidString < $1.id.uuidString }
            return ($0.bookmarkedAt ?? .distantPast) > ($1.bookmarkedAt ?? .distantPast)
        }
    }
}
