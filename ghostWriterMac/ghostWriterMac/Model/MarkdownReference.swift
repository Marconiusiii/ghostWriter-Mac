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

    struct Example {
        let label: String
        let source: String
    }

    var examples: [Example] {
        switch self {
        case .paragraphs:
            [Example(label: "Paragraph example", source: "This is the first paragraph.\n\nThis is the second paragraph.")]
        case .headings:
            [Example(label: "Heading levels example", source: """
                # Heading 1
                ## Heading 2
                ### Heading 3
                #### Heading 4
                ##### Heading 5
                ###### Heading 6
                """)]
        case .footnotes:
            [Example(label: "Footnote reference and definition example", source: "A sentence with a note.[^source]\n\n[^source]: Publication details.")]
        case .lists:
            [
                Example(label: "Nested bulleted list example", source: "* First bullet\n* Second bullet\n  * Nested bullet"),
                Example(label: "Numbered list example", source: "1. First item\n2. Second item"),
                Example(label: "Task list example", source: "- [ ] Unchecked task\n- [x] Completed task")
            ]
        case .emphasis:
            [
                Example(label: "Italic using asterisks example", source: "*italic*"),
                Example(label: "Italic using underscores example", source: "_italic_"),
                Example(label: "Bold using asterisks example", source: "**bold**"),
                Example(label: "Bold using underscores example", source: "__bold__"),
                Example(label: "Bold and italic example", source: "***bold and italic***"),
                Example(label: "Underline example", source: "<u>underlined</u>"),
                Example(label: "Strikethrough example", source: "~~strikethrough~~"),
                Example(label: "Inline code example", source: "`inline code`")
            ]
        case .links:
            [
                Example(label: "Hyperlink example", source: "[Marconius](https://marconius.com)"),
                Example(label: "Image with alternative text example", source: "![Alt text](https://example.com/image.jpg)"),
                Example(label: "Decorative image example", source: "![](decorative-divider.png)"),
                Example(label: "Tactile graphic example", source: "![Tactile map](map.svg \"tactile\")"),
                Example(label: "Reference-style link example", source: "[Marconius][home]\n\n[home]: https://marconius.com")
            ]
        case .quotes:
            [
                Example(label: "Nested blockquote example", source: "> This is a quote\n>> Nested quote"),
                Example(label: "Horizontal rule example", source: "---")
            ]
        case .code:
            [Example(label: "Fenced code block example", source: "```swift\nlet note = \"ghostWriter\"\n```")]
        case .tables:
            [Example(label: "Markdown table example", source: "| Feature | Syntax |\n| --- | --- |\n| Bold | **text** |\n| Italic | *text* |")]
        }
    }
}
