import SwiftUI

struct PowerPointStyleDesigner: View {
	@Bindable var session: PresentationStyleSession

	static func open(_ entry: PresentationStyleFile, store: PresentationStyleStore, settings: AppSettings) {
		guard !entry.builtIn else { return }
		if let editor = PresentationStyleWindowController.windows.editors[entry.id] {
			editor.showWindow(nil)
			return
		}
		let session = PresentationStyleSession(entry, store: store)
		let host = NSHostingController(rootView: PowerPointStyleDesigner(session: session).ghostTheme(settings))
		let controller = PresentationStyleWindowController(session: session, content: host,
			size: NSSize(width: GhostSize.stylerWidth, height: GhostSize.defaultHeight))
		controller.showWindow(nil)
	}

	var body: some View {
		let category = session.category ?? .typography
		VStack(spacing: 0) {
			HSplitView {
				List(PresentationStyleSession.Category.allCases, selection: $session.category) { item in
					Text(item.rawValue).ghostRow()
				}
				.listStyle(.sidebar)
				.ghostList("Categories")
				.frame(minWidth: GhostSize.stylerSidebar, idealWidth: GhostSize.referenceTopicMinimum, maxWidth: GhostSize.list)

				VStack(alignment: .leading, spacing: GhostSpace.section) {
					Text(category.rawValue).ghostHeading()
					switch category {
					case .typography:
						PresentationTypographyView(role: $session.role, type: $session.draft[session.role])
					case .colors:
						PresentationColorsView(style: $session.draft, role: $session.color,
							styleID: session.original.id, invalid: $session.invalidColor)
					case .layout:
						PresentationLayoutView(layout: $session.draft.layout)
					}
				}
				.padding(GhostSpace.section)
				.frame(minWidth: GhostSize.presentationControls, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
				.background(GhostPalette.panel)
				PresentationPreviewView(style: session.draft)
			}
			.frame(minHeight: GhostSize.presentationHeight)
			Divider()
			PresentationAccessibilityStatusBar(status: session.status)
		}
		.disabled(session.saving)
		.foregroundStyle(GhostPalette.text)
		.background(GhostPalette.page)
		.onChange(of: session.changed) { _, changed in
			PresentationStyleWindowController.windows.editors[session.original.id]?.window?.isDocumentEdited = changed
		}
	}
}
