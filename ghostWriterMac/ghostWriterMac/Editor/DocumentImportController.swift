import SwiftUI

@MainActor @Observable final class DocumentImportController: NSObject, NSWindowDelegate {
	enum Destination { case library, folder }

	unowned let editors: EditorWindowManager
	private let showLibrary: () -> Void
	private(set) var sources: [URL] = []
	var destination: Destination
	var folder: URL
	var includeImages = true
	private(set) var completed = 0
	private(set) var currentFile = ""
	private(set) var running = false
	private(set) var cancelling = false

	@ObservationIgnored private var window: NSWindow?
	@ObservationIgnored private var worker: Task<Void, Never>?
	@ObservationIgnored private var completion: (() -> Void)?
	@ObservationIgnored private var result: DocumentImporter.Report?

	init(editors: EditorWindowManager, showLibrary: @escaping () -> Void) {
		self.editors = editors
		self.showLibrary = showLibrary
		folder = editors.store.directory
		destination = editors.store.working || editors.store.disconnected ? .folder : .library
	}

	func start(completion: @escaping () -> Void) {
		self.completion = completion
		let parent = NSApp.keyWindow
		guard parent?.attachedSheet == nil, parent?.sheetParent == nil else { finish(); return }
		sources = ExternalDocumentController.chooseImports()
		guard !sources.isEmpty else { finish(); return }
		let host = NSHostingController(rootView: DocumentImportView(controller: self).ghostTheme(editors.settings))
		let sheet = NSWindow(contentViewController: host)
		sheet.title = String(localized: "Import")
		sheet.styleMask = [.titled, .closable]
		sheet.setContentSize(host.view.fittingSize)
		sheet.isReleasedWhenClosed = false
		sheet.delegate = self
		window = sheet
		if let parent, parent.isVisible {
			parent.beginSheet(sheet) { [weak self] _ in self?.complete() }
		} else {
			sheet.center()
			sheet.makeKeyAndOrderFront(nil)
		}
	}

	func windowShouldClose(_ sender: NSWindow) -> Bool {
		cancel()
		return false
	}

	func cancel() {
		if running {
			cancelling = true
			worker?.cancel()
		} else {
			finish()
		}
	}

	func submit() {
		guard let window, worker == nil else { return }
		worker = Task {
			defer { worker = nil }
			do {
				if destination == .folder {
					guard let selected = try await chooseFolder(in: window) else { return }
					folder = selected
				}
				try await run(in: window)
			} catch {
				running = false
				cancelling = false
				let alert = NSAlert()
				alert.messageText = String(localized: "Could not import documents.")
				alert.informativeText = error.localizedDescription
				_ = await alert.beginSheetModal(for: window)
			}
		}
	}

	private func chooseFolder(in window: NSWindow) async throws -> URL? {
		let panel = NSOpenPanel()
		panel.title = String(localized: "Choose Import Folder")
		panel.message = String(localized: "Choose a destination folder to add to File Access.")
		panel.prompt = String(localized: "Allow Read and Write Access")
		panel.canChooseDirectories = true
		panel.canChooseFiles = false
		panel.canCreateDirectories = true
		guard await panel.beginSheetModal(for: window) == .OK, let selected = panel.url else { return nil }
		defer { selected.stopAccessingSecurityScopedResource() }
		let directory = selected.resolvingSymlinksInPath().standardizedFileURL
		if editors.store.containsLibraryFile(directory) {
			guard editors.store.directories.contains(directory) else { throw LibraryError.invalidLocation }
			destination = .library
			return directory
		}
		let folders = editors.settings.projectFolders
		if folders.writeAccess(in: directory) == nil {
			try await folders.add(selected)
		}
		return directory
	}

	private func run(in window: NSWindow) async throws {
		let settings = editors.settings
		let store = editors.store
		currentFile = sources[0].lastPathComponent
		running = true
		let progress: (Int, URL) -> Void = { [self] index, url in
			completed = index
			currentFile = url.lastPathComponent
		}
		let review: DocumentImporter.Review = { source, resources in
			guard !Task.isCancelled else { return nil }
			return await MissingResourcesView.reviewImport(resources, source: source, window: window, settings: settings)
		}
		let report: DocumentImporter.Report
		switch destination {
		case .library:
			report = try await store.importDocuments(sources, into: folder, settings: settings,
				includeImages: includeImages, progress: progress, review: review)
		case .folder:
			let folders = settings.projectFolders
			guard let access = folders.writeAccess(in: folder)
			else { throw ProjectFolder.Failure.unavailable }
			defer { withExtendedLifetime(access) {} }
			report = await DocumentImporter.run(sources, destination: folder, settings: settings,
				includeImages: includeImages, progress: progress, review: review,
				canWrite: { folders.folders.contains(access.current) })
		}
		running = false
		cancelling = false
		result = report
		if sources.count == 1 && report.failures.isEmpty && report.notices.isEmpty {
			finish()
		} else {
			let name = destination == .library ? store.folderName(folder) : folder.path
			let view = DocumentImportResultView(report: report, total: sources.count, destination: name) { [weak self] in
				self?.finish()
			}
			let host = NSHostingController(rootView: view.ghostTheme(settings))
			window.contentViewController = host
			window.setContentSize(host.view.fittingSize)
		}
	}

	private func finish() {
		window?.delegate = nil
		if let sheet = window, let parent = sheet.sheetParent {
			parent.endSheet(sheet)
		} else {
			window?.orderOut(nil)
			complete()
		}
	}

	private func complete() {
		guard let completion else { return }
		self.completion = nil
		window = nil
		for source in sources { source.stopAccessingSecurityScopedResource() }
		completion()
		guard let report = result, let first = report.imported.first else { return }
		if sources.count == 1 {
			if destination == .library {
				editors.store.open(first)
			} else if let access = editors.settings.projectFolders.writeAccess(for: first) {
				withExtendedLifetime(access) { editors.openFiles([first], fromProject: true) }
			} else {
				ExternalDocumentController.report([ProjectFolder.Failure.unavailable.localizedDescription])
			}
		} else if destination == .library {
			showLibrary()
		}
	}
}
