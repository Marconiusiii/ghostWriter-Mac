//
//  OutlineBuilder.swift
//  ghostWriter
//
//  Extracts the heading structure of a document so it can be navigated as a
//  list. A plain text field is a single flat element to VoiceOver, with no
//  internal structure to move through — this gives that structure back.
//

import Foundation

nonisolated struct OutlineEntry: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let level: Int
    /// Character offset of the start of the heading's text, used to place the
    /// cursor when the user selects this entry.
    let characterOffset: Int
    /// Zero-based line number, shown as context.
    let lineNumber: Int

    var spokenLabel: String {
        let name = title.isEmpty ? "Empty heading" : title
        return String(localized: "\(name), heading level \(level)")
    }
}

nonisolated enum HeadingNavigationDirection {
    case next
    case previous
}

nonisolated enum OutlineBuilder {
    /// Walks the text line by line, collecting headings. Lines inside fenced
    /// code blocks are skipped, since a "#" there is literal text rather than a
    /// heading.
    static func build(from source: String) -> [OutlineEntry] {
        // CRLF is one Swift Character, so normalization preserves character offsets.
        let text = source.utf8.contains(13)
            ? source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            : source
        var entries: [OutlineEntry] = []
        var masked = text
        let htmlFragments = AuthoredHTML.fragments(in: text)
        if !htmlFragments.isEmpty {
            masked = ""
            var start = text.startIndex
            for item in htmlFragments {
                masked += text[start..<item.range.lowerBound]
                for character in item.fragment.source { masked.append(character == "\n" ? "\n" : " ") }
                start = item.range.upperBound
            }
            masked += text[start...]
        }
        let headings = try! NSRegularExpression(pattern: "<h([1-6])(?:\\s[^>]*)?>.*?</h[1-6]\\s*>", options: [.caseInsensitive, .dotMatchesLineSeparators])
        var last = text.startIndex
        var characterOffset = 0
        var lineNumber = 0
        for item in htmlFragments {
            let tag = item.fragment.tag
            guard !["!--", "style", "pre", "code"].contains(tag), !AuthoredHTML.discarded.contains(tag) else { continue }
            let html = item.fragment.source
            for match in headings.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
                guard let range = Range(match.range, in: html), let levelRange = Range(match.range(at: 1), in: html),
                      let level = Int(html[levelRange]) else { continue }
                let start = text.index(item.range.lowerBound, offsetBy: html[..<range.lowerBound].count)
                let preceding = text[last..<start]
                characterOffset += preceding.count
                lineNumber += preceding.lazy.filter { $0 == "\n" }.count
                last = start
                let title = AuthoredHTML.nodes(String(html[range])).map(\.plainText).joined()
                entries.append(OutlineEntry(title: title, level: level, characterOffset: characterOffset, lineNumber: lineNumber))
            }
        }
        var offset = 0
        var fence: (marker: Character, length: Int)?

        let lines = masked.components(separatedBy: "\n")
        var underline: Int?
        for (lineNumber, line) in lines.enumerated() {
            defer { offset += line.count + 1 }
            if lineNumber == underline { continue }
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if let marker = trimmed.first, marker == "`" || marker == "~" {
                let length = trimmed.prefix(while: { $0 == marker }).count
                if let open = fence {
                    if marker == open.marker, length >= open.length, trimmed.count == length { fence = nil }
                } else if length >= 3 {
                    fence = (marker, length)
                }
                if length >= 3 { continue }
            }

            guard fence == nil, !trimmed.isEmpty else { continue }
            let level: Int
            let title: String
            if let hashes = LineAnalyzer.headingLevel(trimmed) {
                level = hashes
                title = String(trimmed.dropFirst(hashes))
                    .replacingOccurrences(of: #"\s+#+$"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespaces)
            } else if trimmed.count <= 6 && trimmed.allSatisfy({ $0 == "#" }) {
                level = trimmed.count
                title = ""
            } else {
                // Match the renderer's underlined (Setext) headings.
                guard lineNumber + 1 < lines.count else { continue }
                let next = lines[lineNumber + 1].trimmingCharacters(in: .whitespaces)
                guard let marker = next.first, marker == "=" || marker == "-",
                      next.allSatisfy({ $0 == marker }), !LineAnalyzer.isHorizontalRule(trimmed),
                      ListMarker(line: line) == nil else { continue }
                level = marker == "=" ? 1 : 2
                title = trimmed
                underline = lineNumber + 1
            }
            entries.append(OutlineEntry(title: title, level: level, characterOffset: offset, lineNumber: lineNumber))
        }

        return entries.sorted { $0.characterOffset < $1.characterOffset }
    }
}
