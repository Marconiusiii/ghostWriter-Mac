import Foundation

enum MarkdownLinkDestination: String, CaseIterable {
	case website = "Website"
	case email = "Email"
	case phone = "Phone"
	case message = "Text Message"
	case anchor = "Link Within Document"
	case relative = "Relative Link"

	var field: String {
		switch self {
		case .website: String(localized: "Web Address")
		case .email: String(localized: "Email Address")
		case .phone, .message: String(localized: "Phone Number")
		case .anchor: String(localized: "Anchor")
		case .relative: String(localized: "Relative Path")
		}
	}

	func destination(_ input: String) -> String? {
		let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !value.isEmpty, !value.hasPrefix("//"), !value.contains("\\"),
				value.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
		let scheme = URLComponents(string: value)?.scheme?.lowercased()
		let result: String
		switch self {
		case .website:
			guard !value.hasPrefix("/") else { return nil }
			if scheme == "http" || scheme == "https" {
				result = value
			} else {
				guard scheme == nil || value.firstMatch(of: /^[^\/:]+\.[^\/:]+:\d+(?:[\/?#]|$)/) != nil else { return nil }
				result = "https://" + value
			}
			guard let url = URLComponents(string: result), let host = url.host,
					!host.isEmpty, url.user == nil, url.password == nil else { return nil }
		case .email, .phone, .message:
			let prefix = self == .email ? "mailto" : (self == .phone ? "tel" : "sms")
			guard scheme == nil || scheme == prefix else { return nil }
			let body = scheme == nil ? value : String(value.dropFirst(prefix.count + 1))
			let recipient = body.prefix { $0 != "?" && $0 != "#" }
			let suffix = body.dropFirst(recipient.count)
			if self == .email {
				let parts = recipient.split(separator: "@", omittingEmptySubsequences: false)
				guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty }),
						!recipient.contains(where: { $0.isWhitespace || ":/".contains($0) }) else { return nil }
				result = "mailto:" + body
			} else {
				let digits = recipient.filter { !" ()-.".contains($0) }
				guard digits.firstMatch(of: /^\+?[0-9]+$/) != nil else { return nil }
				result = prefix + ":" + digits + suffix
			}
		case .anchor:
			let anchor = value.drop(while: { $0 == "#" })
			guard scheme == nil, !anchor.isEmpty else { return nil }
			result = "#" + anchor
		case .relative:
			guard scheme == nil, !value.hasPrefix("#"), !value.hasPrefix("/") else { return nil }
			result = value
		}
		return MarkdownRenderer.safeLinkDestination(result)
	}
}
