import SwiftUI

struct PresentationPreviewView: View {
	let style: PresentationStyle
	@State private var sample = PresentationSample.title
	@State private var image: NSImage?

	private struct Request: Equatable {
		let sample: PresentationSample
		let style: PresentationStyle
	}

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			PresentationPicker("Slide Preview", selection: $sample)
			if let image {
				Image(nsImage: image)
					.resizable()
					.scaledToFit()
					.overlay(Rectangle().strokeBorder(GhostPalette.border, lineWidth: GhostSize.fieldBorder))
					.accessibilityLabel(Text("\(NSLocalizedString(sample.rawValue, comment: "")) Preview"))
					.frame(maxWidth: .infinity, maxHeight: .infinity)
			}
		}
		.padding(GhostSpace.section)
		.frame(minWidth: GhostSize.slidePreview, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
		.background(GhostPalette.panel)
		.onChange(of: Request(sample: sample, style: style), initial: true) { _, request in
			image = PresentationPreviewRenderer.render(request.sample, style: request.style)
		}
	}
}
