//
//  BrailleTranslator.swift
//  ghostWriter Markdown for Mac
//
//  The contract between the eBraille writer and whatever performs translation.
//
//  The writer needs braille characters and a name for the braille system it
//  used — eBraille requires that system to be declared in the publication's
//  metadata, so producing the braille and naming it are one responsibility
//  rather than two. Keeping this a protocol also means the writer's tests can
//  run against a predictable stub instead of loading translation tables.
//

import Foundation

/// A braille code a document can be translated into.
///
/// The raw value is the table liblouis resolves, and `systemName` is what
/// eBraille records in `a11y:brailleSystem`. They are deliberately kept
/// together: a file whose metadata disagrees with its contents is worse than
/// one that offers fewer choices.
nonisolated enum BrailleGrade: String, CaseIterable, Identifiable, Sendable {
	case grade1 = "en-ueb-g1.ctb"
	case grade2 = "en-ueb-g2.ctb"
	case usGrade1 = "en-us-g1.ctb"
	case usGrade2 = "en-us-g2.ctb"
	case spanishGrade1 = "es-g1.ctb"
	case spanishGrade2 = "es-g2.ctb"
	case germanGrade0 = "de-g0.utb"
	case germanGrade1 = "de-g1.ctb"
	case germanGrade2 = "de-g2.ctb"
	case dutchUncontracted = "nl-NL-g0.utb"

	var id: String { rawValue }

	/// Table file this grade translates through.
	var tableName: String { rawValue }

	/// Value written to `a11y:brailleSystem` in the package document.
	///
	/// The form is `[code] [grade]` from the eBraille Braille Codes Registry,
	/// where the grade is spelled `grade1`/`grade2` with no space. "UEB
	/// grade 2" reads naturally but is not the registry syntax, and the spec
	/// asks for a registry value.
	///
	/// The code is `ueb`, not a national variant: liblouis translates these
	/// through the generic Unified English Braille tables, which are not
	/// BANA-specific. Claiming EBAE or a country code would describe a
	/// different transcription than the one in the file.
	var systemName: String {
		switch self {
		case .grade1: return "ueb grade1"
		case .grade2: return "ueb grade2"
		case .usGrade1: return "EBAE grade1"
		case .usGrade2: return "EBAE grade2"
		case .spanishGrade1: return "Spanish grade1"
		case .spanishGrade2: return "Spanish grade2"
		case .germanGrade0: return "German grade0"
		case .germanGrade1: return "German grade1"
		case .germanGrade2: return "German grade2"
		// The Dutch liblouis table calls uncontracted g0. eBraille calls it grade1.
		case .dutchUncontracted: return "Dutch grade1"
		}
	}

	/// The language this grade's table transcribes, as a BCP 47 tag.
	///
	/// UEB is English. The document language must agree with the table that
	/// produced the braille, or the file claims a language its contents are
	/// not in.
	var languageTag: String {
		switch self {
		case .dutchUncontracted: return "nl"
		case .grade1, .grade2, .usGrade1, .usGrade2: return "en"
		case .spanishGrade1, .spanishGrade2: return "es"
		case .germanGrade0, .germanGrade1, .germanGrade2: return "de"
		}
	}

	/// Wording for the export sheet's grade picker.
	var displayName: String {
		switch self {
		case .dutchUncontracted: return String(localized: "Dutch braille, 6-dot (uncontracted)")
		case .grade1: return String(localized: "Unified English Braille, grade 1 (uncontracted)")
		case .grade2: return String(localized: "Unified English Braille, grade 2 (contracted)")
		case .usGrade1: return String(localized: "US English braille, grade 1 (uncontracted)")
		case .usGrade2: return String(localized: "US English braille, grade 2 (contracted)")
		case .spanishGrade1: return String(localized: "Spanish braille, grade 1 (uncontracted)")
		case .spanishGrade2: return String(localized: "Spanish braille, grade 2 (contracted)")
		case .germanGrade0: return String(localized: "German braille, grade 0 (Basisschrift)")
		case .germanGrade1: return String(localized: "German braille, grade 1 (Vollschrift)")
		case .germanGrade2: return String(localized: "German braille, grade 2 (Kurzschrift)")
		}
	}

	static func suggested(for documentLanguage: String, englishDefault: BrailleGrade) -> BrailleGrade {
		switch DocumentLanguage.baseLanguage(of: documentLanguage) {
		case "es": return .spanishGrade1
		case "nl": return .dutchUncontracted
		case "de": return .germanGrade1
		default: return englishDefault.languageTag == "en" ? englishDefault : .grade2
		}
	}
}

nonisolated protocol BrailleTranslator: Sendable {
	/// Translates print text into Unicode braille pattern characters.
	///
	/// The result contains only characters from the U+2800 block plus spaces
	/// and newlines, which is what eBraille permits in renderable text.
	func translate(_ input: BrailleTranslationInput, grade: BrailleGrade) async throws -> String
}

nonisolated struct BrailleTypeform: OptionSet, Hashable, Sendable {
	let rawValue: UInt16

	static let italic = BrailleTypeform(rawValue: 1)
	static let underline = BrailleTypeform(rawValue: 2)
	static let bold = BrailleTypeform(rawValue: 4)
	static let noContract = BrailleTypeform(rawValue: 0x1000)
}

nonisolated struct BrailleTranslationInput: Hashable, Sendable {
	var text: String
	/// One mask for each UTF-16 code unit, matching liblouis's input model.
	var typeforms: [BrailleTypeform]

	init(text: String, typeforms: [BrailleTypeform] = []) {
		self.text = text
		self.typeforms = typeforms
	}
}

extension BrailleTranslator {
	func translate(_ text: String, grade: BrailleGrade) async throws -> String {
		try await translate(BrailleTranslationInput(text: text), grade: grade)
	}
}
