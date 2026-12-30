import XCTest
@testable import LetsDo

final class TaskSearchTests: XCTestCase {
    private func task(_ title: String, _ body: String = "", id: UUID = UUID(),
                      project: Bool = false, done: TimeInterval? = nil, deleted: TimeInterval? = nil,
                      history: [String] = []) -> TaskSnapshot {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let notes = (history + (body.isEmpty ? [] : [body])).map {
            NoteRevision(id: UUID(), taskID: id, body: $0, parentIDs: [], createdAt: date)
        }
        return TaskSnapshot(id: id, title: title, createdAt: date, updatedAt: date,
                            completedAt: done.map(Date.init(timeIntervalSince1970:)),
                            deletedAt: deleted.map(Date.init(timeIntervalSince1970:)),
                            schedule: .none, currentRevisionID: notes.last?.id, revisions: notes,
                            bookmarkedAt: project ? date : nil)
    }

    func testSameQueryAcrossScopesUsesOnlyCommittedCurrentText() {
        let tasks = [
            task("剪一支河边骑行短片", "沿着河岸。", project: true),
            task("确认周六的骑行路线"),
            task("给个人网站增加作品筛选", "保留分类。先用骑行、城市和旅行试排。", project: true),
            task("整理拍摄素材", "挑出十张骑行照片。", done: 24),
            task("做一张骑行地图", project: true, done: 19),
            task("去相机店取胶卷"),
            task("让周计划支持顺延", "挑两件移到下周。\n验收标准：撤销后全部回原位。",
                 project: true, history: ["紫色纸船", "另一条旁支"]),
            task("骑行活动旧海报", project: true, done: 13, deleted: 15)
        ]
        for (query, counts) in [("  骑行\n", [5, 3, 1]), ("撤销后全部回原位", [1, 1, 0]),
                                 ("紫色纸船", [0, 0, 0]), ("旁支", [0, 0, 0]),
                                 ("骑行活动旧海报", [0, 0, 1]), ("取胶卷", [1, 0, 0])] {
            XCTAssertEqual(TaskSearch.Scope.allCases.map {
                TaskSearch.results(in: tasks, query: query, scope: $0).count
            }, counts, query)
        }
        let hits = TaskSearch.results(in: tasks, query: "骑行")
        XCTAssertEqual(hits.map(\.id), [0, 1, 2, 4, 3].map { tasks[$0].id })
        XCTAssertEqual(hits.map(\.group), [.open, .open, .open, .completed, .completed])
        XCTAssertEqual(hits.map(\.rank), [.title, .title, .body, .title, .body])
        XCTAssertEqual(hits.compactMap { $0.summary.highlighted }, ["骑行", "骑行"])
        XCTAssertEqual(hits[2].summary.text, "先用骑行、城市和旅行试排。")
        XCTAssertEqual(TaskSearch.results(in: tasks, query: "旧海报", scope: .trash).first?.group, .trash)
    }

    func testExactTitleFirstThenSnapshotOrderAndOneResultPerID() {
        let matches = [task("标题", "整理周报"), task("周报工具", "同一份周报"),
                       task("周报"), task("周报工具"), task("周报", done: 50)]
        let hits = TaskSearch.results(in: matches + matches, query: "周报")
        XCTAssertEqual(hits.map(\.id), [2, 1, 3, 0, 4].map { matches[$0].id })
        XCTAssertEqual(hits[0].rank, .exact)
        XCTAssertEqual(hits[1].title.highlighted, "周报")
        XCTAssertEqual(hits[1].summary.highlighted, "周报")
        XCTAssertTrue(hits[2].summary.text.isEmpty)
        XCTAssertTrue(TaskSearch.results(in: matches, query: "整 周报").isEmpty)
    }

