import Foundation

// External documents use the same path identity as external cursor positions.
struct ExternalDocumentLanguageStore {
	let defaults: UserDefaults
	private let key = "externalDocumentLanguages"

	func language(for file: URL) -> String {
		defaults.dictionary(forKey: key)?[file.standardizedFileURL.path] as? String ?? DocumentLanguage.automatic
	}

	func save(_ language: String, for file: URL) {
		var languages = defaults.dictionary(forKey: key) as? [String: String] ?? [:]
		languages[file.standardizedFileURL.path] = language.isEmpty ? nil : language
		defaults.set(languages, forKey: key)
	}
}
