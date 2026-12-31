import Foundation

nonisolated enum BuiltInStylesheet: String, CaseIterable, Codable, Sendable {
	case evergreen, midnightLibrary, blueprint, copperLantern, nightshade, coastalFog, highContrast, largePrint

	var collection: BuiltInExportTheme {
		// Keep the original CSS raw values for saved documents.
		switch self {
		case .evergreen: .evergreen
		case .midnightLibrary: .midnightLibrary
		case .blueprint: .blueprint
		case .copperLantern: .copperLantern
		case .nightshade: .nightshade
		case .coastalFog: .coastalFog
		case .highContrast: .highContrast
		case .largePrint: .largePrint
		}
	}

	var name: String { collection.name }

	var description: String {
		switch self {
		case .evergreen:
			String(localized: "Rounded sans-serif text, forest green headings and teal links on warm white. Dark Mode pairs mint headings with charcoal.")
		case .midnightLibrary:
			String(localized: "A narrow column of Georgia text with inset quotations. Burgundy headings on parchment turn gold on deep navy in Dark Mode.")
		case .blueprint:
			String(localized: "Sans-serif text with blue section headings, shaded code blocks and ruled tables. The page changes from cool white to dark blue in Dark Mode.")
		case .copperLantern:
			String(localized: "Palatino text with copper Optima headings on ivory. Dark Mode uses peach headings on dark brown.")
		case .nightshade:
			String(localized: "Avenir Next with purple Baskerville headings and raspberry links. Dark Mode uses lavender on deep purple.")
		case .coastalFog:
			String(localized: "Helvetica Neue with teal headings and airy spacing. Dark Mode uses mint on dark blue-green.")
		case .largePrint:
			String(localized: "Large Arial text with bold underlines and navy headings. Dark Mode uses pale blue headings on charcoal.")
		case .highContrast:
			String(localized: "Black text on white, reversed in Dark Mode. Extra line spacing, thick link underlines and bold table borders separate the content.")
		}
	}

	struct Palette {
		let page, panel, text, heading, link, border, focus: String

		var declarations: String {
			"""
			--page-background: #\(page);
			--code-background: #\(panel);
			--table-header-background: #\(panel);
			--text-color: #\(text);
			--secondary-text-color: #\(text);
			--heading-color: #\(heading);
			--link-color: #\(link);
			--border-color: #\(border);
			--focus-color: #\(focus);
			"""
		}
	}

	var light: Palette {
		switch self {
		case .evergreen:
			Palette(page: "fcfbf6", panel: "e2eee7", text: "212f2b", heading: "164c36", link: "00615e", border: "547366", focus: "963b0b")
		case .midnightLibrary:
			Palette(page: "faf3e3", panel: "ede2cc", text: "312621", heading: "732439", link: "58407a", border: "83634b", focus: "804104")
		case .blueprint:
			Palette(page: "f8fbff", panel: "e0edfa", text: "182d43", heading: "163e70", link: "064fa0", border: "496e96", focus: "9f330f")
		case .copperLantern:
			Palette(page: "fffaf2", panel: "f5e8d7", text: "302823", heading: "853e20", link: "694c13", border: "855c43", focus: "803313")
		case .nightshade:
			Palette(page: "fdfaff", panel: "efe7f6", text: "292536", heading: "563373", link: "823653", border: "70557e", focus: "8a285a")
		case .coastalFog:
			Palette(page: "f7fbfc", panel: "e2eff1", text: "222e39", heading: "245469", link: "435776", border: "50717b", focus: "064e67")
		case .largePrint:
			Palette(page: "ffffff", panel: "e8edf1", text: "171717", heading: "122c45", link: "073e86", border: "334455", focus: "7c2600")
		case .highContrast:
			Palette(page: "ffffff", panel: "ffffff", text: "000000", heading: "000000", link: "002783", border: "000000", focus: "000000")
		}
	}

	var dark: Palette {
		switch self {
		case .evergreen:
			Palette(page: "18201e", panel: "273933", text: "f2f3eb", heading: "a7e4bc", link: "81e5dc", border: "95b8a6", focus: "ffc378")
		case .midnightLibrary:
			Palette(page: "10192c", panel: "222e45", text: "f5ecdb", heading: "ecc887", link: "bacfff", border: "b7a483", focus: "ffd285")
		case .blueprint:
			Palette(page: "0d1b2b", panel: "192f47", text: "edf5ff", heading: "a8d4ff", link: "80dfef", border: "8eb6d9", focus: "ffd181")
		case .copperLantern:
			Palette(page: "211914", panel: "382a20", text: "fff3df", heading: "ffb88b", link: "f5d382", border: "dca780", focus: "ffe082")
		case .nightshade:
			Palette(page: "21182e", panel: "362944", text: "f6eef9", heading: "ddc1ff", link: "ffaacb", border: "c4a2db", focus: "ffcae4")
		case .coastalFog:
			Palette(page: "10242b", panel: "213941", text: "e5f4f6", heading: "92e2df", link: "b6d7ff", border: "95bfc8", focus: "ffd585")
		case .largePrint:
			Palette(page: "121416", panel: "232d32", text: "ffffff", heading: "c5e4ff", link: "9fecff", border: "b7c9d2", focus: "ffd080")
		case .highContrast:
			Palette(page: "000000", panel: "000000", text: "ffffff", heading: "ffffff", link: "a6e7ff", border: "ffffff", focus: "ffffff")
		}
	}

	var colors: String {
		"""
		:root {
			color-scheme: light dark;
			\(light.declarations.replacingOccurrences(of: "\n", with: "\n\t"))
		}

		@media (prefers-color-scheme: dark) {
			:root {
				\(dark.declarations.replacingOccurrences(of: "\n", with: "\n\t\t"))
			}
		}
		"""
	}

	var typography: String {
		let rules: String
		switch self {
		case .evergreen:
			rules = """
			body { font-family: "Avenir Next", "Trebuchet MS", system-ui, sans-serif; line-height: 1.7; }
			h1 { font-size: 1.65rem; }
			h2 { font-size: 1.38rem; }
			h3 { font-size: 1.2rem; }
			h1, h2 { font-weight: 600; }
			p { margin-block-end: 1.1em; }
			li { padding-inline-start: 0.25em; margin-block-end: 0.5em; }
			li::marker { color: var(--heading-color); font-weight: 600; }
			th, td { border-inline: none; padding-block: 0.65em; }
			blockquote { border-inline-start-color: var(--heading-color); }
			"""
		case .midnightLibrary:
			rules = """
			body { font-family: Georgia, "Palatino Linotype", Palatino, serif; line-height: 1.75; }
			main { max-width: 36rem; }
			h1 { text-align: center; margin-block-end: 1em; }
			h2 { font-size: 1.4rem; }
			h3 { font-style: italic; }
			blockquote {
				margin: 1.5em 5%;
				padding: 0.9em 0;
				border: none;
				border-block: 1px solid var(--border-color);
				font-style: italic;
			}
			blockquote > :last-child { margin-bottom: 0; }
			hr { width: 24%; margin: 2em auto; }
			"""
		case .blueprint:
			rules = """
			body { font-family: system-ui, "Helvetica Neue", sans-serif; }
			main { max-width: 48rem; }
			h1, h2 { border-bottom: 2px solid var(--border-color); padding-bottom: 0.3em; }
			h3 { border-inline-start: 0.22em solid currentColor; padding-inline-start: 0.55em; }
			code, pre { border-radius: 0.15em; }
			pre { border-inline-start: 0.3em solid var(--heading-color); line-height: 1.55; }
			th { border-bottom-width: 2px; }
			td { vertical-align: top; }
			li { margin-block-end: 0.45em; }
			"""
		case .copperLantern:
			rules = """
			body { font-family: Palatino, "Book Antiqua", Georgia, serif; line-height: 1.72; }
			main { max-width: 40rem; }
			h1, h2, h3, h4, h5, h6 { font-family: Optima, "Trebuchet MS", sans-serif; }
			h1 { border-bottom: 0.09em double currentColor; padding-bottom: 0.4em; }
			blockquote { font-style: italic; border-inline-start-color: var(--heading-color); }
			li::marker { color: var(--heading-color); }
			th { border-bottom-width: 2px; }
			"""
		case .nightshade:
			rules = """
			body { font-family: "Avenir Next", Arial, sans-serif; line-height: 1.68; }
			main { max-width: 41rem; }
			h1, h2, h3, h4, h5, h6 { font-family: Baskerville, Georgia, serif; }
			h1 { font-size: 2rem; }
			h2 { padding-block-end: 0.25em; border-bottom: 1px solid var(--border-color); }
			blockquote { border-inline-start-color: var(--link-color); padding-block: 0.25em; }
			li::marker { color: var(--link-color); font-weight: bold; }
			th { color: var(--heading-color); }
			"""
		case .coastalFog:
			rules = """
			body { font-family: "Helvetica Neue", Arial, sans-serif; line-height: 1.75; }
			main { max-width: 42rem; }
			h1, h2, h3, h4, h5, h6 { font-family: "Avenir Next", system-ui, sans-serif; }
			h2 { margin-block-start: 1.8em; }
			li { margin-block-end: 0.6em; }
			blockquote { padding-inline-start: 1.35em; }
			th, td { border-inline: none; padding-block: 0.8em; }
			hr { width: 45%; margin: 2em auto; }
			"""
		case .largePrint:
			rules = """
			html { font-size: 150%; }
			body { font-family: Arial, sans-serif; line-height: 1.6; }
			main { max-width: 32rem; }
			h1 { font-size: 1.56rem; }
			h2 { font-size: 1.34rem; }
			h3 { font-size: 1.22rem; }
			p, li { margin-block-end: 1em; }
			code, pre, table, th, td, small, figcaption, .footnotes { font-size: 1rem; }
			a { text-decoration-thickness: 0.14em; text-underline-offset: 0.2em; }
			th, td { border-width: 2px; }
			@media print { html { font-size: 18pt; } }
			"""
		case .highContrast:
			rules = """
			body { font-family: Verdana, system-ui, sans-serif; line-height: 1.85; }
			main { max-width: 38rem; }
			p, li { margin-block-end: 1.2em; }
			h1, h2, h3, h4, h5, h6 { line-height: 1.5; }
			a { text-decoration-thickness: 0.15em; text-underline-offset: 0.22em; }
			th, td { border-width: 2px; }
			th { border-bottom-width: 4px; }
			pre { border: 2px solid currentColor; border-radius: 0; }
			code { font-size: 1em; font-weight: 600; }
			"""
		}
		return rules + "\n" + """
		h6 { font-style: italic; }
		@media print {
			h1, h2, h3, h4, h5, h6 { break-after: avoid; }
			tr, figure { break-inside: avoid; }
			p { orphans: 3; widows: 3; }
			.table-scroll, pre { overflow: visible; }
		}
		"""
	}
}
