import Foundation
import Observation

@MainActor @Observable final class RenderSession {
    struct Page {
        let id = UUID()
        let html: String
        let live: Bool
    }

    private(set) var page: Page?
    private(set) var attached = false
    var isShowing: Bool { attached && page != nil }
    var error: String?
    @ObservationIgnored var presentWindow: (() -> Void)?
    @ObservationIgnored private var task: Task<Void, Never>?

    @ObservationIgnored private var update: Task<Void, Never>?
    @ObservationIgnored private var lastSource: String?
    @ObservationIgnored private var lastFile: URL?
    @ObservationIgnored private var lastStyle: DocumentStyle?
    @ObservationIgnored private var lastLanguage: String?
    @ObservationIgnored private weak var settings: AppSettings?
    @ObservationIgnored private weak var store: DocumentStore?
    @ObservationIgnored private var fontSize: CGFloat = 0

    func cancelUpdate() {
        update?.cancel()
        update = nil
    }

    func scheduleUpdate(_ session: EditorSession) {
        guard attached, settings?.liveRendering == true, isShowing || task != nil else { return }
        cancelUpdate()
        update = Task { [weak self, weak session] in
            do { try await Task.sleep(for: .milliseconds(400)) }
            catch { return }
            // An edit during Command+R must not cancel presentation of the window.
            await self?.task?.value
            guard !Task.isCancelled, let self, let session, !session.closed,
                  isShowing, session.sheet == nil, let store, let settings,
                  settings.liveRendering else { return }
            // Selection changes also schedule autosave. Only parse changed content.
            let text = session.buffer.readText?() ?? session.buffer.text
            guard text != lastSource else { return }
            await generate(text, session: session, store: store, settings: settings,
                           fontSize: fontSize, explicit: false, live: true)
        }
    }

    // Keep the page and its reading position while another tab uses the window.
    func suspendPreview() {
        attached = false
        cancelUpdate()
        task?.cancel()
        task = nil
    }

    func followTab(_ session: EditorSession, store: DocumentStore, settings: AppSettings,
                   fontSize: CGFloat) {
        guard settings.liveRendering, !session.closed else { return }
        attached = true
        let details = store.metadata.details(for: session.url)
        let style = details.style ?? settings.defaultStyle
        let text = session.buffer.readText?() ?? session.buffer.text
        if page != nil, lastFile == session.url, lastSource == text,
           lastLanguage == DocumentLanguage.resolvedTag(details.language),
           lastStyle == style, style.choice != .custom, self.fontSize == fontSize { return }
        render(session, store: store, settings: settings, fontSize: fontSize, explicit: false)
    }

    // A manual split retains each tab's most recent snapshot until Command+R.
    func openSplit(_ session: EditorSession, store: DocumentStore, settings: AppSettings,
                   fontSize: CGFloat) {
        guard !session.closed, !attached else { return }
        if settings.liveRendering {
            followTab(session, store: store, settings: settings, fontSize: fontSize)
        } else if page != nil {
            attached = true
        } else {
            render(session, store: store, settings: settings, fontSize: fontSize, explicit: false)
        }
    }

    func closePreview() {
        suspendPreview()
        lastSource = nil
        lastFile = nil
        lastStyle = nil
        lastLanguage = nil
        settings = nil
        store = nil
        page = nil
        error = nil
    }

    func render(_ session: EditorSession, store: DocumentStore, settings: AppSettings,
                fontSize: CGFloat, explicit: Bool = true) {
        guard !session.closed, session.sheet == nil else { return }
        attached = true
        cancelUpdate()
        task?.cancel()
        self.settings = settings
        self.store = store
        self.fontSize = fontSize
        error = nil
        let text = session.buffer.readText?() ?? session.buffer.text
        task = Task { [weak self, weak session] in
            guard let self, let session, !Task.isCancelled else { return }
            await generate(text, session: session, store: store, settings: settings,
                           fontSize: fontSize, explicit: explicit, live: false)
            if !Task.isCancelled { task = nil }
        }
    }

    private func generate(_ text: String, session: EditorSession, store: DocumentStore,
                          settings: AppSettings, fontSize: CGFloat, explicit: Bool, live: Bool) async {
        let file = session.url
        let details = store.metadata.details(for: file)
        let selection = details.style ?? settings.defaultStyle
        let title = file.libraryTitle
        let language = DocumentLanguage.resolvedTag(details.language)
        let worker = Task.detached(priority: .userInitiated) {
            var style = selection
            let css = try style.resolve()
            try Task.checkCancellation()
            let body = MarkdownRenderer.html(from: text, title: title,
                sourceDirectory: file.deletingLastPathComponent(), embedLocalImages: true)
            try Task.checkCancellation()
            let html = HTMLTemplate.document(title: title, language: language, body: body,
                                             baseFontPointSize: fontSize, baseStyle: css)
            return (html, style)
        }
        do {
            let (html, renewed) = try await withTaskCancellationHandler {
                try await worker.value
            } onCancel: { worker.cancel() }
            guard !Task.isCancelled, !session.closed, file == session.url,
                  !live || (settings.liveRendering && isShowing && session.sheet == nil) else { return }
            // A default or override may have changed during a long parse.
            let current = store.metadata.details(for: file).style
            guard (current ?? settings.defaultStyle) == selection else {
                if live { return }
                render(session, store: store, settings: settings, fontSize: fontSize, explicit: explicit)
                return
            }
            if renewed != selection {
                if current == nil {
                    settings.defaultStyle = renewed
                } else {
                    store.metadata.setStyle(renewed, for: file)
                }
            }
            lastSource = text
            lastFile = file
            lastStyle = renewed
            lastLanguage = language
            page = Page(html: html, live: live || (!explicit && page != nil))
            if explicit { presentWindow?() }
            if explicit && settings.renderSound { await RenderSound.shared.play() }
        } catch {
            // A failed background refresh keeps the last page. Command+R reports errors.
            guard !live, !Task.isCancelled, session.url == file else { return }
            self.error = error.localizedDescription
        }
    }
}
