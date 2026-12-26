import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import LetsDo

final class TaskWritingTextTests: XCTestCase {
    func testTodoPreviewKeepsOneLineAndShowsTheBodyMatch() {
        let note = "\n  一句话概括需求。  \n\n用户和需求：创作者\r\n验收标准：小组件同步显示。"
        XCTAssertEqual(TaskWritingText.previewLine(in: note, matching: ""), "一句话概括需求。")
        XCTAssertEqual(TaskWritingText.previewLine(in: note, matching: "标题里才有"), "一句话概括需求。")
        XCTAssertEqual(TaskWritingText.previewLine(in: note, matching: "同步"), "验收标准：小组件同步显示。")
        let long = "标题\n" + String(repeating: "👩🏽‍💻", count: 200) + "Mac 版\n第二段"
        XCTAssertEqual(TaskWritingText.previewLine(in: long, matching: "mac"),
                       "…" + String(repeating: "👩🏽‍💻", count: 14) + "Mac 版")
        XCTAssertNil(TaskWritingText.previewLine(in: "\n\n  ", matching: ""))
    }

    func testProjectPreviewSnippetCollapsesLinesAndCentersOnMatch() {
        let note = "\n  用户和需求：创作者  \n\n使用流程：周末挑一个项目推进。\r\n验收标准：输出可直接执行。"
        XCTAssertEqual(TaskWritingText.previewSnippet(in: note, matching: ""),
                       "用户和需求：创作者 使用流程：周末挑一个项目推进。 验收标准：输出可直接执行。")
        XCTAssertEqual(TaskWritingText.previewSnippet(in: note, matching: "标题里才有"),
                       "用户和需求：创作者 使用流程：周末挑一个项目推进。 验收标准：输出可直接执行。")
        XCTAssertEqual(TaskWritingText.previewSnippet(in: note, matching: "周末"),
                       "使用流程：周末挑一个项目推进。 验收标准：输出可直接执行。")
        let long = "标题\n" + String(repeating: "👩🏽‍💻", count: 200) + "Mac 版\n第二段说明"
        XCTAssertEqual(TaskWritingText.previewSnippet(in: long, matching: "mac"),
                       "…" + String(repeating: "👩🏽‍💻", count: 14) + "Mac 版 第二段说明")
        XCTAssertNil(TaskWritingText.previewSnippet(in: "\n\n   ", matching: ""))
    }

    func testPlainTextForCopyFormatsTitleAndBody() {
        XCTAssertEqual(TaskWriting(title: "整理设计方案", body: "").plainTextForCopy, "整理设计方案")
        XCTAssertEqual(TaskWriting(title: "整理设计方案", body: "  \n\t ").plainTextForCopy, "整理设计方案")
        XCTAssertEqual(TaskWriting(title: "整理设计方案", body: "第一行\n  第二行").plainTextForCopy,
                       "整理设计方案\n\n第一行\n  第二行")
        XCTAssertEqual(TaskWriting(title: "", body: "仅有正文").plainTextForCopy, "仅有正文")
        XCTAssertEqual(TaskWriting(title: "   ", body: "\n\t  ").plainTextForCopy, "")
    }

    private typealias Replacement = (range: NSRange, text: String)

    private func utf16Length(_ text: String) -> Int {
        (text as NSString).length
    }

    private func applying(_ text: String, replacements: [Replacement]) -> String {
        let value = NSMutableString(string: text)
        for replacement in replacements.reversed() {
            value.replaceCharacters(in: replacement.range, with: replacement.text)
        }
        return value as String
    }

    func testDocumentUsesOnlyFirstHardBreakAndKeepsUTF16BodyOffsets() {
        let title = String(repeating: "长标题 👩🏽‍💻 ", count: 6)
        XCTAssertNil(WritingDocument(title).bodySelection(NSRange(location: title.utf16.count, length: 0)))
        let blank = WritingDocument(title + "\n")
        XCTAssertTrue(blank.hasSeparator)
        XCTAssertEqual(blank.bodySelection(NSRange(location: blank.bodyStart, length: 0)), NSRange(location: 0, length: 0))
        let writing = TaskWriting(title: title, body: "🙂第一段\n\n2. 下一步")
        let document = WritingDocument(writing)
        XCTAssertEqual(document.bodyStart, title.utf16.count + 1)
        XCTAssertEqual(document.body, writing.body)
        XCTAssertEqual(document.content(preserving: title, formatting: nil), writing)
        let all = NSRange(location: 0, length: document.text.utf16.count)
        XCTAssertEqual(document.bodySelection(all), NSRange(location: 0, length: writing.body.utf16.count))
        let emoji = NSRange(location: 0, length: 2)
        XCTAssertEqual(document.bodySelection(document.inDocument(emoji)), emoji)
        XCTAssertNil(document.bodySelection(NSRange(location: NSNotFound, length: 0)))
        XCTAssertNil(document.bodySelection(NSRange(location: 0, length: document.bodyStart)))
        XCTAssertNil(document.bodySelection(NSRange(location: title.utf16.count, length: 0)))
    }

