import Foundation

nonisolated enum BuiltInStylesheet: String, CaseIterable, Codable, Sendable {
	case evergreen, midnightLibrary, blueprint, highContrast

	var name: String {
		switch self {
		case .evergreen: String(localized: "Evergreen")
		case .midnightLibrary: String(localized: "Midnight Library")
		case .blueprint: String(localized: "Blueprint")
		case .highContrast: String(localized: "High Contrast")
		}
	}

	var description: String {
		switch self {
		case .evergreen:
			String(localized: "Rounded sans-serif text, forest green headings and teal links on warm white. Dark Mode pairs mint headings with charcoal.")
		case .midnightLibrary:
			String(localized: "A narrow column of Georgia text with inset quotations. Burgundy headings on parchment turn gold on deep navy in Dark Mode.")
		case .blueprint:
			String(localized: "Sans-serif text with blue section headings, shaded code blocks and ruled tables. The page changes from cool white to dark blue in Dark Mode.")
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
