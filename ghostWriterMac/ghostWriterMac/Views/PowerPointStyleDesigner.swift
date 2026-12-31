import SwiftUI

struct PowerPointStyleDesigner: View {
	@Bindable var session: PresentationStyleSession

	static func open(_ entry: PresentationStyleFile, store: PresentationStyleStore, settings: AppSettings,
		isNew: Bool = false, onCreated: (() -> Void)? = nil) {
		guard !entry.builtIn else { return }
		if let editor = PresentationStyleWindowController.windows.editors[entry.id] {
			editor.showWindow(nil)
			return
		}
		let session = PresentationStyleSession(entry, store: store, isNew: isNew)
		let host = NSHostingController(rootView: PowerPointStyleDesigner(session: session).ghostTheme(settings))
		let controller = PresentationStyleWindowController(session: session, content: host,
			size: NSSize(width: GhostSize.stylerWidth, height: GhostSize.defaultHeight))
		controller.onCreated = onCreated
		controller.showWindow(nil)
	}

	private var controller: PresentationStyleWindowController? {
		PresentationStyleWindowController.windows.editors[session.original.id]
	}

	var body: some View {
		let category = session.category ?? .typography
		VStack(spacing: 0) {
			HSplitView {
				List(PresentationStyleSession.Category.allCases, selection: $session.category) { item in
					Text(NSLocalizedString(item.rawValue, comment: "")).ghostRow()
				}
				.listStyle(.sidebar)
				.ghostList("Categories")
				.frame(minWidth: GhostSize.stylerSidebar, idealWidth: GhostSize.referenceTopicMinimum, maxWidth: GhostSize.list)

				VStack(alignment: .leading, spacing: GhostSpace.section) {
					Text(NSLocalizedString(category.rawValue, comment: "")).ghostHeading()
					switch category {
					case .typography:
						PresentationTypographyView(role: $session.role, type: $session.draft[session.role])
					case .colors:
						PresentationColorsView(session: session)
					case .layout:
						PresentationLayoutView(layout: $session.draft.layout)
					}
				}
				.padding(GhostSpace.section)
				.frame(minWidth: GhostSize.presentationControls, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
				.background(GhostPalette.panel)
				PresentationPreviewView(style: session.preview)
			}
			.frame(minHeight: GhostSize.presentationHeight)
			Divider()
			PresentationAccessibilityStatusBar(status: session.status)
			Divider()
			HStack(spacing: GhostSpace.row) {
				Button("Restore Defaults", action: session.restoreDefaults).ghostSecondary()
				Spacer()
				Button("Cancel") { controller?.cancel() }.ghostSecondary()
				Button("Save") { controller?.save(closeAfterSaving: true) }
					.ghostPrimary()
					.disabled(session.invalidColor)
			}
			.padding(GhostSpace.section)
		}
		.disabled(session.saving || session.pendingColor != nil)
		.foregroundStyle(GhostPalette.text)
		.background(GhostPalette.page)
		.navigationTitle(session.title)
		.onChange(of: session.changed) { _, changed in
			controller?.window?.isDocumentEdited = changed
		}
	}
}
