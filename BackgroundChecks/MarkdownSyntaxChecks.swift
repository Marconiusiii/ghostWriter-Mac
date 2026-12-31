import AppKit

enum MarkdownSyntaxChecks {
	static func run() throws {
		func roles(_ line: String) -> [MarkdownSyntax.Role] {
			MarkdownSyntax.spans(in: line, fenced: false).map(\.role)
		}
		try verify(roles("### Owls") == [.heading])
		try verify(roles("> A quotation") == [.quote])
		try verify(roles("1. **Bold** and _italic_") == [.structure, .emphasis, .emphasis])
		try verify(roles("- [x] Task") == [.structure])
		try verify(roles("![Barn owl](owl.jpg) [link][id]") == [.link, .link])
		try verify(roles("| `a|b` | \\|") == [.structure, .code, .structure])
		try verify(roles("---") == [.structure])
		try verify(roles("Plain snake_case_text and \\*stars\\*").isEmpty)
		let unicode = "🦉 Cafe\u{301} **owl**"
		try verify(MarkdownSyntax.spans(in: unicode, fenced: false).first?.range == (unicode as NSString).range(of: "**owl**"))
		try verify(MarkdownSyntax.spans(in: "# Title", fenced: true).map(\.role) == [.code])
		try editing()
		try fenceEdits()
	}

	private static func editing() throws {
		let content = NSTextContentStorage()
		let layout = NSTextLayoutManager()
		content.addTextLayoutManager(layout)
		layout.textContainer = NSTextContainer(size: NSSize(width: 500, height: 800))
		let storage = NSTextStorage(string: "Hello\n# World\n**Bold** and 🦉 [birds](owls)\n")
		content.textStorage = storage
		let original = NSAttributedString(attributedString: storage)
		let coloring = MarkdownSyntaxColoring()
		func color(at offset: Int) -> NSColor? {
			layout.ensureLayout(for: layout.documentRange)
			var found: NSColor?
			layout.enumerateRenderingAttributes(from: layout.documentRange.location, reverse: false) { _, attributes, range in
				let start = layout.offset(from: layout.documentRange.location, to: range.location)
				let end = layout.offset(from: layout.documentRange.location, to: range.endLocation)
				if start <= offset && offset < end { found = attributes[.foregroundColor] as? NSColor }
				return true
			}
			return found
		}
		let palette: [MarkdownSyntax.Role: NSColor] = [.heading: .red, .emphasis: .blue, .link: .green, .code: .purple]
		coloring.apply(palette, to: layout)
		try verify(color(at: 0) == nil && color(at: 6) == .red && color(at: 14) == .blue && color(at: 30) == .green)
		layout.addRenderingAttribute(.underlineStyle, value: 1, for: layout.documentRange)
		coloring.apply([.heading: .orange], to: layout)
		try verify(color(at: 6) == .orange && color(at: 14) == nil)
		coloring.apply([:], to: layout)
		try verify(color(at: 6) == nil && storage.isEqual(to: original))
		var underline = false
		layout.enumerateRenderingAttributes(from: layout.documentRange.location, reverse: false) { _, attributes, _ in
			underline = attributes[.underlineStyle] as? Int == 1
			return false
		}
		try verify(underline)
		layout.removeRenderingAttribute(.underlineStyle, for: layout.documentRange)
		coloring.apply(palette, to: layout)
		try verify(color(at: 6) == .red)
		content.performEditingTransaction { storage.replaceCharacters(in: NSRange(location: 0, length: 5), with: "~~~") }
		coloring.finishEditing(in: layout)
		try verify(color(at: 4) == .purple && color(at: 12) == .purple)
		content.performEditingTransaction { storage.replaceCharacters(in: NSRange(location: 0, length: 3), with: "Hello") }
		coloring.finishEditing(in: layout)
		try verify(color(at: 6) == .red && color(at: 14) == .blue && storage.string == original.string)
		coloring.apply([:], to: layout)
	}

	private static func fenceEdits() throws {
		let text = NSMutableString(string: "~~~~swift\r\n~~~\r\n# Literal\r\n~~~~\r\n# Heading")
		var index = MarkdownFenceIndex()
		index.update(text, edited: NSRange(location: 0, length: text.length), delta: text.length)
		try verify(index.inside(at: text.range(of: "# Literal").location))
		try verify(!index.inside(at: text.range(of: "# Heading").location))
		text.deleteCharacters(in: NSRange(location: 0, length: 1))
		index.update(text, edited: NSRange(location: 0, length: 0), delta: -1)
		try verify(!index.inside(at: text.range(of: "# Literal").location))
		try verify(index.inside(at: text.range(of: "# Heading").location))

		let large = NSMutableString(string: String(repeating: "A short paragraph.\n", count: 50000) + "~~~\n# Code")
		let start = ContinuousClock.now
		var largeIndex = MarkdownFenceIndex()
		largeIndex.update(large, edited: NSRange(location: 0, length: large.length), delta: large.length)
		let ready = ContinuousClock.now
		for _ in 0..<1000 {
			large.insert("a", at: 1)
			largeIndex.update(large, edited: NSRange(location: 1, length: 1), delta: 1)
			large.deleteCharacters(in: NSRange(location: 1, length: 1))
			largeIndex.update(large, edited: NSRange(location: 1, length: 0), delta: -1)
		}
		try verify(largeIndex.inside(at: large.length - 6))
		print("Syntax coloring checks passed. Indexing 50,000 lines took \(start.duration(to: ready)), 2,000 fence index updates took \(ready.duration(to: .now)).")
	}
}
