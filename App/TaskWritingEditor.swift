import AppKit
import SwiftUI

// Only the note stores formatting. Its ranges are always body-relative UTF-16 offsets.
private let writingBoldAttribute = NSAttributedString.Key("LetsDoBodyBold")

private func writingParagraphStyle(title: Bool) -> NSParagraphStyle {
    let style = NSMutableParagraphStyle()
    style.lineSpacing = title ? 2 : 4
    style.paragraphSpacing = title ? 12 : 6
    return style
}

struct TaskWritingEditor: View {
    @Binding var content: TaskWriting
    var autofocus = false
    let editable: Bool
    let datePresented: Bool
    @ObservedObject var controller: TaskWritingEditorController
    var status = ""
    var create: (() -> Void)?
    var canCreate = false
    var save: (() -> Void)?
    @Environment(\.taskTypeface) private var typeface

    static func finishEditing() {
        if let window = NSApp.keyWindow, window.firstResponder is NSTextView {
            window.makeFirstResponder(nil)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            TaskWritingPlatformEditor(content: $content, autofocus: autofocus, editable: editable,
                                      controller: controller, typeface: typeface, save: save)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 22)
                .onChange(of: datePresented) { _, showing in
                    if !showing { controller.resumeEditing() }
                }
            if editable || create != nil {
                Divider().opacity(0.6)
                HStack(spacing: 2) {
                    ForEach(TaskWritingCommand.allCases, id: \.self) { command in
                        NoteFormatButton(command: command, selected: controller.formats.contains(command)) {
                            controller.input?.command?(command)
                        }
                    }
                    Spacer(minLength: 4)
                    if !status.isEmpty {
                        Text(status).foregroundStyle(.secondary).font(.callout)
                            .lineLimit(1).help(status)
                    }
                    if let create {
                        TaskEditorSubmitButton(title: "添加", action: create)
                            .disabled(!canCreate)
                            .accessibilityIdentifier("captureSave")
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
        }
    }
}

private enum TaskWritingCommand: String, CaseIterable {
    case bold = "bold"
    case bullets = "list.bullet"
    case numbers = "list.number"

    var title: String {
        switch self {
        case .bold: "加粗"
        case .bullets: "项目符号"
        case .numbers: "编号列表"
        }
    }
}

private struct NoteFormatButton: View {
    let command: TaskWritingCommand
    let selected: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appTheme) private var theme
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: command.rawValue)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(selected ? theme.accentText(colorScheme) : Color.primary.opacity(0.76))
                .frame(width: 28, height: 28)
                .background(selected ? theme.accentText(colorScheme).opacity(0.12) :
                                Color.primary.opacity(hovered ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(command == .bold ? "加粗 (⌘B)" : command.title)
        .accessibilityLabel(command.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("note-\(command.rawValue)")
    }
}

@MainActor
final class TaskWritingEditorController: ObservableObject {
    fileprivate weak var input: WritingNSTextView?
    @Published fileprivate var formats = Set<TaskWritingCommand>()

    func insert(_ template: BriefTemplate) {
        input?.insertTemplate?(template)
    }

    func resumeEditing() {
        // The popover releases the window's first responder after it dismisses.
        DispatchQueue.main.async { [weak self] in
            guard let input = self?.input, input.isEditable, let window = input.window,
                  !(window.firstResponder is NSTextView) else { return }
            window.makeFirstResponder(input)
        }
    }
}

extension TaskWritingText {
    /// AppKit can leave the caret at its previous location when a replacement is
    /// outside the selection. Mouse, Tab and formatting commands share this path.
    @MainActor
    static func enterBody(in view: NSTextView) {
        guard view.isEditable, !view.hasMarkedText() else { return }
        let document = WritingDocument(view.string)
        if !document.hasSeparator {
            view.setSelectedRange(NSRange(location: document.titleLength, length: 0))
            view.insertText("\n", replacementRange: view.selectedRange())
        }
        let caret = NSRange(location: min(view.string.utf16.count, document.titleLength + 1), length: 0)
        view.setSelectedRange(caret)
        view.scrollRangeToVisible(caret)
    }

    @MainActor
    static func preview(_ revision: NoteRevision, typeface: TaskTypeface = .system) -> AttributedString {
        var result = AttributedString(revision.body)
        if typeface.usesHandwritingInNotes { result.font = typeface.note() }
        for span in revision.formatting?.bold ?? [] {
            guard let range = Range<AttributedString.Index>(NSRange(location: span.location, length: span.length),
                                                            in: result) else { continue }
            result[range].font = typeface.note().bold()
        }
        return result
    }
}

private final class WritingNSTextView: NSTextView {
    var placeholderFont = NSFont.systemFont(ofSize: 18, weight: .semibold)
    var notePlaceholderFont = NSFont.systemFont(ofSize: 14)
    var command: ((TaskWritingCommand) -> Void)?
    var pastePlain: ((String) -> Void)?
    var insertTemplate: ((BriefTemplate) -> Void)?
    var save: (() -> Void)?
    var focusOnAttach = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focusIfNeeded()
    }

    func focusIfNeeded() {
        guard focusOnAttach, isEditable, window != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.focusOnAttach, self.isEditable, let window = self.window,
                  window.makeFirstResponder(self) else { return }
            self.focusOnAttach = false
            self.setSelectedRange(NSRange(location: WritingDocument(self.string).titleLength, length: 0))
            self.scrollRangeToVisible(self.selectedRange())
        }
    }

