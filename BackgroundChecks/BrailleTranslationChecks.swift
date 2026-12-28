import Foundation
import CLiblouis

enum BrailleTranslationChecks {
	static func run() async throws {
		try verify(String(cString: lou_version()) == "3.40.0" && lou_charSize() == 2)
		let translator = LiblouisBridge.shared
		do {
			try LiblouisBridge.validateTables(at: Bundle.main.bundleURL.appendingPathComponent("missing-tables"))
			try verify(false, "Missing tables accepted")
		} catch BrailleTranslationError.tablesMissing {}
		do {
			_ = try await translator.translate(.init(text: "ab", typeforms: [.bold]), grade: .grade1)
			try verify(false, "Invalid emphasis accepted")
		} catch BrailleTranslationError.invalidTypeforms {}
		let cancelled = Task {
			withUnsafeCurrentTask { $0?.cancel() }
			return try await translator.translate("cancel", grade: .grade2)
		}
		do {
			_ = try await cancelled.value
			try verify(false, "Cancelled translation completed")
		} catch is CancellationError {}

		try verify(try await translator.translate("", grade: .grade2).isEmpty)
		try verify(try await translator.translate("brown words", grade: .grade2) == "⠃⠗⠪⠝⠀⠘⠺⠎")
		try verify(try await translator.translate("26 FILES", grade: .grade1).count > 8)
		for grade in [BrailleGrade.usGrade1, .usGrade2] {
			try verify(try await translator.translate("3.5", grade: grade) == "⠼⠉⠨⠑")
			let phrase = try await translator.translate("by the", grade: grade)
			try verify(phrase.replacingOccurrences(of: "⠀", with: " ") == (grade == .usGrade2 ? "⠴⠮" : "⠃⠽ ⠞⠓⠑"))
			try verify(BrailleGrade.suggested(for: "en-US", englishDefault: grade) == grade)
		}
		let spanish = try await translator.translate("¡El niño preguntó: ¿qué canción?", grade: .spanishGrade1)
		try verify(spanish.contains("⠖") && spanish.contains("⠢"))
		for grade in [BrailleGrade.spanishGrade1, .spanishGrade2] {
			try verify(try await translator.translate("a_b", grade: grade) == "⠁⠠⠃")
		}
		let train = try await translator.translate("El tren de Madrid", grade: .spanishGrade2)
		try verify(train.replacingOccurrences(of: " ", with: "⠀") == "⠨⠑⠀⠴⠢⠀⠙⠀⠨⠍⠁⠲⠊⠙")
		let phrase = "que de la el los las del"
		let full = try await translator.translate(phrase, grade: .spanishGrade1)
		try verify(try await translator.translate(phrase, grade: .spanishGrade2).count < full.count)
		try verify(try await translator.translate("fiets", grade: .dutchUncontracted) == "⠋⠊⠑⠞⠎")
		try verify(try await translator.translate("äöüß", grade: .germanGrade0) == "⠜⠪⠳⠮")
		var german = Set<String>()
		for grade in [BrailleGrade.germanGrade0, .germanGrade1, .germanGrade2] {
			german.insert(try await translator.translate("der Mensch und die Sprache", grade: grade))
			if grade == .germanGrade0 { continue }
			let text = "mensch und sprache"
			let code = BrailleTranslationInput(text: text, typeforms: Array(repeating: .noContract, count: text.utf16.count))
			let plain = try await translator.translate(text, grade: grade)
			let literal = try await translator.translate(code, grade: grade)
			try verify(literal.count == text.count && literal.count > plain.count)
		}
		try verify(german.count == 3)
		try verify(BrailleGrade.suggested(for: "de-CH", englishDefault: .grade2) == .germanGrade1)
		try verify(BrailleGrade.suggested(for: "nl-BE", englishDefault: .grade2) == .dutchUncontracted)
		try verify(BrailleGrade.suggested(for: "es-MX", englishDefault: .grade2) == .spanishGrade1)
		try verify(BrailleLanguageTag.brailleTag(from: "de-Latn-CH") == "de-Brai-CH")
		for form in [BrailleTypeform.italic, .underline, .bold] {
			let input = BrailleTranslationInput(text: "important", typeforms: Array(repeating: form, count: 9))
			let plain = try await translator.translate(input.text, grade: .grade2)
			try verify(try await translator.translate(input, grade: .grade2).count > plain.count)
		}
		for _ in 0..<128 {
			let input = BrailleTranslationInput(text: "A1", typeforms: [.bold, .bold])
			try verify(try await translator.translate(input, grade: .grade2).count > 2)
		}
		let long = String(repeating: "abc", count: 10000)
		try verify(try await translator.translate(long, grade: .grade1) == String(repeating: "⠁⠃⠉", count: 10000))
		try verify(BrailleGrade.allCases.count == 10)
		try await withThrowingTaskGroup(of: Void.self) { group in
			for grade in BrailleGrade.allCases {
				let expected = try await translator.translate("abc 123", grade: grade)
				try verify(!expected.isEmpty)
				for _ in 0..<8 {
					group.addTask {
						let result = try await translator.translate("abc 123", grade: grade)
						try await verify(result == expected)
					}
				}
			}
			try await group.waitForAll()
		}
		print("Liblouis 3.40.0, ten braille codes, emphasis, language, cancellation and concurrent translations passed")
	}
}
