import Foundation

nonisolated enum HTMLPresentation {
    static func extractStyles(_ html: String) -> (body: String, styles: String) {
        let expression = try! NSRegularExpression(pattern: "<style(?:\\s[^>]*)?>.*?</style>", options: [.dotMatchesLineSeparators])
        let matches = expression.matches(in: html, range: NSRange(html.startIndex..., in: html))
        let styles = matches.compactMap { Range($0.range, in: html).map { String(html[$0]) } }.joined(separator: "\n")
        return (expression.stringByReplacingMatches(in: html, range: NSRange(html.startIndex..., in: html), withTemplate: ""), styles)
    }
}
