//
//  HTMLTemplate.swift
//  ghostWriter
//
//  Wraps rendered markdown in a complete HTML document. The CSS is the web
//  app's ghostStyle.css translated so that every size is expressed relative to
//  the reader's Dynamic Type setting rather than in fixed pixels, and so light
//  and dark follow the system.
//

import Foundation

nonisolated enum HTMLTemplate {

    /// A full document for display in the in-app web view.
    ///
    /// - Parameters:
    ///   - title: Used only as the HTML document title.
    ///   - body: Rendered HTML fragment.
    ///   - baseFontPointSize: The reader's current body text size, taken from
    ///     the trait environment so the web view matches the rest of the app.
    static func document(
        title: String,
        language: String = DocumentLanguage.resolvedTag(""),
        body: String,
        baseFontPointSize: CGFloat,
        baseStyle: HTMLExportStyle = .ghostWriter
    ) -> String {
        let authored = HTMLPresentation.extractStyles(body)
        let body = keyboardTables(authored.body, style: baseStyle)
        let content = body.isEmpty
            ? "<p class=\"empty-state\">This document is empty.</p>"
            : body

        return """
        <!DOCTYPE html>
        <html lang="\(MarkdownRenderer.escape(language))">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0">
        <title>\(MarkdownRenderer.escape(title))</title>
        \(previewStyle(baseStyle, size: baseFontPointSize))
        \(authored.styles)
        </head>
        <body>
        <main>
        \(content)
        </main>
        </body>
        </html>
        """
    }

    private static func keyboardTables(_ html: String, style: HTMLExportStyle) -> String {
        guard style == .ghostWriter || style == .standard else { return html }
        // Focus the table itself so WebKit scrolls its parent with the arrow keys.
        return html.replacingOccurrences(of: "<div class=\"table-scroll\"><table>",
                                         with: "<div class=\"table-scroll\"><table tabindex=\"0\">")
    }

    private static func previewStyle(_ style: HTMLExportStyle, size: CGFloat) -> String {
        switch style {
        case .none: return ""
        case .ghostWriter: return "<style>" + stylesheet(baseFontPointSize: size) + builtInAccessibility + noteLinkStyles + "</style>"
        case .standard:
            let base = String(format: "%.1f", max(12, size))
            return "<style>" + exportStylesheet(for: style) + "\nhtml { font-size: \(base)px; }</style>"
        case .custom: return "<style>" + exportStylesheet(for: style) + "</style>"
        }
    }

    /// A standalone document for export or sharing. Font sizing is left to the
    /// receiving application rather than pinned to this device's settings.
    static func exportDocument(
        title: String,
        language: String = DocumentLanguage.resolvedTag(""),
        style: HTMLExportStyle = .standard,
        output: HTMLExportOutput = .completeDocument,
        body: String
    ) -> String {
        if output == .contentOnly { return body }
        let authored = HTMLPresentation.extractStyles(body)
        let exportBody = keyboardTables(authored.body, style: style)
        let content = exportBody.isEmpty
            ? "<p class=\"empty-state\">This document is empty.</p>"
            : exportBody

        return """
        <!DOCTYPE html>
        <html lang="\(MarkdownRenderer.escape(language))">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0">
        <title>\(MarkdownRenderer.escape(title))</title>
        \(style == .none ? "" : "<style>\n" + exportStylesheet(for: style) + "\n</style>")
        \(authored.styles)
        </head>
        <body>
        <main>
        \(content)
        </main>
        </body>
        </html>
        """
    }

    // Retain native list markers for WebKit list navigation. Only the visual
    // marker is hidden on tasks that already have a drawn checkbox.
    private static let builtInAccessibility = """
    ul.contains-task-list > li.task-list-item::marker { color: transparent; }
    pre, pre code { white-space: pre-wrap; overflow-wrap: anywhere; }
    /* Keep the focus ring around the visible part of a wide table. */
    @supports selector(:has(> table:focus-visible)) {
      .table-scroll:has(> table:focus-visible) { outline: 3px solid currentColor; outline-offset: 1px; }
      .table-scroll > table:focus-visible { outline: none; }
    }

    @media screen and (forced-colors: none) and (prefers-contrast: more) {
      :root {
        --page-bg: #fff; --page-background: #fff;
        --text: #000; --text-color: #000;
        --accent: #000; --heading-color: #000;
        --muted: #000; --secondary-text-color: #000;
        --border: #000; --border-color: #000;
        --link: #00336b; --link-color: #00336b;
      }
      a { text-decoration: underline; }
    }
    @media screen and (forced-colors: none) and (prefers-contrast: more) and (prefers-color-scheme: dark) {
      :root {
        --page-bg: #000; --page-background: #000;
        --text: #fff; --text-color: #fff;
        --accent: #fff; --heading-color: #fff;
        --muted: #fff; --secondary-text-color: #fff;
        --border: #fff; --border-color: #fff;
        --link: #bde1ff; --link-color: #bde1ff;
      }
    }
    """

    static let noteLinkStyles = """
    .note-link-prefix {
    \tposition: absolute;
    \twidth: 1px;
    \theight: 1px;
    \toverflow: hidden;
    \tclip-path: inset(50%);
    \twhite-space: nowrap;
    }
    .note-return::before {
    \tcontent: "↩ " / "";
    }
    """

    private static func stylesheet(baseFontPointSize: CGFloat) -> String {
        // The web view's own text scaling is left alone; instead the root font
        // size is set from the app's current Dynamic Type size. That keeps the
        // rendered document in step with every other screen, and it means the
        // reader's accessibility text sizes are honoured rather than merely
        // approximated.
        let base = max(12, baseFontPointSize)

        return """
        :root {
          color-scheme: light dark;
          --page-bg: #f5f0e8;
          --panel-bg: #fffaf3;
          --accent: #23433a;
          --accent-soft: #d7e4dd;
          --border: #827666;
          --text: #1f1b18;
          --muted: #534a42;
          --code-bg: #ece4d6;
          --link: #0d4f8f;
        }

        @media (prefers-color-scheme: dark) {
          :root {
            --page-bg: #13100f;
            --panel-bg: #1c1816;
            --accent: #b7d7c9;
            --accent-soft: #2b342f;
            --border: #96897c;
            --text: #f2ebe1;
            --muted: #d1c4b8;
            --code-bg: #312926;
            --link: #8dc2ff;
          }
        }

        * { box-sizing: border-box; }

        html {
          font-size: \(String(format: "%.1f", base))px;
          -webkit-text-size-adjust: none;
        }

        body {
          margin: 0;
          padding: 1rem;
          font-family: -apple-system, system-ui, Georgia, serif;
          line-height: 1.6;
          color: var(--text);
          background: var(--page-bg);
          overflow-wrap: break-word;
        }

        main { max-width: 42rem; margin: 0 auto; }

        h1, h2, h3, h4, h5, h6 {
          color: var(--accent);
          line-height: 1.25;
          margin: 1.5em 0 0.5em;
        }

        h1 { font-size: 1.8rem; }
        h2 { font-size: 1.5rem; }
        h3 { font-size: 1.3rem; }
        h4 { font-size: 1.15rem; }
        h5, h6 { font-size: 1rem; }

        :first-child { margin-top: 0; }

        p, li { margin: 0 0 0.85em; }

        a { color: var(--link); }

        code {
          font-family: ui-monospace, "SF Mono", Menlo, monospace;
          font-size: 0.92em;
          padding: 0.1em 0.3em;
          border-radius: 0.25em;
          background: var(--code-bg);
        }

        pre {
          padding: 0.9em 1em;
          border-radius: 0.6em;
          background: var(--code-bg);
          overflow-x: auto;
        }

        pre code { padding: 0; background: none; }

        blockquote {
          margin: 0 0 1em;
          padding-left: 1em;
          border-left: 0.25em solid var(--border);
          color: var(--muted);
        }

        hr {
          border: 0;
          border-top: 1px solid var(--border);
          margin: 1.5em 0;
        }

        img { max-width: 100%; height: auto; }

        figure.tactile-graphic { margin: 1.5em 0; }
        figure.tactile-graphic figcaption {
          margin-top: 0.4em;
          color: var(--muted);
          font-style: italic;
        }

        .table-scroll {
          max-width: 100%;
          overflow-x: auto;
        }

        table {
          width: 100%;
          border-collapse: collapse;
          margin: 0 0 1em;
        }

        th, td {
          padding: 0.5em 0.7em;
          border: 1px solid var(--border);
          text-align: left;
        }

        th { background: var(--accent-soft); }
        .align-leading { text-align: left; }
        .align-center { text-align: center; }
        .align-trailing { text-align: right; }
        .image-fallback { font-style: italic; }

        .task-indicator {
          box-sizing: border-box;
          display: inline-block;
          position: relative;
          width: 1em;
          height: 1em;
          margin-right: 0.4em;
          border: 2px solid currentColor;
          border-radius: 0.15em;
          vertical-align: -0.1em;
        }
        .task-indicator.completed::after {
          content: "";
          position: absolute;
          left: 0.23em;
          top: 0.01em;
          width: 0.25em;
          height: 0.55em;
          border: solid currentColor;
          border-width: 0 0.14em 0.14em 0;
          transform: rotate(45deg);
        }
        .task-status { font-weight: 600; }

        .empty-state { color: var(--muted); font-style: italic; }

        /* A visible focus ring matters for anyone navigating the rendered
           document by keyboard or switch control. */
        a:focus-visible, :focus-visible {
          outline: 3px solid #a83b12;
          outline-offset: 2px;
        }

        @media (prefers-color-scheme: dark) {
          a:focus-visible, :focus-visible { outline-color: #f28d49; }
        }

        @media (prefers-reduced-motion: reduce) {
          * { animation: none !important; transition: none !important; }
        }
        """
    }

    /// Shared export CSS, independent of the in-app preview's text sizing.
    static func exportStylesheet(for style: HTMLExportStyle) -> String {
        if case .custom(let css) = style { return css }
        guard style != .none else { return "" }
        return (style == .ghostWriter ? ghostWriterExportStylesheet : exportStylesheet) + "\n" + builtInAccessibility + noteLinkStyles
    }

    private static let ghostWriterExportStylesheet = """
    /* Colors */
    :root {
    \tcolor-scheme: light dark;
    \t--page-background: #f5f0e8;
    \t--text-color: #1f1b18;
    \t--heading-color: #23433a;
    \t--secondary-text-color: #534a42;
    \t--link-color: #0d4f8f;
    \t--code-background: #ece4d6;
    \t--table-header-background: #d7e4dd;
    \t--border-color: #827666;
    \t--focus-color: #a83b12;
    }

    @media (prefers-color-scheme: dark) {
    \t:root {
    \t\t--page-background: #13100f;
    \t\t--text-color: #f2ebe1;
    \t\t--heading-color: #b7d7c9;
    \t\t--secondary-text-color: #d1c4b8;
    \t\t--link-color: #8dc2ff;
    \t\t--code-background: #312926;
    \t\t--table-header-background: #2b342f;
    \t\t--border-color: #96897c;
    \t\t--focus-color: #f28d49;
    \t}
    }

    @media (forced-colors: active) {
    \t:root {
    \t\t--page-background: Canvas;
    \t\t--text-color: CanvasText;
    \t\t--heading-color: CanvasText;
    \t\t--secondary-text-color: CanvasText;
    \t\t--link-color: LinkText;
    \t\t--code-background: Canvas;
    \t\t--table-header-background: Canvas;
    \t\t--border-color: CanvasText;
    \t\t--focus-color: Highlight;
    \t}
    }

    @media print {
    \t:root {
    \t\tcolor-scheme: light;
    \t\t--page-background: #ffffff;
    \t\t--text-color: #000000;
    \t\t--heading-color: #000000;
    \t\t--secondary-text-color: #000000;
    \t\t--link-color: #000000;
    \t\t--code-background: #ffffff;
    \t\t--table-header-background: #ffffff;
    \t\t--border-color: #000000;
    \t\t--focus-color: #000000;
    \t}
    }

    /* Document */
    * {
    \tbox-sizing: border-box;
    }

    html {
    \tfont-size: 100%;
    \t-webkit-text-size-adjust: 100%;
    }

    body {
    \tmargin: 0;
    \tpadding: 1rem;
    \tfont-family: -apple-system, system-ui, Georgia, serif;
    \tline-height: 1.6;
    \tcolor: var(--text-color);
    \tbackground: var(--page-background);
    \toverflow-wrap: anywhere;
    }

    main {
    \tmax-width: 42rem;
    \tmargin: 0 auto;
    }

    h1, h2, h3, h4, h5, h6 {
    \tcolor: var(--heading-color);
    \tline-height: 1.25;
    \tmargin: 1.5em 0 0.5em;
    }

    h1 {
    \tfont-size: 1.8rem;
    }

    h2 {
    \tfont-size: 1.5rem;
    }

    h3 {
    \tfont-size: 1.3rem;
    }

    h4 {
    \tfont-size: 1.15rem;
    }

    h5, h6 {
    \tfont-size: 1rem;
    }

    :first-child {
    \tmargin-top: 0;
    }

    p, li {
    \tmargin: 0 0 0.85em;
    }

    a {
    \tcolor: var(--link-color);
    \ttext-decoration: underline;
    \ttext-underline-offset: 0.15em;
    }

    code {
    \tfont-family: ui-monospace, "SF Mono", Menlo, monospace;
    \tfont-size: 0.92em;
    \tpadding: 0.1em 0.3em;
    \tborder-radius: 0.25em;
    \tbackground: var(--code-background);
    }

    pre {
    \twhite-space: pre-wrap;
    \toverflow-wrap: anywhere;
    \tpadding: 0.9em 1em;
    \tborder-radius: 0.6em;
    \tbackground: var(--code-background);
    \toverflow-x: auto;
    }

    pre code {
    \tpadding: 0;
    \tbackground: none;
    }

    blockquote {
    \tmargin: 0 0 1em;
    \tpadding-inline-start: 1em;
    \tborder-inline-start: 0.25em solid var(--border-color);
    \tcolor: var(--secondary-text-color);
    }

    hr {
    \tborder: 0;
    \tborder-top: 1px solid var(--border-color);
    \tmargin: 1.5em 0;
    }

    img {
    \tmax-width: 100%;
    \theight: auto;
    }

    figure.tactile-graphic {
    \tmargin: 1.5em 0;
    }

    figure.tactile-graphic figcaption {
    \tmargin-top: 0.4em;
    \tcolor: var(--secondary-text-color);
    \tfont-style: italic;
    }

    .table-scroll {
    \tmax-width: 100%;
    \toverflow-x: auto;
    }

    table {
    \toverflow-wrap: anywhere;
    \twidth: 100%;
    \tborder-collapse: collapse;
    \tmargin: 0 0 1em;
    }

    th, td {
    \tpadding: 0.5em 0.7em;
    \tborder: 1px solid var(--border-color);
    \ttext-align: start;
    }

    th {
    \tbackground: var(--table-header-background);
    }

    .align-leading {
    \ttext-align: start;
    }

    .align-center {
    \ttext-align: center;
    }

    .align-trailing {
    \ttext-align: end;
    }

    .image-fallback {
    \tfont-style: italic;
    }

    .task-indicator {
    \tbox-sizing: border-box;
    \tdisplay: inline-block;
    \tposition: relative;
    \twidth: 1em;
    \theight: 1em;
    \tmargin-right: 0.4em;
    \tborder: 2px solid currentColor;
    \tborder-radius: 0.15em;
    \tvertical-align: -0.1em;
    }

    .task-indicator.completed::after {
    \tcontent: "";
    \tposition: absolute;
    \tleft: 0.23em;
    \ttop: 0.01em;
    \twidth: 0.25em;
    \theight: 0.55em;
    \tborder: solid currentColor;
    \tborder-width: 0 0.14em 0.14em 0;
    \ttransform: rotate(45deg);
    }

    .task-status {
    \tfont-weight: 600;
    }

    .empty-state {
    \tcolor: var(--secondary-text-color);
    \tfont-style: italic;
    }

    a:focus-visible, :focus-visible {
    \toutline: 3px solid var(--focus-color);
    \toutline-offset: 2px;
    }

    section + section {
    \tmargin-block-start: 2rem;
    }

    summary {
    \tcursor: pointer;
    \tpadding-block: 0.5em;
    }

    summary h2 {
    \tdisplay: inline;
    \tmargin: 0;
    }

    details {
    \tmargin-block: 1.5em;
    }

    details > ul {
    \tmargin-block-start: 1em;
    }

    details a {
    \tdisplay: inline-block;
    \tpadding-block: 0.2em;
    }

    @media print {
    \tbody {
    \t\tpadding: 0;
    \t}
    \tmain {
    \t\tmax-width: none;
    \t}
    }
    """

    private static let exportStylesheet = """
    /* Colors */
    :root {
    \tcolor-scheme: light dark;
    \t--page-background: #ffffff;
    \t--text-color: #202020;
    \t--heading-color: #202020;
    \t--secondary-text-color: #505050;
    \t--link-color: #004b87;
    \t--code-background: #f0f0f0;
    \t--table-header-background: #eeeeee;
    \t--border-color: #767676;
    \t--focus-color: #005fcc;
    }

    @media (prefers-color-scheme: dark) {
    \t:root {
    \t\t--page-background: #181818;
    \t\t--text-color: #eeeeee;
    \t\t--heading-color: #eeeeee;
    \t\t--secondary-text-color: #cccccc;
    \t\t--link-color: #9ecbff;
    \t\t--code-background: #282828;
    \t\t--table-header-background: #303030;
    \t\t--border-color: #aaaaaa;
    \t\t--focus-color: #ffbf47;
    \t}
    }

    @media (forced-colors: active) {
    \t:root {
    \t\t--page-background: Canvas;
    \t\t--text-color: CanvasText;
    \t\t--heading-color: CanvasText;
    \t\t--secondary-text-color: CanvasText;
    \t\t--link-color: LinkText;
    \t\t--code-background: Canvas;
    \t\t--table-header-background: Canvas;
    \t\t--border-color: CanvasText;
    \t\t--focus-color: Highlight;
    \t}
    }

    @media print {
    \t:root {
    \t\tcolor-scheme: light;
    \t\t--page-background: #ffffff;
    \t\t--text-color: #000000;
    \t\t--heading-color: #000000;
    \t\t--secondary-text-color: #000000;
    \t\t--link-color: #000000;
    \t\t--code-background: #ffffff;
    \t\t--table-header-background: #ffffff;
    \t\t--border-color: #000000;
    \t\t--focus-color: #000000;
    \t}
    }

    /* Document */
    body {
    \tcolor: var(--text-color);
    \tbackground: var(--page-background);
    \tmargin: 0 auto;
    \tpadding: 2rem 1rem;
    \tmax-width: 42rem;
    \tfont-family: -apple-system, system-ui, Georgia, serif;
    \tline-height: 1.6;
    }

    h1, h2, h3, h4, h5, h6 {
    \tcolor: var(--heading-color);
    \tline-height: 1.25;
    }

    img {
    \tmax-width: 100%;
    \theight: auto;
    }

    figure.tactile-graphic {
    \tmargin: 1.5rem 0;
    }

    figure.tactile-graphic figcaption {
    \tcolor: var(--secondary-text-color);
    \tmargin-top: 0.4rem;
    \tfont-style: italic;
    }

    pre {
    \tpadding: 1rem;
    \toverflow-x: auto;
    \tbackground: var(--code-background);
    \tborder-radius: 0.5rem;
    }

    code {
    \tfont-family: ui-monospace, Menlo, monospace;
    }

    blockquote {
    \tcolor: var(--secondary-text-color);
    \tmargin-inline: 0;
    \tpadding-left: 1rem;
    \tborder-left: 0.25rem solid var(--border-color);
    }

    .table-scroll {
    \tmax-width: 100%;
    \toverflow-x: auto;
    }

    table {
    \twidth: 100%;
    \tborder-collapse: collapse;
    }

    th, td {
    \tpadding: 0.5rem 0.7rem;
    \tborder: 1px solid var(--border-color);
    \ttext-align: left;
    }

    .align-leading {
    \ttext-align: left;
    }

    .align-center {
    \ttext-align: center;
    }

    .align-trailing {
    \ttext-align: right;
    }

    .image-fallback {
    \tfont-style: italic;
    }

    .task-indicator {
    \tbox-sizing: border-box;
    \tdisplay: inline-block;
    \tposition: relative;
    \twidth: 1em;
    \theight: 1em;
    \tmargin-right: 0.4em;
    \tborder: 2px solid currentColor;
    \tborder-radius: 0.15em;
    \tvertical-align: -0.1em;
    }

    .task-indicator.completed::after {
    \tcontent: "";
    \tposition: absolute;
    \tleft: 0.23em;
    \ttop: 0.01em;
    \twidth: 0.25em;
    \theight: 0.55em;
    \tborder: solid currentColor;
    \tborder-width: 0 0.14em 0.14em 0;
    \ttransform: rotate(45deg);
    }

    .task-status {
    \tfont-weight: 600;
    }

    a {
    \tcolor: var(--link-color);
    \ttext-decoration: underline;
    }

    th {
    \tbackground: var(--table-header-background);
    }

    hr {
    \tborder: 0;
    \tborder-top: 1px solid var(--border-color);
    }

    .empty-state {
    \tcolor: var(--secondary-text-color);
    }

    :focus-visible {
    \toutline: 3px solid var(--focus-color);
    \toutline-offset: 2px;
    }
    """
}
