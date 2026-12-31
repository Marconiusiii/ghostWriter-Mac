import SwiftUI

// Named resources resolve luminosity and contrast at the point of display.
enum GhostPalette {
	static let code = Color(.codeBackground)
	static let page = Color(.pageBackground)
	static let panel = Color(.panelBackground)
	static let text = Color(.ghostText)
	static let secondary = Color(.ghostMuted)
	static let accent = Color(.ghostAccent)
	static let fill = Color(.controlFill)
	static let onFill = Color.white
	static let border = Color(.ghostBorder)
	static let link = Color(.ghostLink)
	static let editor = NSColor(resource: .editorBackground)
	static let ink = NSColor(resource: .ghostText)
	static let insertion = NSColor(resource: .ghostAccent)

	static let syntax: [MarkdownSyntax.Role: NSColor] = [
		.heading: NSColor(resource: .syntaxHeading),
		.emphasis: NSColor(resource: .syntaxEmphasis),
		.link: NSColor(resource: .syntaxLink),
		.code: NSColor(resource: .syntaxCode),
		.quote: NSColor(resource: .syntaxQuote),
		.structure: NSColor(resource: .syntaxStructure),
	]

	static let writing = EditorTheme(text: ink, background: editor, insertion: insertion)
	static let parchment = EditorTheme(
		text: NSColor(resource: .parchmentText),
		background: NSColor(resource: .parchmentBackground),
		insertion: NSColor(resource: .parchmentInsertion)
	)
	static let forest = EditorTheme(
		text: NSColor(resource: .forestText),
		background: NSColor(resource: .forestBackground),
		insertion: NSColor(resource: .forestInsertion)
	)
	static let midnight = EditorTheme(
		text: NSColor(resource: .midnightText),
		background: NSColor(resource: .midnightBackground),
		insertion: NSColor(resource: .midnightInsertion)
	)
	static let highContrast = EditorTheme(
		text: NSColor(resource: .highContrastText),
		background: NSColor(resource: .highContrastBackground),
		insertion: NSColor(resource: .highContrastInsertion)
	)
}
