import Foundation

enum MarkdownInsertionChecks {
    static func run(defaults: UserDefaults) throws {
        let settings = AppSettings(defaults: defaults)
        try verify(settings.automaticLists && settings.indentUnit == .twoSpaces)
        settings.automaticLists = false
        settings.indentUnit = .tab
        let saved = AppSettings(defaults: defaults)
        try verify(!saved.automaticLists && saved.indentUnit == .tab)
        settings.automaticLists = true
        settings.indentUnit = .twoSpaces

        let links: [(MarkdownLinkDestination, String, String?)] = [
            (.website, "example.com/a?q=two#here", "https://example.com/a?q=two#here"),
            (.website, "http://example.com", "http://example.com"),
            (.website, "example.com:8080", "https://example.com:8080"),
            (.website, "javascript:alert(1)", nil), (.website, "file:///tmp", nil),
            (.email, "a@example.com", "mailto:a@example.com"),
            (.email, "MAILTO:a@example.com?subject=Hi", "mailto:a@example.com?subject=Hi"),
            (.phone, "tel:+1 (202) 555-0100", "tel:+12025550100"),
            (.message, "+44 123?body=Hi", "sms:+44123?body=Hi"),
            (.anchor, "#intro", "#intro"), (.anchor, "intro", "#intro"),
            (.relative, "../a b.md#here", "../a b.md#here"), (.relative, "//example.com", nil),
            (.relative, "data:text/html,test", nil), (.phone, "sms:123", nil)
        ]
        for (kind, value, expected) in links {
            try verify(kind.destination(value) == expected, "Invalid link handling for \(value)")
        }
        for unit in IndentUnit.allCases {
            let before = "👻\r\nB\r\nC" as NSString
            let selection = NSRange(location: 0, length: 7)
            let indent = MarkdownEdit(.indent, in: before, selected: selection, unit: unit)!
            let again = MarkdownEdit(.indent, in: indent.replacement as NSString, selected: indent.selection, unit: unit)!
            try verify(again.confirmation == "Indented to level 2.")
            let back = MarkdownEdit(.outdent, in: again.replacement as NSString, selected: again.selection, unit: unit)!
            try verify(back.selection == indent.selection && back.replacement == indent.replacement)
            let all = NSRange(location: 0, length: back.replacement.utf16.count)
            let out = MarkdownEdit(.outdent, in: back.replacement as NSString, selected: all, unit: unit)!
            try verify(out.selection == selection && out.confirmation == "Outdented to level 0.")
        }
        try verify(ListContinuation.editorReturn(in: "- A", at: 3)?.announcement == "Bullet added")
        try verify(ListContinuation.editorReturn(in: "9. A", at: 4)?.announcement == "Item 10 added")
        try verify(ListContinuation.editorReturn(in: "    - [ ] A", at: 11, unit: .fourSpaces)?.announcement == "Task added, level 2")
        try verify(ListContinuation.editorReturn(in: "- ", at: 2)?.announcement == "List ended")

        func apply(_ command: MarkdownInsertionCommand, _ source: String, _ expected: String,
                   range: NSRange? = nil, caret: Int? = nil, unit: IndentUnit = .twoSpaces) throws {
            let selection = range ?? NSRange(location: 0, length: source.utf16.count)
            guard let edit = MarkdownEdit(command, in: source as NSString, selected: selection, unit: unit)
            else { try verify(false, "No edit for \(command)"); return }
            let output = (source as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
            try verify(output == expected, "Unexpected output for \(command): \(output)")
            try verify(Range(edit.selection, in: output) != nil)
            if let caret { try verify(edit.selection == NSRange(location: caret, length: 0)) }
        }

        for level in 1...6 {
            try apply(.heading(level: level), "Old\nNew\nNext", "Old\n" + String(repeating: "#", count: level) + " New\nNext",
                      range: NSRange(location: 5, length: 0))
        }
        try apply(.bold, "A👻BC", "A**👻B**C", range: NSRange(location: 1, length: 3), caret: 8)
        try apply(.italic, "", "**", caret: 1)
        try apply(.strikethrough, "word", "~~word~~", caret: 8)
        try apply(.inlineCode, "é", "`é`", caret: 3)
        try apply(.codeBlock, "", "```\n\n```", caret: 4)
        try apply(.blockQuote, "A\r\nB\r\nC", "> A\r\n> B\r\nC", range: NSRange(location: 0, length: 6))
        try apply(.bulletedList, "1. A\n2. B", "- A\n- B")
        try apply(.taskList, "- A\n- B", "- [ ] A\n- [ ] B")
        try apply(.numberedList, "- [x] A\n- B", "1. A\n2. B")
        try apply(.indent, "A\nB\nC", "  A\n  B\nC", range: NSRange(location: 0, length: 4))
        try apply(.indent, "A", "\tA", unit: .tab)
        try apply(.outdent, "    A\n    B", "A\nB", unit: .fourSpaces)
        try apply(.horizontalRule, "AB", "A\n\n---\n\nB", range: NSRange(location: 1, length: 0))
        try apply(.table(columns: 1, rows: 2), "", "| Column 1 |\n| --- |\n|  |")
        try apply(.link(label: "A", address: "https://example.com/a b"), "A", "[A](https://example.com/a%20b)")
        try apply(.footnote("First"), "A", "A[^1]\n\n## Footnotes\n\n[^1]: First", caret: 5)
        try apply(.footnote("Next"), "A[^1]", "A[^1][^2]\n\n## Footnotes\n\n[^2]: Next",
                  range: NSRange(location: 5, length: 0), caret: 9)
        try verify(ListContinuation.editorReturn(in: "Plain", at: 5) == nil)
        try verify(ListContinuation.editorReturn(in: "- Item", at: 0) == nil)
        try verify(ListContinuation.editorReturn(in: "- Item", at: 6)?.text == "\n- ")
        try verify(ListContinuation.editorReturn(in: "9. Idea", at: 7)?.text == "\n10. ")
        try verify(ListContinuation.editorReturn(in: "  - [x] Done", at: 12)?.text == "\n  - [ ] ")
        try verify(ListContinuation.editorReturn(in: "👻\r\n- Item", at: 10)?.text == "\r\n- ")
        let end = ListContinuation.editorReturn(in: "- One\n- ", at: 8)
        try verify(end?.text == "" && end?.range == NSRange(location: 6, length: 2))
        print("Insertion commands, Unicode, line endings, caret offsets and Editor preferences passed")
    }
}
