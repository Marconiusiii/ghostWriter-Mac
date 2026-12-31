import SwiftUI

enum FileListField: String, CaseIterable {
	case creation = "Creation Dates"
	case modified = "Modified Dates"
	case compilation = "Compilation Status"
	case pinned = "Pinned Status"
	case cloud = "iCloud Status"
	case folder = "Folder"
	case size = "File Size"
	case language = "Document Language"
	case opened = "Last Opened"
}

enum EditorVerbosity: String, CaseIterable {
	case off = "Off"
	case light = "Light"
	case full = "Full"
}

enum IndentUnit: String, CaseIterable, Identifiable {
	case tab
	case twoSpaces
	case fourSpaces

	var id: String { rawValue }

	var label: String {
		switch self {
		case .tab: return String(localized: "Tabs")
		case .twoSpaces: return String(localized: "Two Spaces")
		case .fourSpaces: return String(localized: "Four Spaces")
		}
	}

	/// The literal text inserted for one level of indentation.
	var string: String {
		switch self {
		case .tab: return "\t"
		case .twoSpaces: return "  "
		case .fourSpaces: return "    "
		}
	}
}

enum NewDocumentDestination: String {
	case ask, library
}

enum RenderLocation: String {
	case window, split
}

enum LibrarySidebarItem: String, CaseIterable {
	case recents, allDocuments, folders

	var label: String {
		switch self {
		case .recents: String(localized: "Show Recents")
		case .allDocuments: String(localized: "Show All Documents")
		case .folders: String(localized: "Show Library Folders")
		}
	}
}

@Observable final class AppSettings {
	private(set) var sidebarItems: Set<LibrarySidebarItem>

	func setSidebarItem(_ item: LibrarySidebarItem, visible: Bool) {
		if visible { sidebarItems.insert(item) }
		else { sidebarItems.remove(item) }
		defaults.set(sidebarItems.map(\.rawValue), forKey: "librarySidebarItems")
	}

	private(set) var fileListFields: Set<FileListField>

	func setFileListField(_ field: FileListField, visible: Bool) {
		if visible { fileListFields.insert(field) }
		else { fileListFields.remove(field) }
		defaults.set(fileListFields.map(\.rawValue), forKey: "fileListFields")
	}

	var statusBarEnabled: Bool {
		didSet { defaults.set(statusBarEnabled, forKey: "statusBarEnabled") }
	}
	var statusOptions: DocumentStatusOptions {
		didSet {
			if let data = try? PropertyListEncoder().encode(statusOptions) {
				defaults.set(data, forKey: "statusOptions")
			}
		}
	}
	var editorVerbosity: EditorVerbosity {
		didSet { defaults.set(editorVerbosity.rawValue, forKey: "editorVerbosity") }
	}
	var automaticLists: Bool {
		didSet { defaults.set(automaticLists, forKey: "automaticLists") }
	}
	var indentUnit: IndentUnit {
		didSet { defaults.set(indentUnit.rawValue, forKey: "indentUnit") }
	}
	var newDocumentDestination: NewDocumentDestination {
		didSet { defaults.set(newDocumentDestination.rawValue, forKey: "newDocumentDestination") }
	}
	var documentOpening: DocumentOpeningPreference {
		didSet { defaults.set(documentOpening.rawValue, forKey: "documentOpening") }
	}
	var editorAppearance: EditorAppearance {
		didSet {
			if let data = try? PropertyListEncoder().encode(editorAppearance) {
				defaults.set(data, forKey: "editorAppearance")
			}
		}
	}
	var appearance: AppearanceMode {
		didSet {
			defaults.set(appearance.rawValue, forKey: "appearance")
			appearance.apply()
		}
	}
	var thematicSeparator: ThematicSeparator {
		didSet { defaults.set(thematicSeparator.rawValue, forKey: "thematicSeparator") }
	}
	var wordStylesheet: String {
		didSet { defaults.set(wordStylesheet, forKey: "wordStylesheet") }
	}
	var eBrailleCreator: String {
		didSet { defaults.set(eBrailleCreator, forKey: "eBrailleCreator") }
	}
	var eBrailleTranscriber: String {
		didSet { defaults.set(eBrailleTranscriber, forKey: "eBrailleTranscriber") }
	}
	var eBrailleGrade: BrailleGrade {
		didSet { defaults.set(eBrailleGrade.rawValue, forKey: "eBrailleGrade") }
	}
	var eBrailleCopyrightDate: String {
		didSet { defaults.set(eBrailleCopyrightDate, forKey: "eBrailleCopyrightDate") }
	}
	var eBrailleIsCompleteDocument: Bool {
		didSet { defaults.set(eBrailleIsCompleteDocument, forKey: "eBrailleIsCompleteDocument") }
	}
	var eBrailleSource: String {
		didSet { defaults.set(eBrailleSource, forKey: "eBrailleSource") }
	}
	var eBraillePublisher: String {
		didSet { defaults.set(eBraillePublisher, forKey: "eBraillePublisher") }
	}
	var eBrailleRights: String {
		didSet { defaults.set(eBrailleRights, forKey: "eBrailleRights") }
	}
	var eBrailleSubject: String {
		didSet { defaults.set(eBrailleSubject, forKey: "eBrailleSubject") }
	}
	var eBrailleDescription: String {
		didSet { defaults.set(eBrailleDescription, forKey: "eBrailleDescription") }
	}
	var eBrailleEducationLevel: String {
		didSet { defaults.set(eBrailleEducationLevel, forKey: "eBrailleEducationLevel") }
	}

