import Foundation

/// HTML-only presentation is removed at the boundary to semantic exporters.
nonisolated enum HTMLFallback {
    static func inline(_ source: [ExportInline]) -> [ExportInline] {
        source.flatMap { span -> [ExportInline] in
            switch span {
            case .html(_, let fallback): return inline(fallback)
            case .emphasis(let c): return [.emphasis(inline(c))]
            case .strong(let c): return [.strong(inline(c))]
            case .strikethrough(let c): return [.strikethrough(inline(c))]
            case .underline(let c): return [.underline(inline(c))]
            case .link(let d, let c): return [.link(destination: d, content: inline(c))]
            default: return [span]
            }
        }
    }
    static func blocks(_ source: [ExportBlock]) -> [ExportBlock] {
        source.flatMap { block -> [ExportBlock] in
            switch block {
            case .html(_, let fallback): return blocks(fallback)
            case .paragraph(let c): return [.paragraph(inline(c))]
            case .heading(let l, let c): return [.heading(level: l, content: inline(c))]
            case .blockQuote(let c): return [.blockQuote(blocks(c))]
            case .list(var list):
                list.items = list.items.map { item in
                    var item = item; item.content = inline(item.content); item.children = blocks(item.children); return item
                }
                return [.list(list)]
            case .table(var table):
                table.headers = table.headers.map(inline); table.rows = table.rows.map { $0.map(inline) }; return [.table(table)]
            default: return [block]
            }
        }
    }
}
