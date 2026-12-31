import Foundation

enum PresentationStyleChecks {
	static func checkCollectionStyle(_ url: URL) throws -> PresentationStyleFile {
		let file = try JSONDecoder().decode(PresentationStyleFile.self, from: Data(contentsOf: url)).validated()
		let evaluator = PresentationStyleEvaluator(style: file.style)
		let issues = evaluator.contrast(.body).issues + evaluator.typography(.body).issues + evaluator.layout().issues
		try verify(issues.isEmpty, file.name + " " + issues.joined(separator: ", "))
		try verify(file.style.fontSubstitutions.isEmpty, file.name + " " + file.style.fontSubstitutions.joined())
		return file
	}

	static func run(root: URL, defaults: UserDefaults) async throws {
		try DocumentStorage(root: root).prepare()
		defaults.set(PowerPointTheme.midnight.rawValue, forKey: "presentationTheme")
		let store = PresentationStyleStore(defaults: defaults)
		await store.connect(to: root)
		try verify(store.selected.style.theme == .midnight)
		try verify(store.entries.count == PowerPointTheme.allCases.count + BuiltInExportTheme.allCases.count)
		for theme in BuiltInExportTheme.allCases {
			store.select(theme.id)
			let restored = PresentationStyleStore(defaults: defaults).selected
			try verify(restored.builtIn && restored.id == theme.id && restored.name == theme.name)
			try verify(try restored.style == theme.presentation())
			try verify(!store.validName(theme.name))
		}
		store.select(PowerPointTheme.midnight.rawValue)
		try await checkDesigner(store: store, root: root)
		var style = store.selected.style
		style[.body].family = "Georgia"
		try verify(style[.table].family == "Georgia" && style[.notes].family == "Georgia")
		style[.table].family = "Verdana"
		style[.body].family = "Arial"
		try verify(style[.table].family == "Verdana")
		style[.title].size = 48
		style[color: .link] = "#87bfff"
		style.layout.size = .standard
		try verify(style[color: .link] == "87BFFF")
		try verify(!store.validName("  midnight "))
		let first = try await store.save(style, name: "Lectures")
		let id = store.selectedID
		try verify(!store.validName("LECTURES") && !store.validName(" "))
		let reopened = PresentationStyleStore(defaults: defaults)
		await reopened.connect(to: root)
		try verify(reopened.selected.style == style)
		let renamed = try await store.save(style, name: "Evening", replacing: first)
		try verify(store.selectedID == id && store.selected.name == "Evening")
		let copy = try await store.save(style, name: "Copy")
		try verify(store.custom.count == 2)
		try await store.delete(copy)
		try await store.delete(renamed)
		try verify(store.custom.isEmpty && store.selected.style.theme == .midnight)
		await reopened.refresh()
		try verify(reopened.custom.isEmpty)
		try verify(PresentationColor.normalized("ZZAA00") == nil)
		var palette = PresentationStyle()
		palette[color: .code] = "123456"
		try verify(palette.customPalette)
		palette[color: .code] = palette.theme.palette.text
		try verify(!palette.customPalette)
		palette[.table].size = 12
		palette[color: .body] = palette[color: .background]
		let issue = PresentationStyleEvaluator(style: palette).contrast(.body)
		try verify(issue.message.contains("Table text") && issue.message.contains("Minimum 4.5"))
		palette[.table].size = 24
		palette[.body].family = "GhostWriter Missing Typeface"
		try verify(PresentationStyleEvaluator(style: palette).typography(.body).message.contains("unavailable"))
		for theme in PowerPointTheme.allCases {
			var preset = PresentationStyle()
			preset.theme = theme
			let report = PresentationStyleEvaluator(style: preset)
			try verify(report.contrast(.background).issues.isEmpty, report.contrast(.background).issues.joined())
			try verify(report.layout().issues.isEmpty, report.layout().issues.joined())
			try verify(report.typography(.notes).issues.isEmpty, report.typography(.notes).issues.joined())
		}
		try verify(PresentationStyleEvaluator.rating(4.499, minimum: 4.5) == "Below standards")
		try verify(PresentationStyleEvaluator.rating(4.5, minimum: 4.5) == "Fair")
		try verify(PresentationStyleEvaluator.rating(4.5, minimum: 3) == "Good")
		try verify(PresentationStyleEvaluator.rating(7, minimum: 3) == "Excellent")
		style[color: .body] = style[color: .background]
		style[color: .title] = style[color: .background]
		style[.body].size = 13
		let report = PresentationStyleEvaluator(style: style)
		try verify(report.contrast(.background).issues.count == 2)
		try verify(report.contrast(.body).message.contains("Minimum 4.5"))
		try verify(report.typography(.body).message.contains("Below recommended"))
		style[.body].size = 14
		style[.body].bold = true
		try verify(PresentationStyleEvaluator(style: style).contrast(.body).message.contains("Minimum 3"))
		style[.body].size = 144
		try verify(!PresentationStyleEvaluator(style: style).layout().issues.isEmpty)
		for size in PresentationLayout.Size.allCases {
			style.layout.size = size
			for alignment in SlideAlignment.allCases {
				style.layout.imageAlignment = alignment
				let frames = style.frames(title: false, images: true, text: true, table: false)
				for index in 0..<4 {
					let frame = style.layout.picture(in: frames.pictures, index: index, count: 4, ratio: 2)
					try verify(frame.x >= style.layout.inset && frame.x + frame.width <= style.layout.width - style.layout.inset)
					try verify(frame.x + frame.width <= frames.body.x || frames.body.x + frames.body.width <= frame.x)
					try verify(abs(frame.width - 2 * frame.height) <= 1)
				}
			}
		}
		print("Presentation styles, contrast ratings, typography, sample sizing and image placement passed")
	}

