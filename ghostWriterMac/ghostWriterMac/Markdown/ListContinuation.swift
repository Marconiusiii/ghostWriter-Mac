//
//  ListContinuation.swift
//  ghostWriter
//
//  Automatic list behaviour when Return is pressed. This is a pure text
//  transformation: given the whole text and a cursor position, it returns the
//  new text and new cursor position. Keeping it free of any UIKit or keyboard
//  types is deliberate — it means the same logic applies no matter how the
//  return arrived, whether from the on-screen keyboard, a hardware keyboard,
//  braille screen input, or dictation.
//

import Foundation

/// The bullet or number that begins a list line.
nonisolated struct ListMarker: Equatable, Sendable {
    nonisolated enum Style: Equatable, Sendable {
        case unordered(Character)
        case ordered(Int)
    }

    let style: Style
    /// Leading whitespace exactly as written, so continuation preserves the
    /// user's choice of tabs or spaces rather than imposing our own.
    let indent: String
    /// Whitespace between the marker and the content.
    let spacing: String
    /// The text after the marker.
    let content: String
    /// An unchecked or checked task box, if this is a task list item.
    let taskBox: String?

    /// Parses a line into a marker, or returns nil if it is not a list item.
    init?(line: String) {
        var index = line.startIndex
        // Leading whitespace.
        while index < line.endIndex, line[index] == " " || line[index] == "\t" {
            index = line.index(after: index)
        }
        let indent = String(line[line.startIndex..<index])
        guard index < line.endIndex else { return nil }

        let style: Style
        let afterMarker: String.Index

        if "-*+".contains(line[index]) {
            style = .unordered(line[index])
            afterMarker = line.index(after: index)
        } else if line[index].isNumber {
            var digits = ""
            var cursor = index
            while cursor < line.endIndex, line[cursor].isNumber {
                digits.append(line[cursor])
                cursor = line.index(after: cursor)
            }
            // A number only starts a list when followed by "." or ")".
            guard cursor < line.endIndex, line[cursor] == "." || line[cursor] == ")",
                  digits.count <= 9, let number = Int(digits) else { return nil }
            style = .ordered(number)
            afterMarker = line.index(after: cursor)
        } else {
            return nil
        }

        // At least one space must separate the marker from the content,
        // otherwise "1.5" would parse as a list item.
        var spacingEnd = afterMarker
        var spacing = ""
        while spacingEnd < line.endIndex, line[spacingEnd] == " " || line[spacingEnd] == "\t" {
            spacing.append(line[spacingEnd])
            spacingEnd = line.index(after: spacingEnd)
        }
        guard !spacing.isEmpty else { return nil }

        var remainder = String(line[spacingEnd...])

        // Task list boxes: "[ ] " or "[x] " immediately after the marker.
        var taskBox: String?
        if remainder.hasPrefix("[ ] ") || remainder.hasPrefix("[x] ") || remainder.hasPrefix("[X] ") {
            taskBox = String(remainder.prefix(3))
            remainder = String(remainder.dropFirst(4))
        }

        self.style = style
        self.indent = indent
        self.spacing = spacing
        self.content = remainder
        self.taskBox = taskBox
    }

    /// The marker text alone, without indent or content.
    var markerText: String {
        switch style {
        case .unordered(let character): return String(character)
        case .ordered(let number): return "\(number)."
        }
    }

    /// The prefix for the *next* item in this list — the same bullet, or the
    /// next number. A task box is carried over but always unchecked, since a
    /// new item should not inherit a completed state.
    var nextItemPrefix: String {
        let marker: String
        switch style {
        case .unordered(let character): marker = String(character)
        case .ordered(let number): marker = "\(number + 1)."
        }
        let box = taskBox != nil ? "[ ] " : ""
        return indent + marker + spacing + box
    }

    /// The full prefix of this line, used to measure where content begins.
    var currentPrefix: String {
        let box = taskBox.map { "\($0) " } ?? ""
        return indent + markerText + spacing + box
    }
}

/// The result of handling a return keypress.
struct EditResult: Equatable {
    let text: String
    let cursor: Int
}

/// A list action captured before a marked-text Return is accepted by UIKit.
/// Braille Screen Input must be allowed to finish its native composition first;
/// the corresponding minimal edit is derived from this plan afterward.
nonisolated struct DeferredListReturnPlan: Equatable, Sendable {
    nonisolated enum Action: Equatable, Sendable {
        case continueList(prefix: String)
        case endList(markerRange: NSRange, markerText: String)
    }

    let action: Action
    let marker: ListMarker
}

