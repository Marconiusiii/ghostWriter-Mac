import Foundation

enum BRFWriterChecks {
	static func run(root: URL) async throws {
		try oversizedWordIsDividedWithoutExceedingTheWidth()
		try await fortyThreeCellSequenceExportsAtFortyCells()
		try await realLiblouisOversizedWordExportsWithinFortyCells()
		try oversizedSequencePrefersAnExistingHyphen()
		try await oversizedListWordUsesTheListRunoverMargin()
		try await authoredHeadingFollowsIntroductoryText()
		try await matchingTitleHeadingIsTranslatedOnlyOnce()
		try await taskStateIsIncludedInTranslation()
		try await tableCellsPreserveInlineEmphasis()
		try await emphasizedGradeTwoDocumentUsesCustomSmallPages()
		try await displayPurposePreservesExistingOutput()
		try await embossedPagesReserveAndNumberTheFinalLine()
		try await embossedPagesRequireRoomForContentAndPageNumber()
		try await embossedPagesWithoutNumbersUseEverySelectedLine()
		try await brfLinksKeepTheirDestinationsWithoutDuplicatingBareURLs()
		try await internalLinksKeepTheirLabelsWithoutPrintingFragments()
		try await longElectronicAddressUsesUEBContinuationInsteadOfHyphen()
		try await unorderedItemsUseBrailleBulletsAndSeparateLines()
		try await nestedListUsesOneCommonRunoverCell()
		try preformattedWrappingPreservesSpacesAndBlankLines()
		try wrappedHeadingMovesIntactToTheNextPage()
		try headingKeepsTheFirstFollowingLineOnItsPage()
		try await codeTabsAreExpandedBeforeFixedCellTranslation()
		try asciiConversionRejectsEightDotBrailleAndPrintText()
		try everySixDotCellUsesStandardBrailleASCII()
		try await gradeTwoUsesExpectedUEBContractionsInBRF()
		try await owAndWordsCellsUseStandardBRFCharacters()
		try await documentUsesOnlyStandardBRFAndExpectedContractions()
		try await localizedDescriptions()
		try await savedFiles(root: root)
		try await exportOptions(root: root)
		print("BRF cell mapping, Markdown, language, layout, saved files, cancellation and recovery passed")
	}

	private actor RecordingTranslator: BrailleTranslator {
		private(set) var inputs: [BrailleTranslationInput] = []

		func translate(
			_ input: BrailleTranslationInput,
			grade: BrailleGrade
		) async throws -> String {
			inputs.append(input)
			return input.text.map { character in
				switch character {
				case " ": return "\u{2800}"
				case "\n": return "\n"
				default: return "\u{2801}"
				}
			}.joined()
		}
	}

	private static func oversizedWordIsDividedWithoutExceedingTheWidth() throws {
		let lines = BRFWriter.wrapped(
			"abcdefghijklmnop",
			width: 6,
			start: 0,
			runover: 2
		)

		try verify(lines == ["abcde-", "  fgh-", "  ijk-", "  lmn-", "  op"])
		try verify(lines.allSatisfy { $0.count <= 6 })
	}

	private static func fortyThreeCellSequenceExportsAtFortyCells() async throws {
		let translator = RecordingTranslator()
		let data = try await BRFWriter.write(
			markdown: String(repeating: "a", count: 43),
			title: "",
			grade: .grade2,
			pageSetup: .init(cellsPerLine: 40, linesPerPage: 25),
			translator: translator
		)
		let lines = String(decoding: data, as: UTF8.self)
			.components(separatedBy: "\r\n")
			.filter { !$0.isEmpty }

		try verify(lines.count == 2)
		try verify(lines[0].hasPrefix("  "))
		try verify(lines[0].hasSuffix("-"))
		try verify(lines.allSatisfy { $0.count <= 40 })
		try verify(lines.map { $0.trimmingCharacters(in: .whitespaces) }
			.joined()
			.replacingOccurrences(of: "-", with: "").count == 43)
	}

	private static func realLiblouisOversizedWordExportsWithinFortyCells() async throws {
		let data = try await BRFWriter.write(
			markdown: "pneumonoultramicroscopicsilicovolcanoconiosis",
			title: "",
			grade: .grade1,
			pageSetup: .standard,
			translator: LiblouisBridge.shared
		)
		let lines = String(decoding: data, as: UTF8.self)
			.components(separatedBy: "\r\n")
			.filter { !$0.isEmpty }

		try verify(lines.count > 1)
		try verify(lines[0].hasSuffix("-"))
		try verify(lines.allSatisfy { $0.count <= 40 })
	}