    /// A hint below a title-only task is part of the same text surface. It never
    /// enters the string, clipboard or accessibility value.
    private var titleBottom: CGFloat? {
        guard isEditable, !hasMarkedText(), !string.isEmpty, !string.contains("\n"),
              let container = textContainer, let layoutManager else { return nil }
        return textContainerOrigin.y + layoutManager.usedRect(for: container).maxY
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard isEditable, !hasMarkedText() else { return }
        let leading = textContainerOrigin.x + (textContainer?.lineFragmentPadding ?? 0)
        let secondary = NSColor.secondaryLabelColor
        if string.isEmpty || string.hasPrefix("\n") {
            ("任务标题" as NSString).draw(at: NSPoint(x: leading, y: textContainerOrigin.y), withAttributes: [
                .font: placeholderFont, .foregroundColor: secondary
            ])
        } else if let bottom = titleBottom {
            ("添加正文" as NSString).draw(at: NSPoint(x: leading, y: bottom + 12), withAttributes: [
                .font: notePlaceholderFont, .foregroundColor: secondary
            ])
        }
    }

    override func mouseDown(with event: NSEvent) {
        if let bottom = titleBottom, event.clickCount == 1, !event.modifierFlags.contains(.shift),
           convert(event.locationInWindow, from: nil).y > bottom,
           window?.makeFirstResponder(self) == true {
            TaskWritingText.enterBody(in: self)
            return
        }
        super.mouseDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let save, window?.firstResponder === self, !hasMarkedText(),
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           let key = event.charactersIgnoringModifiers?.lowercased(), key == "s" || key == "\r" {
            save()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if let command, event.modifierFlags.contains(.command),
           event.charactersIgnoringModifiers?.lowercased() == "b" {
            command(.bold)
            return
        }
        super.keyDown(with: event)
    }

    override func paste(_ sender: Any?) {
        guard isEditable, let value = NSPasteboard.general.string(forType: .string) else { return }
        pastePlain?(value)
    }
}

/// Keep the entire empty note clickable, including after shrinking a long document.
private final class WritingScrollView: NSScrollView {
    override func layout() {
        super.layout()
        guard let textView = documentView as? WritingNSTextView else { return }
        let size = contentSize
        guard size.width > 0, size.height > 0 else { return }
        let minimum = NSSize(width: 0, height: size.height)
        if textView.minSize != minimum { textView.minSize = minimum }
        if textView.frame.width != size.width || textView.frame.height < size.height {
            textView.setFrameSize(NSSize(width: size.width, height: max(size.height, textView.frame.height)))
        }
    }
}

private struct TaskWritingPlatformEditor: NSViewRepresentable {
    @Binding var content: TaskWriting
    let autofocus: Bool
    let editable: Bool
    let controller: TaskWritingEditorController
    let typeface: TaskTypeface
    let save: (() -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(binding: $content, controller: controller, typeface: typeface)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = WritingNSTextView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        textView.focusOnAttach = autofocus
        textView.delegate = context.coordinator
        textView.isEditable = editable
        textView.isSelectable = true
        textView.isRichText = true
        textView.allowsUndo = true
        textView.usesFontPanel = false
        textView.importsGraphics = false
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 0, height: 18)
        textView.textContainer?.lineFragmentPadding = 0
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.containerSize = textView.maxSize
        textView.textContainer?.widthTracksTextView = true
        textView.identifier = NSUserInterfaceItemIdentifier("taskWritingEditor")
        textView.setAccessibilityIdentifier("taskWritingEditor")
        textView.setAccessibilityLabel("任务内容，第一行是标题，换行写正文")
        controller.input = textView
        textView.command = { [weak coordinator = context.coordinator] in coordinator?.perform($0) }
        textView.pastePlain = { [weak coordinator = context.coordinator] in coordinator?.paste($0) }
        textView.insertTemplate = { [weak coordinator = context.coordinator] in coordinator?.insertTemplate($0) }
        textView.save = save

