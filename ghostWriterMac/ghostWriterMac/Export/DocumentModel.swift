//
//  DocumentModel.swift
//  ghostWriter
//
//  A semantic model of a markdown document, shared by every export that needs
//  to know what the content *means* rather than how it looks.
//
//  Preserve nesting and reading order for the HTML renderer and export writers.
//

import Foundation

/// A parsed markdown document: a flat sequence of top-level blocks, each of
/// which may nest further.
nonisolated struct ExportDocument: Equatable, Sendable {
    var blocks: [ExportBlock] = []
    var footnoteCount = 0
    var compilationSections: [ExportCompilationSection] = []
    var compilationLinkedAssets: [String] = []

    var firstTitleHeadingIndex: Int? {
        blocks.firstIndex { block in
            if case .heading(1, _) = block { return true }
            if case .html(_, let fallback) = block { return ExportDocument(blocks: fallback).firstTitleHeadingIndex != nil }
            return false
        }
    }

    /// Every heading in render order, including headings nested in quotes or
    /// list items. The identifier is shared by the content and navigation
    /// writers so their links cannot drift when a title heading is inserted.
    func headings(startingAt firstIdentifier: Int = 1) -> [ExportHeading] {
        var headings: [ExportHeading] = []
        collectHeadings(in: blocks, into: &headings)
        return headings.enumerated().map { offset, heading in
            ExportHeading(
                level: heading.level,
                content: heading.content,
                identifier: "heading-\(firstIdentifier + offset)"
            )
        }
    }

    private func collectHeadings(
        in blocks: [ExportBlock],
        into headings: inout [ExportHeading]
    ) {
        for block in blocks {
            switch block {
            case .html(let html, _): headings += AuthoredHTML.headings(html)
            case .heading(let level, let content):
                let text = content.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                headings.append(ExportHeading(level: level, content: content, identifier: ""))
            case .list(let list):
                for item in list.items {
                    collectHeadings(in: item.children, into: &headings)
                }
            case .blockQuote(let children):
                collectHeadings(in: children, into: &headings)
            case .paragraph, .table, .codeBlock, .thematicBreak:
                continue
            }
        }
    }
}

nonisolated struct ExportHeading: Equatable, Sendable {
    var level: Int
    var content: [ExportInline]
    var identifier: String
}

nonisolated indirect enum ExportBlock: Equatable, Sendable {
    case html(String, fallback: [ExportBlock])
    case heading(level: Int, content: [ExportInline])
    case paragraph([ExportInline])
    case list(ExportList)
    case table(ExportTable)
    case blockQuote([ExportBlock])
    case codeBlock(language: String?, code: String)
    case thematicBreak
}

nonisolated struct ExportList: Equatable, Sendable {
    var isOrdered: Bool
    /// The first number of an ordered list. Markdown allows a list to start at
    /// something other than one, and both PDF numbering and EPUB's `start`
    /// attribute need to honour it.
    var start: Int = 1
    var items: [ExportListItem] = []
}

nonisolated struct ExportListItem: Equatable, Sendable {
    /// The item's own text, before any nested blocks.
    var content: [ExportInline] = []
    /// Nested lists or paragraphs belonging to this item.
    var children: [ExportBlock] = []
    /// Present only for task list items. Nil means an ordinary bullet.
    var taskState: TaskState?

    nonisolated enum TaskState: Equatable, Sendable {
        case completed
        case notCompleted

        /// Spoken prefix used wherever a visual checkbox cannot be relied on.
        /// Every export states the state as words, because a glyph alone is
        /// either silent or read as a meaningless symbol.
        var spokenPrefix: String {
            switch self {
            case .completed: return String(localized: "Completed:")
            case .notCompleted: return String(localized: "Not completed:")
            }
        }

        func spokenPrefix(for language: String) -> String {
            if DocumentLanguage.baseLanguage(of: language) == "de" {
                return self == .completed ? "Erledigt:" : "Nicht erledigt:"
            }
            guard DocumentLanguage.baseLanguage(of: language) == "es" else {
                return self == .completed ? "Completed:" : "Not completed:"
            }
            switch self {
            case .completed: return "Completado:"
            case .notCompleted: return "No completado:"
            }
        }
    }
}

