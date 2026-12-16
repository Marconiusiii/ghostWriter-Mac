import Foundation

// Exercise the same Markdown examples as the iOS renderer without a web view.
enum MarkdownRendererChecks {
    static func run(root: URL) throws {
        try structure()
        try linksAndNotes()
        try authoredHTML()
        try images(root: root)
        print("Markdown structure, Unicode, links, notes, authored HTML, styles and image validation passed")
    }

    private static func structure() throws {
        let headings = (1...6).map { String(repeating: "#", count: $0) + " Chapter \($0)" }
        let html = MarkdownRenderer.html(from: headings.joined(separator: "\n\n"), title: "Filename")
        for level in 1...6 {
            try verify(html.contains("<h\(level)>Chapter \(level)</h\(level)>"))
        }
        try verify(!html.contains("Filename"))
        let setext = MarkdownRenderer.html(from: "Café & 東京\n===\n\nBody", title: "Filename")
        try verify(setext == "<h1>Café &amp; 東京</h1><p>Body</p>")
        let example = MarkdownRenderer.html(from: "~~~markdown\n# Sample\n~~~", title: "Notes")
        try verify(example.hasPrefix("<h1>Notes</h1>") && !example.contains("<h1>Sample"))
        let lists = MarkdownRenderer.html(from: "3. Third\n  - Nested\n4. Fourth")
        try verify(lists.contains(#"<ol start="3">"#))
        try verify(lists.contains("<li>Third<ul><li>Nested</li></ul></li>"))
        let tasks = MarkdownRenderer.html(from: "- [ ] Draft\n- [x] Share")
        for state in ["Not completed:", "Completed:"] {
            try verify(tasks.contains("<span class=\"task-status\">\(state)</span>"))
        }
        try verify(!tasks.contains("<input"))
        let table = MarkdownRenderer.html(from: "| Name | Value |\n| --- | --- |\n| Alpha | 1 |")
        try verify(table.contains(#"<th scope="col">Name</th>"#))
        try verify(table.contains("<tbody><tr><td>Alpha</td><td>1</td></tr></tbody>"))
        let inline = MarkdownRenderer.html(from: "***Both*** and <u>underlined **text**</u>  \nNext")
        try verify(inline.contains("<strong><em>Both</em></strong>"))
        try verify(inline.contains("<u>underlined <strong>text</strong></u><br>Next"))
    }

    private static func linksAndNotes() throws {
        let links = MarkdownRenderer.html(from: """
        [A [nested] label][destination] and [Unsafe](javascript:alert)

        [destination]: https://example.com
        """)
        try verify(links.contains(#"<a href="https://example.com">A [nested] label</a>"#))
        try verify(links.contains("Unsafe") && !links.contains("javascript:"))
        let notes = MarkdownRenderer.html(from: "First[^a] and second[^a].\n\n[^a]: A note.")
        try verify(notes.contains("A note.") && notes.contains("id=\"footnote-1\""))
        for index in 1...2 {
            try verify(notes.contains("id=\"footnote-1-ref-\(index)\""))
            try verify(notes.contains("href=\"#footnote-1-ref-\(index)\""))
        }
    }

    private static func authoredHTML() throws {
        let source = """
        <style>p {color:navy}</style>
        <h1 id="title">My <em>title</em></h1>

        ## Next

        <p onclick="ignored()">Hello<script>ignored()</script></p>
        """
        let body = MarkdownRenderer.html(from: source, title: "Filename", includesTableOfContents: true)
        try verify(!body.contains("Filename") && !body.contains("ignored"))
        try verify(body.contains("id=\"title\"") && body.contains("href=\"#heading-2\""))
        try verify(OutlineBuilder.build(from: source).map(\.title) == ["My title", "Next"])
        let details = "## Context\n\n<details><summary>More</summary><p>Text</p></details>"
        try verify(MarkdownRenderer.html(from: details).contains("<details><summary>More</summary>"))
        try verify(MarkdownDocumentParser.parse(details).headings().map(\.level) == [2, 3])
        let css = "p {color:purple}"
        let custom = HTMLTemplate.exportDocument(title: "Example", style: .custom(css), body: body)
        try verify(custom.contains(css) && !custom.contains("--page-bg"))
        guard let base = custom.range(of: css), let authored = custom.range(of: "p {color:navy}") else {
            throw CheckFailure()
        }
        try verify(base.lowerBound < authored.lowerBound)
        try verify(HTMLTemplate.exportDocument(title: "Example", style: .custom(css),
                                               output: .contentOnly, body: body) == body)
        for style in HTMLExportStyle.allCases {
            let page = HTMLTemplate.document(title: "A & B", language: "es", body: body,
                                             baseFontPointSize: 22, baseStyle: style)
            try verify(page.contains(#"<html lang="es">"#) && page.contains("<title>A &amp; B</title>"))
            let parts = page.components(separatedBy: "</head>")
            try verify(parts.count == 2 && parts[0].contains("p {color:navy}") && !parts[1].contains("<style>"))
            try verify(page.contains("font-size: 22.0px") == (style != .none))
            if style == .ghostWriter { try verify(page.contains("prefers-color-scheme: dark")) }
        }
    }

    private static func images(root: URL) throws {
        let remote = MarkdownRenderer.html(from: """
        ![A bird](https://example.com/bird.png)

        ![An owl](https://example.com/owl.svg "tactile")
        """)
        try verify(remote.contains(#"alt="A bird""#))
        try verify(remote.contains("<figcaption>Tactile graphic: An owl</figcaption>"))
        let directory = root.appendingPathComponent(".ghostwriter-assets-test", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("map.svg")
        let svg = #"<svg xmlns="http://www.w3.org/2000/svg"><path d="M0 0L1 1"/></svg>"#
        try Data(svg.utf8).write(to: file)
        func render() -> String {
            MarkdownRenderer.html(from: "![Map](.ghostwriter-assets-test/map.svg)",
                                  sourceDirectory: root, embedLocalImages: true)
        }
        try verify(render().contains("data:image/svg+xml;base64,"))
        try Data("<svg><script>ignored()</script></svg>".utf8).write(to: file)
        let fallback = render()
        try verify(!fallback.contains("<img") && fallback.contains("Image: Map"))
    }
}
