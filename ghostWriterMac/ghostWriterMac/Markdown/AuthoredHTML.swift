import Foundation
import libxml2

/// Parses authored fragments with the system HTML parser. Source Markdown is
/// never rewritten. Only allow-listed document elements reach HTML output.
nonisolated enum AuthoredHTML {
    static let blockTags: Set<String> = ["!--", "address", "article", "aside", "blockquote", "details", "div", "dl", "figure", "figcaption", "footer", "h1", "h2", "h3", "h4", "h5", "h6", "header", "hr", "main", "nav", "ol", "p", "pre", "section", "style", "table", "ul", "script", "iframe", "form"]
    static let voidTags: Set<String> = ["br", "hr", "img", "wbr", "input", "meta", "link", "embed"]
    static let allowed = blockTags.subtracting(["script", "iframe", "form"]).union(["a", "abbr", "b", "br", "caption", "cite", "code", "dd", "del", "dt", "em", "i", "img", "kbd", "li", "mark", "q", "s", "samp", "small", "span", "strong", "sub", "summary", "sup", "tbody", "td", "th", "thead", "tfoot", "tr", "u", "var", "wbr"])
    static let discarded: Set<String> = ["script", "iframe", "object", "embed", "form", "input", "button", "select", "textarea", "link", "meta", "base", "svg", "math"]

    struct Fragment {
        var source: String
        var tag: String
        var length: Int { source.count }
    }

    /// Finds a complete element, respecting quoted attributes and nested tags.
    /// Unfinished markup remains literal while the author is typing.
    nonisolated static func fragment(at source: Substring) -> Fragment? {
        guard source.first == "<" else { return nil }
        let text = String(source)
        if text.hasPrefix("<!--"), let close = text.range(of: "-->") {
            return Fragment(source: String(text[..<close.upperBound]), tag: "!--")
        }
        guard let regex = try? NSRegularExpression(pattern: #"</?([A-Za-z][A-Za-z0-9-]*)(?:\s+(?:[^<>\"']|\"[^\"]*\"|'[^']*')*)?\s*/?>"#),
              let first = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), first.range.location == 0,
              let nameRange = Range(first.range(at: 1), in: text), let openingRange = Range(first.range, in: text),
              !text.hasPrefix("</") else { return nil }
        let tag = text[nameRange].lowercased()
        if voidTags.contains(tag) || text[openingRange].hasSuffix("/>") {
            return Fragment(source: String(text[openingRange]), tag: tag)
        }
        if tag == "style" || tag == "script" {
            guard let end = text.range(of: "</" + tag + "\\s*>", options: [.regularExpression, .caseInsensitive], range: openingRange.upperBound..<text.endIndex) else { return nil }
            return Fragment(source: String(text[..<end.upperBound]), tag: tag)
        }
        var depth = 0
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let nr = Range(match.range(at: 1), in: text), text[nr].lowercased() == tag,
                  let range = Range(match.range, in: text) else { continue }
            if text[range].hasPrefix("</") { depth -= 1 }
            else if !text[range].hasSuffix("/>") { depth += 1 }
            if depth == 0 { return Fragment(source: String(text[..<range.upperBound]), tag: tag) }
        }
        return nil
    }

    struct Node {
        var tag: String
        var text = ""
        var attributes: [String: String] = [:]
        var children: [Node] = []
        var plainText: String { tag == "#text" ? text : children.map(\.plainText).joined() }
        var html: String {
            if tag == "#text" { return MarkdownRenderer.escape(text) }
            let attrs = attributes.keys.sorted().map { " \($0)=\"\(MarkdownRenderer.escape(attributes[$0]!))\"" }.joined()
            let start = "<\(tag)\(attrs)>"
            if tag == "style" { return start + text + "</style>" }
            return start + (voidTags.contains(tag) ? "" : children.map(\.html).joined() + "</\(tag)>")
        }
    }

    nonisolated static func nodes(_ source: String) -> [Node] {
        // NONET prevents external document loading; we only read an in-memory fragment.
        let wrapped = "<html><body><div>" + source + "</div></body></html>"
        let options = Int32(HTML_PARSE_RECOVER.rawValue | HTML_PARSE_NOERROR.rawValue | HTML_PARSE_NOWARNING.rawValue | HTML_PARSE_NONET.rawValue)
        guard let doc = wrapped.withCString({ htmlReadMemory($0, Int32(wrapped.utf8.count), nil, "UTF-8", options) }) else { return [] }
        defer { xmlFreeDoc(doc) }
        func value(_ pointer: UnsafePointer<xmlChar>?) -> String { pointer.map { String(cString: $0) } ?? "" }
        func content(_ node: xmlNodePtr) -> String {
            guard let p = xmlNodeGetContent(node) else { return "" }
            defer { xmlFree(p) }
            return value(UnsafePointer(p))
        }
        func read(_ first: xmlNodePtr?) -> [Node] {
            var result: [Node] = [], next = first
            while let node = next {
                next = node.pointee.next
                if node.pointee.type == XML_TEXT_NODE || node.pointee.type == XML_CDATA_SECTION_NODE {
                    result.append(Node(tag: "#text", text: content(node))); continue
                }
                guard node.pointee.type == XML_ELEMENT_NODE else { continue }
                let tag = value(node.pointee.name).lowercased()
                if discarded.contains(tag) { continue }
                let children = read(node.pointee.children)
                guard allowed.contains(tag) else { result += children; continue }
                var attrs: [String: String] = [:], attribute = node.pointee.properties
                let global: Set<String> = ["id", "class", "style", "title", "lang", "dir"]
                let specific: [String: Set<String>] = ["style": ["media", "type"], "a": ["href"], "img": ["src", "alt", "width", "height"], "details": ["open", "name"], "ol": ["start", "reversed"], "li": ["value"], "td": ["colspan", "rowspan", "headers"], "th": ["colspan", "rowspan", "scope", "headers"], "abbr": ["title"]]
                while let attr = attribute {
                    attribute = attr.pointee.next
                    let name = value(attr.pointee.name).lowercased()
                    guard global.contains(name) || specific[tag, default: []].contains(name) else { continue }
                    guard let raw = xmlNodeListGetString(doc, attr.pointee.children, 1) else { continue }
                    let val = value(UnsafePointer(raw)); xmlFree(raw)
                    if name == "href", MarkdownRenderer.safeLinkDestination(val) == nil { continue }
                    if name == "src", MarkdownRenderer.safeRemoteImageSource(val) == nil,
                       (val.contains(":") || val.hasPrefix("/") || val.split(separator: "/").contains("..")) { continue }
                    attrs[name] = val
                }
                result.append(Node(tag: tag, text: tag == "style" ? content(node) : "", attributes: attrs, children: tag == "style" ? [] : children))
            }
            return result
        }
        let root = xmlDocGetRootElement(doc)
        // Return only the wrapper's children, not the generated document shell.
        var body = root?.pointee.children
        while let n = body, value(n.pointee.name) != "body" { body = n.pointee.next }
        return read(body?.pointee.children?.pointee.children)
    }

    nonisolated static func inline(_ nodes: [Node]) -> [ExportInline] {
        nodes.flatMap { node -> [ExportInline] in
            let children = inline(node.children)
            switch node.tag {
            case "#text": return [.text(node.text)]
            case "style": return []
            case "strong", "b": return [.strong(children)]
            case "em", "i": return [.emphasis(children)]
            case "u": return [.underline(children)]
            case "del", "s": return [.strikethrough(children)]
            case "code", "kbd", "samp": return [.code(node.plainText)]
            case "br": return [.lineBreak]
            case "a": return [.link(destination: node.attributes["href"] ?? "", content: children)]
            case "img": return [.image(ExportImage(source: node.attributes["src"] ?? "", alternativeText: node.attributes["alt"], title: node.attributes["title"]))]
            default: return children
            }
        }
    }

    nonisolated static func blocks(_ nodes: [Node], headingLevel: Int = 1) -> [ExportBlock] {
        var result: [ExportBlock] = [], pending: [Node] = [], context = headingLevel
        func flush() {
            let spans = inline(pending)
            if !spans.isEffectivelyEmpty { result.append(.paragraph(spans)) }
            pending = []
        }
        for node in nodes {
            guard blockTags.contains(node.tag) else { pending.append(node); continue }
            flush()
            if node.tag.count == 2, node.tag.first == "h", let level = Int(node.tag.dropFirst()) {
                context = level; result.append(.heading(level: level, content: inline(node.children))); continue
            }
            switch node.tag {
            case "style": break
            case "hr": result.append(.thematicBreak)
            case "p": result.append(.paragraph(inline(node.children)))
            case "pre": result.append(.codeBlock(language: nil, code: node.plainText))
            case "blockquote": result.append(.blockQuote(blocks(node.children, headingLevel: context)))
            case "ul", "ol":
                let items = node.children.filter { $0.tag == "li" }.map { item -> ExportListItem in
                    let childBlocks = blocks(item.children, headingLevel: context)
                    if case .paragraph(let content) = childBlocks.first { return ExportListItem(content: content, children: Array(childBlocks.dropFirst())) }
                    return ExportListItem(children: childBlocks)
                }
                result.append(.list(ExportList(isOrdered: node.tag == "ol", start: Int(node.attributes["start"] ?? "1") ?? 1, items: items)))
            case "details":
                let level = min(6, max(2, context + 1))
                if let summary = node.children.first(where: { $0.tag == "summary" }) {
                    result.append(.heading(level: level, content: inline(summary.children)))
                }
                result += blocks(node.children.filter { $0.tag != "summary" }, headingLevel: level)
            case "table":
                func rows(_ nodes: [Node]) -> [Node] { nodes.flatMap { $0.tag == "tr" ? [$0] : rows($0.children) } }
                var table = ExportTable()
                for row in rows(node.children) {
                    let cells = row.children.filter { $0.tag == "td" || $0.tag == "th" }
                    let values = cells.map { inline($0.children) }
                    if table.headers.isEmpty && table.rows.isEmpty && cells.allSatisfy({ $0.tag == "th" }) { table.headers = values }
                    else { table.rows.append(values) }
                }
                result.append(.table(table))
            default: result += blocks(node.children, headingLevel: context)
            }
        }
        flush(); return result
    }
}

