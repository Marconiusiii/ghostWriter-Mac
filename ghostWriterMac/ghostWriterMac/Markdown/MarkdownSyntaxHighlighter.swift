import AppKit

enum MarkdownSyntax {
	enum Role: CaseIterable { case heading, emphasis, link, code, quote, structure }

	struct Span: Equatable {
		let role: Role
		let range: NSRange
	}

	// Match complete inline constructs in source order. Consume escaped punctuation
	// and code first so their contents cannot turn into emphasis or table dividers.
	private static let inline = try! NSRegularExpression(pattern: [
		#"\\."#,
		#"((?<!`)(`++)(?!`)(?:(?!\2).)+?\2(?!`))"#,
		#"(!?\[[^\]\[]*\](?:\((?:[^()\n]|\([^()]*\))*\)|\[[^\]\[]*\])|<https?://[^ >]+>)"#,
		#"((?<!\*)(\*{1,3})(?![\s*])[^*]*?(?<!\s)\5(?!\*)|(?<![\w_])(_{1,3})(?![\s_])[^_]*?(?<!\s)\6(?!\w)|~~(?=\S)[^~]+?(?<!\s)~~)"#,
		#"(\|)"#
	].joined(separator: "|"))

	static func spans(in line: String, fenced: Bool) -> [Span] {
		let full = NSRange(location: 0, length: line.utf16.count)
		guard full.length > 0 else { return [] }
		if fenced { return [Span(role: .code, range: full)] }
		var spans: [Span] = []
		var start = 0
		switch LineAnalyzer.analyze(line).kind {
		case .codeFence, .codeContent: return [Span(role: .code, range: full)]
		case .horizontalRule, .tableDivider: return [Span(role: .structure, range: full)]
		case .heading: spans.append(Span(role: .heading, range: full))
		case .blockquote: spans.append(Span(role: .quote, range: full))
		case .orderedItem, .unorderedItem:
			if let marker = ListMarker(line: line) {
				start = full.length - marker.content.utf16.count
				let indent = marker.indent.utf16.count
				spans.append(Span(role: .structure, range: NSRange(location: indent, length: start - indent)))
			}
		default: break
		}
		let search = NSRange(location: start, length: full.length - start)
		for match in inline.matches(in: line, range: search) {
			for (group, role) in [(1, Role.code), (3, .link), (4, .emphasis), (7, .structure)] {
				if match.range(at: group).location != NSNotFound {
					spans.append(Span(role: role, range: match.range))
					break
				}
			}
		}
		return spans
	}
}

// Keep only possible fence lines. A change to an opening or closing marker
// can change the meaning of later paragraphs without editing their text.
struct MarkdownFenceIndex {
	private struct Marker: Equatable {
		var offset: Int
		let character: unichar
		let count: Int
		let bare: Bool
	}
	private var markers: [Marker] = []
	private var transitions: [Int] = []

	func inside(at offset: Int) -> Bool {
		var low = 0
		var high = transitions.count
		while low < high {
			let middle = (low + high) / 2
			if transitions[middle] < offset { low = middle + 1 } else { high = middle }
		}
		return !low.isMultiple(of: 2)
	}

	@discardableResult
	mutating func update(_ source: NSString, edited: NSRange, delta: Int) -> Bool {
		let lower = max(0, edited.location - 1)
		let upper = min(source.length, NSMaxRange(edited) + 1)
		let lines = source.lineRange(for: NSRange(location: lower, length: upper - lower))
		let oldEnd = NSMaxRange(lines) - delta
		let first = markers.firstIndex { $0.offset >= lines.location } ?? markers.endIndex
		let last = markers[first...].firstIndex { $0.offset >= oldEnd } ?? markers.endIndex
		var replacement: [Marker] = []
		var cursor = lines.location
		while cursor < NSMaxRange(lines) {
			var end = 0
			var contentEnd = 0
			source.getLineStart(nil, end: &end, contentsEnd: &contentEnd, for: NSRange(location: cursor, length: 0))
			defer { cursor = end }
			var i = cursor
			while i < contentEnd && [9, 32].contains(source.character(at: i)) { i += 1 }
			guard i + 3 <= contentEnd else { continue }
			let character = source.character(at: i)
			guard character == 96 || character == 126 else { continue }
			let start = i
			while i < contentEnd && source.character(at: i) == character { i += 1 }
			let count = i - start
			guard count >= 3 else { continue }
			while i < contentEnd && [9, 32].contains(source.character(at: i)) { i += 1 }
			replacement.append(Marker(offset: cursor, character: character, count: count, bare: i == contentEnd))
		}
		let changed = !markers[first..<last].elementsEqual(replacement)
		guard changed || (delta != 0 && last < markers.count) else { return false }
		for index in last..<markers.count { markers[index].offset += delta }
		markers.replaceSubrange(first..<last, with: replacement)
		transitions.removeAll(keepingCapacity: true)
		var opening: Marker?
		for marker in markers {
			if let open = opening {
				guard marker.bare, marker.character == open.character, marker.count >= open.count else { continue }
				opening = nil
			} else {
				opening = marker
			}
			transitions.append(marker.offset)
		}
		return changed
	}
}

