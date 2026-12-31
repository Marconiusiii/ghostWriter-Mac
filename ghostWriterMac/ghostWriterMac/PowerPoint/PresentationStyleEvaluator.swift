import Foundation

nonisolated struct PresentationStyleEvaluator {
	struct Status: Equatable {
		var message: String
		var issues: [String]
	}

	let style: PresentationStyle

	func typography(_ selected: PresentationText) -> Status {
		var issues = [String]()
		var summary = ""
		for role in PresentationText.allCases {
			let type = style[role]
			let minimum: Int
			switch role {
			case .title, .heading: minimum = 28
			case .notes: minimum = 12
			default: minimum = 18
			}
			let name = NSLocalizedString(role.rawValue, comment: "")
			let size = String(localized: "\(type.size) pt")
			let message: String
			if type.needsFallback(for: role) {
				message = String(localized: "\(name), \(type.family) is unavailable in this style. Using \(style.resolvedFonts()[role].family).")
				issues.append(message)
			} else if type.size < minimum {
				message = String(localized: "\(name), \(size). Below recommended size. Use at least \(minimum) pt.")
				issues.append(message)
			} else {
				let grade = type.size >= minimum * 3 / 2 ? String(localized: "Excellent") : type.size >= minimum * 6 / 5 ? String(localized: "Good") : String(localized: "Fair")
				message = String(localized: "\(name), \(size). \(grade).")
			}
			if role == selected { summary = message }
		}
		return Status(message: summary, issues: issues)
	}

	static func rating(_ ratio: Double, minimum: Double) -> String {
		if ratio < minimum { return String(localized: "Below standards") }
		if ratio >= 7 { return String(localized: "Excellent") }
		return ratio >= (minimum == 3 ? 4.5 : 5.5) ? String(localized: "Good") : String(localized: "Fair")
	}

	func contrast(_ selected: PresentationColor) -> Status {
		typealias Pair = (foreground: PresentationColor, background: PresentationColor, minimum: Double)
		let table = style[.table]
		let body = style[.body].minimumContrast
		let pairs: [Pair] = [
			(.title, .background, style[.title].minimumContrast),
			(.heading, .background, style[.heading].minimumContrast),
			(.body, .background, max(body, table.minimumContrast)),
			(.secondary, .background, body),
			(.accent, .background, style[.body].size >= 14 ? 3 : 4.5),
			(.link, .background, PresentationText.allCases.filter { $0 != .notes && $0 != .code }
				.map { style[$0].minimumContrast }.max() ?? body),
			(.code, .codeBackground, style[.code].minimumContrast),
			(.header, .headerBackground, table.size >= 14 ? 3 : 4.5),
			(.border, .background, 3),
			(.border, .headerBackground, 3)
		]
		var issues = [String]()
		var relevant: [(ratio: Double, failed: Bool, text: String)] = []
		for pair in pairs {
			let ratio = PowerPointTheme.contrastRatio(foreground: style[color: pair.foreground],
				background: style[color: pair.background])
			// A value just below the minimum must never round up to a passing value.
			let value = (floor(ratio * 100) / 100).formatted(.number.precision(.fractionLength(0...2)))
			let grade = Self.rating(ratio, minimum: pair.minimum)
			let element = pair.foreground == .body && pair.minimum > body ? String(localized: "Table text (Body Text color)") : NSLocalizedString(pair.foreground.rawValue, comment: "")
			var text = String(localized: "\(element) on \(NSLocalizedString(pair.background.rawValue, comment: "")), \(value) to 1. \(grade).")
			let failed = ratio < pair.minimum
			if failed {
				text += String(localized: " Minimum \(pair.minimum.formatted()) to 1.")
				issues.append(text)
			}
			if pair.foreground == selected || pair.background == selected {
				relevant.append((ratio, failed, text))
			}
		}
		let failures = relevant.filter(\.failed)
		let worst = (failures.isEmpty ? relevant : failures).min { $0.ratio < $1.ratio }
		let prefix = failures.count > 1 ? String(localized: "\(failures.count) contrast issues. ") : ""
		return Status(message: prefix + (worst?.text ?? ""), issues: issues)
	}

	func layout() -> Status {
		let style = style.resolvedFonts()
		let issues = PresentationSample.allCases.flatMap { PowerPointWriter.sample($0, style: style).issues }
		return Status(message: issues.first ?? String(localized: "All sample slides fit within their margins."), issues: issues)
	}
}
