enum MarkdownReference: String, CaseIterable, Identifiable {
    case paragraphs = "Paragraphs"
    case headings = "Headings"
    case footnotes = "Footnotes"
    case lists = "Lists"
    case emphasis = "Emphasis"
    case links = "Links and Images"
    case quotes = "Quotes and Rules"
    case code = "Code Blocks"
    case tables = "Tables"

    var id: Self { self }

    var explanation: String {
        switch self {
        case .paragraphs:
            "Press Return twice to start a new paragraph. A single line break usually keeps the text in the same paragraph."
        case .headings:
            "Start a line with one to six number signs followed by a space. Use one for the main heading and add another for each level below it."
        case .footnotes:
            "Use the same label in the reference and its definition. Indent additional lines of the note by four spaces or a tab."
        case .lists:
            "Start a bullet with a dash or an asterisk. For a numbered list, use a number and a period. Indent a list item to nest it. With Automatic Lists enabled, press Return to continue a list or press Return on an empty item to end it."
        case .emphasis:
            "Single markers give italics, double markers give bold, and triple markers combine both. Use u tags to underline text, two tildes for strikethrough, and backticks for inline code."
        case .links:
            "Put link text in square brackets and the address in parentheses. For an image, start with an exclamation point and put the image description in the brackets. Leave the brackets empty for a decorative image. Use the title \"tactile\" to mark a tactile graphic."
        case .quotes:
            "Start a quotation with a greater-than sign. Add another for a nested quotation. For a horizontal rule, leave a blank line above three dashes on a line of their own."
        case .code:
            "Place three backticks before and after the code, each on its own line. You can add the language name after the opening backticks."
        case .tables:
            "Separate cells with vertical bars. Put a row of dashes beneath the column headers. Colons at the ends of the dashes set the alignment for each column."
        }
    }

    var examples: [String] {
        switch self {
        case .paragraphs:
            ["This is the first paragraph.\n\nThis is the second paragraph."]
        case .headings:
            (1...6).map { String(repeating: "#", count: $0) + " Heading \($0)" }
        case .footnotes:
            ["A sentence with a note.[^source]\n\n[^source]: Publication details."]
        case .lists:
            ["* First bullet\n* Second bullet\n  * Nested bullet",
             "1. First item\n2. Second item",
             "- [ ] Unchecked task\n- [x] Completed task"]
        case .emphasis:
            ["*italic*", "_italic_", "**bold**", "__bold__", "***bold and italic***",
             "<u>underlined</u>", "~~strikethrough~~", "`inline code`"]
        case .links:
            ["[Marconius](https://marconius.com)",
             "![Alt text](https://example.com/image.jpg)",
             "![](decorative-divider.png)",
             "![Tactile map](map.svg \"tactile\")",
             "[Marconius][home]\n\n[home]: https://marconius.com"]
        case .quotes:
            ["> This is a quote\n>> Nested quote", "---"]
        case .code:
            ["```swift\nlet note = \"ghostWriter\"\n```"]
        case .tables:
            ["| Feature | Syntax |\n| --- | --- |\n| Bold | **text** |\n| Italic | *text* |"]
        }
    }
}