@MainActor final class MarkdownSyntaxColoring: NSObject {
	private weak var storage: NSTextStorage?
	private var colors: [MarkdownSyntax.Role: NSColor] = [:]
	private var fences = MarkdownFenceIndex()
	private var needsRefresh = false

	func apply(_ palette: [MarkdownSyntax.Role: NSColor], to layout: NSTextLayoutManager) {
		guard colors != palette else { return }
		colors = palette
		if palette.isEmpty {
			NotificationCenter.default.removeObserver(self)
			storage = nil
			fences = MarkdownFenceIndex()
			layout.renderingAttributesValidator = nil
			layout.removeRenderingAttribute(.foregroundColor, for: layout.documentRange)
		} else if storage == nil, let text = (layout.textContentManager as? NSTextContentStorage)?.textStorage {
			storage = text
			fences.update(text.mutableString, edited: NSRange(location: 0, length: text.length), delta: text.length)
			NotificationCenter.default.addObserver(self, selector: #selector(edited(_:)),
				name: NSTextStorage.didProcessEditingNotification, object: text)
			layout.renderingAttributesValidator = { [weak self] manager, fragment in
				self?.color(fragment, in: manager)
			}
		}
		refresh(layout)
	}

	@objc private func edited(_ notification: Notification) {
		guard let storage, storage.editedMask.contains(.editedCharacters) else { return }
		if fences.update(storage.mutableString, edited: storage.editedRange, delta: storage.changeInLength) {
			needsRefresh = true
		}
	}

	func finishEditing(in layout: NSTextLayoutManager) {
		guard needsRefresh else { return }
		refresh(layout)
		needsRefresh = false
	}

	// TextKit can retain fragments across palette changes. Refresh already laid
	// out paragraphs now and let the validator handle the rest as they appear.
	private func refresh(_ layout: NSTextLayoutManager) {
		guard !colors.isEmpty else { return }
		layout.removeRenderingAttribute(.foregroundColor, for: layout.documentRange)
		let viewport = layout.textViewportLayoutController.viewportRange ?? layout.documentRange
		layout.enumerateTextLayoutFragments(from: viewport.location, options: []) { fragment in
			if fragment.state == .layoutAvailable {
				self.color(fragment, in: layout)
			} else if !self.needsRefresh && layout.textViewportLayoutController.viewportRange == nil {
				// No viewport or existing layout yet on first open.
				return false
			}
			return fragment.rangeInElement.endLocation.compare(viewport.endLocation) == .orderedAscending
		}
	}

	private func color(_ fragment: NSTextLayoutFragment, in layout: NSTextLayoutManager) {
		guard let paragraph = fragment.textElement as? NSTextParagraph else { return }
		let range = fragment.rangeInElement
		let offset = layout.offset(from: layout.documentRange.location, to: range.location)
		let line = paragraph.attributedString.string.trimmingCharacters(in: .newlines)
		layout.removeRenderingAttribute(.foregroundColor, for: range)
		for span in MarkdownSyntax.spans(in: line, fenced: fences.inside(at: offset)) {
			guard let color = colors[span.role],
				let start = layout.location(range.location, offsetBy: span.range.location),
				let end = layout.location(start, offsetBy: span.range.length),
				let target = NSTextRange(location: start, end: end) else { continue }
			layout.addRenderingAttribute(.foregroundColor, value: color, for: target)
		}
	}
}
