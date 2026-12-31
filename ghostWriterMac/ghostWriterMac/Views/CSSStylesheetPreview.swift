import SwiftUI
import WebKit

struct CSSStylesheetPreview: View {
	let entry: DocumentStyle.Entry?
	@Environment(\.controlActiveState) private var state
	@Environment(\.colorScheme) private var scheme
	@State private var prefersDark: Bool?
	@State private var preview: Preview?
	@State private var problem: String?
	@State private var revision = UUID()

	private struct Preview {
		let entry: DocumentStyle.Entry
		let light: NSImage
		let dark: NSImage?
	}

	private var darkMode: Binding<Bool> {
		Binding(get: { prefersDark ?? (scheme == .dark) }, set: { prefersDark = $0 })
	}

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text("Document Preview").ghostHeading()
			if let preview, preview.entry == entry {
				if preview.dark != nil {
					Toggle("Dark Mode", isOn: darkMode)
						.toggleStyle(.switch)
						.ghostControl()
				}
				let dark = darkMode.wrappedValue && preview.dark != nil
				let image = dark ? (preview.dark ?? preview.light) : preview.light
				Image(nsImage: image)
					.resizable()
					.scaledToFit()
					.overlay(Rectangle().strokeBorder(GhostPalette.border, lineWidth: GhostSize.fieldBorder))
					.accessibilityLabel(label(for: preview, dark: dark))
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
		.onChange(of: state) { if state == .key && entry?.style.choice == .custom { revision = UUID() } }
		.task(id: Request(entry: entry, revision: revision)) {
			if preview?.entry != entry { preview = nil }
			problem = nil
			guard let entry else { return }
			do {
				try await Task.sleep(for: .milliseconds(90))
				let html = try await entry.style.sampleDocument()
				try Task.checkCancellation()
				let light = try await CSSSnapshot.render(html, scheme: .light)
				try Task.checkCancellation()
				var dark: NSImage?
				if entry.style != .none {
					let candidate = try await CSSSnapshot.render(html, scheme: .dark)
					try Task.checkCancellation()
					if entry.style.choice != .custom {
						dark = candidate
					} else if let a = light.cgImage(forProposedRect: nil, context: nil, hints: nil),
						let b = candidate.cgImage(forProposedRect: nil, context: nil, hints: nil),
						await CSSPreviewPixels.differ(a, b) {
						dark = candidate
					}
				}
				try Task.checkCancellation()
				preview = Preview(entry: entry, light: light, dark: dark)
			} catch {
				guard !Task.isCancelled else { return }
				preview = nil
				problem = error is CustomStylesheet.Failure ? error.localizedDescription
					: String(localized: "Could not preview “\(entry.name)”. Select the stylesheet again to retry.")
			}
		}
	}

	private struct Request: Equatable {
		let entry: DocumentStyle.Entry?
		let revision: UUID
	}

	private func label(for preview: Preview, dark: Bool) -> Text {
		let name = preview.entry.name
		guard preview.dark != nil else { return Text("\(name) document preview") }
		return dark ? Text("\(name), Dark Mode document preview") : Text("\(name), Light Mode document preview")
	}
}

// Compare rendered pixels in one color space, ignoring image metadata and row padding.
private nonisolated enum CSSPreviewPixels {
	@concurrent static func differ(_ first: CGImage, _ second: CGImage) async -> Bool {
		guard first.width == second.width, first.height == second.height,
			let space = CGColorSpace(name: CGColorSpace.sRGB) else { return false }
		let stride = first.width * 4
		func bitmap(_ image: CGImage) -> CGContext? {
			guard let context = CGContext(data: nil, width: image.width, height: image.height,
				bitsPerComponent: 8, bytesPerRow: stride, space: space,
				bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
			context.setBlendMode(.copy)
			context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
			return context
		}
		guard let a = bitmap(first), let b = bitmap(second) else { return false }
		return withExtendedLifetime((a, b)) {
			guard let left = a.data, let right = b.data else { return false }
			return memcmp(left, right, stride * first.height) != 0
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
