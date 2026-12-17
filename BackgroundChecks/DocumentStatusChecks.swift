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
        defer { status.stop(); buffer.readText = original }
        var snapshots = 0
        buffer.readText = { snapshots += 1; return "one two" }
        status.configure(visible: true, options: standard)
        status.textChanged()
        try await Task.sleep(for: .milliseconds(400))
        try verify(status.value == "Line 1, Column 1, 1 line, 2 words, 7 characters")
        status.selectionChanged()
        try await Task.sleep(for: .milliseconds(100))
        try verify(snapshots == 1)
        status.configure(visible: false, options: standard)
        buffer.readText = { snapshots += 1; return "new" }
        status.textChanged()
        status.selectionChanged()
        try await Task.sleep(for: .milliseconds(250))
        try verify(status.value.isEmpty && snapshots == 1)
        var announcements: [String] = []
        status.read { announcements.append($0) }
        try await Task.sleep(for: .milliseconds(200))
        try verify(announcements == ["Line 1, Column 1, 1 line, 1 word, 3 characters"])
        try verify(status.value.isEmpty && snapshots == 2)
        print("Status preferences, UTF-16 selections, large documents, cache reuse and hidden status reads passed")
    }
}
