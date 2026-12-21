import Foundation

enum EditorSessionChecks {
	@MainActor static func run(storage: DocumentStorage, defaults: UserDefaults) async throws {
		try checkEquivalentPaths(storage.root, defaults: defaults)
		let settings = AppSettings(defaults: defaults)
		try OutlineNavigationChecks.run()
		try MarkdownInsertionChecks.run(defaults: defaults)
		try await MarkdownTypingAnnouncementChecks.run(defaults: defaults)
		try verify(settings.documentOpening == .windows)
		settings.documentOpening = .tabs
		try verify(AppSettings(defaults: defaults).documentOpening == .tabs)

		let store = DocumentStore(storage: storage, defaults: defaults)
		store.create("Manuscript", parent: storage.root, folder: true)
		let parent = store.directory
		store.create("Preface", parent: parent, folder: false)
		let first = store.selected!
		store.sheetDismissed()
		let preface = store.session(for: first)!
		try await DocumentStatusChecks.run(defaults: defaults, buffer: preface.buffer)
		var requested: DocumentOpeningPreference?
		store.presentEditor = { _, mode in requested = mode }
		preface.sheet = .document
		store.create("Chapter", parent: parent, folder: false, from: preface)
		try verify(store.sessions.count == 1)
		store.sheetDismissed(from: preface)
		try verify(requested == nil && store.sessions.count == 2)
		let chapter = store.sessions.last!
		try verify(chapter !== preface && store.selected == first)
		store.select(chapter.url)
		store.search = "Chapter"
		try verify(store.open(first, in: .windows) === preface)
		try verify(requested == .windows && store.sessions.count == 2)
		try verify(store.selected == chapter.url && store.search == "Chapter" && store.directory == parent)

		preface.buffer.text = "How this journey began"
		preface.buffer.selection = NSRange(location: 4, length: 0)
		chapter.buffer.text = "The ferry crossed the bay."
		chapter.buffer.selection = NSRange(location: 10, length: 0)
		preface.buffer.dirty = true
		chapter.buffer.dirty = true
		preface.changed()
		chapter.changed()
		store.navigate(.all)
		store.select(nil)
		try verify(store.sessions.count == 2 && preface.buffer.dirty && chapter.buffer.dirty)
		try await Task.sleep(for: .milliseconds(850))
		let savedFirst = try String(contentsOf: first, encoding: .utf8)
		let savedSecond = try String(contentsOf: chapter.url!, encoding: .utf8)
		try verify(savedFirst == preface.buffer.text && savedSecond == chapter.buffer.text)
		try await checkRendering(preface, chapter, settings: settings, defaults: defaults)
		store.relocate(parent, parent: storage.root, name: "Draft")
		try verify(preface.url?.deletingLastPathComponent().lastPathComponent == "Draft")
		try verify(chapter.url?.deletingLastPathComponent().lastPathComponent == "Draft")
		try verify(store.open(chapter.url!) === chapter && store.sessions.count == 2)
		guard let moved = chapter.url else { throw CheckFailure() }
		store.finish(chapter)
		let reopened = store.open(moved)!
		try verify(reopened !== chapter && reopened.buffer.position == 10 && preface.buffer.position == 4)

		let otherVersion = "Another author's preface"
		try otherVersion.write(to: preface.url!, atomically: true, encoding: .utf8)
		preface.buffer.dirty = true
		reopened.buffer.text = "The evening ferry crossed the bay."
		reopened.buffer.dirty = true
		try verify(!store.saveAll())
		try verify(preface.failure != nil && preface.buffer.dirty && !reopened.buffer.dirty)
		let draft = moved.deletingLastPathComponent()
		store.discard(draft)
		try verify(store.sessions.count == 2 && FileManager.default.fileExists(atPath: draft.path))
		store.saveCopy(preface)
		try verify(store.saveAll())
		store.discard(draft)
		try verify(reopened.closed && !preface.closed && store.sessions.count == 1)
		print("Independent sessions, duplicate opens, Library creation, folder changes and quit protection passed")
	}

	@MainActor private static func checkEquivalentPaths(_ root: URL, defaults: UserDefaults) throws {
		let path = root.standardizedFileURL.path
		let alternate = URL(fileURLWithPath: path.hasPrefix("/var/") || path.hasPrefix("/tmp/")
			? "/private" + path : path, isDirectory: true)
		let raw = alternate.appendingPathComponent(".equivalent/Missing", isDirectory: true)
		let storage = DocumentStorage(root: raw)
		try storage.prepare()
		let folder = try storage.create("Archive", in: raw, folder: true)
		let original = try storage.create("Story", in: raw, folder: false)
		let store = DocumentStore(storage: storage, defaults: defaults)
		try verify(store.folders.map(\.id) == [folder])
		let alias = raw.appendingPathComponent("Story.md")
		guard let session = store.open(original) else { throw CheckFailure() }
		try verify(store.open(alias) === session)
		store.metadata.togglePin(alias)
		let latest = "Last line 👻\n\n"
		session.buffer.readText = { latest }
		session.buffer.selection = NSRange(location: latest.utf16.count, length: 0)
		session.buffer.dirty = true
		session.changed()
		guard let target = store.relocate(alias, parent: raw.appendingPathComponent("Archive", isDirectory: true),
											name: "Moved") else { throw CheckFailure() }
		try verify(try String(contentsOf: target, encoding: .utf8) == latest)
		try verify(session.url == target && !session.buffer.dirty && store.metadata.details(for: target).pinned)
		store.finish(session)
		store.navigate(.folder(raw.appendingPathComponent("Archive", isDirectory: true)))
		try verify(store.visible == [target] && store.open(target)?.buffer.position == latest.count)
		print("Equivalent Library paths, pending edits, folder visibility, pin and cursor passed")
	}

