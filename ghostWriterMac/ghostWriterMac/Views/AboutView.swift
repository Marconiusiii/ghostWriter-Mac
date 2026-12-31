import SwiftUI

@MainActor enum AboutPanel {
	private static var panel: NSPanel?

	static func show(settings: AppSettings, openWindow: OpenWindowAction) {
		if let panel, panel.isVisible {
			panel.makeKeyAndOrderFront(nil)
			return
		}
		// Use the app scene's window action from the standalone AppKit host.
		let host = NSHostingController(rootView: AboutView(openWindow: openWindow).ghostTheme(settings))
		let dialog = NSPanel(contentRect: NSRect(origin: .zero, size: host.view.fittingSize),
			styleMask: [.titled, .closable], backing: .buffered, defer: false)
		dialog.title = String(localized: "About ghostWriter Markdown")
		dialog.contentViewController = host
		dialog.setAccessibilitySubrole(.dialog)
		dialog.isExcludedFromWindowsMenu = true
		dialog.tabbingMode = .disallowed
		dialog.isReleasedWhenClosed = false
		dialog.center()
		panel = dialog
		dialog.makeKeyAndOrderFront(nil)
	}
}

private struct AboutView: View {
	let openWindow: OpenWindowAction

	var body: some View {
		let bundle = Bundle.main
		let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "ghostWriter Markdown"
		return VStack(spacing: GhostSpace.section) {
			Image(decorative: "AboutHeader")
				.resizable()
				.scaledToFit()
			Image(nsImage: NSApp.applicationIconImage)
				.resizable()
				.scaledToFit()
				.frame(width: GhostSize.aboutIcon, height: GhostSize.aboutIcon)
				.accessibilityHidden(true)
			VStack(spacing: GhostSpace.small) {
				Text(verbatim: name).ghostHeading()
				if let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
					let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String {
					Text("Version \(version) (\(build))")
				}
				if let copyright = bundle.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String {
					Text(verbatim: copyright)
						.font(GhostType.detail)
						.foregroundStyle(GhostPalette.secondary)
				}
			}
			ViewThatFits(in: .horizontal) {
				HStack(spacing: GhostSpace.row) { actions }
				VStack(spacing: GhostSpace.row) { actions }
			}
		}
		.multilineTextAlignment(.center)
		.ghostInfoWindow()
	}

	@ViewBuilder private var actions: some View {
		Button("Acknowledgments") { openWindow(id: ApplicationCommands.acknowledgmentsID) }
			.ghostSecondary()
		Button("Support ghostWriter") { openWindow(id: ApplicationCommands.supportID) }
			.ghostSecondary()
	}
}
