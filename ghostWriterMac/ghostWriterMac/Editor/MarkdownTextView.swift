import SwiftUI

// Shared by the Edit menu and the native contextual menu. Keep preferences
// local to ghostWriter and leave the system spelling language alone.
@MainActor @Observable final class MarkdownEditingOptions: NSObject {
	static let shared = MarkdownEditingOptions()
	private let defaults = UserDefaults.standard
	var spelling: Bool { didSet { defaults.set(spelling, forKey: "editorCheckSpelling") } }
	var grammar: Bool { didSet { defaults.set(grammar, forKey: "editorCheckGrammar") } }
	var correction: Bool { didSet { defaults.set(correction, forKey: "editorCorrectSpelling") } }
	var replacement: Bool { didSet { defaults.set(replacement, forKey: "editorTextReplacement") } }

	private override init() {
		spelling = defaults.object(forKey: "editorCheckSpelling") as? Bool ?? true
		grammar = defaults.bool(forKey: "editorCheckGrammar")
		correction = defaults.object(forKey: "editorCorrectSpelling") as? Bool ?? NSSpellChecker.isAutomaticSpellingCorrectionEnabled
		replacement = defaults.object(forKey: "editorTextReplacement") as? Bool ?? NSSpellChecker.isAutomaticTextReplacementEnabled
		super.init()
		NotificationCenter.default.addObserver(self, selector: #selector(menuAction(_:)),
			name: NSMenu.didSendActionNotification, object: nil)
	}

	// AppKit applies a contextual toggle to its text view before posting this notification.
	@objc private func menuAction(_ notification: Notification) {
		guard let item = notification.userInfo?["MenuItem"] as? NSMenuItem,
			let text = NSApp.keyWindow?.firstResponder as? NSTextView,
			text.delegate is MarkdownTextView.Coordinator else { return }
		switch item.action {
		case #selector(NSTextView.toggleContinuousSpellChecking(_:)): spelling = text.isContinuousSpellCheckingEnabled
		case #selector(NSTextView.toggleGrammarChecking(_:)): grammar = text.isGrammarCheckingEnabled
		case #selector(NSTextView.toggleAutomaticSpellingCorrection(_:)): correction = text.isAutomaticSpellingCorrectionEnabled
		case #selector(NSTextView.toggleAutomaticTextReplacement(_:)): replacement = text.isAutomaticTextReplacementEnabled
		default: break
		}
	}

	func apply(to text: NSTextView) {
		if text.isContinuousSpellCheckingEnabled != spelling { text.isContinuousSpellCheckingEnabled = spelling }
		if text.isGrammarCheckingEnabled != grammar { text.isGrammarCheckingEnabled = grammar }
		if text.isAutomaticSpellingCorrectionEnabled != correction { text.isAutomaticSpellingCorrectionEnabled = correction }
		if text.isAutomaticTextReplacementEnabled != replacement { text.isAutomaticTextReplacementEnabled = replacement }
	}
}

struct MarkdownTextView: NSViewRepresentable {
	let session: EditorSession
	let scroll: NSScrollView
	private var buffer: EditorDocumentBuffer { session.buffer }
	let zoom: Int
	let appearance: EditorAppearance
	@Environment(\.colorScheme) private var scheme
	@Environment(\.colorSchemeContrast) private var contrast

	func makeCoordinator() -> Coordinator { Coordinator(session: session) }

	func makeNSView(context: Context) -> NSScrollView {
		guard let text = scroll.documentView as? NSTextView else { return scroll }
		scroll.setAccessibilityLabel(String(localized: "Document Content"))
		text.setAccessibilityLabel(String(localized: "Markdown Editor"))
		text.isRichText = false
		text.usesFontPanel = false
		text.importsGraphics = false
		text.allowsUndo = true
		text.usesFindBar = true
		text.isIncrementalSearchingEnabled = true
		text.isAutomaticQuoteSubstitutionEnabled = false
		text.isAutomaticDashSubstitutionEnabled = false
		text.smartInsertDeleteEnabled = false
		text.isAutomaticLinkDetectionEnabled = false
		text.isAutomaticDataDetectionEnabled = false
		MarkdownEditingOptions.shared.apply(to: text)
		text.textContainerInset = GhostSize.inset
		text.string = buffer.text
		style.apply(to: text, in: scroll, coloring: context.coordinator.coloring)
		text.setSelectedRange(buffer.selection)
		text.scrollRangeToVisible(buffer.selection)
		buffer.readText = { [weak text] in text?.string }
		text.delegate = context.coordinator
		session.headings.attach(text)
		return scroll
	}

