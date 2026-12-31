import SwiftUI

struct PresentationStylePreviewWindow: View {
	let entry: PresentationStyleFile
	let store: PresentationStyleStore
	@Environment(AppSettings.self) private var settings
	@State private var request: NewPresentationStyleView.Request?
	private static var controllers = [String: NSWindowController]()

	static func show(_ entry: PresentationStyleFile, store: PresentationStyleStore, settings: AppSettings) {
		if let existing = controllers[entry.id] {
			existing.showWindow(nil)
			return
		}
		let view = Self(entry: entry, store: store).ghostTheme(settings)
		let window = NSWindow(contentViewController: NSHostingController(rootView: view))
		window.title = String(localized: "\(entry.name) — Style Preview")
		window.tabbingMode = .disallowed
		window.isReleasedWhenClosed = false
		window.setContentSize(NSSize(width: GhostSize.libraryWidth, height: GhostSize.defaultHeight))
		window.center()
		let controller = NSWindowController(window: window)
		controllers[entry.id] = controller
		controller.showWindow(nil)
	}

	static func close(_ id: String) {
		controllers.removeValue(forKey: id)?.close()
	}

	static func closeAll() {
		for key in Array(controllers.keys) { close(key) }
	}

	var body: some View {
		VStack(spacing: GhostSpace.section) {
			PresentationPreviewView(style: store.entries.first(where: { $0.id == entry.id })?.style ?? entry.style)
			Button("Duplicate Style…") {
				request = .init(mode: .duplicate, source: entry, root: store.root)
			}
			.ghostSecondary()
		}
		.padding(GhostSpace.section)
		.frame(minHeight: GhostSize.presentationHeight)
		.onDisappear { Self.controllers[entry.id] = nil }
		.sheet(item: $request) { action in
			NewPresentationStyleView(request: action, store: store) { created in
				PowerPointStyleDesigner.open(created, store: store, settings: settings)
			}
		}
	}
}
