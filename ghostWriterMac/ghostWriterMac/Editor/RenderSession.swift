import Foundation
import Observation

@MainActor @Observable final class RenderSession {
    struct Page {
        let id = UUID()
        let html: String
        let live: Bool
    }

    private(set) var page: Page?
    var isShowing: Bool { page != nil }
    var error: String?
    @ObservationIgnored var presentWindow: (() -> Void)?
    @ObservationIgnored private var task: Task<Void, Never>?

    @ObservationIgnored private var update: Task<Void, Never>?
    @ObservationIgnored private var lastSource: String?
    @ObservationIgnored private weak var settings: AppSettings?
    @ObservationIgnored private weak var store: DocumentStore?
    @ObservationIgnored private var fontSize: CGFloat = 0

    func cancelUpdate() {
        update?.cancel()
        update = nil
    }

    func scheduleUpdate(_ session: EditorSession) {
        guard settings?.liveRendering == true, isShowing || task != nil else { return }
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

    func closePreview() {
        cancelUpdate()
        lastSource = nil
        settings = nil
        store = nil
        task?.cancel()
        task = nil
        page = nil
        error = nil
    }

    func render(_ session: EditorSession, store: DocumentStore, settings: AppSettings,
                fontSize: CGFloat, explicit: Bool = true) {
        guard !session.closed, session.sheet == nil else { return }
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
            page = Page(html: html, live: live)
            if explicit { presentWindow?() }
            if explicit && settings.renderSound { await RenderSound.shared.play() }
        } catch {
            // A failed background refresh keeps the last page. Command+R reports errors.
            guard !live, !Task.isCancelled, session.url == file else { return }
            self.error = error.localizedDescription
        }
    }
}