        let scrollView = WritingScrollView(frame: .zero)
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.scrollerStyle = .overlay
        scrollView.autohidesScrollers = true
        scrollView.documentView = textView
        context.coordinator.textView = textView
        context.coordinator.update(binding: $content, editable: editable, typeface: typeface)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.textView?.save = save
        context.coordinator.update(binding: $content, editable: editable, typeface: typeface)
    }

    static func dismantleNSView(_ scrollView: NSScrollView, coordinator: Coordinator) {
        coordinator.textView?.delegate = nil
        coordinator.textView = nil
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var binding: Binding<TaskWriting>
        weak var textView: WritingNSTextView?
        private let controller: TaskWritingEditorController
        private var typeface: TaskTypeface
        private var lastValue: TaskWriting?
        private var internalEdit = false
        private var refreshScheduled = false

        init(binding: Binding<TaskWriting>, controller: TaskWritingEditorController, typeface: TaskTypeface) {
            self.binding = binding
            self.controller = controller
            self.typeface = typeface
        }

        func update(binding: Binding<TaskWriting>, editable: Bool, typeface: TaskTypeface) {
            self.binding = binding
            guard let textView else { return }
            if textView.isEditable != editable { textView.isEditable = editable }
            guard !textView.hasMarkedText() else { return }
            let changedFont = self.typeface != typeface
            self.typeface = typeface
            textView.placeholderFont = typeface.editorTitle
            textView.notePlaceholderFont = typeface.editorBody()
            let value = binding.wrappedValue
            if lastValue != value {
                applyExternal(value, to: textView)
            } else if changedFont {
                applyStructuralStyles(textView)
                updateTypingStyle(in: textView)
            }
            textView.focusIfNeeded()
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard textView.isEditable, !textView.hasMarkedText() else { return false }
            let doc = WritingDocument(textView.string)
            let selected = textView.selectedRange()
            if selector == #selector(NSResponder.insertTab(_:)), NSMaxRange(selected) <= doc.titleLength {
                TaskWritingText.enterBody(in: textView)
                return true
            }
            if selector == #selector(NSResponder.insertBacktab(_:)), doc.bodySelection(selected) != nil {
                moveCaret(in: textView, to: doc.titleLength)
                return true
            }
            return false
        }

        func paste(_ text: String) {
            guard let textView, textView.isEditable, !textView.hasMarkedText() else { return }
            let selection = textView.selectedRange()
            let doc = WritingDocument(textView.string)
            let paste = TaskWritingText.titlePaste(text)
            guard let notes = paste.notes, NSMaxRange(selection) <= doc.titleLength else {
                let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
                textView.insertText(normalized, replacementRange: selection)
                return
            }
            // A paste into the title replaces the selected title text only. Use one native
            // replacement so undo restores the old title, note and its attributed runs together.
            let existing = (doc.text as NSString).substring(to: doc.titleLength) as NSString
            let title = existing.replacingCharacters(in: selection, with: paste.title)
            let prefix = TaskWriting.notePrefix(notes, beforeExistingBody: doc.bodyRange.length > 0)
            let insertion = NSMutableAttributedString(string: title + "\n", attributes: attributes(title: true))
            insertion.append(NSAttributedString(string: prefix, attributes: attributes()))
            textView.insertText(insertion, replacementRange: NSRange(location: 0, length: doc.bodyStart))
            moveCaret(in: textView, to: title.utf16.count + 1 + notes.utf16.count)
        }

        func insertTemplate(_ template: BriefTemplate) {
            guard let textView, textView.isEditable, !textView.hasMarkedText() else { return }
            let document = WritingDocument(textView.string)
            let edit = template.insertion(in: document.body)
            textView.window?.makeFirstResponder(textView)
            if !edit.suffix.isEmpty {
                let suffix = (document.hasSeparator ? "" : "\n") + edit.suffix
                textView.breakUndoCoalescing()
                let insertion = NSMutableAttributedString(string: suffix, attributes: attributes())
                for prompt in template.prompts {
                    let range = (suffix as NSString).range(of: prompt)
                    if range.location != NSNotFound { insertion.addAttributes(attributes(bold: true), range: range) }
                }
                textView.insertText(insertion, replacementRange: NSRange(location: document.text.utf16.count, length: 0))
                textView.breakUndoCoalescing()
            }
            moveCaret(in: textView, to: document.titleLength == 0 ? 0 : document.titleLength + 1 + edit.caret)
        }

        private func moveCaret(in textView: NSTextView, to location: Int) {
            textView.setSelectedRange(NSRange(location: min(location, textView.string.utf16.count), length: 0))
            textView.scrollRangeToVisible(textView.selectedRange())
            refreshFormats()
        }

        func perform(_ command: TaskWritingCommand) {
            guard let textView, textView.isEditable, !textView.hasMarkedText() else { return }
            textView.window?.makeFirstResponder(textView)
            let doc = WritingDocument(textView.string)
            if let selection = doc.bodySelection(textView.selectedRange()) {
                let range = doc.inDocument(selection)
                if textView.selectedRange() != range { textView.setSelectedRange(range) }
            } else {
                TaskWritingText.enterBody(in: textView)
            }
            switch command {
            case .bold: toggleBold(textView)
            case .bullets: toggleList(textView, kind: .bullets)
            case .numbers: toggleList(textView, kind: .numbers)
            }
            refreshFormats()
        }

        func textDidChange(_ notification: Notification) {
            guard !internalEdit, let textView, !textView.hasMarkedText() else { return }
            // The click or Esc following a paste must see the new draft synchronously.
            applyStructuralStyles(textView)
            publishCurrentContent()
            refreshFormats()
        }

        func textDidEndEditing(_ notification: Notification) {
            if !internalEdit { publishCurrentContent() }
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !internalEdit, !refreshScheduled else { return }
            refreshScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.refreshScheduled = false
                self.refreshFormats()
            }
        }

        func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange,
                      replacementString: String?) -> Bool {
            guard textView.isEditable, !internalEdit, replacementString == "\n",
                  affectedCharRange.length == 0, !textView.hasMarkedText() else { return true }
            let document = WritingDocument(textView.string)
            guard let caret = document.bodySelection(affectedCharRange),
                  let edit = TaskWritingText.newlineEdit(in: document.body, at: caret.location) else { return true }
            internalEdit = true
            textView.insertText(edit.text, replacementRange: document.inDocument(edit.range))
            internalEdit = false
            textView.setSelectedRange(document.inDocument(edit.selection))
            applyStructuralStyles(textView)
            publishCurrentContent()
            return false
        }

        private func attributes(title: Bool = false, bold: Bool = false) -> [NSAttributedString.Key: Any] {
            let font = title ? typeface.editorTitle : typeface.editorBody(bold: bold)
            return [.font: font, writingBoldAttribute: bold, .foregroundColor: NSColor.labelColor,
                    .strokeWidth: typeface.strokeWidth(bold: !title && bold),
                    .paragraphStyle: writingParagraphStyle(title: title)]
        }

        private func applyExternal(_ value: TaskWriting, to textView: WritingNSTextView) {
            internalEdit = true
            defer { internalEdit = false }
            let document = WritingDocument(value)
            let attributed = NSMutableAttributedString(string: document.text, attributes: attributes())
            attributed.addAttributes(attributes(title: true), range: NSRange(location: 0, length: document.bodyStart))
            for span in value.formatting?.bold ?? [] {
                guard span.location >= 0, span.length > 0, span.location <= document.bodyRange.length,
                      span.length <= document.bodyRange.length - span.location else { continue }
                let range = document.inDocument(NSRange(location: span.location, length: span.length))
                attributed.addAttributes(attributes(bold: true), range: range)
            }
            textView.textStorage?.setAttributedString(attributed)
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            textView.typingAttributes = attributes(title: true)
            textView.needsDisplay = true
            lastValue = value
            DispatchQueue.main.async { [weak self] in self?.refreshFormats() }
        }

        private func applyStructuralStyles(_ textView: NSTextView) {
            guard let storage = textView.textStorage, !textView.hasMarkedText() else { return }
            let document = WritingDocument(storage.string)
            let heading = attributes(title: true)
            let normal = attributes()
            let bold = attributes(bold: true)
            // Enumerate the two paragraphs separately. One run can cross a newly inserted
            // newline, and AppKit can extend a paragraph's style past the removed boundary.
            var changes: [(NSRange, [NSAttributedString.Key: Any])] = []
            for range in [NSRange(location: 0, length: document.bodyStart), document.bodyRange] where range.length > 0 {
                storage.enumerateAttributes(in: range) { current, run, _ in
                    let style = run.location < document.bodyStart ? heading :
                        (current[writingBoldAttribute] as? Bool == true ? bold : normal)
                    if !hasStyle(style, in: current) {
                        changes.append((run, style))
                    }
                }
            }
            if !changes.isEmpty {
                storage.beginEditing()
                for (range, style) in changes { storage.addAttributes(style, range: range) }
                storage.endEditing()
            }
            textView.needsDisplay = true
        }

        private func hasStyle(_ style: [NSAttributedString.Key: Any],
                              in current: [NSAttributedString.Key: Any]) -> Bool {
            (current[.font] as? NSFont) == style[.font] as? NSFont &&
            (current[.paragraphStyle] as? NSParagraphStyle) == style[.paragraphStyle] as? NSParagraphStyle &&
            (current[writingBoldAttribute] as? Bool) == style[writingBoldAttribute] as? Bool &&
            (current[.strokeWidth] as? CGFloat ?? 0) == (style[.strokeWidth] as? CGFloat ?? 0)
        }

        private func updateTypingStyle(in textView: NSTextView) {
            let selected = textView.selectedRange()
            guard selected.length == 0, !textView.hasMarkedText() else { return }
            let title = WritingDocument(textView.string).bodySelection(selected) == nil
            let style = attributes(title: title, bold: !title && isBold(in: textView, range: selected))
            if !hasStyle(style, in: textView.typingAttributes) { textView.typingAttributes = style }
        }

        private func publishCurrentContent() {
            guard let textView, !textView.hasMarkedText(), let storage = textView.textStorage else { return }
            let document = WritingDocument(storage.string)
            let spans = boldSpans(in: storage, body: document.bodyRange)
            let formatting = spans.isEmpty ? nil : NoteFormatting(bold: spans)
            let value = document.content(preserving: lastValue?.title ?? "", formatting: formatting)
            guard value != lastValue else { return }
            lastValue = value
            if binding.wrappedValue != value { binding.wrappedValue = value }
        }

        private func refreshFormats() {
            guard let textView, !textView.hasMarkedText() else { return }
            let document = WritingDocument(textView.string)
            let selection = document.bodySelection(textView.selectedRange())
            var formats = Set<TaskWritingCommand>()
            if let selection {
                if isBold(in: textView, range: document.inDocument(selection)) { formats.insert(.bold) }
                switch TaskWritingText.listKind(in: document.body, selection: selection) {
                case .bullets: formats.insert(.bullets)
                case .numbers: formats.insert(.numbers)
                case nil: break
                }
            }
            updateTypingStyle(in: textView)
            if formats != controller.formats { controller.formats = formats }
        }

        private func toggleBold(_ textView: NSTextView) {
            let selection = textView.selectedRange()
            let bold = !isBold(in: textView, range: selection)
            if selection.length == 0 {
                textView.typingAttributes = attributes(bold: bold)
                return
            }
            guard let storage = textView.textStorage, NSMaxRange(selection) <= storage.length else { return }
            let previous = storage.attributedSubstring(from: selection)
            storage.addAttributes(attributes(bold: bold), range: selection)
            registerFormattingUndo(in: textView, range: selection, oldAttributes: previous)
            publishCurrentContent()
        }

        private func registerFormattingUndo(in textView: NSTextView, range: NSRange,
                                            oldAttributes: NSAttributedString) {
            guard let undoManager = textView.undoManager else { return }
            undoManager.registerUndo(withTarget: self) { [weak textView] target in
                guard let textView else { return }
                target.restoreFormatting(in: textView, range: range, attributes: oldAttributes)
            }
            undoManager.setActionName("粗体")
        }

        private func restoreFormatting(in textView: NSTextView, range: NSRange,
                                       attributes: NSAttributedString) {
            guard let storage = textView.textStorage,
                  range.location >= 0, range.length == attributes.length,
                  NSMaxRange(range) <= storage.length else { return }
            let current = storage.attributedSubstring(from: range)
            textView.undoManager?.registerUndo(withTarget: self) { [weak textView] target in
                guard let textView else { return }
                target.restoreFormatting(in: textView, range: range, attributes: current)
            }
            let selection = textView.selectedRange()
            internalEdit = true
            attributes.enumerateAttributes(in: NSRange(location: 0, length: attributes.length)) { value, subrange, _ in
                storage.setAttributes(value,
                                      range: NSRange(location: range.location + subrange.location,
                                                     length: subrange.length))
            }
            internalEdit = false
            applyStructuralStyles(textView)
            textView.setSelectedRange(selection)
            publishCurrentContent()
            refreshFormats()
        }

        private func toggleList(_ textView: NSTextView, kind: WritingListKind) {
            let document = WritingDocument(textView.string)
            guard let selection = document.bodySelection(textView.selectedRange()) else { return }
            let replacements = TaskWritingText.listReplacements(in: document.body, selection: selection, kind: kind)
            guard !replacements.isEmpty else { return }
            internalEdit = true
            textView.breakUndoCoalescing()
            for replacement in replacements.reversed() {
                textView.insertText(replacement.text, replacementRange: document.inDocument(replacement.range))
            }
            textView.breakUndoCoalescing()
            internalEdit = false
            let newSelection = TaskWritingText.adjustedSelection(selection, replacements: replacements,
                textLength: textView.string.utf16.count - document.bodyStart)
            textView.setSelectedRange(document.inDocument(newSelection))
            applyStructuralStyles(textView)
            publishCurrentContent()
        }

        private func boldSpans(in storage: NSTextStorage, body: NSRange) -> [NoteFormatting.Span] {
            var spans: [NoteFormatting.Span] = []
            storage.enumerateAttribute(writingBoldAttribute, in: body) { value, range, _ in
                if value as? Bool == true {
                    spans.append(.init(location: range.location - body.location, length: range.length))
                }
            }
            return TaskWritingText.merged(spans)
        }

        private func isBold(in textView: NSTextView, range: NSRange) -> Bool {
            if range.length == 0 { return textView.typingAttributes[writingBoldAttribute] as? Bool == true }
            guard let storage = textView.textStorage, range.location <= storage.length,
                  range.length <= storage.length - range.location else { return false }
            var allBold = true
            storage.enumerateAttribute(writingBoldAttribute, in: range) { value, _, stop in
                if value as? Bool != true { allBold = false; stop.pointee = true }
            }
            return allBold
        }
    }
}