	private static func oversizedSequencePrefersAnExistingHyphen() throws {
		let lines = BRFWriter.wrapped(
			"abc-defgh",
			width: 6,
			start: 0,
			runover: 0
		)

		try verify(lines == ["abc-", "defgh"])
	}

	private static func oversizedListWordUsesTheListRunoverMargin() async throws {
		let translator = RecordingTranslator()
		let data = try await BRFWriter.write(
			markdown: "- \(String(repeating: "a", count: 43))",
			title: "",
			grade: .grade2,
			pageSetup: .init(cellsPerLine: 40, linesPerPage: 25),
			translator: translator
		)
		let lines = String(decoding: data, as: UTF8.self)
			.components(separatedBy: "\r\n")
			.filter { !$0.isEmpty }

		try verify(lines.count == 3)
		try verify(lines[0] == "_4")
		try verify(lines.dropFirst().allSatisfy { $0.hasPrefix("  ") })
		try verify(lines.allSatisfy { $0.count <= 40 })
	}

	private static func authoredHeadingFollowsIntroductoryText() async throws {
		let translator = RecordingTranslator()
		_ = try await BRFWriter.write(markdown: "Field notes.\n\n# The Winter Garden", title: "Draft 4",
									grade: .grade2, translator: translator)
		let inputs = await translator.inputs.map(\.text)
		try verify(inputs == ["Field notes.", "The Winter Garden"])
	}

	private static func matchingTitleHeadingIsTranslatedOnlyOnce() async throws {
		let translator = RecordingTranslator()
		_ = try await BRFWriter.write(
			markdown: "# Same title\n\nBody.",
			title: "Same title",
			grade: .grade2,
			translator: translator
		)

		let inputs = await translator.inputs
		try verify(inputs.filter { $0.text == "Same title" }.count == 1)
	}

	private static func taskStateIsIncludedInTranslation() async throws {
		let translator = RecordingTranslator()
		_ = try await BRFWriter.write(
			markdown: "- [x] Finished\n- [ ] Waiting",
			title: "",
			grade: .grade2,
			translator: translator
		)

		let text = await translator.inputs.map(\.text)
		try verify(text.contains("Completed:"))
		try verify(text.contains("Not completed:"))
	}

	private static func tableCellsPreserveInlineEmphasis() async throws {
		let translator = RecordingTranslator()
		_ = try await BRFWriter.write(
			markdown: "| Name |\n| --- |\n| **Important** |",
			title: "",
			grade: .grade2,
			translator: translator
		)

		let inputs = await translator.inputs
		let emphasized = inputs.first { $0.text == "Important" }
		try verify(emphasized != nil)
		try verify(emphasized?.typeforms.allSatisfy { $0.contains(.bold) } == true)
	}

	private static func emphasizedGradeTwoDocumentUsesCustomSmallPages() async throws {
		let markdown = """
		This is about **braille confidence drift**.

		**EXPECT. EXPOSE. ENABLE. EMPOWER. ENJOY.**

		**Maximum literacy. Maximum independence. Maximum choice.**
		"""
		let data = try await BRFWriter.write(
			markdown: markdown,
			title: "Braille Confidence",
			grade: .grade2,
			pageSetup: .init(cellsPerLine: 20, linesPerPage: 10),
			translator: LiblouisBridge.shared
		)
		let pages = String(decoding: data, as: UTF8.self)
			.components(separatedBy: "\r\n\u{000C}")

		try verify(pages.count > 1)
		for page in pages {
			var lines = page.components(separatedBy: "\r\n")
			if lines.last?.isEmpty == true { lines.removeLast() }
			try verify(lines.count <= 10)
			try verify(lines.allSatisfy { $0.count <= 20 })
		}
	}

	private static func displayPurposePreservesExistingOutput() async throws {
		let translator = RecordingTranslator()
		let implicit = try await BRFWriter.write(
			markdown: "A short document.",
			title: "Title",
			grade: .grade2,
			pageSetup: .init(cellsPerLine: 20, linesPerPage: 10),
			translator: translator
		)
		let explicit = try await BRFWriter.write(
			markdown: "A short document.",
			title: "Title",
			grade: .grade2,
			pageSetup: .init(cellsPerLine: 20, linesPerPage: 10),
			outputPurpose: .brailleDisplay,
			translator: RecordingTranslator()
		)

		try verify(implicit == explicit)
	}

