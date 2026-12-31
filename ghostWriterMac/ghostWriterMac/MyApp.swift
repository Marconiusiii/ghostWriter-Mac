import SwiftUI

@main struct GhostWriterMacApp: App {
	@NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

	var body: some Scene {
		Window("ghostWriter Markdown", id: "library") {
			ContentView(store: delegate.editors.store)
				.ghostTheme(delegate.editors.settings)
		}
		.defaultSize(width: GhostSize.libraryWidth, height: GhostSize.defaultHeight)
		.windowToolbarStyle(.expanded)
		.commands {
			ApplicationCommands(editors: delegate.editors)
			FileCommands(editors: delegate.editors)
			WindowCommands()
			EditorCommands(editors: delegate.editors)
			SidebarCommands()
			InsertionCommands(editors: delegate.editors)
			ToolsCommands(editors: delegate.editors)
			ViewCommands(settings: delegate.editors.settings, editors: delegate.editors)
		}

		Window("Acknowledgments", id: ApplicationCommands.acknowledgmentsID) {
			AcknowledgmentsView().ghostTheme(delegate.editors.settings)
		}
		.windowStyle(.titleBar)
		.windowResizability(.contentSize)
		.commandsRemoved()

		Window("Support ghostWriter", id: ApplicationCommands.supportID) {
			SupportView(store: delegate.support).ghostTheme(delegate.editors.settings)
		}
		.windowResizability(.contentSize)
		.commandsRemoved()

		Settings {
			SettingsView(store: delegate.editors.store).ghostTheme(delegate.editors.settings)
		}
	}
}

@MainActor final class StylerWindow {
	private static var controller: NSWindowController?

	static func show(library: DocumentStore, settings: AppSettings) {
		if let window = controller?.window {
			if window.isMiniaturized { window.deminiaturize(nil) }
			window.makeKeyAndOrderFront(nil)
			return
		}
		let host = NSHostingController(rootView: StylerLibraryView(library: library).ghostTheme(settings))
		let window = NSWindow(contentViewController: host)
		window.title = String(localized: "Styler")
		window.tabbingMode = .disallowed
		window.isReleasedWhenClosed = false
		window.setContentSize(NSSize(width: GhostSize.referenceWidth, height: GhostSize.defaultHeight))
		window.center()
		controller = NSWindowController(window: window)
		window.makeKeyAndOrderFront(nil)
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
		window.title = String(localized: "Markdown Reference")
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
	lazy var editors: EditorWindowManager = {
		let store = DocumentStore()
		store.presentationStyles.beforeSwitch = {
			guard await PresentationStyleWindowController.closeEditors() else { return false }
			PresentationStylePreviewWindow.closeAll()
			return true
		}
		let settings = AppSettings()
		store.attachStylesheets(settings.stylesheetLibrary)
		return EditorWindowManager(store: store, settings: settings)
	}()

	func applicationDidBecomeActive(_ notification: Notification) {
		Task { await editors.settings.stylesheetLibrary.refresh() }
	}

	func application(_ application: NSApplication, open urls: [URL]) {
		editors.openFiles(urls)
	}

	func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

	func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
		let sessions = editors.store.editorSessions.all
		if PresentationStyleWindowController.windows.editors.isEmpty && !sessions.contains(where: { $0.libraryURL == nil && $0.buffer.dirty }) {
			return editors.store.saveAll() ? .terminateNow : .terminateCancel
		}
		Task { @MainActor in
			guard await PresentationStyleWindowController.closeEditors() else {
				sender.reply(toApplicationShouldTerminate: false)
				return
			}
			let ready = await editors.prepareToQuit()
			sender.reply(toApplicationShouldTerminate: ready)
		}
		return .terminateLater
	}
}