nonisolated struct DeferredListReturnEdit: Equatable, Sendable {
    let range: NSRange
    let replacementText: String
    let selectedRange: NSRange
}

enum ListContinuation {
    // Read only the current line from AppKit's text storage. Keep Return on
    // ordinary lines and inside the marker in the native text system.
    static func editorReturn(in source: NSString, at caret: Int, unit: IndentUnit = .twoSpaces)
        -> (range: NSRange, text: String, announcement: String)? {
        guard caret >= 0, caret <= source.length else { return nil }
        let selection = NSRange(location: caret, length: 0)
        var start = 0, end = 0, contentsEnd = 0
        source.getLineStart(&start, end: &end, contentsEnd: &contentsEnd, for: selection)
        let range = NSRange(location: start, length: contentsEnd - start)
        guard let marker = ListMarker(line: source.substring(with: range)),
              caret - start >= marker.currentPrefix.utf16.count else { return nil }
        if marker.content.trimmingCharacters(in: .whitespaces).isEmpty {
            return (range, "", "List ended")
        }
        let lineBreak = end > contentsEnd
            ? source.substring(with: NSRange(location: contentsEnd, length: end - contentsEnd))
            : (start >= 2 && source.character(at: start - 2) == 13 ? "\r\n" : "\n")
        let depth = Indentation.level(of: marker.indent, unit: unit)
        let base: String
        switch marker.style {
        case .unordered: base = marker.taskBox == nil ? "Bullet added" : "Task added"
        case .ordered(let number): base = "Item \(number + 1) added"
        }
        let message = depth > 0 ? "\(base), level \(depth + 1)" : base
        return (selection, lineBreak + marker.nextItemPrefix, message)
    }

    static func isReturn(_ replacementText: String) -> Bool {
        replacementText == "\n"
            || replacementText == "\r"
            || replacementText == "\r\n"
    }

    /// Captures the list operation before UIKit accepts a Return that is also
    /// committing marked text. The plan contains no whole-document replacement;
    /// it is resolved into one minimal edit after the native change completes.
    static func deferredReturnPlan(
        in text: String,
        utf16Cursor: Int,
        replacementText: String
    ) -> DeferredListReturnPlan? {
        guard isReturn(replacementText) else { return nil }
        let nsText = text as NSString
        let safeCursor = min(max(0, utf16Cursor), nsText.length)
        let lineRange = nsText.lineRange(
            for: NSRange(location: safeCursor, length: 0)
        )
        var line = nsText.substring(with: lineRange)
        while line.last == "\n" || line.last == "\r" {
            line.removeLast()
        }
        guard let marker = ListMarker(line: line) else { return nil }

        let action: DeferredListReturnPlan.Action
        if marker.content.trimmingCharacters(in: .whitespaces).isEmpty {
            action = .endList(
                markerRange: NSRange(
                    location: lineRange.location,
                    length: line.utf16.count
                ),
                markerText: line
            )
        } else {
            action = .continueList(prefix: marker.nextItemPrefix)
        }
        return DeferredListReturnPlan(action: action, marker: marker)
    }

    /// Resolves a marked-text plan after UIKit has inserted the native line
    /// break. Validation prevents a delayed plan from modifying unrelated text
    /// if the native result is not the change that was expected.
    static func editAfterNativeReturn(
        _ plan: DeferredListReturnPlan,
        in text: String,
        selectedRange: NSRange
    ) -> DeferredListReturnEdit? {
        guard selectedRange.length == 0 else { return nil }
        let nsText = text as NSString

        switch plan.action {
        case .continueList(let prefix):
            guard lineBreakLength(
                before: selectedRange.location,
                in: nsText
            ) != nil else { return nil }
            return DeferredListReturnEdit(
                range: selectedRange,
                replacementText: prefix,
                selectedRange: NSRange(
                    location: selectedRange.location + prefix.utf16.count,
                    length: 0
                )
            )

        case .endList(let markerRange, let markerText):
            guard markerRange.location <= nsText.length,
                  markerRange.length <= nsText.length - markerRange.location,
                  nsText.substring(with: markerRange) == markerText,
                  let breakLength = lineBreakLength(
                    at: markerRange.location + markerRange.length,
                    in: nsText
                  ) else { return nil }
            return DeferredListReturnEdit(
                range: NSRange(
                    location: markerRange.location,
                    length: markerRange.length + breakLength
                ),
                replacementText: "",
                selectedRange: NSRange(
                    location: markerRange.location,
                    length: 0
                )
            )
        }
    }

