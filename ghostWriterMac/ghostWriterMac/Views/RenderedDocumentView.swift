import SwiftUI
import WebKit

struct RenderedDocumentView: NSViewRepresentable {
    let page: RenderSession.Page
    let zoom: Int

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.setAccessibilityLabel("Rendered Document")
        web.navigationDelegate = context.coordinator
        web.underPageBackgroundColor = GhostPalette.editor
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        let scale = CGFloat(zoom) / 100
        if web.pageZoom != scale { web.pageZoom = scale }
        guard context.coordinator.pageID != page.id else { return }
        context.coordinator.pageID = page.id
        web.loadHTMLString(page.html, baseURL: nil)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var pageID: UUID?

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
