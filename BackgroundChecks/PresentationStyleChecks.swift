import Foundation

enum PresentationStyleChecks {
	static func run(root: URL, defaults: UserDefaults) async throws {
		try DocumentStorage(root: root).prepare()
		defaults.set(PowerPointTheme.midnight.rawValue, forKey: "presentationTheme")
		let store = PresentationStyleStore(defaults: defaults)
		await store.connect(to: root)
		try verify(store.selected.style.theme == .midnight)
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
}