    @MainActor
    func testClickingBelowAnUnfocusedTitleStartsWritingInTheBody() {
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 340, height: 500))
        let title = "📷 整理周末拍的照片"
        view.string = title
        view.setSelectedRange(NSRange(location: 0, length: 0))
        TaskWritingText.enterBody(in: view)
        XCTAssertEqual(view.selectedRange(), NSRange(location: title.utf16.count + 1, length: 0))
        view.insertText("按路线分成四组。", replacementRange: view.selectedRange())
        XCTAssertEqual(view.string, title + "\n按路线分成四组。")
        view.setSelectedRange(NSRange(location: 0, length: title.utf16.count))
        TaskWritingText.enterBody(in: view)
        XCTAssertEqual(view.selectedRange(), NSRange(location: title.utf16.count + 1, length: 0))
        XCTAssertEqual(view.string, title + "\n按路线分成四组。")
    }

    func testLegacyTitleIsUnchangedWhenEditingItsNote() {
        let title = "第一行\r\n第二行\n第三行"
        let display = WritingDocument(TaskWriting(title: title, body: "原备注"))
        let edited = WritingDocument(display.text + "\n第四行")
        XCTAssertEqual(edited.content(preserving: title, formatting: nil), TaskWriting(title: title, body: "原备注\n第四行"))
        let joined = WritingDocument("标题已合并正文")
        XCTAssertEqual(joined.content(preserving: "标题", formatting: nil), TaskWriting(title: "标题已合并正文"))
        XCTAssertFalse(WritingDocument("\n已有内容").content(preserving: "", formatting: nil).hasTitle)
    }

    func testTemplatesAppendWithoutTouchingExistingNoteOrDuplicatingPrompts() {
        let body = "📷 拍摄计划\nhttps://example.com/notes"
        for template in BriefTemplate.allCases {
            let edit = template.insertion(in: body)
            let result = body + edit.suffix
            XCTAssertTrue(edit.suffix.hasPrefix("\n\n"))
            XCTAssertTrue((result as NSString).substring(to: edit.caret).hasSuffix("："))
            let filled = (result as NSString).replacingCharacters(in: NSRange(location: edit.caret, length: 0), with: "保留回答")
            let again = template.insertion(in: filled)
            XCTAssertTrue(again.suffix.isEmpty)
            XCTAssertEqual(again.caret, edit.caret)
            XCTAssertFalse(template.insertion(in: "").suffix.hasPrefix("\n"))
            XCTAssertEqual(template.insertion(in: body + "\n\n").suffix, template.insertion(in: "").suffix)
        }
    }

    func testListToggleStartsInTheFirstLineOfNotesAndAdjustsWholeSelection() {
        let input = "alpha\nbeta"
        let selection = NSRange(location: 0, length: utf16Length(input))
        let replacements = TaskWritingText.listReplacements(in: input, selection: selection, kind: .bullets)

        XCTAssertEqual(replacements.map { $0.text }, ["• ", "• "])
        XCTAssertEqual(replacements.map { $0.range }, [
            NSRange(location: 0, length: 0),
            NSRange(location: utf16Length("alpha\n"), length: 0)
        ])

        let result = applying(input, replacements: replacements)
        XCTAssertEqual(result, "• alpha\n• beta")
        XCTAssertEqual(TaskWritingText.adjustedSelection(selection, replacements: replacements,
                                                         textLength: utf16Length(result)),
                       NSRange(location: 0, length: utf16Length(result)))
    }

    func testMixedListConversionThenRemovalPreservesSelection() {
        let input = "• alpha\n2. beta\nplain"
        let selection = NSRange(location: 0, length: utf16Length(input))
        let conversion = TaskWritingText.listReplacements(in: input, selection: selection, kind: .numbers)
        let converted = applying(input, replacements: conversion)
        XCTAssertEqual(converted, "1. alpha\n2. beta\n3. plain")
        let convertedSelection = TaskWritingText.adjustedSelection(selection, replacements: conversion,
                                                                    textLength: utf16Length(converted))
        XCTAssertEqual(convertedSelection,
                       NSRange(location: 0, length: utf16Length(converted)))

        let removal = TaskWritingText.listReplacements(in: converted, selection: convertedSelection, kind: .numbers)
        let removed = applying(converted, replacements: removal)
        XCTAssertEqual(removed, "alpha\nbeta\nplain")
        XCTAssertEqual(TaskWritingText.adjustedSelection(convertedSelection, replacements: removal,
                                                         textLength: utf16Length(removed)),
                       NSRange(location: 0, length: utf16Length(removed)))
    }

    func testMultiLineSelectionWithTrailingNewlineDoesNotPrefixEmptyLine() {
        let input = "one\ntwo\n"
        let selection = NSRange(location: 0, length: utf16Length(input))
        let replacements = TaskWritingText.listReplacements(in: input, selection: selection, kind: .bullets)

        XCTAssertEqual(replacements.count, 2)
        let result = applying(input, replacements: replacements)
        XCTAssertEqual(result, "• one\n• two\n")
        XCTAssertEqual(TaskWritingText.adjustedSelection(selection, replacements: replacements,
                                                         textLength: utf16Length(result)),
                       NSRange(location: 0, length: utf16Length(result)))
    }

    func testEmptyListItemExitsWithoutLeavingAnExtraBlankLine() throws {
        let input = "• 读书\n• "
        let location = utf16Length(input)
        let edit = try XCTUnwrap(TaskWritingText.newlineEdit(in: input, at: location))

        XCTAssertEqual(edit.range, NSRange(location: utf16Length("• 读书\n"), length: utf16Length("• ")))
        XCTAssertEqual(edit.text, "")
        let result = applying(input, replacements: [(edit.range, edit.text)])
        XCTAssertEqual(result, "• 读书\n")
        XCTAssertEqual(edit.selection, NSRange(location: utf16Length(result), length: 0))
    }

    func testNumberContinuationKeepsIntMaxWithoutOverflow() throws {
        let input = "3. item"
        let edit = try XCTUnwrap(TaskWritingText.newlineEdit(in: input, at: utf16Length(input)))
        XCTAssertEqual(edit.text, "\n4. ")
        let result = applying(input, replacements: [(edit.range, edit.text)])
        XCTAssertEqual(result, "3. item\n4. ")
        XCTAssertEqual(edit.selection, NSRange(location: utf16Length(result), length: 0))

        let maximum = String(Int.max)
        let maxInput = "\(maximum). item"
        let maxEdit = try XCTUnwrap(TaskWritingText.newlineEdit(in: maxInput, at: utf16Length(maxInput)))
        XCTAssertEqual(maxEdit.text, "\n\(maximum). ")
        let maxResult = applying(maxInput, replacements: [(maxEdit.range, maxEdit.text)])
        XCTAssertEqual(maxResult, "\(maximum). item\n\(maximum). ")
        XCTAssertEqual(maxEdit.selection, NSRange(location: utf16Length(maxResult), length: 0))
    }

    func testEmojiUsesUTF16SelectionOffsetsWhenTogglingList() {
        let input = "🙂alpha\nbeta"
        let afterEmoji = utf16Length("🙂")
        let selection = NSRange(location: afterEmoji, length: utf16Length(input) - afterEmoji)
        let replacements = TaskWritingText.listReplacements(in: input, selection: selection, kind: .numbers)
        let result = applying(input, replacements: replacements)

        XCTAssertEqual(result, "1. 🙂alpha\n2. beta")
        XCTAssertEqual(TaskWritingText.adjustedSelection(selection, replacements: replacements,
                                                         textLength: utf16Length(result)),
                       NSRange(location: 5, length: 13))
    }

    func testListInEmptyNotesNeverPrefixesTheTaskTitle() {
        var writing = TaskWriting(title: "仅标题")
        let caret = NSRange(location: 0, length: 0)
        let replacements = TaskWritingText.listReplacements(in: writing.body, selection: caret, kind: .bullets)
        writing.body = applying(writing.body, replacements: replacements)
        XCTAssertEqual(writing.title, "仅标题")
        XCTAssertEqual(writing.body, "• ")
        XCTAssertEqual(TaskWritingText.adjustedSelection(caret, replacements: replacements, textLength: 2),
                       NSRange(location: 2, length: 0))
    }

    func testMultilineTitlePasteKeepsTheRestAsNotesAndNormalizesLineEndings() {
        let pasted = TaskWritingText.titlePaste("计划 🗓️\r\n第一行\r第二行\n\n最后一行")
        XCTAssertEqual(pasted.title, "计划 🗓️")
        XCTAssertEqual(pasted.notes, "第一行\n第二行\n\n最后一行")
        XCTAssertNil(TaskWritingText.titlePaste("普通标题").notes)
        XCTAssertEqual(TaskWritingText.titlePaste("标题\n").notes, "")
        XCTAssertFalse(TaskWriting(title: "  \n", body: "保留备注").hasTitle)
    }

    func testTitlePasteProducesOneCompleteDraftAndKeepsTheOriginalBoldRange() throws {
        var writing = TaskWriting(title: "旧标题", body: "旧备注", formatting: NoteFormatting(bold: [.init(location: 1, length: 2)]))
        let prefix = writing.applyTitlePaste(title: "新标题", notes: "🙂新内容\n第二行")
        XCTAssertEqual(prefix, "🙂新内容\n第二行\n")
        XCTAssertEqual(writing.title, "新标题")
        XCTAssertEqual(writing.body, prefix + "旧备注")
        let span = try XCTUnwrap(writing.formatting?.validated(for: writing.body)?.bold.first)
        XCTAssertEqual((writing.body as NSString).substring(with: NSRange(location: span.location, length: span.length)), "备注")
        let before = writing
        XCTAssertEqual(writing.applyTitlePaste(title: "新标题", notes: ""), "")
        XCTAssertEqual(writing, before)
        XCTAssertEqual(writing.applyTitlePaste(title: "新标题", notes: "首行\n"), "首行\n")
        XCTAssertTrue(writing.body.hasPrefix("首行\n🙂新内容"))
    }

    func testFormatSelectionAndTrailingEmptyLine() {
        let notes = "1. 起草\n2. 确认\n"
        XCTAssertEqual(TaskWritingText.listKind(in: notes, selection: NSRange(location: 0, length: notes.utf16.count)), .numbers)
        XCTAssertNil(TaskWritingText.listKind(in: notes, selection: NSRange(location: notes.utf16.count, length: 0)))
        XCTAssertNil(TaskWritingText.listKind(in: notes, selection: NSRange(location: NSNotFound, length: 0)))
        let mixed = "1. 起草\n• 确认"
        XCTAssertNil(TaskWritingText.listKind(in: mixed, selection: NSRange(location: 0, length: mixed.utf16.count)))
        let caret = NSRange(location: notes.utf16.count, length: 0)
        let replacements = TaskWritingText.listReplacements(in: notes, selection: caret, kind: .bullets)
        XCTAssertEqual(applying(notes, replacements: replacements), notes + "• ")
    }

    func testCaretInsideRemovedPrefixStaysOnTheSameLine() {
        let notes = "第一行\n23. 第二行"
        let caret = NSRange(location: 5, length: 0)
        let replacements = TaskWritingText.listReplacements(in: notes, selection: caret, kind: .numbers)
        let result = applying(notes, replacements: replacements)
        XCTAssertEqual(result, "第一行\n第二行")
        XCTAssertEqual(TaskWritingText.adjustedSelection(caret, replacements: replacements, textLength: result.utf16.count),
                       NSRange(location: 4, length: 0))
    }

    @MainActor
    func testVersionPreviewUsesBodyRelativeFormattingAfterEmoji() {
        let revision = NoteRevision(id: UUID(), taskID: UUID(), body: "🙂确认时间", parentIDs: [], createdAt: .now,
                                    formatting: NoteFormatting(bold: [.init(location: 2, length: 2)]))
        let preview = TaskWritingText.preview(revision)
        XCTAssertEqual(String(preview.characters), revision.body)
        XCTAssertEqual(preview.runs.compactMap { run in
            run.font == .body.bold() ? String(preview[run.range].characters) : nil
        }, ["确认"])
    }
}
