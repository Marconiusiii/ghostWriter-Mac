import SwiftUI
import WebKit

struct CSSStylesheetPreview: View {
	let entry: DocumentStyle.Entry?
	@Environment(\.controlActiveState) private var state
	@Environment(\.colorScheme) private var scheme
	@State private var image: NSImage?
	@State private var problem: String?
	@State private var revision = UUID()

	private struct Request: Equatable {
		let entry: DocumentStyle.Entry?
		let scheme: ColorScheme
		let revision: UUID
	}

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text("Document Preview").ghostHeading()
			if let entry, let image {
				Image(nsImage: image)
					.resizable()
					.scaledToFit()
					.overlay(Rectangle().strokeBorder(GhostPalette.border, lineWidth: GhostSize.fieldBorder))
					.accessibilityLabel(Text("\(entry.name) document preview"))
					.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
			} else if let problem {
				Text(verbatim: problem)
			}
		}
		.padding(GhostSpace.section)
		.frame(minWidth: GhostSize.wordPreview, idealWidth: GhostSize.wordPreviewIdeal,
			maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
		.foregroundStyle(GhostPalette.text)
		.background(GhostPalette.panel)
		.onChange(of: state) { if state == .key { revision = UUID() } }
		.task(id: Request(entry: entry, scheme: scheme, revision: revision)) {
			image = nil
			problem = nil
			guard let entry else { return }
			do {
				try await Task.sleep(for: .milliseconds(90))
				let html = try await entry.style.sampleDocument()
				try Task.checkCancellation()
				let snapshot = try await CSSSnapshot.render(html, scheme: scheme)
				try Task.checkCancellation()
				image = snapshot
			} catch {
				guard !Task.isCancelled else { return }
				problem = error is CustomStylesheet.Failure ? error.localizedDescription
					: "Could not preview “\(entry.name)”. Select the stylesheet again to retry."
			}
		}
	}
}

// Only the snapshot goes into the view hierarchy. The sample never needs network access.
@MainActor private final class CSSSnapshot: NSObject, WKNavigationDelegate {
	private let ready = AsyncThrowingStream<Void, Error>.makeStream()

	static func render(_ html: String, scheme: ColorScheme) async throws -> NSImage {
		let configuration = WKWebViewConfiguration()
		configuration.websiteDataStore = .nonPersistent()
		configuration.defaultWebpagePreferences.allowsContentJavaScript = false
		let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 620, height: 820), configuration: configuration)
		web.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
		let delegate = CSSSnapshot()
		web.navigationDelegate = delegate
		defer {
			web.stopLoading()
			web.navigationDelegate = nil
			withExtendedLifetime(delegate) {}
		}
		let policy = #"<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src data:">"#
		guard web.loadHTMLString(html.replacingOccurrences(of: "<head>", with: "<head>" + policy), baseURL: nil) != nil
			else { throw URLError(.cannotLoadFromNetwork) }
		for try await _ in delegate.ready.stream { break }
		try Task.checkCancellation()
		return try await web.takeSnapshot(configuration: nil)
	}

	func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
		ready.continuation.yield(())
		ready.continuation.finish()
	}

	func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
		ready.continuation.finish(throwing: error)
	}

	func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
		ready.continuation.finish(throwing: error)
	}

	func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
		ready.continuation.finish(throwing: URLError(.cannotDecodeContentData))
	}
}