	private static func embossedPagesReserveAndNumberTheFinalLine() async throws {
		let data = try await BRFWriter.write(
			markdown: Array(repeating: "One two three four five.", count: 20)
				.joined(separator: "\n\n"),
			title: "",
			grade: .grade1,
			pageSetup: .init(cellsPerLine: 20, linesPerPage: 10),
			outputPurpose: .embossedPages,
			translator: LiblouisBridge.shared
		)
		let output = String(decoding: data, as: UTF8.self)
		try verify(output.hasSuffix("\r\n"))
		let withoutFinalCRLF = String(output.dropLast())
		let pages = withoutFinalCRLF.components(separatedBy: "\r\n\u{000C}")

		try verify(pages.count > 1)
		for (index, page) in pages.enumerated() {
			let lines = page.components(separatedBy: "\r\n")
			let expectedNumber = try BRFWriter.asciiBraille(
				try await LiblouisBridge.shared.translate("\(index + 1)", grade: .grade1)
			)
			try verify(lines.count == 10)
			try verify(lines.allSatisfy { $0.count <= 20 })
			try verify(lines.last?.count == 20)
			try verify(lines.last?.hasSuffix(expectedNumber) == true)
		}
	}

	private static func embossedPagesRequireRoomForContentAndPageNumber() async throws {
		do {
			_ = try await BRFWriter.write(
				markdown: "Text",
				title: "",
				grade: .grade2,
				pageSetup: .init(cellsPerLine: 20, linesPerPage: 1),
				outputPurpose: .embossedPages,
				translator: RecordingTranslator()
			)
			try verify(false, "Accepted a numbered page without room for content")
		} catch BRFExportError.pageTooShortForPageNumber {}
	}

	private static func embossedPagesWithoutNumbersUseEverySelectedLine() async throws {
		let data = try await BRFWriter.write(
			markdown: Array(repeating: "One.", count: 20)
				.joined(separator: "\n\n"),
			title: "",
			grade: .grade2,
			pageSetup: .init(cellsPerLine: 20, linesPerPage: 10),
			outputPurpose: .embossedPages,
			includeBraillePageNumbers: false,
			translator: RecordingTranslator()
		)
		let output = String(decoding: data, as: UTF8.self)
		let withoutFinalCRLF = String(output.dropLast(2))
		let pages = withoutFinalCRLF.components(separatedBy: "\r\n\u{000C}")

		try verify(pages.count == 2)
		for page in pages {
			let lines = page.components(separatedBy: "\r\n")
			try verify(lines.count == 10)
			try verify(lines.allSatisfy { $0.count <= 20 })
		}
	}

	private static func brfLinksKeepTheirDestinationsWithoutDuplicatingBareURLs() async throws {
		let translator = RecordingTranslator()
		_ = try await BRFWriter.write(
			markdown: "[Guide](https://example.com) and <https://openai.com>.",
			title: "",
			grade: .grade2,
			translator: translator
		)

		let inputs = await translator.inputs.map(\.text)
		try verify(inputs.contains("Guide"))
		try verify(inputs.contains("(https://example.com)"))
		try verify(inputs.filter { $0 == "https://openai.com" }.count == 1)
	}

	private static func internalLinksKeepTheirLabelsWithoutPrintingFragments() async throws {
		let translator = RecordingTranslator()
		_ = try await BRFWriter.write(
			markdown: "[Introduction](#introduction)",
			title: "",
			grade: .grade2,
			translator: translator
		)

		let inputs = await translator.inputs.map(\.text)
		try verify(inputs.contains("Introduction"))
		try verify(!inputs.contains { $0.contains("#introduction") })
	}

	private static func longElectronicAddressUsesUEBContinuationInsteadOfHyphen() async throws {
		let destination = "https://example.com/" + String(repeating: "a", count: 50)
		let data = try await BRFWriter.write(
			markdown: "[Guide](\(destination))",
			title: "",
			grade: .grade2,
			pageSetup: .init(cellsPerLine: 20, linesPerPage: 25),
			translator: RecordingTranslator()
		)
		let output = String(decoding: data, as: UTF8.self)

		try verify(output.contains("\""))
		try verify(!output.contains("-"))
		try verify(output.components(separatedBy: "\r\n")
			.allSatisfy { $0.count <= 20 })
	}

