import SwiftUI
import WebKit

@Observable final class RenderSurface {
    weak var web: WKWebView?
    var followSelection: (() -> Void)?
    var focusOnLoad = false

    var showFind = false
    var noMatches = false
    private(set) var query = ""
    private var pendingSearch = false
    private var backwards = false

    func find(_ action: NSTextFinder.Action) {
        guard let web, web.window?.isKeyWindow == true, web.window?.attachedSheet == nil else { return }
        switch action {
        case .setSearchString:
            web.callAsyncJavaScript("return window.getSelection().toString()", arguments: [:],
                                    in: nil, in: .defaultClient) { [weak self] result in
                if case .success(let selected as String) = result, !selected.isEmpty {
                    self?.query = selected
                }
            }
        case .showFindInterface, .nextMatch, .previousMatch:
            backwards = action == .previousMatch
            if action == .showFindInterface || query.isEmpty {
                showFind = true
            } else {
                search()
            }
        default: break
        }
    }

    func submitFind(_ text: String) {
        query = text
        pendingSearch = true
        showFind = false
    }

    func finishFind() {
        guard pendingSearch else { return }
        pendingSearch = false
        search()
    }

    private func search() {
        let configuration = WKFindConfiguration()
        configuration.backwards = backwards
        configuration.wraps = true
        web?.find(query, configuration: configuration) { [weak self] result in
            self?.noMatches = !result.matchFound
        }
    }

    func focus() {
        guard let web, let window = web.window, window.isKeyWindow,
              window.attachedSheet == nil, web.acceptsFirstResponder else { return }
        window.makeFirstResponder(web)
    }
}

struct RenderFindSheet: View {
    let surface: RenderSurface
    @State private var query: String

    init(surface: RenderSurface) {
        self.surface = surface
        _query = State(initialValue: surface.query)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: GhostSpace.section) {
            Text("Find in Render View").ghostHeading()
            LabeledContent("Find") {
                TextField("Find", text: $query, prompt: Text("")).labelsHidden().ghostField()
            }
            SheetButtons(action: "Find", enabled: !query.isEmpty) { surface.submitFind(query) }
        }
        .ghostSheet("Find in Render View")
    }
}

struct RenderedDocumentView: NSViewRepresentable {
    let page: RenderSession.Page
    let zoom: Int

    let surface: RenderSurface

    func makeCoordinator() -> Coordinator { Coordinator(surface: surface) }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: .zero, configuration: configuration)
        // WebKit exposes the document through its own native web area.
        web.setAccessibilityElement(false)
        surface.web = web
        web.navigationDelegate = context.coordinator
        web.underPageBackgroundColor = GhostPalette.editor
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        let scale = CGFloat(zoom) / 100
        if web.pageZoom != scale { web.pageZoom = scale }
        context.coordinator.display(page, in: web)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let surface: RenderSurface
        init(surface: RenderSurface) { self.surface = surface }

        var pageID: UUID?
        var navigation: WKNavigation?
        private var enteringRender = true

        func display(_ page: RenderSession.Page, in web: WKWebView) {
            guard pageID != page.id else { return }
            pageID = page.id
            guard page.live, !enteringRender, !web.isLoading else {
                navigation = web.loadHTMLString(page.html, baseURL: nil)
                return
            }
            // Keep the document and unchanged WebKit accessibility nodes in place.
            // Only this fixed script runs in the app's isolated world. Page scripts stay disabled.
            web.callAsyncJavaScript(Self.updateDocument, arguments: ["html": page.html],
                                    in: nil, in: .defaultClient) { [weak self, weak web] result in
                guard case .failure = result, let self, let web, pageID == page.id else { return }
                navigation = web.loadHTMLString(page.html, baseURL: nil)
            }
        }

        private static let updateDocument = """
        const next = new DOMParser().parseFromString(html, "text/html");
        const x = window.scrollX, y = window.scrollY;
        function updateChildren(current, replacement) {
            const before = Array.from(current.childNodes);
            const after = Array.from(replacement.childNodes);
            let start = 0, end = before.length, limit = after.length;
            while (start < end && start < limit && before[start].isEqualNode(after[start])) start++;
            while (end > start && limit > start && before[end-1].isEqualNode(after[limit-1])) {
                end--;
                limit--;
            }
            for (let i = start; i < end; i++) before[i].remove();
            const fragment = document.createDocumentFragment();
            for (let i = start; i < limit; i++) fragment.appendChild(after[i]);
            current.insertBefore(fragment, before[end] || null);
        }
        document.documentElement.lang = next.documentElement.lang;
        updateChildren(document.head, next.head);
        updateChildren(document.querySelector("main"), next.querySelector("main"));
        window.scrollTo({left: x, top: y, behavior: "instant"});
        """

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // A cached tab may have loaded while its editor was still key.
            guard navigation === self.navigation else { return }
            enteringRender = false
            guard let window = webView.window else { return }
            if window.windowController is EditorWindowController {
                if surface.focusOnLoad {
                    surface.focusOnLoad = false
                    surface.focus()
                }
                return
            }
            window.initialFirstResponder = webView
            guard window.isKeyWindow, window.firstResponder === window, window.attachedSheet == nil,
                  webView.acceptsFirstResponder else { return }
            window.makeFirstResponder(webView)
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard action.navigationType == .linkActivated else {
                decisionHandler(.allow)
                return
            }
            guard let url = action.request.url else { decisionHandler(.cancel); return }
            if url.fragment != nil, let current = webView.url,
               url.absoluteString.components(separatedBy: "#").first ==
                current.absoluteString.components(separatedBy: "#").first {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
            if MarkdownRenderer.safeLinkDestination(url.absoluteString) != nil, url.scheme != nil {
                NSWorkspace.shared.open(url)
            }
        }
    }
}