	private static func checkDesigner(store: PresentationStyleStore, root: URL) async throws {
		let draft = PresentationStyleFile(name: "Workshop", style: store.selected.style)
		let cancelled = PresentationStyleSession(draft, store: store, isNew: true)
		cancelled.draft[.body].size = 29
		try verify(store.custom.isEmpty && store.selected.style.theme == .midnight)
		let editor = PresentationStyleSession(draft, store: store, isNew: true)
		try verify(editor.canSave && editor.title == "Workshop — PowerPoint Styler")
		editor.category = .colors
		editor.color = .body
		let originalStatus = editor.status.message
		editor.pendingColor = draft.style[color: .background]
		try verify(!editor.canSave && editor.status.message != originalStatus && editor.draft == draft.style)
		editor.finishColor(accept: false)
		try verify(editor.preview == draft.style && editor.status.message == originalStatus)
		editor.pendingColor = "ABCDEF"
		editor.finishColor(accept: true)
		try verify(editor.draft[color: .body] == "ABCDEF")
		editor.draft.layout.size = .standard
		editor.draft[.body].size = 29
		editor.invalidColor = true
		editor.restoreDefaults()
		try verify(editor.draft == draft.style && editor.canSave && store.custom.isEmpty)
		try await editor.save()
		try verify(!editor.changed && !editor.isNew && store.custom == [draft])
		let conflict = PresentationStyleSession(PresentationStyleFile(name: draft.name, style: draft.style), store: store, isNew: true)
		do {
			try await conflict.save()
			try verify(false, "Duplicate name accepted")
		} catch LibraryError.exists {}
		try verify(conflict.canSave && store.custom == [draft])
		var request = DocumentExporter()
		request.format = .powerPoint
		for spacing in [100, 115, 125, 135, 150, 175, 200] {
			editor.draft[.body].linePercent = spacing
			try await editor.save()
			let snapshot = try PresentationStyleStorage(root: root).load()
			try verify(snapshot.entries == [editor.original] && editor.original.id == draft.id)
			request.presentationStyle = editor.original.style
			let plan = try await request.preparePresentation(source: nil, to: root.appendingPathComponent("Workshop.pptx"),
				language: "en", snapshot: Data("# Workshop\n\n## Topic\n\nSample body".utf8), title: "Workshop", project: nil)
			let xml = try PowerPointExportChecks.content(plan.data)
			try verify(xml.contains("<a:lnSpc><a:spcPct val=\"\(spacing * 1000)\"/></a:lnSpc>"), "Line spacing \(spacing)")
		}
		editor.restoreDefaults()
		try verify(store.custom.first?.style[.body].linePercent == 200 && editor.changed)
		try await store.delete(editor.original)
		try await conflict.save()
		try await store.delete(conflict.original)
		print("Style drafts, color preview, restoration, save recovery and exported line spacing passed")
	}
}
