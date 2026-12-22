import SwiftUI

@main struct GhostWriterMacApp: App {
	@NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

	var body: some Scene {
		Window("ghostWriter Markdown", id: "library") {
			ContentView(store: delegate.editors.store)
				.ghostTheme(delegate.editors.settings)
		}
		.defaultSize(width: GhostSize.libraryWidth, height: GhostSize.defaultHeight)
		.commands {
			ApplicationCommands(settings: delegate.editors.settings)
			FileCommands(editors: delegate.editors)
			WindowCommands()
			EditorCommands(editors: delegate.editors)
			SidebarCommands()
			InsertionCommands(editors: delegate.editors)
			ToolsCommands(editors: delegate.editors)
			ViewCommands(settings: delegate.editors.settings, editors: delegate.editors)
		}

		Window("About ghostWriter Markdown", id: ApplicationCommands.aboutID) {
			AboutView().ghostTheme(delegate.editors.settings)
		}
		.windowStyle(.hiddenTitleBar)
		.windowResizability(.contentSize)
		.commandsRemoved()

		Window("Support ghostWriter", id: ApplicationCommands.supportID) {
			SupportView(store: delegate.support).ghostTheme(delegate.editors.settings)
		}
		.windowResizability(.contentSize)
		.commandsRemoved()

		Window("PowerPoint Style Designer", id: PowerPointStyleDesigner.windowID) {
			PowerPointStyleDesigner(store: delegate.editors.settings.presentationStyles)
				.ghostTheme(delegate.editors.settings)
		}
		.windowResizability(.contentMinSize)
		.defaultSize(width: GhostSize.referenceWidth, height: GhostSize.defaultHeight)

		Settings {
			SettingsView(store: delegate.editors.store).ghostTheme(delegate.editors.settings)
		}
	}
}

// Both SwiftUI commands and the AppKit editor menu open this same window.
@MainActor final class MarkdownReferenceWindow {
	private static var controller: NSWindowController?

	static func show(settings: AppSettings) {
		if let window = controller?.window {
			if window.isMiniaturized { window.deminiaturize(nil) }
			window.makeKeyAndOrderFront(nil)
			return
		}
		let host = NSHostingController(rootView: MarkdownReferenceView().ghostTheme(settings))
		let window = NSWindow(contentViewController: host)
		window.title = "Markdown Reference"
		window.tabbingMode = .disallowed
		window.isReleasedWhenClosed = false
		window.setContentSize(NSSize(width: GhostSize.referenceWidth, height: GhostSize.referenceHeight))
		window.center()
		controller = NSWindowController(window: window)
		window.makeKeyAndOrderFront(nil)
	}
}

final class AppDelegate: NSObject, NSApplicationDelegate {
	let support = SupportStore()
	lazy var editors = EditorWindowManager(store: DocumentStore(), settings: AppSettings())

	func application(_ application: NSApplication, open urls: [URL]) {
		editors.openFiles(urls)
	}

	func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

	func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
		let sessions = editors.store.editorSessions.all
		if !sessions.contains(where: { $0.libraryURL == nil && $0.buffer.dirty }) {
			return editors.store.saveAll() ? .terminateNow : .terminateCancel
		}
		Task { @MainActor in
			let ready = await editors.prepareToQuit()
			sender.reply(toApplicationShouldTerminate: ready)
		}
		return .terminateLater
	}
}
