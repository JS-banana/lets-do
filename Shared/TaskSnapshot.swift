import Foundation

struct NoteRevision: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let taskID: UUID
    let body: String
    let parentIDs: [UUID]
    let createdAt: Date
    var formatting: NoteFormatting? = nil

    static func heads(in revisions: [NoteRevision]) -> [NoteRevision] {
        let parents = Set(revisions.flatMap(\.parentIDs))
        return revisions.filter { !parents.contains($0.id) }.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    static func current(in revisions: [NoteRevision], preferred: UUID?) -> NoteRevision? {
        revisions.first { $0.id == preferred } ?? heads(in: revisions).first
    }

    static func validateGraph(_ revisions: [NoteRevision]) throws {
        guard cyclic(revisions).isEmpty else { throw AppError.invalid("正文父版本存在循环，未覆盖原记录。") }
    }

    /// Revisions on a parent cycle or descending from one; empty for a valid history.
    static func cyclic(_ revisions: [NoteRevision]) -> Set<UUID> {
        let ids = Set(revisions.map(\.id))
        var dependencies = Dictionary(uniqueKeysWithValues: revisions.map { ($0.id, Set($0.parentIDs).intersection(ids)) })
        var children: [UUID: [UUID]] = [:]
        for revision in revisions { for parent in Set(revision.parentIDs).intersection(ids) { children[parent, default: []].append(revision.id) } }
        var ready = dependencies.filter { $0.value.isEmpty }.map(\.key)
        var visited = Set<UUID>()
        while let id = ready.popLast() {
            visited.insert(id)
            for child in children[id, default: []] {
                dependencies[child]?.remove(id)
                if dependencies[child]?.isEmpty == true { ready.append(child) }
            }
        }
        return ids.subtracting(visited)
    }
}

// Drafts are device-local recovery material, outside the Core Data model.
struct LocalDraft: Codable, Equatable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable { case capture, editor }
    let formatVersion: Int
    let id: UUID
    let taskID: UUID
    let kind: Kind
    let title: String
    let body: String
    let parentIDs: [UUID]
    let updatedAt: Date
    var captureSchedule: TaskSchedule? = nil
    var formatting: NoteFormatting? = nil
    var originalTitle: String? = nil
    /// The capture plan came from a date in the title, so removing that phrase may still change it.
    var captureScheduleFromTitle: Bool? = nil
    var captureBookmarked: Bool? = nil

    // One byte of a 1 MB note can occupy six bytes as a JSON escape.
    // Allow space for both titles, formatting, parent IDs and the plan.
    static func checkSize(_ data: Data) throws {
        guard data.count <= 8_000_000 else { throw AppError.invalid("草稿文件超过 8 MB，原文件保留。") }
    }

    // Keep the on-disk field names used by the first version of bookmarks.
    private enum CodingKeys: String, CodingKey {
        case formatVersion, id, taskID, kind, title, body, parentIDs, updatedAt
        case captureSchedule, formatting, originalTitle, captureScheduleFromTitle
        case captureBookmarked = "captureForAI"
    }

    /// Residue of a save whose draft cleanup failed: this exact text and title are already committed.
    func isCommitted(in task: TaskSnapshot) -> Bool {
        guard let revision = task.revisions.first(where: { $0.id == id }) else { return false }
        return revision.body == body && revision.formatting == formatting
            && TaskStore.titleChange(title, from: task.title) == nil
    }

    func editorTitle(current: String) -> (text: String, baseline: String, needsChoice: Bool) {
        guard let originalTitle else {
            // A legacy draft may contain either a deliberate rename or an old copy.
            return (title, current, TaskStore.titleChange(title, from: current) != nil)
        }
        if TaskStore.titleChange(title, from: originalTitle) == nil {
            return (current, current, false)
        }
        return (title, originalTitle, false)
    }
}

struct TaskSnapshot: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let title: String
    let createdAt: Date
    let updatedAt: Date
    let completedAt: Date?
    let deletedAt: Date?
    let schedule: TaskSchedule
    let currentRevisionID: UUID?
    let revisions: [NoteRevision]
    var bookmarkedAt: Date? = nil

    private enum CodingKeys: String, CodingKey {
        case id, title, createdAt, updatedAt, completedAt, deletedAt, schedule, currentRevisionID, revisions
        case bookmarkedAt = "queuedForAIAt"
    }

    var isBookmarked: Bool { bookmarkedAt != nil }

    var isCompleted: Bool { completedAt != nil }
    var currentNote: NoteRevision? { NoteRevision.current(in: revisions, preferred: currentRevisionID) }
    var heads: [NoteRevision] { NoteRevision.heads(in: revisions) }
}

struct TaskArchive: Codable, Sendable {
    let formatVersion: Int
    let modelVersion: Int
    let exportedAt: Date
    let tasks: [TaskSnapshot]

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .millisecondsSince1970
        let data = try encoder.encode(self)
        try Self.checkSize(data)
        return data
    }

    private static func checkSize(_ data: Data) throws {
        guard data.count <= 20_000_000 else {
            throw AppError.invalid("JSON 备份超过 20 MB，无法导出或恢复。原库已保留。")
        }
    }

    static func decode(_ data: Data) throws -> Self {
        try checkSize(data)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        let archive = try decoder.decode(Self.self, from: data)
        guard archive.formatVersion == 1, (1...StoreSession.modelVersion).contains(archive.modelVersion) else {
            throw AppError.invalid("备份版本不受支持；原库未改动。")
        }
        guard Set(archive.tasks.map(\.id)).count == archive.tasks.count else {
            throw AppError.invalid("备份存在重复任务 UUID；未导入。")
        }
        var revisionIDs = Set<UUID>()
        for task in archive.tasks {
            _ = try TaskStore.validTitle(task.title)
            _ = try task.schedule.validated()
            for revision in task.revisions {
                guard revision.taskID == task.id, revision.body.utf8.count <= 1_000_000,
                      !revision.parentIDs.contains(revision.id), revisionIDs.insert(revision.id).inserted else {
                    throw AppError.invalid("正文版本内容或身份无效；未导入。")
                }
                _ = try revision.formatting?.validated(for: revision.body)
            }
            try NoteRevision.validateGraph(task.revisions)
        }
        return archive
    }
}

extension CalendarTask {
    init(widgetTask task: TaskSnapshot) {
        self.init(id: task.id, title: task.title, schedule: task.schedule,
                  isCompleted: task.isCompleted, preview: task.currentNote?.body ?? "")
    }
}
