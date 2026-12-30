import Foundation

enum CompilationBRFExportChecks {
	@MainActor static func run(root: URL) async throws {
		let originals = try CompilationTextExportChecks.chapters(in: root)
		let target = root.appendingPathComponent("Book.brf")
		var options = DocumentExporter()
		options.format = .brf
		options.includesLinkedFiles = true
		for grade in BrailleGrade.allCases {
			let passage = EBrailleValidationChecks.samplePassage(grade)
			let expected = try reference(passage, grade: grade)
			let sources = originals.enumerated().map { index, source in
				let name = index == 0 ? "one" : "two"
				let body = String(repeating: passage + "\n\n", count: 14)
				return CompilationSource(sourceURL: source.sourceURL,
					markdown: "# \(name)\n\n" + body + "![map](missing.png)",
					language: source.language, libraryRoot: root)
			}
			options.brf.grade = grade
			for numbered in [false, true] {
				options.brf.purpose = numbered ? .embossedPages : .brailleDisplay
				options.brf.customLayout = numbered
				options.brf.customPage = .init(cellsPerLine: 24, linesPerPage: 8)
				try await CompilationFileWriter.write(title: "Book", sources: sources, to: target,
					options: options, preservesHeadings: false)
				let data = try Data(contentsOf: target)
				try verify(data.allSatisfy { (32...95).contains($0) || [10, 12, 13].contains($0) })
				let text = String(decoding: data, as: UTF8.self)
				try verify(text.hasSuffix("\r\n"))
				let pages = text.components(separatedBy: "\r\n\u{c}")
				let page = options.brf.page
				try verify(pages.count > 1)
				let first = try reference("one", grade: grade)
				let second = try reference("two", grade: grade)
				var titles = [String]()
				var matches = 0
				for (index, value) in pages.enumerated() {
					var lines = value.components(separatedBy: "\r\n")
					if index == pages.count - 1 { lines.removeLast() }
					try verify(lines.count <= page.linesPerPage && lines.allSatisfy { $0.count <= page.cellsPerLine })
					if numbered {
						let number = try await LiblouisBridge.shared.translate(String(index + 1), grade: grade)
						try verify(lines.count == page.linesPerPage && lines.last?.count == page.cellsPerLine)
						try verify(try lines.removeLast().trimmingCharacters(in: .whitespaces) == BRFWriter.asciiBraille(number))
					}
					for line in lines {
						let cells = line.trimmingCharacters(in: .whitespaces)
						if cells == first || cells == second { titles.append(cells) }
						if cells == expected { matches += 1 }
					}
				}
				try verify(titles == [first, second] && matches == 28, "\(grade.tableName) \(titles) \(matches)")
			}
		}
		let original = try Data(contentsOf: target)
		options.brf.customPage.cellsPerLine = 0
		do {
			try await CompilationFileWriter.write(title: "Book", sources: originals, to: target, options: options)
			throw CheckFailure()
		} catch BRFExportError.invalidPageSetup {}
		options.brf = BRFWriter.Options()
		let request = options
		let cancelled = Task {
			withUnsafeCurrentTask { $0?.cancel() }
			try await CompilationFileWriter.write(title: "Book", sources: originals, to: target, options: request)
		}
		do {
			try await cancelled.value
			throw CheckFailure()
		} catch is CancellationError {}
		try verify(try Data(contentsOf: target) == original)
		try await CompilationFileWriter.write(title: "Book", sources: originals, to: target, options: options)
		try verify(try Data(contentsOf: target) != original)
		print("Compilation BRF ten tables, ASCII, display and embossed pagination, cancellation and recovery passed")
	}

	private static func reference(_ text: String, grade: BrailleGrade) throws -> String {
		let process = Process()
		process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
		// The app bundles translation tables, but the BRF display table belongs to the CLI.
		process.environment = ProcessInfo.processInfo.environment.filter { $0.key != "LOUIS_TABLEPATH" }
		process.arguments = ["lou_translate", "-f", "en-us-brf.dis,\(grade.tableName)"]
		let input = Pipe()
		let output = Pipe()
		process.standardInput = input
		process.standardOutput = output
		try process.run()
		try input.fileHandleForWriting.write(contentsOf: Data((text + "\n").utf8))
		try input.fileHandleForWriting.close()
		let result = output.fileHandleForReading.readDataToEndOfFile()
		process.waitUntilExit()
		try verify(process.terminationStatus == 0)
		return String(decoding: result, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
	}
}
