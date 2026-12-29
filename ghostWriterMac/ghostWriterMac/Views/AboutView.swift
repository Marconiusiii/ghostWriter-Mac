import SwiftUI

struct AboutView: View {
	@Environment(\.openWindow) private var openWindow
	@State private var showingAcknowledgments = false
	@AccessibilityFocusState private var headingFocused: Bool
	@Environment(\.controlActiveState) private var state

	var body: some View {
		if #available(macOS 26, *) {
			content.accessibilityDefaultFocus($headingFocused, true)
		} else {
			content
		}
	}

	private var content: some View {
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
					.accessibilityFocused($headingFocused)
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
		.sheet(isPresented: $showingAcknowledgments) {
			AcknowledgmentsView()
		}
		.onChange(of: state, initial: true) { _, state in
			if state == .key { NSApp.keyWindow?.isExcludedFromWindowsMenu = true }
		}
	}

	@ViewBuilder private var actions: some View {
		Button("Acknowledgments") { showingAcknowledgments = true }
			.ghostSecondary()
		Button("Support ghostWriter") { openWindow(id: ApplicationCommands.supportID) }
			.ghostSecondary()
	}
}
