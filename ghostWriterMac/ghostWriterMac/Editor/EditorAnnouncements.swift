import SwiftUI

@MainActor
final class EditorAnnouncements {
    static func status(_ message: String, in window: NSWindow) {
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
            .announcement: message,
            .priority: NSAccessibilityPriorityLevel.high.rawValue
        ])
    }

    static func heading(_ message: String) {
        AccessibilityNotification.Announcement(message).post()
    }

    private let settings: AppSettings
    private let active: () -> Bool
    private let post: (String) -> Void
    private var generation = 0
    private var lastCompletion: (message: String, end: Int)?
    private var insertedEnd: Int?

    init(settings: AppSettings, active: @escaping () -> Bool, post: @escaping (String) -> Void = { message in
        var speech = AttributedString(message)
        speech.accessibilitySpeechAnnouncementPriority = .low
        AccessibilityNotification.Announcement(speech).post()
    }) {
        self.settings = settings
        self.active = active
        self.post = post
    }

    func reset() {
        generation &+= 1
        clearCompletion()
    }

    func clearCompletion() {
        lastCompletion = nil
        insertedEnd = nil
    }

    func confirm(_ message: String, end: Int, fromSheet: Bool = false) {
        lastCompletion = nil
        insertedEnd = end
        queue(message, delay: fromSheet ? 700 : 350, typed: false)
    }

    func typed(in source: NSString, caret: Int, committed: String) {
        guard settings.editorVerbosity == .full, caret > 0, caret <= source.length,
              caret <= 131_072, let trigger = committed.last,
              "*_~`) \t\r\n".contains(trigger) || trigger == "\r\n" else {
            clearCompletion()
            return
        }
        // Search backward only through the candidate line, even in a long document.
        let probe = caret - (source.character(at: caret - 1) == 10 && caret > 1 &&
                             source.character(at: caret - 2) == 13 ? 2 : 1)
        let start = max(0, caret - 8193)
        let separator = source.rangeOfCharacter(from: .newlines, options: .backwards,
                                                range: NSRange(location: start, length: probe - start))
        let lineStart = separator.location == NSNotFound ? start : NSMaxRange(separator)
        let length = caret - lineStart
        guard length <= 8192,
              let candidate = MarkdownTypingAnnouncement.candidate(
                linePrefix: source.substring(with: NSRange(location: lineStart, length: length)),
                committedText: committed) else {
            clearCompletion()
            return
        }
        let end = caret - candidate.trailingBoundaryUTF16Length
        guard insertedEnd != end,
              lastCompletion?.end != end || lastCompletion?.message != candidate.message else { return }
        let prefix = source.substring(to: lineStart)
        let lines = prefix.split(whereSeparator: \.isNewline).map(String.init)
        guard !LineAnalyzer.isInsideCodeBlock(lines: lines, lineIndex: lines.count) else { return }
        insertedEnd = nil
        lastCompletion = (candidate.message, end)
        queue(candidate.message, delay: 350, typed: true)
    }

    private func queue(_ message: String, delay: Int, typed: Bool) {
        guard settings.editorVerbosity != .off else { return }
        Task { [weak self, generation] in
            try? await Task.sleep(for: .milliseconds(delay))
            guard let self, self.generation == generation, self.active(),
                  self.settings.editorVerbosity != .off,
                  !typed || self.settings.editorVerbosity == .full else { return }
            self.post(message)
        }
    }
}
