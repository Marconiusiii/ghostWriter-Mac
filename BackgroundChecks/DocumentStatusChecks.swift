import Foundation

enum DocumentStatusChecks {
    static func run(defaults: UserDefaults, buffer: EditorDocumentBuffer) async throws {
        let settings = AppSettings(defaults: defaults)
        let standard = DocumentStatusOptions()
        try verify(settings.statusBarEnabled && settings.statusOptions == standard)
        var all = standard
        all.sentenceCount = true
        all.headingLevel = true
        all.selectedWordCount = true
        all.selectedCharacterCount = true
        settings.statusOptions = all
        settings.statusBarEnabled = false
        let restored = AppSettings(defaults: defaults)
        try verify(restored.statusOptions == all && !restored.statusBarEnabled)
        settings.statusOptions = standard
        settings.statusBarEnabled = true

        let text = "👻 e\u{301}\r\n## Hello there\r\n"
        let index = try DocumentStatusIndex(text: text, options: all)
        let selection = (text as NSString).range(of: "Hello there")
        let info = try index.status(selection: selection, options: all)
        try verify(info.currentLine == 2 && info.currentColumn == 4 && info.headingLevel == 2)
        try verify(info.lineCount == 3 && info.characterCount == text.count && info.wordCount == 5)
        try verify(info.selectedWordCount == 2 && info.selectedCharacterCount == 11)
        let last = try index.status(selection: NSRange(location: text.utf16.count, length: 0), options: all)
        try verify(last.currentLine == 3 && last.currentColumn == 1 && !last.description(options: all).contains("selected"))
        let emoji = try index.status(selection: NSRange(location: 2, length: 0), options: all)
        try verify(emoji.currentColumn == 2)
        let sentences = try FolderTextCount.count("Hello there. Another sentence!")
        try verify(sentences.words == 4 && sentences.sentences == 2)
        let long = String(repeating: "one two\n", count: 50_000)
        let largeIndex = try DocumentStatusIndex(text: long, options: standard)
        let end = try largeIndex.status(selection: NSRange(location: long.utf16.count, length: 0), options: standard)
        try verify(end.currentLine == 50_001 && end.wordCount == 100_000 && end.sentenceCount == 0)

        let status = EditorStatusController(buffer: buffer)
        let original = buffer.readText
        let originalSelection = buffer.selection
        defer {
            status.stop()
            buffer.readText = original
            buffer.selection = originalSelection
        }
        var announcements: [String] = []
        let first = "Line 1, Column 1, 1 line, 2 words, 7 characters"
        let second = "Line 1, Column 2, 1 line, 2 words, 7 characters"
        var snapshots = 0
        buffer.readText = { snapshots += 1; return "one two" }
        status.configure(visible: true, options: standard)
        // First command precedes the initial bar update. Selection callbacks
        // arrive in the same run loop while the document is opening.
        status.read { announcements.append($0) }
        buffer.selection = NSRange(location: 1, length: 0)
        status.selectionChanged()
        status.selectionChanged()
        try await Task.sleep(for: .milliseconds(400))
        try verify(announcements == [first] && status.value == second && snapshots == 1)

        let visibleLines = try await status.documentLines()
        try verify(visibleLines.count == 1 && snapshots == 1)
        // An up-to-date reading returns synchronously without another snapshot.
        status.read { announcements.append($0) }
        try verify(announcements == [first, second] && snapshots == 1)
        buffer.selection = NSRange(location: 0, length: 0)
        status.selectionChanged()
        status.read { announcements.append($0) }
        status.read { announcements.append($0) }
        status.selectionChanged()
        try await Task.sleep(for: .milliseconds(150))
        try verify(announcements == [first, second, first, first] && snapshots == 1)

        try verify(announcements.allSatisfy { !$0.localizedCaseInsensitiveContains("Status Bar") })
        // A subsequent edit must not discard a pending request or leave the old
        // visual result eligible for the next read.
        announcements.removeAll()
        status.textChanged()
        status.read { announcements.append($0) }
        buffer.readText = { snapshots += 1; return "new" }
        status.textChanged()
        try await Task.sleep(for: .milliseconds(400))
        let updated = "Line 1, Column 1, 1 line, 1 word, 3 characters"
        try verify(announcements == [first] && status.value == updated && snapshots == 3)
        status.configure(visible: false, options: standard)
        status.textChanged()
        status.selectionChanged()
        try await Task.sleep(for: .milliseconds(250))
        try verify(status.value.isEmpty && snapshots == 3)
        announcements.removeAll()
        status.read { announcements.append($0) }
        status.selectionChanged()
        try await Task.sleep(for: .milliseconds(200))
        try verify(announcements == [updated] && status.value.isEmpty && snapshots == 4)
        status.read { announcements.append($0) }
        status.stop()
        try await Task.sleep(for: .milliseconds(100))
        try verify(announcements == [updated])
        buffer.readText = { "First\n\n👻 Third" }
        let hiddenLines = try await status.documentLines()
        let thirdLine = try hiddenLines.destination(for: "3")
        buffer.selection = NSRange(location: thirdLine, length: 0)
        announcements.removeAll()
        status.read { announcements.append($0) }
        try await Task.sleep(for: .milliseconds(200))
        let statistics = "Line 3, Column 1, 3 lines, 3 words, 14 characters"
        try verify(announcements == [statistics] && status.value.isEmpty)

        // Showing the bar must not add its navigable name or the menu title
        // to either an initial reading or one served from the displayed value.
        status.configure(visible: true, options: standard)
        status.read { announcements.append($0) }
        try await Task.sleep(for: .milliseconds(400))
        try verify(status.value == statistics)
        status.read { announcements.append($0) }
        try verify(announcements == [statistics, statistics, statistics])
        print("Jump to Line and statistics-only status readings passed")
        print("First status read, repeated requests, selection changes, edits and cancellation passed")
        print("Status preferences, UTF-16 selections, large documents, cache reuse and hidden status reads passed")
    }
}
