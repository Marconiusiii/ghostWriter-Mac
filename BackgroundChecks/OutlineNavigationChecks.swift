import Foundation

enum OutlineNavigationChecks {
	static func run() throws {
		let empty = try LineNavigation(text: "")
		let first = try empty.destination(for: "1")
		try verify(empty.count == 1 && first == 0)
		let sample = "👻 e\u{301}\r\n\r\n## Title\nLong \(String(repeating: "word ", count: 500))\rEnd\n"
		let navigation = try LineNavigation(text: sample)
		let expected = [0, 7, 9, 18, sample.utf16.count - 4, sample.utf16.count]
		try verify(navigation.count == expected.count)
		let status = try DocumentStatusIndex(text: sample, options: DocumentStatusOptions())
		for (index, offset) in expected.enumerated() {
			let destination = try navigation.destination(for: " \(index + 1) ")
			try verify(destination == offset)
			let position = try status.status(selection: NSRange(location: destination, length: 0),
											options: DocumentStatusOptions())
			try verify(position.currentLine == index + 1 && position.currentColumn == 1)
		}
		try verify(HeadingIndex(sample).ranges.first?.location == expected[2])
		for invalid in ["", "0", "-1", "2.5", "7", "abc", String(repeating: "9", count: 32)] {
			do {
				_ = try navigation.destination(for: invalid)
				try verify(false, "Accepted invalid line \(invalid)")
			} catch let error as LineNavigationError {
				try verify(error.localizedDescription.contains("6"))
			}
		}
		let none = HeadingIndex("Ordinary text\n```\n# Example\n```")
		try verify(none.destination(from: nil, moving: .next) == nil)
		try verify(none.message(for: nil, moving: .previous) == "No headings.")
		let source = "👻 e\u{301}\r\n# First\r\n```swift\r\n~~~\r\n## Hidden\r\n```\r\n<h2>Second</h2>\r\n### Third ###\r\n#### First\r\n##### C#\r\n###### Last"
		let headings = HeadingIndex(source)
		try verify(headings.entries.map(\.level) == Array(1...6))
		try verify(headings.entries.map(\.title) == ["First", "Second", "Third", "First", "C#", "Last"])
		let lines = headings.ranges.map { (source as NSString).substring(with: $0) }
		try verify(lines == ["# First", "<h2>Second</h2>", "### Third ###", "#### First", "##### C#", "###### Last"])
		try verify(headings.destination(from: nil, moving: .next) == 0)
		try verify(headings.destination(from: NSNotFound, moving: .previous) == 5)
		try verify(headings.destination(from: headings.ranges[0].location, moving: .next, filter: "FIRST") == 3)
		try verify(headings.destination(from: nil, moving: .previous, filter: "absent") == nil)
		let labels = [
			"Heading Level 1, First", "Heading Level 2, Second", "Heading Level 3, Third",
			"Heading Level 4, First", "Heading Level 5, C#", "Heading Level 6, Last"
		]
		try verify(headings.entries.map(\.spokenLabel) == labels)
		for (index, label) in labels.enumerated() {
			try verify(headings.message(for: index, moving: .next) == label)
			try verify(headings.message(for: index, moving: .previous) == label)
		}
		let full = HeadingIndex("# Introduction\n## Creating Your First Document 👻")
		let destination = full.destination(from: 0, moving: .next)
		try verify(full.message(for: destination, moving: .next) == "Heading Level 2, Creating Your First Document 👻")
		try verify(full.destination(from: nil, moving: .next, filter: "Heading Level 2") == destination)
		try verify(headings.message(for: nil, moving: .next) == "No next heading.")
		try verify(headings.message(for: nil, moving: .previous) == "No previous heading.")
		let underlined = HeadingIndex("Title\n===\nPart\n---\n\n- Item\n---\n## ")
		try verify(underlined.entries.map(\.title) == ["Title", "Part", ""])
		try verify(underlined.entries.last?.spokenLabel == "Heading Level 2, Empty heading")
		let many = HeadingIndex((1...1000).map { "## Part \($0)\nParagraph 👻" }.joined(separator: "\n"))
		try verify(many.entries.count == 1000)
		for (i, range) in many.ranges.enumerated() {
			try verify(many.destination(from: range.location, moving: .previous) == (i == 0 ? nil : i - 1))
			try verify(many.destination(from: range.location, moving: .next) == (i == 999 ? nil : i + 1))
			try verify(many.destination(from: range.location + 1, moving: .previous) == i)
		}
		print("Heading levels, UTF-16 ranges, rotor search, boundaries and 1,000-heading navigation passed")
	}
}
