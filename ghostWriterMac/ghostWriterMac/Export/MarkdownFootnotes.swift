import Foundation

/// Labels belong to a source file; numbers and anchor IDs belong to the export.
nonisolated struct FootnoteMark: Equatable, Sendable {
    enum Kind: Sendable { case reference, definition, returns }
    var kind: Kind
    var label: String
    var number = 0
    var occurrence = 0
    var totalReferences = 0

    var targetID: String { "footnote-\(number)" }
    func referenceID(_ index: Int) -> String { "\(targetID)-ref-\(index)" }
    var referenceName: String { marker(for: occurrence, count: totalReferences) }

    var returnLinks: [(name: String, target: String)] {
        (0..<occurrence).map { (marker(for: $0 + 1, count: occurrence), referenceID($0 + 1)) }
    }

    struct NavigationText {
        let text: String
        var id: String? = nil
        var href: String? = nil
    }

    func navigationText(language: String = "en") -> [NavigationText] {
        let baseLanguage = DocumentLanguage.baseLanguage(of: language)
        let spanish = baseLanguage == "es"
        switch kind {
        case .reference:
            return [.init(text: "[\(referenceName)]", id: referenceID(occurrence), href: "#" + targetID)]
        case .definition:
            let swiss = Locale(identifier: DocumentLanguage.resolvedTag(language)).region?.identifier == "CH"
            let label = baseLanguage == "de" ? (swiss ? "Fussnote" : "Fußnote") : (spanish ? "Nota" : "Footnote")
            return [.init(text: "\(label) \(number): ", id: targetID)]
        case .returns:
            return returnLinks.map {
                .init(text: (baseLanguage == "de" ? " Zurück zu " : (spanish ? " Volver a " : " Return to ")) + $0.name, href: "#" + $0.target)
            }
        }
    }

    static func hasReturnLink(_ spans: [ExportInline]) -> Bool {
        guard case .footnote(let mark) = spans.last else { return false }
        return mark.kind == .returns && mark.occurrence > 0
    }

    var text: String {
        switch kind {
        case .reference: return "[\(number)]"
        case .definition: return String(localized: "Footnote \(number): ")
        case .returns: return ""
        }
    }

    var markdown: String {
        switch kind {
        case .reference: return "[^\(label)]"
        case .definition: return "[^\(label)]: "
        case .returns: return ""
        }
    }

    static func referenceCounts(in document: ExportDocument) -> [Int: Int] {
        var counts: [Int: Int] = [:]
        for case .paragraph(let content) in document.blocks {
            if case .footnote(let mark) = content.last, mark.kind == .returns {
                counts[mark.number] = mark.occurrence
            }
        }
        return counts
    }

    private func marker(for index: Int, count: Int) -> String {
        var suffix = ""
        var position = count > 1 ? index : 0
        while position > 0 {
            position -= 1
            suffix = String(UnicodeScalar(97 + position % 26)!) + suffix
            position /= 26
        }
        return "\(number)\(suffix)"
    }

    func html(referenceCounts: [Int: Int], epub: Bool = false) -> String {
        let target = "footnote-\(number)"
        switch kind {
        case .reference:
            let name = marker(for: occurrence, count: referenceCounts[number, default: 0])
            let semantics = epub ? " epub:type=\"noteref\"" : ""
            return "<sup><a\(semantics) id=\"\(target)-ref-\(occurrence)\" href=\"#\(target)\"><span class=\"note-link-prefix\">\(MarkdownRenderer.escape(String(localized: "Footnote ")))</span>\(name)</a></sup>"
        case .definition:
            return ""
        case .returns:
            guard occurrence > 0 else { return "" }
            return (1...occurrence).map { index in
                let name = marker(for: index, count: occurrence)
                return " <a class=\"note-return\" href=\"#\(target)-ref-\(index)\"><span class=\"note-link-prefix\">\(MarkdownRenderer.escape(String(localized: "Return to ")))</span>\(name)</a>"
            }.joined()
        }
    }

    static func definition(in content: [ExportInline]) -> FootnoteMark? {
        guard case .footnote(let mark) = content.first, mark.kind == .definition else { return nil }
        return mark
    }

    /// Keep every block of a definition inside the same ordered-list item.
    static func listBlocks(_ blocks: [ExportBlock]) -> [ExportBlock] {
        var output: [ExportBlock] = []
        var list = ExportList(isOrdered: true)
        var insideNote = false
        for block in blocks {
            let endsNote: Bool
            if case .paragraph(let spans) = block, case .footnote(let mark) = spans.last {
                endsNote = mark.kind == .returns
            } else { endsNote = false }
            if case .paragraph(let content) = block, let mark = definition(in: content) {
                if list.items.isEmpty { list.start = mark.number }
                list.items.append(ExportListItem(content: content))
                insideNote = !endsNote
            } else if insideNote {
                list.items[list.items.count - 1].children.append(block)
                insideNote = !endsNote
            } else {
                if !list.items.isEmpty {
                    output.append(.list(list))
                    list.items.removeAll()
                }
                output.append(block)
            }
        }
        if !list.items.isEmpty { output.append(.list(list)) }
        return output
    }

    static func listItemContent(_ text: String, item: ExportListItem) -> String {
        guard !text.isEmpty, !item.children.isEmpty, definition(in: item.content) != nil else { return text }
        return "<p>" + text + "</p>"
    }

    static func listItemAttributes(_ item: ExportListItem) -> String {
        guard let mark = definition(in: item.content) else { return "" }
        return " id=\"footnote-\(mark.number)\" tabindex=\"-1\""
    }
}

