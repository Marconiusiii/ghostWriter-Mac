import Foundation

enum FeedbackMailDraft {
	static let recipient = "marco@marconius.com"
	static let subject = "ghostWriter Markdown Mac Feedback"

	static var current: URL? {
		let bundle = Bundle.main
		return url(version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?",
			build: bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?",
			system: ProcessInfo.processInfo.operatingSystemVersion)
	}

	static func url(version: String, build: String, system: OperatingSystemVersion) -> URL? {
		var os = "\(system.majorVersion).\(system.minorVersion)"
		if system.patchVersion != 0 { os += ".\(system.patchVersion)" }
		let body = [
			String(localized: "App Version: \(version) (\(build))"),
			String(localized: "OS: macOS \(os)"),
			"",
			String(localized: "Please describe your feedback below:"),
			"", ""
		].joined(separator: "\r\n")
		var components = URLComponents()
		components.scheme = "mailto"
		components.path = recipient
		components.queryItems = [
			URLQueryItem(name: "subject", value: subject),
			URLQueryItem(name: "body", value: body)
		]
		return components.url
	}
}
