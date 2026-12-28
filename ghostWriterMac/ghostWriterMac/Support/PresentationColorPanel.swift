import SwiftUI

@MainActor final class PresentationColorPanel: NSObject {
	static let shared = PresentationColorPanel()
	private weak var owner: NSWindow?
	private weak var session: PresentationStyleSession?
	private var previousAccessory: NSView?
	private var previousAlpha = false
	private var previousContinuous = false

	func show(_ session: PresentationStyleSession, settings: AppSettings) {
		guard let window = PresentationStyleWindowController.windows.editors[session.original.id]?.window else { return }
		let panel = NSColorPanel.shared
		if panel.isVisible { panel.close() }
		owner = window
		self.session = session
		previousAccessory = panel.accessoryView
		previousAlpha = panel.showsAlpha
		previousContinuous = panel.isContinuous
		panel.showsAlpha = false
		panel.isContinuous = true
		let hex = session.draft[color: session.color]
		session.pendingColor = hex
		panel.color = NSColor(Color(presentationHex: hex))
		let buttons = NSHostingView(rootView: HStack(spacing: GhostSpace.row) {
			Button("Cancel") { panel.close() }
				.ghostSecondary().keyboardShortcut(.cancelAction)
			Button("Choose Color") {
				self.update()
				session.finishColor(accept: true)
				panel.close()
			}
			.ghostPrimary().keyboardShortcut(.defaultAction)
		}
		.padding(GhostSpace.row)
		.ghostTheme(settings))
		buttons.setFrameSize(buttons.fittingSize)
		panel.accessoryView = buttons

		let center = NotificationCenter.default
		center.addObserver(self, selector: #selector(update), name: NSColorPanel.colorDidChangeNotification, object: panel)
		center.addObserver(self, selector: #selector(finish), name: NSWindow.willCloseNotification, object: panel)
		center.addObserver(self, selector: #selector(close), name: NSWindow.willCloseNotification, object: window)
		center.addObserver(self, selector: #selector(mainChanged), name: NSWindow.didBecomeMainNotification, object: nil)
		panel.makeKeyAndOrderFront(nil)
	}

	@objc private func update() {
		guard let rgb = NSColorPanel.shared.color.usingColorSpace(.sRGB) else { return }
		session?.pendingColor = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
			.map { String(format: "%02X", Int((max(0, min(1, $0)) * 255).rounded())) }.joined()
	}

	@objc private func mainChanged(_ notification: Notification) {
		if let window = notification.object as? NSWindow, window !== owner, !(window is NSPanel) {
			close()
		}
	}

	@objc private func close() {
		NSColorPanel.shared.close()
	}

	@objc private func finish() {
		NotificationCenter.default.removeObserver(self)
		session?.finishColor(accept: false)
		session = nil
		owner = nil
		let panel = NSColorPanel.shared
		panel.accessoryView = previousAccessory
		previousAccessory = nil
		panel.showsAlpha = previousAlpha
		panel.isContinuous = previousContinuous
	}
}
