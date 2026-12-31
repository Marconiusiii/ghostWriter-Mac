import Foundation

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
				Page(title: NSLocalizedString(rawValue, comment: ""), paragraphs: [
					String(localized: "Use a paragraph for each new idea. Press Return twice between paragraphs so there's one empty line between them. The rendered document separates the paragraphs for you."),
					String(localized: "Pressing Return once usually joins the two lines with a space. To keep a line break within a paragraph, as in a mailing address, type two spaces at the end of the line before pressing Return.")
				], examples: [
					Example(label: String(localized: "Paragraph example"), source: String(localized: "This is the first paragraph.\n\nThis is the second paragraph."))
				])
			]
		case .headings:
			[
				Page(title: NSLocalizedString(rawValue, comment: ""), paragraphs: [
					String(localized: "Headings organize a document into sections and let screen reader users jump between them in the rendered document."),
					String(localized: "Start a new line with one to six number signs, then type a space and the heading text. The number of signs sets the heading level."),
					String(localized: "Use level 1 for the document title, level 2 for major sections, and level 3 for subsections. When you start another major section, return to level 2. Avoid skipping levels when you add a subsection.")
				], examples: [
					Example(label: String(localized: "Heading levels example"), source: String(localized: """
						# Heading 1
						## Heading 2
						### Heading 3
						#### Heading 4
						##### Heading 5
						###### Heading 6
						"""))
				])
			]
		case .lists:
			[
				Page(title: String(localized: "Bulleted"), paragraphs: [
					String(localized: "Use bullets for related items in any order. Start each line with a dash or an asterisk followed by a space."),
					String(localized: "To nest a bullet, line up its marker with the first letter of the parent item's text. In this example, two spaces make the third bullet part of the second item."),
					String(localized: "With Automatic Lists enabled, press Return to continue the list. Press Return on an empty item to end it.")
				], examples: [
					Example(label: String(localized: "Nested bulleted list example"), source: String(localized: "* First bullet\n* Second bullet\n  * Nested bullet"))
				]),
				Page(title: String(localized: "Numbered"), paragraphs: [
					String(localized: "Use a numbered list for steps that follow a sequence. Start each item on a new line with a number, a period, and a space."),
					String(localized: "With Automatic Lists enabled, press Return to continue the list. Press Return on an empty item to end it.")
				], examples: [
					Example(label: String(localized: "Numbered list example"), source: String(localized: "1. First item\n2. Second item"))
				]),
				Page(title: String(localized: "Tasks"), paragraphs: [
					String(localized: "Use a task list to track completed work. Start each line with a dash and a space, then add square brackets, a space, and the task."),
					String(localized: "Put a space inside the brackets for an unfinished task or an x for a completed one."),
					String(localized: "With Automatic Lists enabled, press Return to continue the list. Press Return on an empty item to end it.")
				], examples: [
					Example(label: String(localized: "Task list example"), source: String(localized: "- [ ] Unchecked task\n- [x] Completed task"))
				])
			]
		case .emphasis:
			[
				Page(title: String(localized: "Italic"), paragraphs: [
					String(localized: "To emphasize a word or phrase in italic, place one asterisk or one underscore on each side. Keep the markers next to the text, without spaces.")
				], examples: [
					Example(label: String(localized: "Italic using asterisks example"), source: String(localized: "*italic*")),
					Example(label: String(localized: "Italic using underscores example"), source: String(localized: "_italic_"))
				]),
				Page(title: String(localized: "Bold"), paragraphs: [
					String(localized: "To mark a word or phrase as important, put two asterisks or two underscores on each side. Keep the markers next to the text, without spaces.")
				], examples: [
					Example(label: String(localized: "Bold using asterisks example"), source: String(localized: "**bold**")),
					Example(label: String(localized: "Bold using underscores example"), source: String(localized: "__bold__"))
				]),
				Page(title: String(localized: "Bold and Italic"), paragraphs: [
					String(localized: "For both bold and italic, put three asterisks immediately before and after the text.")
				], examples: [
					Example(label: String(localized: "Bold and italic example"), source: String(localized: "***bold and italic***"))
				]),
				Page(title: String(localized: "Underline"), paragraphs: [
					String(localized: "To underline text, put it between the opening and closing HTML u tags. Readers may mistake underlined text for a link, so use it sparingly.")
				], examples: [
					Example(label: String(localized: "Underline example"), source: String(localized: "<u>underlined</u>"))
				]),
				Page(title: String(localized: "Strikethrough"), paragraphs: [
					String(localized: "To show a deletion, put two tildes on each side of the text. Describe important changes in words too, since a screen reader may skip the formatting.")
				], examples: [
					Example(label: String(localized: "Strikethrough example"), source: String(localized: "~~strikethrough~~"))
				]),
				Page(title: String(localized: "Inline Code"), paragraphs: [
					String(localized: "For a short piece of code, put one backtick on each side. This keeps Markdown characters inside the code visible in the rendered text.")
				], examples: [
					Example(label: String(localized: "Inline code example"), source: String(localized: "`inline code`"))
				])
			]
		case .links:
			[
				Page(title: String(localized: "Links"), paragraphs: [
					String(localized: "Put the link text in square brackets and the address in parentheses immediately afterward. Readers see the link text, so choose words that identify the destination even when read on their own.")
				], examples: [
					Example(label: String(localized: "Hyperlink example"), source: "[Marconius](https://marconius.com)")
				]),
				Page(title: String(localized: "Reference Links"), paragraphs: [
					String(localized: "To reuse an address, put the link text in square brackets followed immediately by a second pair of brackets containing a label."),
					String(localized: "Leave a blank line and define the label in square brackets followed by a colon, a space, and the address. The example uses home as the label.")
				], examples: [
					Example(label: String(localized: "Reference-style link example"), source: "[Marconius][home]\n\n[home]: https://marconius.com")
				]),
				Page(title: String(localized: "Images"), paragraphs: [
					String(localized: "Type an exclamation point followed by the image description in square brackets. Put the image address in parentheses immediately afterward."),
					String(localized: "Describe what the image conveys so readers can understand its purpose without seeing it.")
				], examples: [
					Example(label: String(localized: "Image with alternative text example"), source: String(localized: "![Alt text](https://example.com/image.jpg)"))
				]),
				Page(title: String(localized: "Decorative Images"), paragraphs: [
					String(localized: "For an image that adds no information, type an exclamation point followed by empty square brackets and the image address in parentheses. Empty brackets let screen readers skip the image.")
				], examples: [
					Example(label: String(localized: "Decorative image example"), source: "![](decorative-divider.png)")
				]),
				Page(title: String(localized: "Tactile Graphics"), paragraphs: [
					String(localized: "For a graphic prepared for tactile reading, type an exclamation point followed by a description in square brackets. Inside the parentheses, type the image address, a space, and the word \"tactile\" in double quotes.")
				], examples: [
					Example(label: String(localized: "Tactile graphic example"), source: String(localized: "![Tactile map](map.svg \"tactile\")"))
				])
			]
		case .quotes:
			[
				Page(title: String(localized: "Blockquotes"), paragraphs: [
					String(localized: "Use a blockquote to set a passage apart from your own words. Start each quoted line with a greater-than sign and a space. For a quotation within the passage, use two greater-than signs followed by a space.")
				], examples: [
					Example(label: String(localized: "Nested blockquote example"), source: String(localized: "> This is a quote\n>> Nested quote"))
				]),
				Page(title: String(localized: "Horizontal Rules"), paragraphs: [
					String(localized: "A horizontal rule marks a break in the subject, such as a scene change. Leave a blank line before and after three dashes on a line of their own. Dashes directly under text can turn it into a heading.")
				], examples: [
					Example(label: String(localized: "Horizontal rule example"), source: "---")
				])
			]
		case .code:
			[
				Page(title: NSLocalizedString(rawValue, comment: ""), paragraphs: [
					String(localized: "Use a code block to show several lines exactly as written. The rendered block preserves indentation and line breaks and displays Markdown punctuation literally."),
					String(localized: "Type three backticks at the start of a line. You can name the language immediately after them, as in the Swift example. Press Return, type the code, then close the block with three backticks on a line of their own.")
				], examples: [
					Example(label: String(localized: "Fenced code block example"), source: "```swift\nlet note = \"ghostWriter\"\n```")
				])
			]
		case .tables:
			[
				Page(title: NSLocalizedString(rawValue, comment: ""), paragraphs: [
					String(localized: "Use a table to compare related values. Give each column a descriptive heading so readers can tell what each value means."),
					String(localized: "Type the headings on the first line, separating cells with vertical bars. On the next line, put three dashes under each heading, using the same vertical bars to separate columns. Then enter one row per line with the same number of cells."),
					String(localized: "To align a column, put a colon at the left end of its dashes for left alignment, at the right end for right alignment, or at both ends to center the contents.")
				], examples: [
					Example(label: String(localized: "Markdown table example"), source: String(localized: "| Feature | Syntax |\n| --- | --- |\n| Bold | **text** |\n| Italic | *text* |"))
				])
			]
		case .footnotes:
			[
				Page(title: NSLocalizedString(rawValue, comment: ""), paragraphs: [
					String(localized: "Use a footnote for a citation or an aside. The rendered document links a numbered reference in the text to the note."),
					String(localized: "At the point where the reference belongs, type a caret and a short label inside square brackets. The example uses the label source."),
					String(localized: "Leave a blank line, then repeat the entire reference at the start of a line. Add a colon, a space, and the note. Indent continuation lines by four spaces or a tab. Use a different label for each new note.")
				], examples: [
					Example(label: String(localized: "Footnote reference and definition example"), source: String(localized: "A sentence with a note.[^source]\n\n[^source]: Publication details."))
				])
			]
		}
	}
}
