import SwiftUI

struct WordStylesheetPreview: View {
	private typealias Renderer = WordStylesheetPreviewRenderer
	let selection: WordStylesheetPreviewRenderer.Selection?

	private struct Page {
		let selection: Renderer.Selection
		let image: NSImage
	}

	@State private var pages: [Page] = []
	@State private var failed: Renderer.Selection?

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text("Document Preview").ghostHeading()
			if let selection {
				if let page = pages.first(where: { $0.selection == selection }) {
					Image(nsImage: page.image)
						.resizable()
						.scaledToFit()
						.overlay(Rectangle().strokeBorder(GhostPalette.border, lineWidth: GhostSize.fieldBorder))
						.accessibilityLabel(Text("\(selection.name) document preview"))
						.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
				} else if failed == selection {
					Text("Could not preview “\(selection.name)”. Select the stylesheet again to retry.")
				}
			}
		}
		.padding(GhostSpace.section)
		.frame(minWidth: GhostSize.wordPreview, idealWidth: GhostSize.wordPreviewIdeal,
			maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
		.foregroundStyle(GhostPalette.text)
		.background(GhostPalette.panel)
		.task(id: selection) {
			failed = nil
			guard let selection, !pages.contains(where: { $0.selection == selection }) else { return }
			do {
				// Skip intermediate rows while the user is moving through the list.
				try await Task.sleep(for: .milliseconds(90))
				let image = try await Renderer.render(selection)
				try Task.checkCancellation()
				pages.insert(Page(selection: selection, image: NSImage(cgImage: image, size: .zero)), at: 0)
				if pages.count > 4 { pages.removeLast() }
			} catch {
				if !Task.isCancelled { failed = selection }
			}
		}
	}
}
