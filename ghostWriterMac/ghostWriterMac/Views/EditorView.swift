import SwiftUI

struct EditorView: View {
	@Environment(AppSettings.self) private var settings
	@Bindable var session: EditorSession
	let store: DocumentStore
	let scroll: NSScrollView

	var body: some View {
		VStack(spacing: 0) {
			MarkdownTextView(session: session, scroll: scroll, zoom: settings.zoom,
							appearance: settings.editorAppearance)
				.disabled(session.cloudDisconnected)
			if settings.statusBarEnabled {
				EditorStatusBar(status: session.status)
			}
		}
		.onChange(of: settings.statusBarEnabled, initial: true) {
			session.status.configure(visible: settings.statusBarEnabled, options: settings.statusOptions)
		}
		.onChange(of: settings.statusOptions) {
			session.status.configure(visible: settings.statusBarEnabled, options: settings.statusOptions)
		}
		.documentPresentation(session, store: store, inRender: false)
	}
}

extension View {
	func documentPresentation(_ session: EditorSession, store: DocumentStore, inRender: Bool) -> some View {
		let render = session.render
		let sheet = Binding<EditorSheet?>(
			get: { session.sheetInRender == inRender ? session.sheet : nil },
			set: { if session.sheetInRender == inRender { session.sheet = $0 } }
		)
		return self.alert(render.error ?? "", isPresented: Binding(
			get: { render.isShowing == inRender && render.error != nil },
			set: { if !$0 && render.isShowing == inRender { render.error = nil } }
		)) { Button("OK") {} }
		.sheet(item: sheet, onDismiss: {
			session.headings.finishNavigationSheet()
			session.finishInsertionSheet()
			store.sheetDismissed(from: session)
			let completion = session.librarySaveCompletion
			session.librarySaveCompletion = nil
			completion?(session.libraryURL != nil && !session.buffer.dirty)
		}) { sheet in
			Group {
				switch sheet {
				case .saveToLibrary:
					SaveToLibraryView(store: store, session: session)
				case .document:
					NewDocumentView(store: store, parent: store.directory, owner: session)
				case .rename:
					NameSheet(title: String(localized: "Rename Document"), label: String(localized: "Name"), action: String(localized: "Rename"),
								initial: session.title) { name in
						guard let url = session.libraryURL else { return }
						store.relocate(url, parent: url.deletingLastPathComponent(),
										name: name, from: session)
					}
				case .outline:
					OutlineView(entries: session.headings.index.entries) { position in
						session.headings.choose(position)
						session.sheet = nil
					}
				case .jumpToLine:
					JumpToLineView(status: session.status) { offset in
						session.headings.chooseLine(at: offset)
						session.sheet = nil
					}
				case .link:
					MarkdownInsertionView(label: session.linkText, insert: session.insert)
				case .table:
					TableInsertionView(insert: session.insert)
				case .footnote:
					FootnoteInsertionView(insert: session.insert)
				case .language:
					DocumentLanguageView(language: session.details.language, save: session.setLanguage)
				case .wordCount:
					DocumentCountView(store: store, url: session.url, owner: session)
				case .export:
					ExportSheet(store: store, url: session.url, owner: session)
				}
			}
			.editorFailure(session, store: store, inSheet: true)
		}
		.editorFailure(session, store: store, inSheet: false, enabled: !inRender)
	}
}

private extension View {
	func editorFailure(_ session: EditorSession, store: DocumentStore, inSheet: Bool, enabled: Bool = true) -> some View {
		alert(session.title, isPresented: Binding(
			get: { enabled && session.failure != nil && (session.sheet != nil) == inSheet },
			set: { if !$0 { session.failure = nil } }
		)) {
			if session.libraryURL != nil, session.buffer.dirty {
				Button("Save a Copy") { store.saveCopy(session) }
				Button("Cancel", role: .cancel) {}
			} else {
				Button("OK") {}
			}
		} message: {
			Text(session.failure ?? "")
		}
	}
}