extension AuthoredHTML {
    /// Source ranges are also used by Outline and definition extraction so CSS
    /// and HTML examples cannot be mistaken for Markdown headings or footnotes.
    nonisolated static func fragments(in source: String) -> [(range: Range<String.Index>, fragment: Fragment)] {
        var result: [(Range<String.Index>, Fragment)] = []
        var index = source.startIndex
        var fence: (Character, Int)?
        while index < source.endIndex {
            let atLineStart = index == source.startIndex || source[source.index(before: index)] == "\n"
            if atLineStart {
                let end = source[index...].firstIndex(of: "\n") ?? source.endIndex
                let line = source[index..<end].drop(while: { $0 == " " || $0 == "\t" })
                if let first = line.first, first == "`" || first == "~" {
                    let count = line.prefix(while: { $0 == first }).count
                    if count >= 3 {
                        if let current = fence {
                            if current.0 == first && count >= current.1 && line.dropFirst(count).trimmingCharacters(in: .whitespaces).isEmpty { fence = nil }
                        } else { fence = (first, count) }
                        index = end == source.endIndex ? end : source.index(after: end); continue
                    }
                }
                if fence != nil || source[index..<end].hasPrefix("    ") || source[index..<end].hasPrefix("\t") {
                    index = end == source.endIndex ? end : source.index(after: end); continue
                }
            }
            if source[index] == "\\" {
                index = source.index(after: index)
                if index < source.endIndex { index = source.index(after: index) }
                continue
            }
            if source[index] == "`" {
                let run = source[index...].prefix(while: { $0 == "`" })
                let start = source.index(index, offsetBy: run.count)
                if let end = source.range(of: String(run), range: start..<source.endIndex) { index = end.upperBound; continue }
            }
            if source[index] == "<", let fragment = fragment(at: source[index...]) {
                let end = source.index(index, offsetBy: fragment.length)
                result.append((index..<end, fragment)); index = end; continue
            }
            index = source.index(after: index)
        }
        return result
    }