    func testArchiveTiesUseEventDateThenUUIDWithinRank() throws {
        let low = try XCTUnwrap(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
        let high = try XCTUnwrap(UUID(uuidString: "00000000-0000-0000-0000-000000000002"))
        for scope in [TaskSearch.Scope.all, .trash] {
            func archived(_ title: String, _ time: TimeInterval, _ id: UUID = UUID()) -> TaskSnapshot {
                task(title, "周报", id: id, done: scope == .trash ? 1 : time,
                     deleted: scope == .trash ? time : nil)
            }
            let tasks = [archived("新", 4), archived("周报 B", 2, high), archived("周报 A", 2, low),
                         archived("最早周报", 1), archived("最新周报", 3)]
            XCTAssertEqual(TaskSearch.results(in: tasks, query: "周报", scope: scope).map(\.id),
                           [tasks[4].id, low, high, tasks[3].id, tasks[0].id])
        }
    }

    func testEmptySearchShowsOnlyCurrentRecentIDsNeverTrash() {
        let tasks = [task("A"), task("B", project: true, done: 1), task("C", deleted: 3)]
        let recent = [UUID(), tasks[1].id, tasks[2].id, tasks[0].id, tasks[1].id]
        XCTAssertTrue(TaskSearch.results(in: tasks, query: "  \n").isEmpty)
        let hits = TaskSearch.results(in: tasks, query: "\t", recent: recent)
        XCTAssertEqual(hits.map(\.id), [tasks[1].id, tasks[0].id])
        XCTAssertTrue(hits.allSatisfy { $0.group == .recent && $0.title.highlighted == nil })
        XCTAssertEqual(TaskSearch.results(in: tasks, query: "", scope: .projects, recent: recent).map(\.id),
                       [tasks[1].id])
        XCTAssertTrue(TaskSearch.results(in: tasks, query: "", scope: .trash, recent: recent).isEmpty)
    }

    func testBodyPreviewPreservesAShortSentenceBeforeTheHit() {
        let sentence = "验收标准：本周留一件，下周出现两件，撤销后全部回原位。"
        let tasks = [task("顺延", "周五有三件没做完，挑两件移到下周。\n" + sentence + "下一个话题")]
        let hit = TaskSearch.results(in: tasks, query: "撤销后全部回原位").first
        XCTAssertEqual(hit?.summary.text, sentence)
        XCTAssertEqual(hit?.summary.highlighted, "撤销后全部回原位")
    }

    func testLongContextHighlightUsesDisplayedCharacters() throws {
        let title = String(repeating: "中文 English ", count: 300) + "Cafe\u{301} 👩🏽‍🚀 🚲"
        let note = String(repeating: "a", count: 999_900) + "\r\n•  🎬   计划：第２段 👩🏽‍🚀  收尾！"
        let row = task(title, note)
        let before = row.revisions
        let hit = try XCTUnwrap(TaskSearch.results(in: [row], query: "CAFE").first)
        XCTAssertEqual(hit.title.highlighted, "Cafe\u{301}")
        XCTAssertTrue(hit.title.text.hasPrefix("…"))
        let emoji = try XCTUnwrap(TaskSearch.results(in: [row], query: "👩🏽‍🚀").first)
        XCTAssertEqual(emoji.title.highlighted, "👩🏽‍🚀")
        XCTAssertEqual(emoji.summary.highlighted, "👩🏽‍🚀")
        XCTAssertEqual(TaskSearch.results(in: [task("看👩🏽‍🚀")], query: "🚀").first?.title.highlighted, "👩🏽‍🚀")
        XCTAssertEqual(emoji.summary.text, "• 🎬 计划：第２段 👩🏽‍🚀 收尾！")
        let end = try XCTUnwrap(TaskSearch.results(in: [row], query: "收尾").first)
        XCTAssertEqual(end.summary.highlighted, "收尾")
        XCTAssertEqual(row.revisions, before)
        let list = task("list", "one\r\n   two\t\tthree")
        XCTAssertEqual(TaskSearch.results(in: [list], query: "one\r\n   two").first?.summary.highlighted, "one two")
        let wide = task("Mixed", "１２３ ＡＢＣ")
        XCTAssertEqual(TaskSearch.results(in: [wide], query: "abc").count,
                       "１２３ ＡＢＣ".localizedStandardContains("abc") ? 1 : 0)
    }
}