nonisolated struct MarkdownFootnotes {
    var definitions: [String: String] = [:]
    var labels: [String] = []

    private(set) var trailingDefinitionLine: Int?
    private(set) var headingLineInBody: Int?

    init(lines: inout [String]) {
        let htmlLines = AuthoredHTML.protectedLines(lines)
        var kept: [String] = []
        var fence: (Character, Int)?
        var index = 0
        while index < lines.count {
            let sourceIndex = index
            let line = lines[index]
            index += 1
            if htmlLines.contains(sourceIndex) { kept.append(line); continue }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let first = trimmed.first, first == "`" || first == "~" {
                let count = trimmed.prefix { $0 == first }.count
                if count >= 3 {
                    if let open = fence {
                        if open.0 == first, count >= open.1, trimmed.dropFirst(count).isEmpty { fence = nil }
                    } else { fence = (first, count) }
                    trailingDefinitionLine = nil
                    kept.append(line); continue
                }
            }
            guard fence == nil, let match = line.firstMatch(of: /^ {0,3}\[\^([^\s\[\]]+)\]:[ \t]*(.*)$/) else {
                if !trimmed.isEmpty { trailingDefinitionLine = nil }
                kept.append(line); continue
            }
            let label = String(match.1)
            guard definitions[label] == nil else {
                trailingDefinitionLine = nil
                kept.append(line)
                continue
            }
            if trailingDefinitionLine == nil { trailingDefinitionLine = sourceIndex }
            var body = [String(match.2)]
            while index < lines.count {
                let next = lines[index]
                if next.hasPrefix("    ") { body.append(String(next.dropFirst(4))) }
                else if next.hasPrefix("\t") { body.append(String(next.dropFirst())) }
                else if next.isEmpty, index + 1 < lines.count,
                        lines[index + 1].hasPrefix("    ") || lines[index + 1].hasPrefix("\t") { body.append("") }
                else { break }
                index += 1
            }
            labels.append(label)
            definitions[label] = body.joined(separator: "\n")
            kept.append("") // Retain the paragraph boundary.
        }
        if trailingDefinitionLine != nil,
           let last = kept.lastIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }),
           !kept[last].contains("[^"),
           kept[last].firstMatch(of: /^ {0,3}#{2,6}[ \t]+\S/) != nil {
            headingLineInBody = last
        }
        lines = kept
    }

    func registering(in links: [String: String]) -> [String: String] {
        links.merging(Dictionary(uniqueKeysWithValues: labels.map { ("^" + $0, "") })) { _, note in note }
    }

    func document(_ input: [ExportBlock], links: [String: String], offset: Int, prefix: String) -> ExportDocument {
        guard !labels.isEmpty else { return ExportDocument(blocks: input) }
        var numbers: [String: Int] = [:], occurrences: [String: Int] = [:], order: [String] = []
        func number(_ label: String) -> Int {
            if let n = numbers[label] { return n }
            let n = offset + order.count + 1
            order.append(label); numbers[label] = n
            return n
        }
        var totals: [String: Int] = [:]
        func spans(_ input: [ExportInline]) -> [ExportInline] {
            input.map {
                switch $0 {
                case .footnote(var mark):
                    mark.number = number(mark.label)
                    mark.totalReferences = totals[mark.label, default: 0]
                    occurrences[mark.label, default: 0] += 1
                    mark.occurrence = occurrences[mark.label]!
                    mark.label = prefix + mark.label
                    return .footnote(mark)
                case .strong(let c): return .strong(spans(c))
                case .emphasis(let c): return .emphasis(spans(c))
                case .underline(let c): return .underline(spans(c))
                case .strikethrough(let c): return .strikethrough(spans(c))
                case .link(let d, let c): return .link(destination: d, content: spans(c))
                default: return $0
                }
            }
        }
        func blocks(_ input: [ExportBlock]) -> [ExportBlock] {
            input.map {
                switch $0 {
                case .heading(let n, let c): return .heading(level: n, content: spans(c))
                case .paragraph(let c): return .paragraph(spans(c))
                case .list(var l):
                    for i in l.items.indices {
                        l.items[i].content = spans(l.items[i].content)
                        l.items[i].children = blocks(l.items[i].children)
                    }
                    return .list(l)
                case .table(var t):
                    t.headers = t.headers.map(spans); t.rows = t.rows.map { $0.map(spans) }
                    return .table(t)
                case .blockQuote(let c): return .blockQuote(blocks(c))
                default: return $0
                }
            }
        }
        _ = blocks(input)
        totals = occurrences
        occurrences.removeAll(keepingCapacity: true)
        var body = blocks(input)
        if headingLineInBody == nil {
            body.append(.heading(level: 2, content: [.text(String(localized: "Footnotes"))]))
        }
        for label in labels { _ = number(label) }
        for label in order {
            let n = numbers[label]!, count = occurrences[label, default: 0]
            let start = FootnoteMark(kind: .definition, label: prefix + label, number: n)
            let end = FootnoteMark(kind: .returns, label: prefix + label, number: n, occurrence: count)
            var note = MarkdownDocumentParser.parseBlocks(definitions[label]!.components(separatedBy: "\n"),
                                                           baseIndent: 0, definitions: links)
            if case .paragraph(let first) = note.first {
                note[0] = .paragraph([.footnote(start)] + first)
            } else {
                note.insert(.paragraph([.footnote(start)]), at: 0)
            }
            if case .paragraph(let last) = note.last {
                note[note.count - 1] = .paragraph(last + [.footnote(end)])
            } else {
                note.append(.paragraph([.footnote(end)]))
            }
            body += note
        }
        return ExportDocument(blocks: body, footnoteCount: labels.count)
    }
}
