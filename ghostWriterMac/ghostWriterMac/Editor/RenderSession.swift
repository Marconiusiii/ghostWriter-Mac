import Foundation
import Observation

@MainActor @Observable final class RenderSession {
    struct Page {
        let id = UUID()
        let html: String
    }

    private(set) var page: Page?
    var isShowing: Bool { page != nil }
    var error: String?
    @ObservationIgnored var presentWindow: (() -> Void)?
    @ObservationIgnored private var task: Task<Void, Never>?

    func closePreview() {
        task?.cancel()
        task = nil
        page = nil
        error = nil
    }

    func render(_ session: EditorSession, store: DocumentStore, settings: AppSettings,
                fontSize: CGFloat, explicit: Bool = true) {
        guard !session.closed, session.sheet == nil else { return }
        task?.cancel()
        error = nil
        let file = session.url
        let text = session.buffer.readText?() ?? session.buffer.text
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
        task = Task { [weak self, weak session] in
            do {
                let (html, renewed) = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: { worker.cancel() }
                guard let self, let session, !Task.isCancelled, !session.closed,
                      file == session.url else { return }
                // A default or override may have changed during a long parse.
                let current = store.metadata.details(for: file).style
                guard (current ?? settings.defaultStyle) == selection else {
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
                page = Page(html: html)
                if explicit { presentWindow?() }
                if explicit && settings.renderSound { await RenderSound.shared.play() }
            } catch {
                guard !Task.isCancelled, session?.url == file else { return }
                self?.error = error.localizedDescription
            }
        }
    }
}