    nonisolated static func protectedLines(_ lines: [String]) -> Set<Int> {
        let text = lines.joined(separator: "\n")
        var result: Set<Int> = []
        for item in fragments(in: text) {
            let first = text[..<item.range.lowerBound].filter { $0 == "\n" }.count
            let count = item.fragment.source.filter { $0 == "\n" }.count
            result.formUnion(first...(first + count))
        }
        return result
    }

    nonisolated static func semanticMarkdown(_ source: String) -> String {
        var result = source
        for item in fragments(in: source).reversed() where blockTags.contains(item.fragment.tag) {
            let context = OutlineBuilder.build(from: String(source[..<item.range.lowerBound])).last?.level ?? 1
            let fallback = blocks(nodes(item.fragment.source), headingLevel: context)
            var counter = 0
            let markdown = CompilationMarkdownWriter.blocks(fallback, headingCounter: &counter, includesHeadingAnchors: false)
            let replacement = markdown.isEmpty ? "" : "\n\n" + markdown + "\n\n"
            result.replaceSubrange(item.range, with: replacement)
        }
        return result
    }
}

extension AuthoredHTML {
    nonisolated static func headings(_ html: String) -> [ExportHeading] {
        func collect(_ nodes: [Node]) -> [ExportHeading] {
            nodes.flatMap { node -> [ExportHeading] in
                if node.tag.count == 2, node.tag.first == "h", let level = Int(node.tag.dropFirst()), !node.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return [ExportHeading(level: level, content: inline(node.children), identifier: "")]
                }
                return collect(node.children)
            }
        }
        return collect(nodes(html))
    }

    nonisolated static func rendered(_ html: String, headingCounter: inout Int, identifiesHeadings: Bool,
                         xhtml: Bool = false, imageSource: (String) -> String? = { $0 }) -> String {
        func render(_ nodes: [Node]) -> String {
            nodes.map { source in
                var node = source
                if node.tag == "img", let src = node.attributes["src"] {
                    if let resolved = imageSource(src) { node.attributes["src"] = resolved }
                    else { return MarkdownRenderer.escape(node.attributes["alt"] ?? "") }
                }
                var anchor = ""
                if node.tag.count == 2, node.tag.first == "h", Int(node.tag.dropFirst()) != nil, !node.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    headingCounter += 1
                    if identifiesHeadings {
                        let id = "heading-\(headingCounter)"
                        if node.attributes["id"] == nil { node.attributes["id"] = id }
                        else if node.attributes["id"] != id { anchor = "<a id=\"\(id)\"></a>" }
                    }
                }
                if node.tag == "#text" { return MarkdownRenderer.escape(node.text) }
                let attrs = node.attributes.keys.sorted().map { " \($0)=\"\(MarkdownRenderer.escape(node.attributes[$0]!))\"" }.joined()
                if node.tag == "style" { return "<style\(attrs)>" + (xhtml ? MarkdownRenderer.escape(node.text) : node.text) + "</style>" }
                if voidTags.contains(node.tag) { return "<\(node.tag)\(attrs)\(xhtml ? "/" : "")>" }
                return anchor + "<\(node.tag)\(attrs)>" + render(node.children) + "</\(node.tag)>"
            }.joined()
        }
        return render(nodes(html))
    }
}

extension AuthoredHTML {
    nonisolated static func rewriting(_ html: String, headingShift: Int = 0,
                          destination: (String, Bool) throws -> String) rethrows -> String {
        func rewrite(_ nodes: [Node]) throws -> [Node] {
            try nodes.map { source in
                var node = source
                if node.tag == "a", let href = node.attributes["href"] { node.attributes["href"] = try destination(href, false) }
                if node.tag == "img", let src = node.attributes["src"] { node.attributes["src"] = try destination(src, true) }
                if node.tag.count == 2, node.tag.first == "h", let level = Int(node.tag.dropFirst()) {
                    node.tag = "h\(min(6, level + headingShift))"
                }
                node.children = try rewrite(node.children)
                return node
            }
        }
        return try rewrite(nodes(html)).map(\.html).joined()
    }
}
