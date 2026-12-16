import AppKit
import CoreText
import SwiftUI
import XCTest
@testable import LetsDo

final class TaskTypefaceTests: XCTestCase {
    func testFirstRunUsesHandwritingAcrossWorkspaceAndKeepsSavedChoices() throws {
        let suite = "test.letsdo.font.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        TaskTypeface.preparePreferences(in: defaults)
        XCTAssertEqual(TaskTypeface.defaultFamily, .handwriting)
        XCTAssertEqual(defaults.string(forKey: TaskTypeface.scopePreference), "workspace")

        defaults.set("system", forKey: TaskTypeface.preference)
        defaults.set("content", forKey: TaskTypeface.scopePreference)
        TaskTypeface.preparePreferences(in: defaults)
        XCTAssertEqual(defaults.string(forKey: TaskTypeface.preference), "system")
        XCTAssertEqual(defaults.string(forKey: TaskTypeface.scopePreference), "content")

        defaults.set("xiaolai", forKey: TaskTypeface.preference)
        defaults.removeObject(forKey: TaskTypeface.scopePreference)
        TaskTypeface.preparePreferences(in: defaults)
        XCTAssertNil(defaults.object(forKey: TaskTypeface.scopePreference))
    }

    @MainActor
    func testLegacyXiaolaiPreferenceOnlyChangesTitles() throws {
        XCTAssertEqual(TaskTypeface.preference, "TaskTitleTypeface")
        let legacy = try XCTUnwrap(TaskTypeface.Family(rawValue: "xiaolai"))
        let face = TaskTypeface(family: legacy)
        XCTAssertEqual(legacy, .handwriting)
        XCTAssertEqual(TaskTypeface.scopePreference, "XiaolaiScope")
        XCTAssertEqual(face.scope, .titles)
        XCTAssertEqual(face.editorTitle.fontName, "Excalifont-Regular")
        XCTAssertEqual(face.editorBody(), TaskTypeface.system.editorBody())
        XCTAssertEqual(face.note(), .body)
        XCTAssertEqual(face.navigation(size: 16), TaskTypeface.system.navigation(size: 16))
    }

    @MainActor
    func testContentAndWorkspaceApplyProgressively() {
        let content = TaskTypeface(family: .handwriting, scope: .content)
        let workspace = TaskTypeface(family: .handwriting, scope: .workspace)
        XCTAssertEqual(content.editorBody().fontName, "Excalifont-Regular")
        XCTAssertEqual(content.editorBody().pointSize, 15)
        XCTAssertEqual(content.title(), workspace.title())
        XCTAssertEqual(content.note(), workspace.note())
        XCTAssertEqual(content.navigation(size: 24), TaskTypeface.system.navigation(size: 24))
        XCTAssertNotEqual(workspace.navigation(size: 24), content.navigation(size: 24))
        XCTAssertEqual(workspace.strokeWidth(bold: false), 0)
        XCTAssertLessThan(workspace.strokeWidth(bold: true), 0)
    }

    @MainActor
    func testMissingResourcesDoNotPickUpSystemInstalledCopies() {
        XCTAssertNil(TaskTypeface.loadHandwriting(in: Bundle(for: Self.self)))
        for scope in TaskTypeface.Scope.allCases {
            let face = TaskTypeface(family: .system, scope: scope)
            XCTAssertEqual(face.scope, scope)
            XCTAssertEqual(face.title(), TaskTypeface.system.title())
            XCTAssertEqual(face.editorTitle, TaskTypeface.system.editorTitle)
            XCTAssertEqual(face.editorBody(bold: true), NSFont.systemFont(ofSize: 14, weight: .bold))
            XCTAssertEqual(face.strokeWidth(bold: true), 0)
            XCTAssertEqual(face.note(), .body)
            XCTAssertEqual(face.navigation(size: 16), TaskTypeface.system.navigation(size: 16))
        }
    }

    @MainActor
    func testMixedWritingUsesBundledLatinAndChineseGlyphsAndSystemEmoji() throws {
        let face = TaskTypeface(family: .handwriting, scope: .content)
        let sample = "周五 Figma 18，初稿 👋"
        let resources = try XCTUnwrap(Bundle.main.resourceURL).resolvingSymlinksInPath()
        for font in [face.editorTitle, face.editorBody(), face.editorBody(bold: true)] {
            let text = NSAttributedString(string: sample, attributes: [.font: font])
            let line = CTLineCreateWithAttributedString(text)
            let runs = try XCTUnwrap(CTLineGetGlyphRuns(line) as? [CTRun])
            var results: [String: String] = [:]
            for run in runs {
                let attributes = CTRunGetAttributes(run) as NSDictionary
                let typeface = try XCTUnwrap(attributes[kCTFontAttributeName]) as! CTFont
                let range = CTRunGetStringRange(run)
                let string = (sample as NSString).substring(with: NSRange(location: range.location, length: range.length))
                let url = try XCTUnwrap(CTFontCopyAttribute(typeface, kCTFontURLAttribute) as? URL)
                if !string.contains("👋") {
                    XCTAssertEqual(url.resolvingSymlinksInPath().deletingLastPathComponent().path, resources.path)
                }
                for glyph in string { results[String(glyph)] = CTFontCopyPostScriptName(typeface) as String }
            }
            for glyph in ["周", "五", "，", "初", "稿"] { XCTAssertEqual(results[glyph], "Xiaolai") }
            for glyph in ["F", "a", "1", "8"] { XCTAssertEqual(results[glyph], "Excalifont-Regular") }
            XCTAssertEqual(results["👋"], "AppleColorEmoji")
        }
    }

    @MainActor
    func testNoteHistoryUsesBodyOffsetsAndKeepsBoldWithHandwriting() {
        let note = NoteRevision(id: UUID(), taskID: UUID(), body: "🌊海边的相册",
                                parentIDs: [], createdAt: .now,
                                formatting: NoteFormatting(bold: [.init(location: 2, length: 2)]))
        let style = TaskTypeface(family: .handwriting, scope: .workspace)
        let preview = TaskWritingText.preview(note, typeface: style)
        XCTAssertEqual(String(preview.characters), note.body)
        let bold = preview.runs.compactMap { run in
            run.font == style.note().bold() ? String(preview[run.range].characters) : nil
        }
        XCTAssertEqual(bold, ["海边"])
        XCTAssertEqual(note.formatting?.bold, [.init(location: 2, length: 2)])
    }

    @MainActor
    func testSingleLineOpticalOffsetAppliesOnlyToHandwriting() {
        let handwriting = TaskTypeface(family: .handwriting, scope: .workspace)
        XCTAssertGreaterThan(handwriting.singleLineOpticalOffset(size: 14.5), 0)
        XCTAssertEqual(TaskTypeface.system.singleLineOpticalOffset(size: 14.5), 0)
    }

    func testThemesAndBackdropsHaveStableDefaultsAndDistinctLabels() {
        XCTAssertEqual(AppTheme.defaultTheme, .indigo)
        XCTAssertEqual(CanvasBackdrop.defaultBackdrop, .glow)
        XCTAssertEqual(Set(AppTheme.allCases.map(\.label)).count, AppTheme.allCases.count)
        XCTAssertEqual(Set(CanvasBackdrop.allCases.map(\.label)).count, CanvasBackdrop.allCases.count)
        XCTAssertEqual(AppTheme.allCases.count, 5)
        XCTAssertEqual(CanvasBackdrop.allCases.count, 3)
        XCTAssertEqual(CanvasBackdrop.glow.label, "质感")
    }
}
