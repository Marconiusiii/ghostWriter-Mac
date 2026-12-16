import Foundation

enum CustomStylesheetChecks {
    static func run(root: URL) async throws {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        try verify(settings.defaultStyle == .ghostWriter && settings.renderSound && settings.renderZoom == 100)
        settings.renderZoom = 150
        settings.renderSound = false
        let file = root.appendingPathComponent("Author.css")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let css = "body {color:navy} @media print { body {color:black} }"
        try css.write(to: file, atomically: true, encoding: .utf8)
        settings.defaultStyle = .custom(try CustomStylesheet(url: file))
        let reopened = AppSettings(defaults: defaults)
        try verify(reopened.defaultStyle == settings.defaultStyle && !reopened.renderSound)
        try verify(reopened.renderZoom == 150 && reopened.zoom == 100)
        var style = reopened.defaultStyle
        try verify(try style.resolve() == .custom(css))
        let updated = "h1 { color: teal; }"
        try updated.write(to: file, atomically: true, encoding: .utf8)
        try verify(try style.resolve() == .custom(updated))

        let storage = DocumentStorage(root: root.appendingPathComponent("Library", isDirectory: true))
        let store = DocumentStore(storage: storage, defaults: defaults)
        store.create("Chapter", parent: store.root, folder: false)
        guard let url = store.selected, let session = store.open(url) else { throw CheckFailure() }
        session.buffer.readText = { "# Unpublished" }
        session.buffer.selection = NSRange(location: 3, length: 2)
        var presentations = 0
        session.render.presentWindow = { presentations += 1 }
        session.render.render(session, store: store, settings: reopened, fontSize: 16)
        for _ in 0..<200 where session.render.page == nil && session.render.error == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        let html = session.render.page?.html ?? ""
        try verify(html.contains("<h1>Unpublished</h1>") && html.contains(updated), session.render.error ?? "")
        try verify(presentations == 1)
        let original = session.render.page?.id
        session.render.render(session, store: store, settings: reopened, fontSize: 16, explicit: false)
        for _ in 0..<200 where session.render.page?.id == original && session.render.error == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        try verify(session.render.isShowing && session.render.page?.id != original && presentations == 1)
        session.render.closePreview()
        try verify(!session.closed && !session.render.isShowing && session.buffer.selection == NSRange(location: 3, length: 2))
        try verify(try String(contentsOf: url, encoding: .utf8).isEmpty)
        store.finish(session)

        for invalid in ["@import 'other.css';", "p{background:url(pic.png)}", "</STYLE><p>Injected</p>"] {
            try invalid.write(to: file, atomically: false, encoding: .utf8)
            do {
                _ = try CustomStylesheet.contents(at: file)
                throw CheckFailure()
            } catch is CustomStylesheet.Failure {}
        }
        try FileManager.default.removeItem(at: file)
        do {
            _ = try style.resolve()
            throw CheckFailure()
        } catch is CustomStylesheet.Failure {}
        print("Custom CSS selection, persistence, rereading, render snapshots, zoom and file errors passed")
    }
}