    /// Handles Return at `cursor`. Returns nil when the line is not a list item,
    /// in which case the caller should let the text view insert a plain newline.
    ///
    /// Behaviour matches the web app: continuing a list inserts the next marker,
    /// and pressing Return on an item whose content is empty clears the marker
    /// and ends the list rather than adding another empty bullet.
    static func handleReturn(in text: String, cursor: Int) -> EditResult? {
        let characters = Array(text)
        let safeCursor = min(max(cursor, 0), characters.count)

        let lineStart = lineStartIndex(characters, before: safeCursor)
        let lineEnd = lineEndIndex(characters, from: safeCursor)
        let line = String(characters[lineStart..<lineEnd])

        guard let marker = ListMarker(line: line) else { return nil }

        // Empty item: remove the marker and end the list. The line becomes
        // blank rather than disappearing, which keeps the paragraph break the
        // user is about to type into.
        if marker.content.trimmingCharacters(in: .whitespaces).isEmpty {
            var updated = characters
            updated.replaceSubrange(lineStart..<lineEnd, with: [])
            return EditResult(text: String(updated), cursor: lineStart)
        }

        // Continue the list: insert a newline plus the next marker at the cursor.
        let prefix = "\n" + marker.nextItemPrefix
        var updated = characters
        updated.insert(contentsOf: Array(prefix), at: safeCursor)
        return EditResult(text: String(updated), cursor: safeCursor + prefix.count)
    }

    /// Renumbers consecutive ordered list items so that a list stays sequential
    /// after an insertion in the middle. Only runs over items at the same indent
    /// depth, so nested lists are numbered independently.
    static func renumberOrderedLists(in text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        // Tracks the next number to use at each indent depth.
        var counters: [Int: Int] = [:]
        var previousDepth: Int?

        for index in lines.indices {
            let line = lines[index]
            guard let marker = ListMarker(line: line),
                  case .ordered = marker.style else {
                // A blank line or non-list line ends the run of numbering.
                if line.trimmingCharacters(in: .whitespaces).isEmpty {
                    counters.removeAll()
                    previousDepth = nil
                }
                continue
            }

            let depth = LineAnalyzer.indentColumns(of: line) / 2

            // Moving out to a shallower depth discards deeper counters so a new
            // nested list starts from its own first number.
            if let previous = previousDepth, depth < previous {
                for key in counters.keys where key > depth {
                    counters.removeValue(forKey: key)
                }
            }

            let number = counters[depth, default: 1]
            counters[depth] = number + 1
            previousDepth = depth

            let box = marker.taskBox.map { "\($0) " } ?? ""
            lines[index] = marker.indent + "\(number)." + marker.spacing + box + marker.content
        }

        return lines.joined(separator: "\n")
    }

    // MARK: - Line boundaries

    static func lineStartIndex(_ characters: [Character], before cursor: Int) -> Int {
        var index = cursor
        while index > 0, characters[index - 1] != "\n" {
            index -= 1
        }
        return index
    }

    static func lineEndIndex(_ characters: [Character], from cursor: Int) -> Int {
        var index = cursor
        while index < characters.count, characters[index] != "\n" {
            index += 1
        }
        return index
    }

    private static func lineBreakLength(
        before location: Int,
        in text: NSString
    ) -> Int? {
        guard location > 0 else { return nil }
        if location >= 2,
           text.substring(with: NSRange(location: location - 2, length: 2))
            == "\r\n" {
            return 2
        }
        let character = text.substring(
            with: NSRange(location: location - 1, length: 1)
        )
        return character == "\n" || character == "\r" ? 1 : nil
    }

    private static func lineBreakLength(
        at location: Int,
        in text: NSString
    ) -> Int? {
        guard location < text.length else { return nil }
        if location + 1 < text.length,
           text.substring(with: NSRange(location: location, length: 2))
            == "\r\n" {
            return 2
        }
        let character = text.substring(
            with: NSRange(location: location, length: 1)
        )
        return character == "\n" || character == "\r" ? 1 : nil
    }
}
