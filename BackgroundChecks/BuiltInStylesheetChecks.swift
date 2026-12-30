import Foundation

enum BuiltInStylesheetChecks {
	static func checkCSS(_ output: String, theme: BuiltInStylesheet) throws {
		for token in ["--page-background: #\(theme.light.page)", "--page-background: #\(theme.dark.page)",
			"prefers-color-scheme: dark", "prefers-contrast: more", "forced-colors: active", "@media print",
			"outline: 3px solid var(--focus-color)", "text-decoration: underline", "overflow-wrap: anywhere",
			theme.typography.components(separatedBy: "\n")[0]] {
			try verify(output.contains(token), "\(theme.name) missing \(token)")
		}
	}

	static func run() async throws {
		let suite = UUID().uuidString
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }
		let settings = AppSettings(defaults: defaults)
		let entries = DocumentStyle.entries([])
		try verify(entries.map(\.name) == ["ghostWriter", "Standard", "Evergreen", "Midnight Library", "Blueprint", "High Contrast", "None"])
		var minimumText = Double.infinity
		var minimumBoundary = Double.infinity
		for theme in BuiltInStylesheet.allCases {
			let style = DocumentStyle.theme(theme)
			settings.defaultStyle = style
			var restored = AppSettings(defaults: defaults).defaultStyle
			try verify(restored == style && restored.key == .theme(theme))
			let resolved = try restored.resolve()
			try verify(resolved == .theme(theme))
			let sample = try await restored.sampleDocument()
			try checkCSS(sample, theme: theme)
			try verify(sample.contains("<table tabindex=\"0\">") && sample.contains("<ul>"))
			let css = HTMLTemplate.exportStylesheet(for: resolved)
			try verify(!css.contains("@import") && !css.contains("url("))
			for palette in [theme.light, theme.dark] {
				for background in [palette.page, palette.panel] {
					for text in [palette.heading, palette.text, palette.link] {
						minimumText = min(minimumText, contrast(text, background))
					}
					for line in [palette.border, palette.focus] {
						minimumBoundary = min(minimumBoundary, contrast(line, background))
					}
				}
			}
			try verify(minimumText >= 4.5 && minimumBoundary >= 3, theme.name)
		}
		print(String(format: "Built-in CSS previews, persistence and palettes passed. Minimum text %.2f, boundary %.2f", minimumText, minimumBoundary))
	}

	private static func contrast(_ a: String, _ b: String) -> Double {
		func luminance(_ hex: String) -> Double {
			let value = Int(hex, radix: 16)!
			func channel(_ shift: Int) -> Double {
				let c = Double((value >> shift) & 255) / 255
				return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
			}
			return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
		}
		let x = luminance(a), y = luminance(b)
		return (max(x, y) + 0.05) / (min(x, y) + 0.05)
	}
}
