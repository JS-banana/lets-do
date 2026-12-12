import XCTest
@testable import LetsDo

final class TodoFilterTests: XCTestCase {
    private func task(_ title: String, plan: TaskSchedule = .none, mark: TimeInterval? = nil,
                      completed: Bool = false, trashed: Bool = false) -> TaskSnapshot {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        return TaskSnapshot(id: UUID(), title: title, createdAt: date, updatedAt: date,
                            completedAt: completed ? date : nil, deletedAt: trashed ? date : nil,
                            schedule: plan, currentRevisionID: nil, revisions: [],
                            bookmarkedAt: mark.map { Date(timeIntervalSince1970: $0) })
    }

    func testBookmarksAreAFilterAcrossExistingDateGroups() throws {
        let day = try Day("2026-12-09")
        let week = try XCTUnwrap(day.weekStart)
        let original = [
            task("随想", mark: 1),
            task("有日期的需求", plan: .singleDay(day), mark: 2),
            task("已有周计划", plan: .week(start: week), mark: 3),
            task("最新素材", mark: 4),
            task("之前的需求", plan: .singleDay(day.adding(days: -3)), mark: 5),
            task("以后的视频", plan: .singleDay(day.adding(days: 13)), mark: 6),
            task("普通待办", plan: .singleDay(day)),
            task("没有书签也没有排期"),
        ]
        XCTAssertTrue(TodoFilter.hasBookmarks(in: original))
        let all = TodoFilter.all.tasks(in: original)
        XCTAssertEqual(all, original)
        let marked = TodoFilter.bookmarked.tasks(in: original)
        let groups = TodoSections(marked, on: day, timeZone: .gmt).groups
        XCTAssertEqual(groups.map(\.group), [.earlier, .today, .thisWeek, .later, .unscheduled])
        XCTAssertEqual(groups.flatMap(\.items), [original[4], original[1], original[2], original[5], original[3], original[0]])
        XCTAssertEqual(TodoSections(all, on: day, timeZone: .gmt).groups.last?.items,
                       [original[0], original[3], original[7]])
    }

    func testEmptyFilterIgnoresCompletedAndTrashedBookmarks() {
        let completed = task("完成", mark: 1, completed: true)
        let trashed = task("已删除", mark: 2, trashed: true)
        let plain = task("待办")
        let tasks = [completed, trashed, plain]
        XCTAssertFalse(TodoFilter.hasBookmarks(in: tasks))
        XCTAssertEqual(TodoFilter.all.tasks(in: tasks), [plain])
        XCTAssertTrue(TodoFilter.bookmarked.tasks(in: tasks).isEmpty)
        XCTAssertEqual(TodoFilter.bookmarked.tasks(in: tasks, including: [completed.id, trashed.id]), [completed])
    }

    func testExistingBookmarkAndDraftKeysRoundTripWithoutAModelUpgrade() throws {
        let id = UUID().uuidString
        let archiveJSON = """
        {"formatVersion":1,"modelVersion":3,"exportedAt":3000,"tasks":[
          {"id":"\(id)","title":"选题","createdAt":1000,"updatedAt":2000,"schedule":{"none":{}},
           "revisions":[],"queuedForAIAt":2000}
        ]}
        """
        let archive = try TaskArchive.decode(Data(archiveJSON.utf8))
        let first = try XCTUnwrap(TodoFilter.bookmarked.tasks(in: archive.tasks).first)
        XCTAssertEqual(first.bookmarkedAt, Date(timeIntervalSince1970: 2))
        XCTAssertTrue(String(decoding: try archive.encoded(), as: UTF8.self).contains("\"queuedForAIAt\""))

        let draftJSON = """
        {"formatVersion":1,"id":"\(id)","taskID":"\(id)","kind":"capture",
         "title":"选题","body":"原文","parentIDs":[],"updatedAt":1000,"captureForAI":true}
        """
        let draft = try JSONDecoder().decode(LocalDraft.self, from: Data(draftJSON.utf8))
        XCTAssertEqual(draft.captureBookmarked, true)
        XCTAssertTrue(String(decoding: try JSONEncoder().encode(draft), as: UTF8.self).contains("\"captureForAI\""))
    }
}
