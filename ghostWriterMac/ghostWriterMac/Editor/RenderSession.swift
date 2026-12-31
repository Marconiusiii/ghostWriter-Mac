import Foundation
import Observation

@MainActor @Observable final class RenderSession {
	struct Page {
		let id = UUID()
		let html: String
		let live: Bool
		let links: [String: String]
	}

	enum AccessChoice { case retry, skip, cancel }
	@ObservationIgnored var recoverImages: ((Set<String>, String) async throws -> DocumentAssets.Images?)?
	@ObservationIgnored var requestAccess: ((String) async -> AccessChoice)?
	@ObservationIgnored private var lastWebsiteRoot: URL?
	@ObservationIgnored private var lastFolders: [ProjectFolder] = []
	private(set) var requestingAccess = false

	private(set) var page: Page?
	private(set) var attached = false
	var isShowing: Bool { attached && page != nil }
	var error: String?
	@ObservationIgnored var presentWindow: (() -> Void)?
	@ObservationIgnored private var task: Task<Void, Never>?

	@ObservationIgnored private var update: Task<Void, Never>?
	@ObservationIgnored private var lastSource: String?
	@ObservationIgnored private var lastFile: URL?
	@ObservationIgnored private var lastStyle: DocumentStyle?
	@ObservationIgnored private var lastLanguage: String?
	@ObservationIgnored private weak var settings: AppSettings?
	@ObservationIgnored private var fontSize: CGFloat = 0

	private func projectChanged(_ session: EditorSession, settings: AppSettings) -> Bool {
		lastFolders != settings.projectFolders.folders ||
			lastWebsiteRoot != settings.websiteRoots.root(for: session.externalURL)
	}

	func sourceChanged(_ session: EditorSession) {
		lastFile = nil
		lastSource = nil
		lastFolders = []
		lastWebsiteRoot = nil
		scheduleUpdate(session)
	}

	func cancelUpdate() {
		update?.cancel()
		update = nil
	}

	func scheduleUpdate(_ session: EditorSession) {
		guard attached, settings?.liveRendering == true, isShowing || task != nil else { return }
		cancelUpdate()
		update = Task { [weak self, weak session] in
			do { try await Task.sleep(for: .milliseconds(400)) }
			catch { return }
			// An edit during Command+R must not cancel presentation of the window.
			await self?.task?.value
			guard !Task.isCancelled, let self, let session, !session.closed,
					isShowing, session.sheet == nil, let settings,
					settings.liveRendering else { return }
			// Selection changes also schedule autosave. Only parse changed content.
			let text = session.buffer.readText?() ?? session.buffer.text
			guard text != lastSource || lastFile != session.url ||
				lastLanguage != DocumentLanguage.resolvedTag(session.details.language) ||
				(session.externalURL != nil && projectChanged(session, settings: settings)) else { return }
			await generate(text, session: session, settings: settings,
							fontSize: fontSize, explicit: false, live: true)
		}
	}

	// Keep the page and its reading position while another tab uses the window.
	func suspendPreview() {
		attached = false
		cancelUpdate()
		task?.cancel()
		task = nil
	}

	func followTab(_ session: EditorSession, settings: AppSettings,
					fontSize: CGFloat) {
		guard settings.liveRendering, !session.closed else { return }
		attached = true
		let details = session.details
		let style = settings.currentStyle(details.style ?? settings.defaultStyle)
		let text = session.buffer.readText?() ?? session.buffer.text
		if page != nil, lastFile == session.url, lastSource == text,
			(session.externalURL == nil || !projectChanged(session, settings: settings)),
			lastLanguage == DocumentLanguage.resolvedTag(details.language),
			lastStyle == style, style.choice != .custom, self.fontSize == fontSize { return }
		render(session, settings: settings, fontSize: fontSize, explicit: false)
	}

	// A manual split retains each tab's most recent snapshot until Command+R.
	func openSplit(_ session: EditorSession, settings: AppSettings,
					fontSize: CGFloat) {
		guard !session.closed, !attached else { return }
		if settings.liveRendering {
			followTab(session, settings: settings, fontSize: fontSize)
		} else if page != nil {
			attached = true
		} else {
			render(session, settings: settings, fontSize: fontSize, explicit: false)
		}
	}

	func closePreview() {
		suspendPreview()
		lastFolders = []
		lastWebsiteRoot = nil
		lastSource = nil
		lastFile = nil
		lastStyle = nil
		lastLanguage = nil
		settings = nil
		page = nil
		error = nil
	}

