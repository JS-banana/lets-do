import Foundation

/// One read-only projection of the current, verified snapshot. No draft or revision history in hits.
enum TaskSearch {
    enum Scope: String, CaseIterable, Sendable {
        case all = "全部任务", projects = "仅项目", trash = "仅回收站"

        func includes(_ task: TaskSnapshot) -> Bool {
            switch self {
            case .all: task.deletedAt == nil
            case .projects: task.deletedAt == nil && task.isBookmarked
            case .trash: task.deletedAt != nil
            }
        }
    }

    enum Group: String, Sendable {
        case recent = "最近打开", open = "未完成", completed = "已完成", trash = "回收站"
    }

    enum Rank: Int, Sendable { case exact, title, body, recent }

    struct Hit: Identifiable, Equatable, Sendable {
        let id: UUID
        let group: Group
        let rank: Rank
        let title: Fragment
        let summary: Fragment
        let isBookmarked: Bool
        let schedule: TaskSchedule
        let completedAt: Date?
        let deletedAt: Date?

        fileprivate init(_ task: TaskSnapshot, titleMatch: Range<String.Index>?, body: String,
                         bodyMatch: Range<String.Index>?, recent: Bool) {
            id = task.id
            isBookmarked = task.isBookmarked
            schedule = task.schedule
            completedAt = task.completedAt
            deletedAt = task.deletedAt
            group = recent ? .recent : task.deletedAt != nil ? .trash : task.isCompleted ? .completed : .open
            if recent {
                rank = .recent
            } else if let titleMatch {
                rank = titleMatch == task.title.startIndex..<task.title.endIndex ? .exact : .title
            } else {
                rank = .body
            }
            title = Fragment(task.title, match: titleMatch, isTitle: true)
            summary = Fragment(body, match: bodyMatch, isTitle: false)
        }
    }

    static func results(in tasks: [TaskSnapshot], query: String, scope: Scope = .all,
                        recent: [UUID] = []) -> [Hit] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen = Set<UUID>()
        var hits = [Hit]()
        if term.isEmpty {
            guard scope != .trash else { return [] }
            for id in recent where seen.insert(id).inserted {
                guard let task = tasks.first(where: { $0.id == id }), scope.includes(task) else { continue }
                hits.append(Hit(task, titleMatch: nil, body: task.currentNote?.body ?? "", bodyMatch: nil, recent: true))
                if hits.count == 4 { break }
            }
            return hits
        }
        for task in tasks {
            if Task.isCancelled { return [] }
            guard scope.includes(task), seen.insert(task.id).inserted else { continue }
            let title = task.title.localizedStandardRange(of: term)
            let body = task.currentNote?.body ?? ""
            let note = body.localizedStandardRange(of: term)
            guard title != nil || note != nil else { continue }
            hits.append(Hit(task, titleMatch: title, body: body, bodyMatch: note, recent: false))
        }
        // Swift's stable sort preserves snapshot order for equally ranked open tasks.
        hits.sort {
            if $0.group != $1.group { return $0.group == .open }
            if $0.rank != $1.rank { return $0.rank.rawValue < $1.rank.rawValue }
            guard let left = $0.deletedAt ?? $0.completedAt, let right = $1.deletedAt ?? $1.completedAt else {
                return false
            }
            return left == right ? $0.id.uuidString < $1.id.uuidString : left > right
        }
        return hits
    }

    struct Fragment: Equatable, Sendable {
        let text: String
        let highlight: Range<String.Index>?

        var highlighted: String? { highlight.map { String(text[$0]) } }

        fileprivate init(_ source: String, match: Range<String.Index>?, isTitle: Bool) {
            // Only walk a bounded number of Characters around the original hit, even at the end
            // of a long note. Map the emphasis after whitespace folding, never by UTF-16 offset.
            guard let match else {
                text = Self.compact(source.prefix(100)).trimmingCharacters(in: .whitespacesAndNewlines)
                highlight = nil
                return
            }
            // A localized match can begin or end inside a joined emoji.
            let characters: Range<String.Index>
            if match.lowerBound.samePosition(in: source) == nil || match.upperBound.samePosition(in: source) == nil {
                let range = (source as NSString).rangeOfComposedCharacterSequences(for: NSRange(match, in: source))
                characters = Range(range, in: source) ?? match
            } else {
                characters = match
            }
            var before = source[..<characters.lowerBound].suffix(isTitle ? 18 : 22)
            var after = source[characters.upperBound...].prefix(isTitle ? 55 : 40)
            var clipped = before.startIndex != source.startIndex
            if !isTitle {
                if let boundary = before.lastIndex(where: Self.endsSentence) {
                    before = before[before.index(after: boundary)...]
                    clipped = false
                } else if clipped {
                    before = before.suffix(13)
                }
                if let boundary = after.firstIndex(where: Self.endsSentence) {
                    after = after[...boundary]
                }
            }
            let left = (clipped ? "…" : "") + Self.compact(before).drop(while: \.isWhitespace)
            let matched = source[characters].prefix(60)
            let middle = Self.compact(matched)
            let right = matched.endIndex == characters.upperBound ? Self.compact(after) : "…"
            text = (left + middle + right).trimmingCharacters(in: .whitespacesAndNewlines)
            highlight = Range(NSRange(location: left.utf16.count, length: middle.utf16.count), in: text)
        }

        private static func endsSentence(_ c: Character) -> Bool {
            c.isNewline || "。？！!?；;".contains(c)
        }

        private static func compact(_ slice: Substring) -> String {
            var result = ""
            for c in slice {
                if !c.isWhitespace { result.append(c) }
                else if result.last != " " { result.append(" ") }
            }
            return result
        }
    }
}
