import Foundation

enum MarkdownTypingAnnouncementChecks {
    @MainActor static func run(defaults: UserDefaults) async throws {
        let settings = AppSettings(defaults: defaults)
        try verify(settings.editorVerbosity == .light)
        defer { settings.editorVerbosity = .light }
        var messages: [String] = []
        let feedback = EditorAnnouncements(settings: settings, active: { true }) { messages.append($0) }
        func type(_ string: String) {
            feedback.typed(in: string as NSString, caret: string.utf16.count, committed: String(string.last!))
        }

        feedback.confirm("Canceled", end: 3)
        feedback.reset()
        settings.editorVerbosity = .off
        feedback.confirm("Muted", end: 2)
        settings.editorVerbosity = .light
        feedback.confirm("Bullet added", end: 2)
        type("**Light**")
        settings.editorVerbosity = .full
        try verify(AppSettings(defaults: defaults).editorVerbosity == .full)
        type("**word*")
        type("**word**")
        type("**word** ")
        type("```\n**no**")
        type("~~~\n# ")
        type("```\n```\n## ")
        type("one_two_three_")
        type("**word**\r\n")
        type(String(repeating: "a", count: 8192) + " **end**")
        type(String(repeating: "a", count: 131072) + "\n# ")
        type("👻 _hello_")
        type("~~gone~~")
        type("`code`")
        type("[A](#a)")
        type("![A](a.png)")
        feedback.confirm("Link created.", end: 7, fromSheet: true)
        type("[A](#a) ")
        try await Task.sleep(for: .milliseconds(850))
        let expected = ["Bullet added", "Bold applied.", "Bold applied.", "Heading level 2.", "Italics applied.",
                        "Strikethrough applied.", "Inline code applied.", "Link created.", "Image created.", "Link created."]
        try verify(messages.sorted() == expected.sorted(), "Unexpected confirmations \(messages)")
    }
}
