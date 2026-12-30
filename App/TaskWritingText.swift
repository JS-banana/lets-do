import Foundation

struct TaskWriting: Equatable {
    var title = ""
    var body = ""
    var formatting: NoteFormatting?

    var hasText: Bool { !title.isEmpty || !body.isEmpty }
    var hasTitle: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Plain text representation for copying the live task title and note body.
    var plainTextForCopy: String {
        let titlePresent = !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let bodyPresent = !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        switch (titlePresent, bodyPresent) {
        case (true, true): return "\(title)\n\n\(body)"
        case (true, false): return title
        case (false, true): return body
        case (false, false): return ""
        }
    }

    static func notePrefix(_ notes: String, beforeExistingBody: Bool) -> String {
        guard beforeExistingBody, !notes.isEmpty, !notes.hasSuffix("\n") else { return notes }
        return notes + "\n"
    }

    /// Keep existing text and its formatting when a title paste includes notes.
    mutating func applyTitlePaste(title: String, notes: String) -> String {
        self.title = title
        guard !notes.isEmpty else { return "" }
        let prefix = Self.notePrefix(notes, beforeExistingBody: !body.isEmpty)
        let offset = prefix.utf16.count
        body = prefix + body
        if let spans = formatting?.bold {
            formatting = NoteFormatting(bold: spans.map { .init(location: $0.location + offset, length: $0.length) })
        }
        return prefix
    }
}

/// A single native document. Only a hard line break ends the title, regardless of wrapping.
struct WritingDocument {
    let text: String
    let titleLength: Int
    let bodyStart: Int
    var hasSeparator: Bool { bodyStart > titleLength }
    var bodyRange: NSRange { NSRange(location: bodyStart, length: text.utf16.count - bodyStart) }
    var body: String { (text as NSString).substring(from: bodyStart) }

    init(_ text: String) {
        self.text = text
        let newline = (text as NSString).range(of: "\n")
        titleLength = newline.location == NSNotFound ? text.utf16.count : newline.location
        bodyStart = titleLength + newline.length
    }

    // Old imports can contain multi-line titles. Keep their visual line breaks inside
    // the first paragraph and preserve their original spelling on a note-only edit.
    static func displayTitle(_ title: String) -> String {
        title.replacingOccurrences(of: "\r\n", with: "\u{2028}")
            .replacingOccurrences(of: "\r", with: "\u{2028}")
            .replacingOccurrences(of: "\n", with: "\u{2028}")
    }

    init(_ writing: TaskWriting) {
        self.init(Self.displayTitle(writing.title) + (writing.body.isEmpty ? "" : "\n" + writing.body))
    }

    func content(preserving title: String, formatting: NoteFormatting?) -> TaskWriting {
        let current = (text as NSString).substring(to: titleLength)
        let savedTitle = current == Self.displayTitle(title) ? title : current
        return TaskWriting(title: savedTitle, body: body, formatting: formatting)
    }

    func bodySelection(_ selection: NSRange) -> NSRange? {
        guard hasSeparator, selection.location <= text.utf16.count,
              selection.length <= text.utf16.count - selection.location,
              selection.location >= bodyStart || NSMaxRange(selection) > bodyStart else { return nil }
        let start = max(selection.location, bodyStart)
        return NSRange(location: start - bodyStart, length: NSMaxRange(selection) - start)
    }

    func inDocument(_ range: NSRange) -> NSRange {
        NSRange(location: bodyStart + range.location, length: range.length)
    }
}

enum WritingListKind {
    case bullets
    case numbers
}

private struct WritingListPrefix {
    let kind: WritingListKind
    let range: NSRange
}

private struct WritingLine {
    let range: NSRange
    let prefix: WritingListPrefix?
}

enum TaskWritingText {
    /// Keep the list to one meaningful line, starting near the match for long notes.
    static func previewLine(in body: String, matching query: String) -> String? {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let hit = query.isEmpty ? nil : Range((text as NSString).localizedStandardRange(of: query), in: text)
        let prefix = text[..<(hit?.lowerBound ?? text.startIndex)].suffix(14)
        let start = prefix.lastIndex(where: \.isNewline).map { text.index(after: $0) } ?? prefix.startIndex
        let clipped = start > text.startIndex && !text[text.index(before: start)].isNewline
        let line = text[start...].prefix(160).prefix { !$0.isNewline }
        return (clipped ? "…" : "") + line.trimmingCharacters(in: .whitespaces)
    }

    /// Continuous multi-line preview for project rows, collapsing line breaks so two lines
    /// stay readable even for short bulleted or template notes.
    static func previewSnippet(in body: String, matching query: String) -> String? {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let hit = query.isEmpty ? nil : Range((text as NSString).localizedStandardRange(of: query), in: text)
        let start: String.Index
        let clipped: Bool
        if let hit {
            let prefix = text[..<hit.lowerBound].suffix(14)
            start = prefix.lastIndex(where: \.isNewline).map { text.index(after: $0) } ?? prefix.startIndex
            clipped = start > text.startIndex && !text[text.index(before: start)].isNewline
        } else {
            start = text.startIndex
            clipped = false
        }
        let collapsed = text[start...].prefix(320)
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        return (clipped ? "…" : "") + collapsed
    }

    /// A multi-line paste into the title keeps the first line there and sends
    /// subsequent lines to the note without deleting any existing content.
    static func titlePaste(_ text: String) -> (title: String, notes: String?) {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        guard let separator = normalized.firstIndex(of: "\n") else { return (normalized, nil) }
        return (String(normalized[..<separator]), String(normalized[normalized.index(after: separator)...]))
    }