	func render(_ session: EditorSession, settings: AppSettings,
				fontSize: CGFloat, explicit: Bool = true, allowRequest: Bool = true, selected: DocumentAssets.Images = [:], allowRecovery: Bool = true) {
		guard !session.closed, session.sheet == nil else { return }
		attached = true
		cancelUpdate()
		task?.cancel()
		self.settings = settings
		self.fontSize = fontSize
		error = nil
		let text = session.buffer.readText?() ?? session.buffer.text
		task = Task { [weak self, weak session] in
			guard let self, let session, !Task.isCancelled else { return }
			await generate(text, session: session, settings: settings,
							fontSize: fontSize, explicit: explicit, live: false, allowRequest: allowRequest, selected: selected, allowRecovery: allowRecovery)
			if !Task.isCancelled { task = nil }
		}
	}

	private func generate(_ text: String, session: EditorSession,
							settings: AppSettings, fontSize: CGFloat, explicit: Bool, live: Bool, allowRequest: Bool = false, selected: DocumentAssets.Images = [:], allowRecovery: Bool = false) async {
		let file = session.url
		let details = session.details
		let selection = settings.currentStyle(details.style ?? settings.defaultStyle)
		let title = session.title
		let language = DocumentLanguage.resolvedTag(details.language)
		let external = session.externalURL
		let websiteRoot = settings.websiteRoots.root(for: external)
		let folders = external == nil ? [] : settings.projectFolders.folders
		let worker = Task.detached(priority: .userInitiated) {
			var style = selection
			let css = try style.resolve()
			try Task.checkCancellation()
			let resources = file.map { ProjectRenderResources(document: $0, folders: folders, websiteRoot: websiteRoot, library: external == nil, selected: selected) }
			let body = MarkdownRenderer.html(from: text, title: title,
				sourceDirectory: file?.deletingLastPathComponent(), embedLocalImages: true, project: resources)
			try Task.checkCancellation()
			let html = HTMLTemplate.document(title: title, language: language, body: body,
											baseFontPointSize: fontSize, baseStyle: css)
			return (html, style, resources?.links ?? [:], resources?.needsAccess, resources?.renewed ?? [:], resources?.missing ?? [])
		}
		do {
			let (html, renewed, links, missing, bookmarks, unavailable) = try await withTaskCancellationHandler {
				try await worker.value
			} onCancel: { worker.cancel() }
			guard !Task.isCancelled, !session.closed, file == session.url,
					!live || (settings.liveRendering && isShowing && session.sheet == nil) else { return }
			var skipped = false
			if external != nil {
				guard folders == settings.projectFolders.folders, websiteRoot == settings.websiteRoots.root(for: external) else {
					render(session, settings: settings, fontSize: fontSize, explicit: explicit, allowRequest: allowRequest)
					return
				}
				if explicit, allowRequest, let missing, let requestAccess {
					requestingAccess = true
					let choice = await requestAccess(missing)
					requestingAccess = false
					guard !Task.isCancelled, !session.closed, file == session.url else { return }
					switch choice {
					case .retry:
						render(session, settings: settings, fontSize: fontSize, explicit: true, allowRequest: false)
						return
					case .skip: skipped = true
					case .cancel:
						if page == nil { attached = false }
						return
					}
				}
				settings.projectFolders.renew(bookmarks, from: folders)
				lastFolders = settings.projectFolders.folders
				lastWebsiteRoot = websiteRoot
			}
			if explicit, allowRecovery, !skipped, !unavailable.isEmpty, let recoverImages {
				requestingAccess = true
				defer { requestingAccess = false }
				let found = try await recoverImages(unavailable, text)
				guard !Task.isCancelled, !session.closed, file == session.url else { return }
				guard let found else {
					if page == nil { attached = false }
					return
				}
				if !found.isEmpty || session.buffer.currentText != text {
					render(session, settings: settings, fontSize: fontSize, explicit: true,
						allowRequest: false, selected: found, allowRecovery: false)
					return
				}
			}
			// A default or override may have changed during a long parse.
			let current = session.details.style
			guard settings.currentStyle(current ?? settings.defaultStyle) == selection else {
				if live { return }
				render(session, settings: settings, fontSize: fontSize, explicit: explicit, allowRequest: allowRequest)
				return
			}
			if renewed != selection {
				if current == nil {
					settings.defaultStyle = renewed
				} else {
					session.setStyle(renewed)
				}
			}
			lastSource = text
			lastFile = file
			lastStyle = renewed
			lastLanguage = language
			page = Page(html: html, live: live || (!explicit && page != nil), links: links)
			if explicit { presentWindow?() }
			if explicit && settings.renderSound { await RenderSound.shared.play() }
		} catch {
			// A failed background refresh keeps the last page. Command+R reports errors.
			guard !live, !Task.isCancelled, session.url == file else { return }
			self.error = error.localizedDescription
		}
	}
}