nonisolated struct ExportTable: Equatable, Sendable {
    var headers: [[ExportInline]] = []
    var rows: [[[ExportInline]]] = []
    var alignments: [ExportAlignment] = []

    /// Column count taken from the widest row, so a malformed table with a
    /// short row still produces a rectangular grid rather than dropping cells.
    var columnCount: Int {
        max(headers.count, rows.map(\.count).max() ?? 0)
    }

    func alignment(forColumn column: Int) -> ExportAlignment {
        column < alignments.count ? alignments[column] : .natural
    }
}

nonisolated enum ExportAlignment: Equatable, Sendable {
    case natural
    case leading
    case center
    case trailing
}

/// A span of inline content. Formatting nests, so emphasis inside a link inside
/// a heading survives to every output format.
nonisolated indirect enum ExportInline: Equatable, Sendable {
    case html(String, fallback: [ExportInline])
    case footnote(FootnoteMark)
    case text(String)
    case emphasis([ExportInline])
    case strong([ExportInline])
    case strikethrough([ExportInline])
    case underline([ExportInline])
    case code(String)
    case link(destination: String, content: [ExportInline])
    case image(ExportImage)
    /// A hard line break within a paragraph.
    case lineBreak
}

nonisolated struct ExportImage: Equatable, Sendable {
    nonisolated enum Presentation: Equatable, Sendable {
        case ordinary
        case decorative
        case tactile
    }

    /// The source exactly as written in the markdown.
    var source: String
    var alternativeText: String?
    /// Standard Markdown's optional image title. ghostWriter reserves the exact
    /// title "tactile" as an author declaration that the attached resource was
    /// prepared for tactile presentation.
    var title: String? = nil

    var presentation: Presentation {
        if title?.trimmingCharacters(in: .whitespacesAndNewlines)
            .caseInsensitiveCompare("tactile") == .orderedSame {
            return .tactile
        }
        return (alternativeText ?? "").isEmpty ? .decorative : .ordinary
    }

    var isDecorative: Bool { presentation == .decorative }
    var isTactile: Bool { presentation == .tactile }
}

extension ExportDocument {
    nonisolated var images: [ExportImage] {
        var result: [ExportImage] = []

        func collect(inline: [ExportInline]) {
            for span in inline {
                switch span {
                case .html(_, let fallback): collect(inline: fallback)
                case .image(let image):
                    result.append(image)
                case .emphasis(let children), .strong(let children),
                     .strikethrough(let children), .underline(let children),
                     .link(_, let children):
                    collect(inline: children)
                case .footnote, .text, .code, .lineBreak:
                    break
                }
            }
        }

        func collect(blocks: [ExportBlock]) {
            for block in blocks {
                switch block {
                case .html(_, let fallback): collect(blocks: fallback)
                case .heading(_, let content), .paragraph(let content):
                    collect(inline: content)
                case .list(let list):
                    for item in list.items {
                        collect(inline: item.content)
                        collect(blocks: item.children)
                    }
                case .table(let table):
                    for cell in table.headers { collect(inline: cell) }
                    for row in table.rows {
                        for cell in row { collect(inline: cell) }
                    }
                case .blockQuote(let children):
                    collect(blocks: children)
                case .codeBlock, .thematicBreak:
                    break
                }
            }
        }

        collect(blocks: blocks)
        return result
    }
}

// MARK: - Inline text extraction

extension ExportInline {
    /// The plain text of an inline span, ignoring all formatting. Used for
    /// table column measurement, PDF alt text, and anywhere a bare string is
    /// needed.
    nonisolated var plainText: String {
        switch self {
        case .html(_, let fallback): return fallback.plainText
        case .footnote(let mark): return mark.text
        case .text(let value):
            return value
        case .emphasis(let children),
             .strong(let children),
             .strikethrough(let children),
             .underline(let children):
            return children.plainText
        case .code(let value):
            return value
        case .link(_, let content):
            return content.plainText
        case .image(let image):
            return image.alternativeText ?? ""
        case .lineBreak:
            return " "
        }
    }
}

extension Array where Element == ExportInline {
    nonisolated var plainText: String {
        map(\.plainText).joined()
    }

    nonisolated var isEffectivelyEmpty: Bool {
        plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

nonisolated struct ExportCompilationSection: Equatable, Sendable {
    var start: Int
    var end: Int
    var title: String
    var language: String
}