	private static func unorderedItemsUseBrailleBulletsAndSeparateLines() async throws {
		let translator = RecordingTranslator()
		let data = try await BRFWriter.write(
			markdown: "- First\n- Second\n- Third",
			title: "",
			grade: .grade2,
			translator: translator
		)
		let lines = String(decoding: data, as: UTF8.self)
			.components(separatedBy: "\r\n")
			.filter { !$0.isEmpty }

		try verify(lines.count == 3)
		try verify(lines.allSatisfy { $0.hasPrefix("_4 ") })
	}

	private static func nestedListUsesOneCommonRunoverCell() async throws {
		let translator = RecordingTranslator()
		let data = try await BRFWriter.write(
			markdown: "- Outer item with enough words to wrap here\n  - Inner item with enough words to wrap too",
			title: "",
			grade: .grade2,
			pageSetup: .init(cellsPerLine: 20, linesPerPage: 25),
			translator: translator
		)
		let lines = String(decoding: data, as: UTF8.self)
			.components(separatedBy: "\r\n")
			.filter { !$0.isEmpty }

		try verify(lines.contains { $0.hasPrefix("    ") && !$0.hasPrefix("     ") })
		try verify(lines.contains { $0.hasPrefix("  _4 ") })
	}

	private static func preformattedWrappingPreservesSpacesAndBlankLines() throws {
		try verify(BRFWriter.wrappedPreformatted("a  b", width: 8, margin: 2) == ["  a  b"])
		try verify(BRFWriter.wrappedPreformatted("", width: 8, margin: 2) == ["  "])
	}

	private static func wrappedHeadingMovesIntactToTheNextPage() throws {
		let output = BRFWriter.paginate(
			[
				.init(lines: Array(repeating: "body", count: 6), isHeading: false),
				.init(
					lines: ["", "heading one", "heading two", "heading three"],
					isHeading: true
				),
				.init(lines: ["following"], isHeading: false)
			],
			linesPerPage: 10
		)
		let pages = output.components(separatedBy: "\r\n\u{000C}")

		try verify(pages.count == 2)
		try verify(!pages[0].contains("heading"))
		try verify(pages[1].contains("heading one\r\nheading two\r\nheading three"))
		try verify(pages[1].contains("heading three\r\nfollowing"))
	}

	private static func headingKeepsTheFirstFollowingLineOnItsPage() throws {
		let output = BRFWriter.paginate(
			[
				.init(lines: Array(repeating: "body", count: 6), isHeading: false),
				.init(lines: ["", "heading one", "heading two"], isHeading: true),
				.init(lines: ["following"], isHeading: false)
			],
			linesPerPage: 10
		)
		let pages = output.components(separatedBy: "\r\n\u{000C}")

		try verify(pages.count == 1)
		try verify(pages[0].contains("heading two\r\nfollowing"))
		let lines = pages[0].components(separatedBy: "\r\n")
			.filter { !$0.isEmpty }
		try verify(lines.count <= 10)
		try verify(lines.allSatisfy { $0.count <= 20 })
	}

	private static func codeTabsAreExpandedBeforeFixedCellTranslation() async throws {
		let translator = RecordingTranslator()
		_ = try await BRFWriter.write(
			markdown: "```\nleft\tright\n```",
			title: "",
			grade: .grade2,
			translator: translator
		)

		let inputs = await translator.inputs
		try verify(inputs.contains { $0.text == "left    right" })
		try verify(!inputs.contains { $0.text.contains("\t") })
	}

	private static func asciiConversionRejectsEightDotBrailleAndPrintText() throws {
		do {
			_ = try BRFWriter.asciiBraille("\u{2840}")
			try verify(false, "Invalid BRF input accepted")
		} catch is BRFExportError {}
		do {
			_ = try BRFWriter.asciiBraille("A")
			try verify(false, "Invalid BRF input accepted")
		} catch is BRFExportError {}
	}

	private static func everySixDotCellUsesStandardBrailleASCII() throws {
		var unicodeBraille = ""
		for value in 0..<64 {
			unicodeBraille.unicodeScalars.append(UnicodeScalar(0x2800 + value)!)
		}

		let expected = " A1B'K2L@CIF/MSP\"E3H9O6R^DJG>NTQ,*5<-U8V.%[$+X!&;:4\\0Z7(_?W]#Y)="
		try verify(try BRFWriter.asciiBraille(unicodeBraille) == expected)
	}

