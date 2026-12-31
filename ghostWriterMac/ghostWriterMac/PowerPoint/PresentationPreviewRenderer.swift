import SwiftUI

nonisolated enum PresentationSample: String, CaseIterable, Sendable {
	case title = "Title Slide"
	case text = "Text and Lists"
	case image = "Image and Text"
	case table = "Table"
	case code = "Code"

	var heading: String {
		switch self {
		case .title: String(localized: "A Night at the Observatory")
		case .text: String(localized: "Tonight’s sky")
		case .image: String(localized: "The Moon")
		case .table: String(localized: "Observation times")
		case .code: String(localized: "Plot a star")
		}
	}

	var markdown: String {
		switch self {
		case .title: String(localized: "An introduction to stargazing")
		case .text: String(localized: "### Objects to look for\n\n- The Moon\n- Saturn and its rings\n- The Milky Way\n\n[View the sky map](https://example.org)")
		case .image: String(localized: "Look along the edge of the shadow to see craters and mountain ranges.")
		case .table: String(localized: "| Object | Direction | Time |\n| --- | --- | --- |\n| Venus | West | 8 pm |\n| Saturn | East | 10 pm |")
		case .code: "~~~\nlet star = Point(x: 24, y: 42)\nchart.plot(star)\n~~~"
		}
	}
}

nonisolated struct PresentationPreviewPlan {
	struct Item {
		var frame: PresentationLayout.Frame
		var text: String
		var type: PresentationType
		var color: PresentationColor
		var fill: PresentationColor? = nil
		var cell = false
	}
	var items = [Item]()
	var picture: PresentationLayout.Frame?
	var issues = [String]()
}

extension Color {
	init(presentationHex hex: String) {
		let value = Int(hex, radix: 16) ?? 0
		self.init(.sRGB, red: Double((value >> 16) & 255) / 255,
			green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
	}
}

// Rasterize the entire slide as one native image. Its individual drawing
// operations never become separate controls in the designer.
@MainActor enum PresentationPreviewRenderer {
	static func render(_ sample: PresentationSample, style: PresentationStyle) -> NSImage {
		let style = style.resolvedFonts()
		let plan = PowerPointWriter.sample(sample, style: style)
		let width = CGFloat(style.layout.width) / 12_700
		let height = CGFloat(style.layout.height) / 12_700
		let slide = ZStack(alignment: .topLeading) {
			Color(presentationHex: style[color: .background])
			ForEach(plan.items.indices, id: \.self) { index in
				let item = plan.items[index]
				let type = item.type
				let font = PresentationType.font(type.family, size: CGFloat(type.size),
					bold: type.bold, italic: type.italic)
				let alignment: TextAlignment = type.alignment == .left ? .leading : type.alignment == .right ? .trailing : .center
				let anchor: Alignment = type.alignment == .left ? .topLeading : type.alignment == .right ? .topTrailing : .top
				Text(verbatim: item.text)
					.font(font.map { Font($0) } ?? .system(size: CGFloat(type.size)))
					.multilineTextAlignment(alignment)
					.lineSpacing(CGFloat(type.linePercent - 100) * CGFloat(type.size) / 100)
					.foregroundStyle(Color(presentationHex: style[color: item.color]))
					.underline(item.color == .link)
					.background(item.fill == .codeBackground ? Color(presentationHex: style[color: .codeBackground]) : Color.clear)
					.padding(.horizontal, item.cell ? 9.6 : 0)
					.padding(.vertical, item.cell ? 7.2 : 0)
					.frame(width: CGFloat(item.frame.width) / 12_700, height: CGFloat(item.frame.height) / 12_700, alignment: anchor)
					.background(item.cell ? Color(presentationHex: style[color: item.fill ?? .background]) : Color.clear)
					.overlay {
						if item.cell { Rectangle().stroke(Color(presentationHex: style[color: .border]), lineWidth: 1) }
					}
					.clipped()
					.offset(x: CGFloat(item.frame.x) / 12_700, y: CGFloat(item.frame.y) / 12_700)
			}
			if let frame = plan.picture {
				Image(systemName: "moon.stars.fill")
					.resizable().scaledToFit()
					.foregroundStyle(Color(presentationHex: style[color: .accent]))
					.frame(width: CGFloat(frame.width) / 12_700, height: CGFloat(frame.height) / 12_700)
					.offset(x: CGFloat(frame.x) / 12_700, y: CGFloat(frame.y) / 12_700)
			}
		}
		.frame(width: width, height: height)
		.clipped()
		let renderer = ImageRenderer(content: slide)
		renderer.scale = 2
		return renderer.nsImage ?? NSImage(size: NSSize(width: width, height: height))
	}
}
