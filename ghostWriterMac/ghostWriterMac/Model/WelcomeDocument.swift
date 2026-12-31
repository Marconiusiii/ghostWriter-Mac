import Foundation

enum WelcomeDocument {
	static let name = "Welcome to ghostWriter Markdown"

	static func markdown(in bundle: Bundle = .main) throws -> String {
		guard let url = bundle.url(forResource: name, withExtension: "md") else {
			throw CocoaError(.fileNoSuchFile)
		}
		let text = try String(contentsOf: url, encoding: .utf8)
		guard text.hasPrefix("# ") else { throw CocoaError(.fileReadCorruptFile) }
		return text
	}

	static func install(in storage: DocumentStorage, from bundle: Bundle) throws {
		guard !storage.cloud else { return }
		let destination = storage.root.appendingPathComponent(name + ".md")
		try Data(markdown(in: bundle).utf8).write(to: destination, options: .withoutOverwriting)
	}
}
