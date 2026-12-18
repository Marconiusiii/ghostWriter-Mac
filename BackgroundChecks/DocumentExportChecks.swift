import Foundation

enum DocumentExportChecks {
    static func run(root: URL) throws {
        let images = root.appendingPathComponent(".ghostwriter-assets-export", isDirectory: true)
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        let svg = #"<svg xmlns="http://www.w3.org/2000/svg"><path d="M0 0L1 1"/></svg>"#
        try Data(svg.utf8).write(to: images.appendingPathComponent("map.svg"))
        let source = root.appendingPathComponent("A & B.md")
        let markdown = """
        # Café

        ## Trip

        **Visit** [Paris](https://example.org) now.[^note]

        - [x] Pack

        > Safe travels

        | City | Days |
        | --- | --- |
        | Paris | 3 |

        ---

        ![A map](.ghostwriter-assets-export/map.svg)

        ~~~swift
        let distance = 42
        ~~~

        [^note]: Buy a ticket.
        """
        let original = Data(("\u{feff}" + markdown.replacingOccurrences(of: "\n", with: "\r\n") + "  \r\n").utf8)
        try original.write(to: source)
        var request = DocumentExporter()
        func export(_ name: String) throws -> Data {
            let target = root.appendingPathComponent(name)
            try request.write(source: source, to: target, language: "fr_CA")
            return try Data(contentsOf: target)
        }
        try verify(DocumentExportFormat.allCases.map { $0.filename(for: "Trip.1") }
                   == ["Trip.1.md", "Trip.1.txt", "Trip.1.html"])
        try verify(try export("Copy.md") == original)
        request.format = .plainText
        for separator in ThematicSeparator.allCases {
            request.separator = separator
            let text = String(decoding: try export("Copy.txt"), as: UTF8.self)
            try verify(!text.contains("**Visit**") && !text.contains("# Café") && !text.contains("[^note]"))
            for expected in ["Café", "Trip", "Visit Paris (https://example.org)", "Pack", "Safe travels",
                             "City", "Days", "A map", "let distance = 42", "Buy a ticket."] {
                try verify(text.contains(expected), "Missing plain text: " + expected)
            }
            if let decoration = separator.text { try verify(text.contains(decoration)) }
        }

        request.format = .html
        for style in [DocumentStyle.ghostWriter, .standard, .none] {
            request.style = style
            let html = String(decoding: try export("Copy.html"), as: UTF8.self)
            try verify(html.contains("<html lang=\"fr-CA\">") && html.contains("<meta charset=\"utf-8\">"))
            try verify(html.contains("<title>A &amp; B</title>") && html.contains("id=\"footnote-1\""))
            try verify(html.contains("data:image/svg+xml;base64,") && !html.contains(root.path))
            try verify(html.contains("<style>") == (style != .none))
            try verify(!html.contains("<details>"))
        }

        let css = root.appendingPathComponent("Writing.css")
        try Data("p { color: red; }".utf8).write(to: css)
        request.style = .custom(try CustomStylesheet(url: css))
        request.includesTableOfContents = true
        try Data("p { color: navy; }".utf8).write(to: css)
        let complete = try export("Copy.html")
        let html = String(decoding: complete, as: UTF8.self)
        try verify(html.contains("p { color: navy; }") && html.contains("<details>"))
        try verify(html.contains("href=\"#heading-2\"") && html.contains("id=\"heading-2\""))
        try Data([0xff]).write(to: css)
        do {
            _ = try export("Copy.html")
            try verify(false, "Invalid stylesheet accepted")
        } catch CustomStylesheet.Failure.unreadable { }
        try verify(try Data(contentsOf: root.appendingPathComponent("Copy.html")) == complete)
        request.output = .contentOnly
        let fragment = String(decoding: try export("Fragment.html"), as: UTF8.self)
        try verify(!fragment.contains("<html") && !fragment.contains("<style>") && !fragment.contains("<head>"))
        try verify(fragment.contains("<details>") && fragment.contains("Café"))
        do {
            try request.write(source: source, to: source, language: "")
            try verify(false, "Source overwrite accepted")
        } catch DocumentExporter.Failure.sameFile { }
        try verify(try Data(contentsOf: source) == original)
        print("Markdown, plain text separators, HTML, local images, stylesheet failure and source protection passed")
    }
}