	private static func gradeTwoUsesExpectedUEBContractionsInBRF() async throws {
		let unicodeBraille = try await LiblouisBridge.shared.translate(
			"words how show Markdown",
			grade: .grade2
		)

		try verify(try BRFWriter.asciiBraille(unicodeBraille) == "^WS H[ %[ ,M>KD[N")
	}

	private static func owAndWordsCellsUseStandardBRFCharacters() async throws {
		let ow = try await LiblouisBridge.shared.translate("ow", grade: .grade2)
		let words = try await LiblouisBridge.shared.translate("words", grade: .grade2)

		try verify(try BRFWriter.asciiBraille(ow) == "[")
		try verify(try BRFWriter.asciiBraille(words) == "^WS")
	}

	private static func documentUsesOnlyStandardBRFAndExpectedContractions() async throws {
		let markdown = "# Welcome to ghostWriter Markdown\n\nWrite with words. Find out how Markdown works."
		let data = try await BRFWriter.write(
			markdown: markdown,
			title: "Welcome to ghostWriter Markdown",
			grade: .grade2,
			pageSetup: .standard,
			translator: LiblouisBridge.shared
		)
		let allowed = Set(
			" A1B'K2L@CIF/MSP\"E3H9O6R^DJG>NTQ,*5<-U8V.%[$+X!&;:4\\0Z7(_?W]#Y)="
				.utf8
		).union([10, 12, 13])
		let brf = String(decoding: data, as: UTF8.self)

		try verify(data.allSatisfy { allowed.contains($0) })
		try verify(brf.contains("^WS"))
		try verify(brf.contains("H["))
	}
	private static func localizedDescriptions() async throws {
		let markdown = """
		- [x] First
		- [ ] Second

		| Name |
		| --- |
		| Example |

		![Moon](moon.png)

		![Map](map.png "tactile")
		"""
		let expected: [(BrailleGrade, [String])] = [
			(.grade2, ["Completed:", "Not completed:", "Row 1", "Image: Moon", "Tactile graphic: Map"]),
			(.germanGrade1, ["Erledigt:", "Nicht erledigt:", "Zeile 1", "Bild: Moon", "Taktile Grafik: Map"]),
			(.spanishGrade2, ["Completado:", "No completado:", "Fila 1", "Imagen: Moon", "Gráfico táctil: Map"]),
			(.dutchUncontracted, ["Voltooid:", "Niet voltooid:", "Rij 1", "Afbeelding: Moon", "Voelbare afbeelding: Map"])
		]
		for (grade, labels) in expected {
			let translator = RecordingTranslator()
			_ = try await BRFWriter.write(markdown: markdown, title: "", grade: grade, translator: translator)
			let inputs = await translator.inputs.map(\.text)
			for label in labels { try verify(inputs.contains(label), "Missing BRF label \(label)") }
		}
	}

	private static func savedFiles(root: URL) async throws {
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
		let destination = root.appendingPathComponent("Sample.brf")
		let translator = LiblouisBridge.shared
		let markdown = """
		# Notes

		A **short** paragraph with a [link](https://example.org) and a note.[^1]

		> A quotation

		---

		- [x] First
		- [ ] Second

		[^1]: A note.
		"""
		let allowed = Set(32...95).union([10, 12, 13])
		for grade in BrailleGrade.allCases {
			for purpose in [BRFWriter.OutputPurpose.brailleDisplay, .embossedPages] {
				let numbered = purpose == .embossedPages
				let setup = numbered ? BRFWriter.PageSetup(cellsPerLine: 20, linesPerPage: 6) : .standard
				let data = try await BRFWriter.write(markdown: markdown, title: "Notes", grade: grade,
					pageSetup: setup, outputPurpose: purpose, translator: translator)
				var request = DocumentExporter()
				request.format = .brf
				request.brf = .init(grade: grade, purpose: purpose, customLayout: numbered, customPage: setup)
				let writer = try await request.prepareExport(source: nil, to: destination, language: grade.languageTag,
					snapshot: Data(markdown.utf8), title: "Notes")
				try writer.write()
				let saved = try Data(contentsOf: destination)
				try verify(saved == data && !saved.isEmpty && saved.allSatisfy { allowed.contains(Int($0)) })
				let output = String(decoding: saved, as: UTF8.self)
				try verify(output.hasSuffix("\r\n"))
				let pages = String(output.dropLast()).components(separatedBy: "\r\n\u{C}")
				if numbered { try verify(pages.count > 1) }
				for (index, page) in pages.enumerated() {
					let lines = page.components(separatedBy: "\r\n")
					try verify(lines.count <= setup.linesPerPage)
					try verify(lines.allSatisfy { $0.count <= setup.cellsPerLine && !$0.contains(where: \.isNewline) })
					if numbered {
						let number = try BRFWriter.asciiBraille(try await translator.translate("\(index + 1)", grade: grade))
						try verify(lines.count == setup.linesPerPage && lines.last?.count == setup.cellsPerLine)
						try verify(lines.last?.hasSuffix(number) == true)
					}
				}
			}
		}
		let previous = try Data(contentsOf: destination)
		let cancelled = Task {
			withUnsafeCurrentTask { $0?.cancel() }
			var request = DocumentExporter()
			request.format = .brf
			try await request.prepareExport(source: nil, to: destination, language: "en", snapshot: Data(markdown.utf8)).write()
		}
		do {
			try await cancelled.value
			try verify(false, "Cancelled BRF export completed")
		} catch is CancellationError {}
		try verify(try Data(contentsOf: destination) == previous)
		let recovered = try await BRFWriter.write(markdown: "brown words", title: "", grade: .grade2, translator: translator)
		try verify(String(decoding: recovered, as: UTF8.self).contains("BR[N ^WS"))
	}

