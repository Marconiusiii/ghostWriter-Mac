import Foundation

// PowerPoint uses 12,700 English Metric Units per point.
nonisolated struct PresentationLayout: Equatable, Codable, Sendable {
	enum Size: String, Codable, CaseIterable, Sendable {
		case wide = "Widescreen (16:9)", standard = "Standard (4:3)"
	}
	enum Spacing: String, Codable, CaseIterable, Sendable {
		case compact = "Compact", standard = "Standard", spacious = "Spacious"
	}
	enum Margin: String, Codable, CaseIterable, Sendable {
		case narrow = "Narrow", standard = "Standard", wide = "Wide"
	}
	enum ImageSize: String, Codable, CaseIterable, Sendable {
		case small = "Small", medium = "Medium", large = "Large"
	}

	var size = Size.wide
	var spacing = Spacing.standard
	var margin = Margin.standard
	var imageAlignment = SlideAlignment.center
	var imageSize = ImageSize.large
	var width: Int { size == .wide ? 12_192_000 : 9_144_000 }
	var height: Int { 6_858_000 }
	var gap: Int { spacing == .compact ? 4 : spacing == .standard ? 7 : 12 }
	var inset: Int { (margin == .narrow ? 24 : margin == .standard ? 44 : 64) * 12_700 }
	typealias Frame = (x: Int, y: Int, width: Int, height: Int)

	func frames(title: Bool, images: Bool, text: Bool, table: Bool, type: PresentationType) -> (heading: Frame, body: Frame, pictures: Frame) {
		let plainTitle = title && !images && !table
		let top = plainTitle ? 1_200_000 : inset / 2
		let line = (Double(type.size) * 1.5 * Double(type.linePercent) / 100 + 5) * 12_700
		let headingHeight = min(height / 2, max(title ? 1_400_000 : 822_960, Int(line)))
		let available = width - inset * 2
		let y = top + headingHeight + gap * 2 * 12_700
		let room = height - inset - y
		let shared = images && text
		let imageWidth = shared ? available * (imageSize == .large ? 44 : imageSize == .medium ? 36 : 28) / 100 : available
		let bodyWidth = shared ? available - imageWidth - 2 * gap * 12_700 : available
		let left = shared && imageAlignment == .left
		return ((inset, top, available, headingHeight),
			(left ? width - inset - bodyWidth : inset, y, bodyWidth, room),
			(left ? inset : width - inset - imageWidth, y, imageWidth, room))
	}

	// Keep the original spacing and bottom edges when a title wraps.
	func fitTitle(_ required: Int, named name: String, heading: Frame, body: Frame,
		pictures: Frame, hasText: Bool, imageCount: Int, pictureGap: Int
	) throws -> (heading: Frame, body: Frame, pictures: Frame) {
		let growth = max(0, required - heading.height)
		guard growth > 0 else { return (heading, body, pictures) }
		guard required <= height - inset - heading.y else {
			throw PowerPointExportError.titleTooLong(name)
		}
		guard !hasText || body.height > growth,
			imageCount == 0 || pictures.height - growth > (imageCount > 2 ? pictureGap + 1 : 0) else {
			throw PowerPointExportError.slideTooFull(name)
		}
		func shifted(_ frame: Frame) -> Frame {
			(frame.x, frame.y + growth, frame.width, max(0, frame.height - growth))
		}
		return ((heading.x, heading.y, heading.width, required), shifted(body), shifted(pictures))
	}

	func picture(in area: Frame, index: Int, count: Int, ratio: Double) -> Frame {
		let columns = count == 1 ? 1 : 2
		let rows = (count + columns - 1) / columns
		let space = gap * 2 * 12_700
		let w = (area.width - (columns - 1) * space) / columns
		let h = (area.height - (rows - 1) * space) / rows
		let scale = imageSize == .large ? 1.0 : imageSize == .medium ? 0.8 : 0.6
		let fit = min(Double(w) / ratio, Double(h)) * scale
		let cx = max(1, Int(fit * ratio))
		let cy = max(1, Int(fit))
		let offset = imageAlignment == .left ? 0 : imageAlignment == .center ? (w - cx) / 2 : w - cx
		return (area.x + index % columns * (w + space) + offset,
			area.y + index / columns * (h + space) + (h - cy) / 2, cx, cy)
	}
}

extension PresentationStyle {
	nonisolated func frames(title: Bool, images: Bool, text: Bool, table: Bool)
		-> (heading: PresentationLayout.Frame, body: PresentationLayout.Frame, pictures: PresentationLayout.Frame) {
		layout.frames(title: title, images: images, text: text, table: table, type: self[title ? .title : .heading])
	}
}