    private static func selectedLines(in text: String, selection: NSRange) -> [WritingLine] {
        let value = text as NSString
        guard selection.location >= 0, selection.location <= value.length,
              selection.length >= 0, selection.length <= value.length - selection.location else { return [] }
        var lines: [WritingLine] = []
        var cursor = selection.location
        repeat {
            var start = 0, end = 0, contentsEnd = 0
            value.getLineStart(&start, end: &end, contentsEnd: &contentsEnd,
                               for: NSRange(location: cursor, length: 0))
            let range = NSRange(location: start, length: contentsEnd - start)
            let prefix = listPrefix(in: value.substring(with: range), location: start)
            lines.append(WritingLine(range: range, prefix: prefix))
            guard end > cursor else { break }
            cursor = end
        } while cursor < NSMaxRange(selection)
        return lines
    }

    private static func listPrefix(in line: String, location: Int) -> WritingListPrefix? {
        let value = line as NSString
        if value.length >= 2, value.character(at: 0) == 0x2022, value.character(at: 1) == 0x20 {
            return WritingListPrefix(kind: .bullets, range: NSRange(location: location, length: 2))
        }

        var digitEnd = 0
        while digitEnd < value.length {
            let scalar = value.character(at: digitEnd)
            guard scalar >= 0x30 && scalar <= 0x39 else { break }
            digitEnd += 1
        }
        guard digitEnd > 0, value.length >= digitEnd + 2,
              value.character(at: digitEnd) == 0x2e,
              value.character(at: digitEnd + 1) == 0x20 else { return nil }
        return WritingListPrefix(kind: .numbers,
                                 range: NSRange(location: location, length: digitEnd + 2))
    }

    private static func prefixText(for kind: WritingListKind, number: Int) -> String {
        switch kind {
        case .bullets: return "• "
        case .numbers: return "\(number). "
        }
    }

    static func listKind(in text: String, selection: NSRange) -> WritingListKind? {
        let selected = selectedLines(in: text, selection: selection)
        guard let kind = selected.first?.prefix?.kind, selected.allSatisfy({ $0.prefix?.kind == kind }) else { return nil }
        return kind
    }

    static func listReplacements(in text: String, selection: NSRange,
                                 kind: WritingListKind) -> [(range: NSRange, text: String)] {
        let selected = selectedLines(in: text, selection: selection)
        guard !selected.isEmpty else { return [] }
        let remove = selected.allSatisfy { $0.prefix?.kind == kind }
        var replacements: [(range: NSRange, text: String)] = []
        for (index, line) in selected.enumerated() {
            if remove {
                if let prefix = line.prefix, prefix.kind == kind {
                    replacements.append((prefix.range, ""))
                }
            } else {
                let range = line.prefix?.range ?? NSRange(location: line.range.location, length: 0)
                replacements.append((range, prefixText(for: kind, number: index + 1)))
            }
        }
        return replacements
    }

    static func newlineEdit(in text: String, at location: Int)
        -> (range: NSRange, text: String, selection: NSRange)? {
        guard let line = selectedLines(in: text, selection: NSRange(location: location, length: 0)).first,
              let prefix = line.prefix,
              location >= NSMaxRange(prefix.range) else { return nil }

        let value = text as NSString
        let remainderStart = NSMaxRange(prefix.range)
        let remainder = value.substring(with: NSRange(location: remainderStart,
                                                       length: NSMaxRange(line.range) - remainderStart))
        let replacementRange: NSRange
        let insertion: String
        if remainder.trimmingCharacters(in: .whitespaces).isEmpty {
            replacementRange = line.range
            insertion = ""
        } else {
            replacementRange = NSRange(location: location, length: 0)
            let number = prefix.kind == .numbers ? nextNumber(in: text, line: line) : 0
            insertion = "\n" + prefixText(for: prefix.kind, number: number)
        }
        return (replacementRange, insertion,
                NSRange(location: replacementRange.location + insertion.utf16.count, length: 0))
    }

    private static func nextNumber(in text: String, line: WritingLine) -> Int {
        let value = text as NSString
        guard let prefix = line.prefix else { return 1 }
        let prefixText = value.substring(with: prefix.range) as NSString
        let digits = prefixText.substring(to: max(0, prefixText.length - 2))
        guard let number = Int(digits) else { return 1 }
        return number == Int.max ? Int.max : number + 1
    }

    static func adjustedSelection(_ selection: NSRange,
                                  replacements: [(range: NSRange, text: String)],
                                  textLength: Int) -> NSRange {
        func adjusted(_ offset: Int, includeAtOffset: Bool) -> Int {
            var result = offset
            for replacement in replacements {
                let start = replacement.range.location
                if offset < start || (offset == start && !includeAtOffset) { break }
                // A caret inside a removed prefix belongs at this line's start, not the previous line.
                let removed = min(replacement.range.length, offset - start)
                result += replacement.text.utf16.count - removed
            }
            return max(0, min(result, textLength))
        }
        let collapsed = selection.length == 0
        let start = adjusted(selection.location, includeAtOffset: collapsed)
        let end = adjusted(NSMaxRange(selection), includeAtOffset: true)
        return NSRange(location: min(start, end), length: max(0, end - start))
    }

    static func merged(_ spans: [NoteFormatting.Span]) -> [NoteFormatting.Span] {
        var result: [NoteFormatting.Span] = []
        for span in spans.sorted(by: { $0.location < $1.location }) where span.length > 0 {
            if let last = result.last, last.location + last.length >= span.location {
                result[result.count - 1].length = max(last.location + last.length,
                                                      span.location + span.length) - last.location
            } else {
                result.append(span)
            }
        }
        return result
    }
}
