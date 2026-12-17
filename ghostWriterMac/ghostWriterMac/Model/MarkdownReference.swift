enum MarkdownReference: String, CaseIterable, Identifiable {
    case paragraphs = "Paragraphs"
    case headings = "Headings"
    case lists = "Lists"
    case emphasis = "Emphasis"
    case links = "Links and Images"
    case quotes = "Quotes and Rules"
    case code = "Code Blocks"
    case tables = "Tables"
    case footnotes = "Footnotes"

    var id: Self { self }

    struct Example {
        let label: String
        let source: String
    }

    struct Page: Identifiable {
        let title: String
        let paragraphs: [String]
        let examples: [Example]
        var id: String { title }
    }

    var pages: [Page] {
        switch self {
        case .paragraphs:
            [
                Page(title: rawValue, paragraphs: [
                    "Use a paragraph for each new idea. Press Return twice between paragraphs so there's one empty line between them. The rendered document separates the paragraphs for you.",
                    "Pressing Return once usually joins the two lines with a space. To keep a line break within a paragraph, as in a mailing address, type two spaces at the end of the line before pressing Return."
                ], examples: [
                    Example(label: "Paragraph example", source: "This is the first paragraph.\n\nThis is the second paragraph.")
                ])
            ]
        case .headings:
            [
                Page(title: rawValue, paragraphs: [
                    "Headings organize a document into sections and let screen reader users jump between them in the rendered document.",
                    "Start a new line with one to six number signs, then type a space and the heading text. The number of signs sets the heading level.",
                    "Use level 1 for the document title, level 2 for major sections, and level 3 for subsections. When you start another major section, return to level 2. Avoid skipping levels when you add a subsection."
                ], examples: [
                    Example(label: "Heading levels example", source: """
                        # Heading 1
                        ## Heading 2
                        ### Heading 3
                        #### Heading 4
                        ##### Heading 5
                        ###### Heading 6
                        """)
                ])
            ]
        case .lists:
            [
                Page(title: "Bulleted", paragraphs: [
                    "Use bullets for related items in any order. Start each line with a dash or an asterisk followed by a space.",
                    "To nest a bullet, line up its marker with the first letter of the parent item's text. In this example, two spaces make the third bullet part of the second item.",
                    "With Automatic Lists enabled, press Return to continue the list. Press Return on an empty item to end it."
                ], examples: [
                    Example(label: "Nested bulleted list example", source: "* First bullet\n* Second bullet\n  * Nested bullet")
                ]),
                Page(title: "Numbered", paragraphs: [
                    "Use a numbered list for steps that follow a sequence. Start each item on a new line with a number, a period, and a space.",
                    "With Automatic Lists enabled, press Return to continue the list. Press Return on an empty item to end it."
                ], examples: [
                    Example(label: "Numbered list example", source: "1. First item\n2. Second item")
                ]),
                Page(title: "Tasks", paragraphs: [
                    "Use a task list to track completed work. Start each line with a dash and a space, then add square brackets, a space, and the task.",
                    "Put a space inside the brackets for an unfinished task or an x for a completed one.",
                    "With Automatic Lists enabled, press Return to continue the list. Press Return on an empty item to end it."
                ], examples: [
                    Example(label: "Task list example", source: "- [ ] Unchecked task\n- [x] Completed task")
                ])
            ]
        case .emphasis:
            [
                Page(title: "Italic", paragraphs: [
                    "To emphasize a word or phrase in italic, place one asterisk or one underscore on each side. Keep the markers next to the text, without spaces."
                ], examples: [
                    Example(label: "Italic using asterisks example", source: "*italic*"),
                    Example(label: "Italic using underscores example", source: "_italic_")
                ]),
                Page(title: "Bold", paragraphs: [
                    "To mark a word or phrase as important, put two asterisks or two underscores on each side. Keep the markers next to the text, without spaces."
                ], examples: [
                    Example(label: "Bold using asterisks example", source: "**bold**"),
                    Example(label: "Bold using underscores example", source: "__bold__")
                ]),
                Page(title: "Bold and Italic", paragraphs: [
                    "For both bold and italic, put three asterisks immediately before and after the text."
                ], examples: [
                    Example(label: "Bold and italic example", source: "***bold and italic***")
                ]),
                Page(title: "Underline", paragraphs: [
                    "To underline text, put it between the opening and closing HTML u tags. Readers may mistake underlined text for a link, so use it sparingly."
                ], examples: [
                    Example(label: "Underline example", source: "<u>underlined</u>")
                ]),
                Page(title: "Strikethrough", paragraphs: [
                    "To show a deletion, put two tildes on each side of the text. Describe important changes in words too, since a screen reader may skip the formatting."
                ], examples: [
                    Example(label: "Strikethrough example", source: "~~strikethrough~~")
                ]),
                Page(title: "Inline Code", paragraphs: [
                    "For a short piece of code, put one backtick on each side. This keeps Markdown characters inside the code visible in the rendered text."
                ], examples: [
                    Example(label: "Inline code example", source: "`inline code`")
                ])
            ]
        case .links:
            [
                Page(title: "Links", paragraphs: [
                    "Put the link text in square brackets and the address in parentheses immediately afterward. Readers see the link text, so choose words that identify the destination even when read on their own."
                ], examples: [
                    Example(label: "Hyperlink example", source: "[Marconius](https://marconius.com)")
                ]),
                Page(title: "Reference Links", paragraphs: [
                    "To reuse an address, put the link text in square brackets followed immediately by a second pair of brackets containing a label.",
                    "Leave a blank line and define the label in square brackets followed by a colon, a space, and the address. The example uses home as the label."
                ], examples: [
                    Example(label: "Reference-style link example", source: "[Marconius][home]\n\n[home]: https://marconius.com")
                ]),
                Page(title: "Images", paragraphs: [
                    "Type an exclamation point followed by the image description in square brackets. Put the image address in parentheses immediately afterward.",
                    "Describe what the image conveys so readers can understand its purpose without seeing it."
                ], examples: [
                    Example(label: "Image with alternative text example", source: "![Alt text](https://example.com/image.jpg)")
                ]),
                Page(title: "Decorative Images", paragraphs: [
                    "For an image that adds no information, type an exclamation point followed by empty square brackets and the image address in parentheses. Empty brackets let screen readers skip the image."
                ], examples: [
                    Example(label: "Decorative image example", source: "![](decorative-divider.png)")
                ]),
                Page(title: "Tactile Graphics", paragraphs: [
                    "For a graphic prepared for tactile reading, type an exclamation point followed by a description in square brackets. Inside the parentheses, type the image address, a space, and the word \"tactile\" in double quotes."
                ], examples: [
                    Example(label: "Tactile graphic example", source: "![Tactile map](map.svg \"tactile\")")
                ])
            ]
        case .quotes:
            [
                Page(title: "Blockquotes", paragraphs: [
                    "Use a blockquote to set a passage apart from your own words. Start each quoted line with a greater-than sign and a space. For a quotation within the passage, use two greater-than signs followed by a space."
                ], examples: [
                    Example(label: "Nested blockquote example", source: "> This is a quote\n>> Nested quote")
                ]),
                Page(title: "Horizontal Rules", paragraphs: [
                    "A horizontal rule marks a break in the subject, such as a scene change. Leave a blank line before and after three dashes on a line of their own. Dashes directly under text can turn it into a heading."
                ], examples: [
                    Example(label: "Horizontal rule example", source: "---")
                ])
            ]
        case .code:
            [
                Page(title: rawValue, paragraphs: [
                    "Use a code block to show several lines exactly as written. The rendered block preserves indentation and line breaks and displays Markdown punctuation literally.",
                    "Type three backticks at the start of a line. You can name the language immediately after them, as in the Swift example. Press Return, type the code, then close the block with three backticks on a line of their own."
                ], examples: [
                    Example(label: "Fenced code block example", source: "```swift\nlet note = \"ghostWriter\"\n```")
                ])
            ]
        case .tables:
            [
                Page(title: rawValue, paragraphs: [
                    "Use a table to compare related values. Give each column a descriptive heading so readers can tell what each value means.",
                    "Type the headings on the first line, separating cells with vertical bars. On the next line, put three dashes under each heading, using the same vertical bars to separate columns. Then enter one row per line with the same number of cells.",
                    "To align a column, put a colon at the left end of its dashes for left alignment, at the right end for right alignment, or at both ends to center the contents."
                ], examples: [
                    Example(label: "Markdown table example", source: "| Feature | Syntax |\n| --- | --- |\n| Bold | **text** |\n| Italic | *text* |")
                ])
            ]
        case .footnotes:
            [
                Page(title: rawValue, paragraphs: [
                    "Use a footnote for a citation or an aside. The rendered document links a numbered reference in the text to the note.",
                    "At the point where the reference belongs, type a caret and a short label inside square brackets. The example uses the label source.",
                    "Leave a blank line, then repeat the entire reference at the start of a line. Add a colon, a space, and the note. Indent continuation lines by four spaces or a tab. Use a different label for each new note."
                ], examples: [
                    Example(label: "Footnote reference and definition example", source: "A sentence with a note.[^source]\n\n[^source]: Publication details.")
                ])
            ]
        }
    }
}