	@MainActor private static func checkRendering(_ first: EditorSession, _ second: EditorSession,
													settings: AppSettings,
													defaults: UserDefaults) async throws {
		try verify(!settings.liveRendering)
		try verify(settings.renderLocation == .window)
		settings.renderLocation = .split
		try verify(AppSettings(defaults: defaults).renderLocation == .split)
		settings.renderLocation = .window
		try verify(AppSettings(defaults: defaults).renderLocation == .window)
		settings.renderSound = false
		let selection = first.buffer.selection
		let originals = [(first, first.buffer.text), (second, second.buffer.text)]
		var presentations = 0
		first.render.presentWindow = { presentations += 1 }
		second.render.presentWindow = { presentations += 1 }
		func open(_ session: EditorSession) {
			session.render.render(session, settings: settings, fontSize: 16)
		}
		func edit(_ session: EditorSession, _ source: String) {
			session.buffer.readText = { source }
			session.buffer.dirty = true
			session.changed()
		}
		func waitForPage(_ session: EditorSession, containing text: String) async throws {
			for _ in 0..<200 {
				if session.render.page?.html.contains(text) == true { return }
				try await Task.sleep(for: .milliseconds(10))
			}
			throw CheckFailure()
		}

		open(first)
		try await waitForPage(first, containing: first.buffer.text)
		let original = first.render.page?.id
		edit(first, "Manual only")
		try await Task.sleep(for: .milliseconds(550))
		try verify(first.render.page?.id == original)
		settings.liveRendering = true
		try verify(AppSettings(defaults: defaults).liveRendering)
		open(second)
		edit(second, "Chapter update")
		for index in 0..<30 { edit(first, "Revision \(index)") }
		try await Task.sleep(for: .milliseconds(150))
		try verify(first.render.page?.id == original)
		edit(first, "# Latest revision")
		try await waitForPage(first, containing: "<h1>Latest revision</h1>")
		try await waitForPage(second, containing: "Chapter update")
		try verify(first.render.page?.live == true && second.render.page?.live == true)
		try verify(first.buffer.selection == selection && presentations == 2)

		let cached = second.render.page?.id
		second.render.suspendPreview()
		try verify(!second.render.isShowing)
		second.render.followTab(second, settings: settings, fontSize: 16)
		try verify(second.render.isShowing && second.render.page?.id == cached)
		edit(second, "Edited just before leaving")
		second.render.suspendPreview()
		try await Task.sleep(for: .milliseconds(450))
		try verify(second.render.page?.id == cached)
		second.render.followTab(second, settings: settings, fontSize: 16)
		try await waitForPage(second, containing: "Edited just before leaving")
		second.render.closePreview()
		second.render.followTab(second, settings: settings, fontSize: 16)
		second.render.suspendPreview()
		try await Task.sleep(for: .milliseconds(100))
		try verify(second.render.page == nil)
		second.render.followTab(second, settings: settings, fontSize: 16)
		try await waitForPage(second, containing: "Edited just before leaving")
		try verify(presentations == 2 && first.buffer.selection == selection)

		edit(first, "Manual refresh")
		open(first)
		try await waitForPage(first, containing: "Manual refresh")
		let manual = first.render.page?.id
		first.changed()
		edit(second, "Pending close")
		second.render.closePreview()
		edit(second, "Closed preview")
		try await Task.sleep(for: .milliseconds(600))
		try verify(first.render.page?.id == manual && first.render.page?.live == false)
		try verify(!second.render.isShowing && presentations == 3)
		edit(first, "Pending disable")
		settings.liveRendering = false
		second.render.followTab(second, settings: settings, fontSize: 16)
		try await Task.sleep(for: .milliseconds(550))
		try verify(first.render.page?.id == manual && !second.render.isShowing)
		first.render.suspendPreview()
		first.render.openSplit(first, settings: settings, fontSize: 16)
		try verify(first.render.isShowing && first.render.page?.id == manual)
		second.render.openSplit(second, settings: settings, fontSize: 16)
		try await waitForPage(second, containing: "Closed preview")
		try verify(second.render.isShowing && presentations == 3)
		first.render.suspendPreview()
		settings.liveRendering = true
		first.render.openSplit(first, settings: settings, fontSize: 16)
		try await waitForPage(first, containing: "Pending disable")
		try verify(first.render.page?.id != manual && presentations == 3)
		try verify(first.buffer.selection == selection)
		settings.liveRendering = false
		for (session, originalText) in originals {
			session.render.closePreview()
			session.render.presentWindow = nil
			session.buffer.readText = nil
			session.buffer.text = originalText
			session.buffer.dirty = true
			try verify(session.save())
		}
		settings.renderSound = true
		print("Manual and live rendering, rapid edits, independent previews, cancellation and selection passed")
	}
}
