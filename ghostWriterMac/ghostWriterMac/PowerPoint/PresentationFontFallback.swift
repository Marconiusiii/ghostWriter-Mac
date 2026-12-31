import Foundation
import CoreText

nonisolated enum PresentationFontFallback: String, Codable, CaseIterable, Sendable {
	case arial = "Arial"
	case georgia = "Georgia"
	case courier = "Courier New"
}

extension PresentationStyle {
	nonisolated var fontSubstitutions: [String] {
		let resolved = resolvedFonts()
		var messages = [String]()
		for role in PresentationText.allCases where self[role].family != resolved[role].family {
			let message = String(localized: "\(self[role].family) is unavailable. Using \(resolved[role].family).")
			if !messages.contains(message) { messages.append(message) }
		}
		return messages
	}

	// Resolve a copy for this device. Never persist a substituted family.
	nonisolated func resolvedFonts() -> PresentationStyle {
		var result = self
		for role in PresentationText.allCases {
			var type = self[role]
			if type.needsFallback(for: role) {
				type.family = type.fallback?.rawValue ?? (role == .code ? "Courier New" : "Arial")
			}
			result[role] = type
		}
		return result
	}
}

extension PresentationType {
	nonisolated func needsFallback(for role: PresentationText) -> Bool {
		!available || (role == .table && Self.font(family, size: CGFloat(size), bold: true, italic: italic) == nil)
	}
}
