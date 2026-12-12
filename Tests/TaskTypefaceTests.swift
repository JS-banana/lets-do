import AppKit
import SwiftUI
import XCTest
@testable import LetsDo

final class TaskTypefaceTests: XCTestCase {
    func testLegacyXiaolaiPreferenceOnlyChangesTitles() throws {
        XCTAssertEqual(TaskTypeface.preference, "TaskTitleTypeface")
        let legacy = try XCTUnwrap(TaskTypeface.Family(rawValue: "xiaolai"))
        let face = TaskTypeface(family: legacy, installedName: "Helvetica")
        XCTAssertEqual(face.scope, .titles)
        XCTAssertEqual(face.editorTitle.fontName, "Helvetica")
        XCTAssertEqual(face.editorBody(), TaskTypeface.system.editorBody())
        XCTAssertEqual(face.note(), .body)
        XCTAssertEqual(face.navigation(size: 16), TaskTypeface.system.navigation(size: 16))
    }

    func testContentAndWorkspaceApplyProgressively() {
        let content = TaskTypeface(family: .xiaolai, scope: .content, installedName: "Helvetica")
        let workspace = TaskTypeface(family: .xiaolai, scope: .workspace, installedName: "Helvetica")
        XCTAssertEqual(content.editorBody().fontName, "Helvetica")
        XCTAssertEqual(content.editorBody().pointSize, 15)
        XCTAssertEqual(content.title(), workspace.title())
        XCTAssertEqual(content.note(), workspace.note())
        XCTAssertEqual(content.navigation(size: 24), TaskTypeface.system.navigation(size: 24))
        XCTAssertNotEqual(workspace.navigation(size: 24), content.navigation(size: 24))
        XCTAssertEqual(workspace.strokeWidth(bold: false), 0)
        XCTAssertLessThan(workspace.strokeWidth(bold: true), 0)
    }

    func testUnavailableFontOrSystemChoiceFallsBackAtEveryScope() {
        for scope in TaskTypeface.Scope.allCases {
            let missing = TaskTypeface(family: .xiaolai, scope: scope, installedName: nil)
            let system = TaskTypeface(family: .system, scope: scope, installedName: "Helvetica")
            for face in [missing, system] {
                XCTAssertEqual(face.scope, scope)
                XCTAssertEqual(face.title(), TaskTypeface.system.title())
                XCTAssertEqual(face.editorTitle, TaskTypeface.system.editorTitle)
                XCTAssertEqual(face.editorBody(bold: true), NSFont.systemFont(ofSize: 14, weight: .bold))
                XCTAssertEqual(face.strokeWidth(bold: true), 0)
                XCTAssertEqual(face.note(), .body)
                XCTAssertEqual(face.navigation(size: 16), TaskTypeface.system.navigation(size: 16))
            }
        }
    }

    func testNoteHistoryUsesBodyOffsetsAndKeepsBoldWithHandwriting() {
        let note = NoteRevision(id: UUID(), taskID: UUID(), body: "🌊海边的相册",
                                parentIDs: [], createdAt: .now,
                                formatting: NoteFormatting(bold: [.init(location: 2, length: 2)]))
        let style = TaskTypeface(family: .xiaolai, scope: .workspace, installedName: "Helvetica")
        let preview = TaskWritingText.preview(note, typeface: style)
        XCTAssertEqual(String(preview.characters), note.body)
        let bold = preview.runs.compactMap { run in
            run.font == style.note().bold() ? String(preview[run.range].characters) : nil
        }
        XCTAssertEqual(bold, ["海边"])
        XCTAssertEqual(note.formatting?.bold, [.init(location: 2, length: 2)])
    }
}
