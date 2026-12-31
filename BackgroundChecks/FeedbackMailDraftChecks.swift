import Foundation

enum FeedbackMailDraftChecks {
	@MainActor static func run() throws {
		for patch in [0, 1] {
			let system = OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: patch)
			let url = FeedbackMailDraft.url(version: "1.2", build: "42", system: system)
			let fields = try inspect(url)
			let os = patch == 0 ? "27.2" : "27.2.1"
			try verify(fields == "App Version: 1.2 (42)\r\nOS: macOS \(os)\r\n\r\nPlease describe your feedback below:\r\n\r\n")
		}
		let encoded = FeedbackMailDraft.url(version: "A&B #1", build: "β?=2", system: ProcessInfo.processInfo.operatingSystemVersion)
		try verify(try inspect(encoded).hasPrefix("App Version: A&B #1 (β?=2)"))
		try verify(try inspect(FeedbackMailDraft.current).contains("OS: macOS "))
		print("Feedback recipient, subject, version fields, line endings and URL encoding passed")
	}

	private static func inspect(_ url: URL?) throws -> String {
		guard let url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
			let items = components.queryItems, items.count == 2,
			let body = items.first(where: { $0.name == "body" })?.value else { throw CocoaError(.fileReadCorruptFile) }
		try verify(components.scheme == "mailto" && components.path == "marco@marconius.com")
		try verify(components.fragment == nil)
		try verify(items.first(where: { $0.name == "subject" })?.value == "ghostWriter Markdown Mac Feedback")
		return body
	}
}
