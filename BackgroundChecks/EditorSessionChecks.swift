import Foundation

enum EditorSessionChecks {
    @MainActor static func run(storage: DocumentStorage, defaults: UserDefaults) async throws {
        let settings = AppSettings(defaults: defaults)
        try verify(settings.documentOpening == .windows)
        settings.documentOpening = .tabs
        try verify(AppSettings(defaults: defaults).documentOpening == .tabs)

        let store = DocumentStore(storage: storage, defaults: defaults)
        store.create("Manuscript", parent: storage.root, folder: true)
        let parent = store.directory
        store.create("Preface", parent: parent, folder: false)
        let first = store.selected!
        store.sheetDismissed()
        let preface = store.session(for: first)!
        var requested: DocumentOpeningPreference?
        store.presentEditor = { _, mode in requested = mode }
        preface.sheet = .newTab
        store.create("Chapter", parent: parent, folder: false, from: preface)
        try verify(store.sessions.count == 1)
        store.sheetDismissed(from: preface)
        try verify(requested == .tabs && store.sessions.count == 2)
        let chapter = store.sessions.last!
        try verify(chapter !== preface && store.selected == first)
        store.select(chapter.url)
        store.search = "Chapter"
        try verify(store.open(first, in: .windows) === preface)
        try verify(requested == .windows && store.sessions.count == 2)
        try verify(store.selected == chapter.url && store.search == "Chapter" && store.directory == parent)

        preface.buffer.text = "How this journey began"
        preface.buffer.selection = NSRange(location: 4, length: 0)
        chapter.buffer.text = "The ferry crossed the bay."
        chapter.buffer.selection = NSRange(location: 10, length: 0)
        preface.buffer.dirty = true
        chapter.buffer.dirty = true
        preface.changed()
        chapter.changed()
        store.navigate(.all)
        store.select(nil)
        try verify(store.sessions.count == 2 && preface.buffer.dirty && chapter.buffer.dirty)
        try await Task.sleep(for: .milliseconds(850))
        let savedFirst = try String(contentsOf: first, encoding: .utf8)
        let savedSecond = try String(contentsOf: chapter.url, encoding: .utf8)
        try verify(savedFirst == preface.buffer.text && savedSecond == chapter.buffer.text)
        store.relocate(parent, parent: storage.root, name: "Draft")
        try verify(preface.url.deletingLastPathComponent().lastPathComponent == "Draft")
        try verify(chapter.url.deletingLastPathComponent().lastPathComponent == "Draft")
        try verify(store.open(chapter.url) === chapter && store.sessions.count == 2)
        let moved = chapter.url
        store.finish(chapter)
        let reopened = store.open(moved)!
        try verify(reopened !== chapter && reopened.buffer.position == 10 && preface.buffer.position == 4)

        let otherVersion = "Another author's preface"
        try otherVersion.write(to: preface.url, atomically: true, encoding: .utf8)
        preface.buffer.dirty = true
        reopened.buffer.text = "The evening ferry crossed the bay."
        reopened.buffer.dirty = true
        try verify(!store.saveAll())
        try verify(preface.failure != nil && preface.buffer.dirty && !reopened.buffer.dirty)
        let draft = moved.deletingLastPathComponent()
        store.discard(draft)
        try verify(store.sessions.count == 2 && FileManager.default.fileExists(atPath: draft.path))
        store.saveCopy(preface)
        try verify(store.saveAll())
        store.discard(draft)
        try verify(reopened.closed && !preface.closed && store.sessions.count == 1)
        print("Independent sessions, duplicate opens, tab requests, folder changes and quit protection passed")
    }
}
