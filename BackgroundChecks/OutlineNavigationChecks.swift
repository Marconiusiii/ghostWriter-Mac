import Foundation

enum OutlineNavigationChecks {
    static func run() throws {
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
        try verify(headings.message(for: 1, moving: .next) == "Heading 2 of 6, Second, heading level 2.")
        try verify(headings.message(for: nil, moving: .next) == "No next heading.")
        try verify(headings.message(for: nil, moving: .previous) == "No previous heading.")
        let underlined = HeadingIndex("Title\n===\nPart\n---\n\n- Item\n---\n## ")
        try verify(underlined.entries.map(\.title) == ["Title", "Part", ""])
        try verify(underlined.entries.last?.spokenLabel == "Empty heading, heading level 2")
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
