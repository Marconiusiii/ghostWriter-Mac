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

    var paragraphs: [String] {
        switch self {
        case .paragraphs:
            [
                "Use a paragraph for each new idea. Press Return twice between paragraphs so there's one empty line between them. The rendered document separates the paragraphs for you.",
                "Pressing Return once usually joins the two lines with a space. To keep a line break within a paragraph, as in a mailing address, type two spaces at the end of the line before pressing Return."
            ]
        case .headings:
            [
                "Headings organize a document into sections and let screen reader users jump between them in the rendered document.",
                "Start a new line with one to six number signs, then type a space and the heading text. The number of signs sets the heading level.",
                "Use level 1 for the document title, level 2 for major sections, and level 3 for subsections. When you start another major section, return to level 2. Avoid skipping levels when you add a subsection."
            ]
        case .footnotes:
            [
                "Use a footnote for a citation or an aside. The rendered document links a numbered reference in the text to the note.",
                "At the point where the reference belongs, type a caret and a short label inside square brackets. The example uses the label source.",
                "Leave a blank line, then repeat the entire reference at the start of a line. Add a colon, a space, and the note. Indent continuation lines by four spaces or a tab. Use a different label for each new note."
            ]
        case .lists:
            [
                "Use bullets for related items and numbers for steps in order. Start each item on a new line. Type a dash or an asterisk and a space for a bullet, or a number, a period, and a space for a numbered item.",
                "To put a bullet under the preceding item, indent its marker to line up with the first letter of the parent item's text. In the example, two spaces make the third bullet part of the second item.",
                "For a task, follow the bullet marker and space with square brackets, then a space and the task. Put a space inside the brackets for an unfinished task or an x for a completed one.",
                "With Automatic Lists enabled, press Return to continue a list. Press Return on an empty item to end it."
            ]
        case .emphasis:
            [
                "Emphasize a word or phrase by placing matching characters on both sides, with no space between the characters and the text. Use one asterisk or underscore on each side for italic, two for bold, or three asterisks for bold italic.",
                "For strikethrough, place two tildes on each side. To underline text, put it between the opening and closing HTML u tags shown below. If a change matters, describe it in words too, since a screen reader may skip formatting.",
                "For a short piece of code, put one backtick on each side. This keeps Markdown characters inside the code visible in the rendered text."
            ]
        case .links:
            [
                "Put the link text in square brackets and the address in parentheses immediately afterward. Readers see the link text, so choose words that identify the destination even when read on their own.",
                "For an image, add an exclamation point immediately before the opening bracket. Describe what the image conveys inside the brackets and put the image address in parentheses. Leave the brackets empty for a purely decorative image.",
                "For a graphic prepared for tactile reading, add a space and the word \"tactile\" in double quotes after the image address, before the closing parenthesis.",
                "To reuse an address, follow the link text with a second pair of square brackets containing a label. Leave a blank line and define the label in square brackets followed by a colon, a space, and the address. The last example uses home as the label."
            ]
        case .quotes:
            [
                "Use a blockquote to set a passage apart from your own words. Start each quoted line with a greater-than sign and a space. For a quotation within the passage, use two greater-than signs followed by a space.",
                "A horizontal rule marks a break in the subject, such as a scene change. Leave a blank line before and after three dashes on a line of their own. Dashes directly under text can turn it into a heading."
            ]
        case .code:
            [
                "Use a code block to show several lines exactly as written. The rendered block preserves indentation and line breaks and displays Markdown punctuation literally.",
                "Type three backticks at the start of a line. You can name the language immediately after them, as in the Swift example. Press Return, type the code, then close the block with three backticks on a line of their own."
            ]
        case .tables:
            [
                "Use a table to compare related values. Give each column a descriptive heading so readers can tell what each value means.",
                "Type the headings on the first line, separating cells with vertical bars. On the next line, put three dashes under each heading, using the same vertical bars to separate columns. Then enter one row per line with the same number of cells.",
                "To align a column, put a colon at the left end of its dashes for left alignment, at the right end for right alignment, or at both ends to center the contents."
            ]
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