	private static func exportOptions(root: URL) async throws {
		let suite = "BRF-" + UUID().uuidString
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }
		let settings = AppSettings(defaults: defaults)
		try verify(settings.brfOptions(for: "en-US") == BRFWriter.Options())
		try verify(settings.brfOptions(for: "es-MX").grade == .spanishGrade1)
		try verify(settings.brfOptions(for: "de-CH").grade == .germanGrade1)
		try verify(settings.brfOptions(for: "nl-NL").grade == .dutchUncontracted)
		let library = DocumentStorage(root: root.appendingPathComponent("Library"))
		try library.prepare()
		let source = library.root.appendingPathComponent("Notes.md")
		let destination = root.appendingPathComponent("Notes.brf")
		let original = Data("\u{feff}# Notes\r\n\r\nEl tren de Madrid\r\n\r\n![Mapa](missing.png)".utf8)
		try original.write(to: source)
		var request = DocumentExporter()
		request.format = .brf
		try verify(request.format.contentType.preferredFilenameExtension == "brf")
		request.brf = .init(grade: .spanishGrade2, purpose: .embossedPages, includePageNumbers: false,
			customLayout: true, customPage: .init(cellsPerLine: 24, linesPerPage: 8))
		try verify(settings.brfOptions(for: "es").grade == .spanishGrade1)
		let plan = try await request.prepareExport(source: source, to: destination, language: "es")
		try verify(!plan.review.required && plan.copies.isEmpty && plan.folder == nil)
		try plan.write()
		let expected = try await BRFWriter.write(markdown: "# Notes\n\nEl tren de Madrid\n\n![Mapa](missing.png)",
			title: "Notes", grade: .spanishGrade2, pageSetup: request.brf.page, outputPurpose: .embossedPages,
			includeBraillePageNumbers: false, translator: LiblouisBridge.shared)
		try verify(try Data(contentsOf: destination) == expected)
		try verify(try Data(contentsOf: source) == original)
		settings.rememberBRF(request.brf, for: "es-MX")
		let reloaded = AppSettings(defaults: defaults)
		try verify(reloaded.brfOptions(for: "es-ES") == request.brf)
		try verify(reloaded.brfOptions(for: "en").grade == .grade2)
		request.brf.customLayout = false
		try verify(request.brf.page == .standard)
		reloaded.rememberBRF(request.brf, for: "es")
		var restored = settings.brfOptions(for: "es")
		try verify(!restored.customLayout && restored.page == .standard)
		restored.customLayout = true
		try verify(restored.page == .init(cellsPerLine: 24, linesPerPage: 8))
		defaults.set(0, forKey: "brfCellsPerLine")
		defaults.set(-1, forKey: "brfLinesPerPage")
		try verify(settings.brfOptions(for: "es").customPage == .standard)
		request.brf = .init()
		request.usesSmartPunctuation = true
		let smart = try await request.prepareExport(source: nil, to: destination, language: "en",
			snapshot: Data("\"Yes\"... and `code...`".utf8), title: "Notes...")
		let formatted = try await BRFWriter.write(markdown: "“Yes”… and `code...`", title: "Notes…",
			grade: .grade2, translator: LiblouisBridge.shared)
		try verify(smart.data == formatted)
	}
}