	static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
		guard let text = scroll.documentView as? NSTextView else { return }
		if let layout = text.textLayoutManager { coordinator.coloring.apply([:], to: layout) }
		coordinator.session.headings.detach()
		text.delegate = nil
		if !coordinator.session.closed {
			if coordinator.session.libraryURL != nil { coordinator.session.save() }
			coordinator.session.buffer.readText = nil
		}
	}

	func updateNSView(_ scroll: NSScrollView, context: Context) {
		guard let text = scroll.documentView as? NSTextView else { return }
		MarkdownEditingOptions.shared.apply(to: text)
		// Leave AppKit in charge of selection, marked text and undo.
		if text.hasMarkedText() {
			context.coordinator.pendingStyle = style
		} else {
			context.coordinator.pendingStyle = nil
			style.apply(to: text, in: scroll, coloring: context.coordinator.coloring)
		}
	}

	private var style: WritingStyle {
		let palette = scheme == .dark ? appearance.dark : appearance.light
		let theme = EditorTheme.resolve(palette)
		let syntax = appearance.syntaxColoring ? theme.syntaxColors(for: palette.theme,
			dark: scheme == .dark, increasedContrast: contrast == .increased) : [:]
		return WritingStyle(font: GhostType.editor(zoom: zoom, appearance: appearance), colors: theme, syntax: syntax)
	}

	struct WritingStyle {
		let font: NSFont
		let colors: EditorTheme
		let syntax: [MarkdownSyntax.Role: NSColor]

		func apply(to text: NSTextView, in scroll: NSScrollView, coloring: MarkdownSyntaxColoring) {
			if text.font != font { text.font = font }
			if text.textColor != colors.text { text.textColor = colors.text }
			if text.backgroundColor != colors.background { text.backgroundColor = colors.background }
			if text.insertionPointColor != colors.insertion { text.insertionPointColor = colors.insertion }
			if scroll.backgroundColor != colors.background { scroll.backgroundColor = colors.background }
			if let layout = text.textLayoutManager { coloring.apply(syntax, to: layout) }
		}
	}

	final class Coordinator: NSObject, NSTextViewDelegate {
		let coloring = MarkdownSyntaxColoring()
		var pendingStyle: WritingStyle?
		private func finishComposition(in text: NSTextView) {
			guard !text.hasMarkedText() else { return }
			if let layout = text.textLayoutManager { coloring.finishEditing(in: layout) }
			guard let pendingStyle, let scroll = text.enclosingScrollView else { return }
			self.pendingStyle = nil
			pendingStyle.apply(to: text, in: scroll, coloring: coloring)
		}

		let session: EditorSession
		var buffer: EditorDocumentBuffer { session.buffer }

		init(session: EditorSession) { self.session = session }

		func textView(_ textView: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
			let controller = textView.window?.windowController as? EditorWindowController
			filterSubstitutions(in: menu)
			controller?.insertion.extend(menu)
			return menu
		}

		// Match public AppKit actions, never translated titles or menu positions.
		private static let excluded: Set<Selector> = [
			#selector(NSTextView.orderFrontSubstitutionsPanel(_:)),
			#selector(NSTextView.toggleSmartInsertDelete(_:)),
			#selector(NSTextView.toggleAutomaticQuoteSubstitution(_:)),
			#selector(NSTextView.toggleAutomaticDashSubstitution(_:)),
			#selector(NSTextView.toggleAutomaticLinkDetection(_:)),
			#selector(NSTextView.toggleAutomaticDataDetection(_:))
		]

		private func filterSubstitutions(in menu: NSMenu) {
			for item in menu.items {
				if let action = item.action, Self.excluded.contains(action) {
					menu.removeItem(item)
					continue
				}
				guard let submenu = item.submenu,
					submenu.items.contains(where: { $0.action.map(Self.excluded.contains) == true }) else { continue }
				filterSubstitutions(in: submenu)
				let remaining = submenu.items.filter { !$0.isSeparatorItem }
				if remaining.isEmpty {
					menu.removeItem(item)
				} else if remaining.count == 1, let replacement = remaining.first,
					replacement.action == #selector(NSTextView.toggleAutomaticTextReplacement(_:)) {
					let index = menu.index(of: item)
					submenu.removeItem(replacement)
					menu.removeItem(item)
					menu.insertItem(replacement, at: index)
				}
			}
		}

		func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
			guard commandSelector == #selector(NSResponder.insertNewline(_:)),
					let controller = textView.window?.windowController as? EditorWindowController else { return false }
			return controller.insertion.continueList()
		}

		func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange,
						replacementString: String?) -> Bool {
			let controller = textView.window?.windowController as? EditorWindowController
			controller?.insertion.willChange(range: range, replacement: replacementString)
			return true
		}

		func textDidChange(_ notification: Notification) {
			guard let text = notification.object as? NSTextView, !session.closed else { return }
			finishComposition(in: text)
			(text.window?.windowController as? EditorWindowController)?.insertion.changed()
			session.headings.invalidate()
			buffer.dirty = true
			buffer.selection = text.selectedRange()
			session.status.textChanged()
			session.changed()
		}

		func textViewDidChangeSelection(_ notification: Notification) {
			guard let text = notification.object as? NSTextView, !session.closed,
					!text.hasMarkedText() else { return }
			finishComposition(in: text)
			buffer.selection = text.selectedRange()
			session.status.selectionChanged()
			session.changed()
		}
	}
}
