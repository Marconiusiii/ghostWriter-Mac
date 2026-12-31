import SwiftUI

@MainActor final class InsertionWindowController: NSWindowController, NSWindowDelegate {
	enum Kind {
		case link, table, footnote

		var title: String {
			switch self {
			case .link: String(localized: "Insert Link")
			case .table: String(localized: "Insert Table")
			case .footnote: String(localized: "Insert Footnote")
			}
		}
	}

	struct Actions {
		let session: EditorSession
		let cancel: () -> Void
		let insert: (MarkdownInsertionCommand) -> Void
	}

	private var didClose: (() -> Void)?

	init(kind: Kind, label: String, settings: AppSettings, session: EditorSession,
		insert: @escaping (MarkdownInsertionCommand) -> Bool, didClose: @escaping () -> Void) {
		self.didClose = didClose
		super.init(window: nil)
		let actions = Actions(session: session, cancel: { [weak self] in self?.close() }, insert: { [weak self] command in
			guard let self, self.didClose != nil else { return }
			if insert(command) { self.close() }
		})
		let form = InsertionForm(kind: kind, label: label, actions: actions)
		let host = NSHostingController(rootView: form.ghostTheme(settings))
		host.title = kind.title
		let window = NSWindow(contentViewController: host)
		window.title = kind.title
		window.tabbingMode = .disallowed
		window.isReleasedWhenClosed = false
		window.delegate = self
		window.center()
		self.window = window
	}

	required init?(coder: NSCoder) { nil }

	func windowWillClose(_ notification: Notification) {
		didClose?()
		didClose = nil
	}
}

private struct InsertionForm: View {
	let kind: InsertionWindowController.Kind
	let label: String
	let actions: InsertionWindowController.Actions

	var body: some View {
		Group {
			switch kind {
			case .link: MarkdownInsertionView(label: label, actions: actions)
			case .table: TableInsertionView(actions: actions)
			case .footnote: FootnoteInsertionView(actions: actions)
			}
		}
		.ghostInfoWindow(alignment: .leading)
	}
}

struct InsertionButtons: View {
	let actions: InsertionWindowController.Actions
	var enabled = true
	let submit: () -> Void

	var body: some View {
		HStack(spacing: GhostSpace.row) {
			Spacer()
			Button("Cancel", action: actions.cancel).keyboardShortcut(.cancelAction).ghostSecondary()
			Button("Insert", action: submit).keyboardShortcut(.defaultAction)
				.ghostPrimary()
				.disabled(!enabled || actions.session.sheet != nil || actions.session.closed || actions.session.cloudDisconnected)
		}
	}
}
