import XCTest
@testable import LetsDo

final class ProjectListTests: XCTestCase {
    private func task(_ title: String, id: UUID = UUID(), plan: TaskSchedule = .none,
                      body: String = "", mark: TimeInterval? = nil,
                      completedAt: TimeInterval? = nil, deletedAt: TimeInterval? = nil) -> TaskSnapshot {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let revision = body.isEmpty ? nil : NoteRevision(id: UUID(), taskID: id, body: body,
                                                         parentIDs: [], createdAt: date)
        return TaskSnapshot(id: id, title: title, createdAt: date, updatedAt: date,
                            completedAt: completedAt.map { Date(timeIntervalSince1970: $0) },
                            deletedAt: deletedAt.map { Date(timeIntervalSince1970: $0) },
                            schedule: plan, currentRevisionID: revision?.id,
                            revisions: revision.map { [$0] } ?? [],
                            bookmarkedAt: mark.map { Date(timeIntervalSince1970: $0) })
    }

    func testProjectsAreFlatSortedByBookmarkedAtDescendingAndStayInTodo() throws {
        let day = try Day("2026-12-09")
        let week = try XCTUnwrap(day.weekStart)
        let lowerID = try XCTUnwrap(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
        let higherID = try XCTUnwrap(UUID(uuidString: "00000000-0000-0000-0000-000000000002"))
        let oldest = task("随想", mark: 1)
        let scheduled = task("有日期的需求", plan: .singleDay(day), mark: 2)
        let weekly = task("已有周计划", plan: .week(start: week), mark: 3)
        let tiedHigh = task("同时间B", id: higherID, mark: 5)
        let tiedLow = task("同时间A", id: lowerID, mark: 5)
        let newest = task("以后的视频", plan: .singleDay(day.adding(days: 13)), mark: 6)
        let plainScheduled = task("普通待办", plan: .singleDay(day))
        let plainUnscheduled = task("普通未安排")
        let all = [oldest, scheduled, weekly, tiedHigh, tiedLow, newest, plainScheduled, plainUnscheduled]

        let projects = ProjectList.open(in: all)
        XCTAssertEqual(projects.map(\.id), [newest.id, tiedLow.id, tiedHigh.id, weekly.id, scheduled.id, oldest.id])

        // Projects remain part of the complete Todo list and keep their normal date groups.
        let todo = ProjectList.todoOpen(in: all)
        XCTAssertEqual(todo, all)
        let groups = TodoSections(todo, on: day, timeZone: .gmt).groups
        XCTAssertEqual(groups.map(\.group), [.today, .thisWeek, .later, .unscheduled])
        XCTAssertTrue(groups.flatMap(\.items).contains(where: { $0.id == newest.id }))
    }

    func testProjectsExcludeCompletedAndTrashedUnlessFinishing() {
        let completed = task("完成的项目", mark: 1, completedAt: 10)
        let trashed = task("删除的项目", mark: 2, deletedAt: 20)
        let plain = task("普通待办")
        let tasks = [completed, trashed, plain]

        XCTAssertTrue(ProjectList.open(in: tasks).isEmpty)
        XCTAssertEqual(ProjectList.open(in: tasks, including: [completed.id, trashed.id]), [completed])
        XCTAssertEqual(ProjectList.todoOpen(in: tasks), [plain])
    }

    func testProjectSearchMatchesTitleAndBodyAndSplitsCompletedSection() {
        let openTitle = task("周报工具", body: "先做草稿", mark: 10)
        let openBody = task("自动化脚本", body: "读取 git log 生成周报", mark: 20)
        let doneOld = task("旧周报脚本", body: "已上线", mark: 30, completedAt: 100)
        let doneNew = task("新工具", body: "也支持周报导出", mark: 5, completedAt: 200)
        let trashed = task("已删周报", body: "周报", mark: 40, deletedAt: 300)
        let regular = task("写周报", body: "普通待办的周报")
        let all = [openTitle, openBody, doneOld, doneNew, trashed, regular]

        let results = ProjectList.search(in: all, matching: "周报")
        XCTAssertEqual(results.open.map(\.id), [openBody.id, openTitle.id])
        XCTAssertEqual(results.completed.map(\.id), [doneNew.id, doneOld.id])
        XCTAssertEqual(results.totalCount, 4)

        let emptyQuery = ProjectList.search(in: all, matching: "   ")
        XCTAssertEqual(emptyQuery.open.map(\.id), [openBody.id, openTitle.id])
        XCTAssertTrue(emptyQuery.completed.isEmpty)
    }

    func testTrashAndCompletedSortByEventTimestampDescending() throws {
        let low = try XCTUnwrap(UUID(uuidString: "00000000-0000-0000-0000-000000000010"))
        let high = try XCTUnwrap(UUID(uuidString: "00000000-0000-0000-0000-000000000020"))
        let del1 = task("最早删的笔记", deletedAt: 100)
        let del2High = task("同刻删的笔记B", id: high, deletedAt: 200)
        let del2Low = task("同刻删的笔记A", id: low, deletedAt: 200)
        let del3 = task("刚删的草稿", deletedAt: 300)
        let done1 = task("较早完成", completedAt: 50)
        let done2 = task("最近完成", completedAt: 150)
        let active = task("未完成笔记")
        let all = [del1, del2High, del2Low, del3, done1, done2, active]

        XCTAssertEqual(ProjectList.trash(in: all).map(\.id), [del3.id, del2Low.id, del2High.id, del1.id])
        XCTAssertEqual(ProjectList.trash(in: all, matching: "笔记").map(\.id), [del2Low.id, del2High.id, del1.id])
        XCTAssertEqual(ProjectList.completed(in: all).map(\.id), [done2.id, done1.id])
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
        let first = try XCTUnwrap(ProjectList.open(in: archive.tasks).first)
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

    func testOutOfRangeHistoryTimestampsFormatSafelyWithoutCrashing() throws {
        let id = UUID().uuidString
        // 253402387200000 ms is in year 10000, outside Day's 1...9999 Gregorian range.
        let archiveJSON = """
        {"formatVersion":1,"modelVersion":3,"exportedAt":3000,"tasks":[
          {"id":"\(id)","title":"极远日期备份","createdAt":1000,"updatedAt":2000,
           "completedAt":253402387200000,"deletedAt":253402387200000,
           "schedule":{"none":{}},"revisions":[]}
        ]}
        """
        let archive = try TaskArchive.decode(Data(archiveJSON.utf8))
        let task = try XCTUnwrap(archive.tasks.first)
        let completedAt = try XCTUnwrap(task.completedAt)
        let deletedAt = try XCTUnwrap(task.deletedAt)
        XCTAssertNil(Day(validatingDate: completedAt, timeZone: .gmt))
        XCTAssertNil(Day(validatingDate: deletedAt, timeZone: .gmt))
        XCTAssertNotNil(AppStyle.dayLabel(for: completedAt, timeZone: .gmt))
        XCTAssertNotNil(AppStyle.dayLabel(for: deletedAt, timeZone: .gmt))
        XCTAssertNil(AppStyle.dayLabel(for: Date(timeIntervalSinceReferenceDate: .infinity), timeZone: .gmt))
    }
}