	var eBrailleMetadataDefaults: EBrailleMetadata {
		EBrailleMetadata(
			creator: eBrailleCreator,
			transcriber: eBrailleTranscriber,
			grade: eBrailleGrade,
			copyrightYear: eBrailleCopyrightDate,
			isCompleteTranscription: eBrailleIsCompleteDocument,
			source: eBrailleSource,
			publisher: eBraillePublisher,
			rights: eBrailleRights,
			subject: eBrailleSubject,
			descriptionText: eBrailleDescription,
			educationLevel: eBrailleEducationLevel
		)
	}

	func brfOptions(for language: String) -> BRFWriter.Options {
		let base = DocumentLanguage.baseLanguage(of: language)
		var options = BRFWriter.Options()
		options.grade = defaults.string(forKey: "brfGrade.\(base)").flatMap(BrailleGrade.init(rawValue:))
			?? BrailleGrade.suggested(for: language, englishDefault: .grade2)
		options.purpose = defaults.string(forKey: "brfPurpose").flatMap(BRFWriter.OutputPurpose.init(rawValue:))
			?? .brailleDisplay
		options.includePageNumbers = defaults.object(forKey: "brfPageNumbers") as? Bool ?? true
		options.customLayout = defaults.bool(forKey: "brfCustomLayout")
		let cells = defaults.integer(forKey: "brfCellsPerLine")
		let lines = defaults.integer(forKey: "brfLinesPerPage")
		if BRFWriter.PageSetup.cellChoices.contains(cells) { options.customPage.cellsPerLine = cells }
		if BRFWriter.PageSetup.lineChoices.contains(lines) { options.customPage.linesPerPage = lines }
		return options
	}

	func rememberBRF(_ options: BRFWriter.Options, for language: String) {
		let base = DocumentLanguage.baseLanguage(of: language)
		defaults.set(options.grade.rawValue, forKey: "brfGrade.\(base)")
		defaults.set(options.purpose.rawValue, forKey: "brfPurpose")
		defaults.set(options.includePageNumbers, forKey: "brfPageNumbers")
		defaults.set(options.customLayout, forKey: "brfCustomLayout")
		defaults.set(options.customPage.cellsPerLine, forKey: "brfCellsPerLine")
		defaults.set(options.customPage.linesPerPage, forKey: "brfLinesPerPage")
	}

	var usesSmartPunctuation: Bool {
		didSet { defaults.set(usesSmartPunctuation, forKey: "usesSmartPunctuation") }
	}
	static let stylesheetKey = "savedCSSStylesheets"

	static func stylesheets(from data: Data?) -> [CustomStylesheet] {
		guard let data, let files = try? PropertyListDecoder().decode([CustomStylesheet].self, from: data) else {
			return []
		}
		var ids = Set<UUID>()
		return files.filter { file in
			guard let id = file.savedID else { return false }
			return ids.insert(id).inserted
		}
	}

	let stylesheetLibrary: StylesheetLibrary
	var cssStylesheets: [CustomStylesheet] { stylesheetLibrary.files }

	func currentStyle(_ choice: DocumentStyle) -> DocumentStyle {
		guard case .saved(let id) = choice.key,
			let file = cssStylesheets.first(where: { $0.savedID == id }) else { return choice }
		return .custom(file)
	}

	func refreshStyles(in options: inout DocumentExporter) {
		options.style = currentStyle(options.style)
		options.epubStyle = currentStyle(options.epubStyle)
	}

	// Validate and bookmark the file before showing the sheet. Only Save or
	// Import commits the draft, including a refreshed bookmark on reimport.
	func prepareStylesheet(_ url: URL) async throws -> CustomStylesheet.Draft {
		let file = try await CustomStylesheet.imported(from: url, existing: cssStylesheets)
		try Task.checkCancellation()
		let entries = DocumentStyle.entries(cssStylesheets)
		let key = DocumentStyle.custom(file).key
		var name = entries.first { $0.id == key }?.name ?? file.filename
		var number = 1
		while entries.contains(where: { $0.id != key && $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
			number += 1
			name = "\(file.filename) (\(number))"
		}
		return CustomStylesheet.Draft(file: file, name: name, importing: true)
	}

	@discardableResult
	func saveStylesheet(_ draft: CustomStylesheet.Draft) async throws -> DocumentStyle.Key {
		guard let id = draft.file.savedID else { throw CustomStylesheet.RenameFailure.missing }
		let key = DocumentStyle.Key.saved(id)
		let index = cssStylesheets.firstIndex { $0.savedID == id }
		guard draft.importing || index != nil else { throw CustomStylesheet.RenameFailure.missing }
		let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !name.isEmpty else { throw CustomStylesheet.RenameFailure.empty }
		guard !DocumentStyle.entries(cssStylesheets).contains(where: {
			$0.id != key && $0.name.caseInsensitiveCompare(name) == .orderedSame
		}) else { throw CustomStylesheet.RenameFailure.duplicate }

		var file = draft.file
		file.displayName = name
		let description = draft.description.trimmingCharacters(in: .whitespacesAndNewlines)
		file.styleDescription = description.isEmpty ? nil : description
		try await stylesheetLibrary.save(file, importing: draft.importing)
		if defaultStyle.key == key { defaultStyle = currentStyle(.custom(file)) }
		return key
	}

	func removeStylesheet(_ style: DocumentStyle) async throws {
		guard case .custom(let file) = style else { throw CustomStylesheet.RenameFailure.missing }
		try await stylesheetLibrary.remove(file)
	}

	var defaultStyle: DocumentStyle {
		get { currentStyle(preferredStyle) }
		set { preferredStyle = newValue }
	}

	private var preferredStyle: DocumentStyle {
		didSet {
			if let data = try? PropertyListEncoder().encode(preferredStyle) {
				defaults.set(data, forKey: "defaultDocumentStyle")
			}
		}
	}
	var renderLocation: RenderLocation {
		didSet { defaults.set(renderLocation.rawValue, forKey: "renderLocation") }
	}
	var liveRendering: Bool {
		didSet { defaults.set(liveRendering, forKey: "liveRendering") }
	}
	var renderSound: Bool {
		didSet { defaults.set(renderSound, forKey: "renderSound") }
	}
	var renderZoom: Int {
		didSet { defaults.set(renderZoom, forKey: "renderZoom") }
	}
	var zoom: Int {
		didSet { defaults.set(zoom, forKey: "textZoom") }
	}
	let projectFolders: ProjectFolderStore
	let websiteRoots: WebsiteRootStore
	var powerPointImportOptions: PowerPointImportOptions {
		didSet {
			if let data = try? JSONEncoder().encode(powerPointImportOptions) {
				defaults.set(data, forKey: "powerPointImportOptions")
			}
		}
	}

	private let defaults: UserDefaults

	init(defaults: UserDefaults = .standard) {
		self.defaults = defaults
		eBrailleCreator = defaults.string(forKey: "eBrailleCreator") ?? ""
		eBrailleTranscriber = defaults.string(forKey: "eBrailleTranscriber") ?? ""
		eBrailleGrade = defaults.string(forKey: "eBrailleGrade").flatMap(BrailleGrade.init(rawValue:)) ?? .grade2
		eBrailleCopyrightDate = defaults.string(forKey: "eBrailleCopyrightDate") ?? ""
		eBrailleIsCompleteDocument = defaults.object(forKey: "eBrailleIsCompleteDocument") as? Bool ?? true
		eBrailleSource = defaults.string(forKey: "eBrailleSource") ?? ""
		eBraillePublisher = defaults.string(forKey: "eBraillePublisher") ?? ""
		eBrailleRights = defaults.string(forKey: "eBrailleRights") ?? ""
		eBrailleSubject = defaults.string(forKey: "eBrailleSubject") ?? ""
		eBrailleDescription = defaults.string(forKey: "eBrailleDescription") ?? ""
		eBrailleEducationLevel = defaults.string(forKey: "eBrailleEducationLevel") ?? ""
		thematicSeparator = defaults.string(forKey: "thematicSeparator").flatMap(ThematicSeparator.init(rawValue:)) ?? .none
		wordStylesheet = defaults.string(forKey: "wordStylesheet") ?? ""
		usesSmartPunctuation = defaults.bool(forKey: "usesSmartPunctuation")
		powerPointImportOptions = defaults.data(forKey: "powerPointImportOptions").flatMap {
			try? JSONDecoder().decode(PowerPointImportOptions.self, from: $0)
		} ?? PowerPointImportOptions()
		projectFolders = ProjectFolderStore(defaults: defaults)
		websiteRoots = WebsiteRootStore(defaults: defaults)
		editorAppearance = defaults.data(forKey: "editorAppearance").flatMap {
			try? PropertyListDecoder().decode(EditorAppearance.self, from: $0)
		} ?? EditorAppearance()
		statusBarEnabled = defaults.object(forKey: "statusBarEnabled") as? Bool ?? true
		statusOptions = defaults.data(forKey: "statusOptions").flatMap {
			try? PropertyListDecoder().decode(DocumentStatusOptions.self, from: $0)
		} ?? DocumentStatusOptions()
		editorVerbosity = defaults.string(forKey: "editorVerbosity").flatMap(EditorVerbosity.init(rawValue:)) ?? .light
		automaticLists = defaults.object(forKey: "automaticLists") as? Bool ?? true
		indentUnit = defaults.string(forKey: "indentUnit").flatMap(IndentUnit.init(rawValue:)) ?? .twoSpaces
		stylesheetLibrary = StylesheetLibrary(defaults: defaults)
		preferredStyle = defaults.data(forKey: "defaultDocumentStyle").flatMap {
			try? PropertyListDecoder().decode(DocumentStyle.self, from: $0)
		} ?? .ghostWriter
		renderLocation = RenderLocation(rawValue: defaults.string(forKey: "renderLocation") ?? "") ?? .window
		liveRendering = defaults.bool(forKey: "liveRendering")
		renderSound = defaults.object(forKey: "renderSound") as? Bool ?? true
		let renderSize = defaults.integer(forKey: "renderZoom")
		renderZoom = TextZoom.levels.contains(renderSize) ? renderSize : TextZoom.standard
		let savedItems = defaults.stringArray(forKey: "librarySidebarItems")
		sidebarItems = Set(savedItems?.compactMap(LibrarySidebarItem.init(rawValue:)) ?? LibrarySidebarItem.allCases)
		if let savedFields = defaults.stringArray(forKey: "fileListFields") {
			fileListFields = Set(savedFields.compactMap(FileListField.init(rawValue:)))
		} else {
			fileListFields = Set(FileListField.allCases)
		}
		newDocumentDestination = NewDocumentDestination(rawValue: defaults.string(forKey: "newDocumentDestination") ?? "") ?? .ask
		documentOpening = DocumentOpeningPreference(rawValue: defaults.string(forKey: "documentOpening") ?? "") ?? .windows
		appearance = AppearanceMode(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
		let saved = defaults.integer(forKey: "textZoom")
		zoom = TextZoom.levels.contains(saved) ? saved : TextZoom.standard
		stylesheetLibrary.removed = { [weak self] id in
			guard let self, preferredStyle.key == .saved(id) else { return }
			defaultStyle = .ghostWriter
		}
	}
}
