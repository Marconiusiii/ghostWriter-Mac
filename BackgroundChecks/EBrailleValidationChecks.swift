import Foundation

enum EBrailleValidationChecks {
	static func run(root: URL) async throws {
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
		let source = root.appendingPathComponent("Atlas.md")
		let project = ProjectResourceResolver.Project(document: source, folders: [try ProjectFolder(root)], websiteRoot: nil)
		let svg = #"<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><circle cx="12" cy="12" r="8"/></svg>"#
		try Data(svg.utf8).write(to: root.appendingPathComponent("route.svg"))

		for grade in BrailleGrade.allCases {
			let passage = samplePassage(grade)
			let repeated = Array(repeating: passage, count: 10).joined(separator: " ")
			let markdown = """
			# Atlas

			## Coast

			### North

			#### River

			##### Port

			###### Bay

			\(passage)

			\(repeated)

			**bold**

			*italic*

			<u>underlined</u>

			`code`

			Café, niño, schön! 12.5% & 42.

			Before [link](https://example.org/) after.[^one] Again.[^one]

			1. \(repeated)
				- \(repeated)
			2. End

			- [x] Ready
			- [ ] Next

			> \(passage)

			| City | Distance |
			| --- | --- |
			| Paris | 12 |

			```
			let total = 42
			```

			![Route](route.svg "tactile")

			![Circle](route.svg)

			[^one]: Note.
			"""
			try Data(markdown.utf8).write(to: source)
			let target = root.appendingPathComponent(grade.tableName + ".ebrl")
			var options = DocumentExporter()
			options.format = .eBraille
			options.eBraille = EBrailleWriterChecks.publication
			options.eBraille.grade = grade
			options.eBraille.isCompleteTranscription = grade != .grade2
			let plan = try await options.prepareExport(source: source, to: target, language: grade.languageTag, project: project)
			try plan.write()
			let data = try Data(contentsOf: target)
			let html = try EBrailleWriterChecks.content(data)
			let package = try WordPackage.entries(from: data, paths: ["package.opf"])
			let opf = String(decoding: package["package.opf"] ?? Data(), as: UTF8.self)
			try verify(opf.contains("completeTranscription\">\(options.eBraille.isCompleteTranscription)<"))
			for level in 1...6 { try verify(html.contains("<h\(level) id="), "Heading \(level)") }
			for expected in ["<table>", "<blockquote>", "<pre>", "<ol", "<ul", "https://example.org/", "tactile-graphic"] {
				try verify(html.contains(expected), expected)
			}
			for (word, form) in [("bold", BrailleTypeform.bold), ("italic", .italic), ("underlined", .underline), ("code", .noContract)] {
				let input = BrailleInlineTranslation.styledInput(word, adding: form)
				let cells = try await LiblouisBridge.shared.translate(input, grade: grade)
				try verify(html.contains("<p>\(cells)</p>"), "\(grade.tableName) \(word)")
			}
			for state in [ExportListItem.TaskState.completed, .notCompleted] {
				let prefix = state.spokenPrefix(for: grade.languageTag)
				let cells = try await LiblouisBridge.shared.translate(prefix, grade: grade)
				try verify(html.contains(cells), prefix)
			}
			let punctuation = try await LiblouisBridge.shared.translate("Café, niño, schön! 12.5% & 42.", grade: grade)
			try verify(html.contains("<p>\(punctuation)</p>"), "Accents, punctuation and numbers")
			for alt in ["Route", "Circle"] {
				let cells = try await LiblouisBridge.shared.translate(alt, grade: grade)
				try verify(html.contains("alt=\"\(cells)\""), alt)
			}
			let refs = html.matches(of: /href="#([^"]+)"/)
			try verify(refs.count == 4, "Two references and their return links")
			for ref in refs { try verify(html.contains("id=\"\(ref.1)\"")) }

			try await validate(target, grade: grade, passage: passage, repeated: repeated)
			print("Verified \(grade.tableName) publication, back-translation and 20/32/40/80-cell layouts")
		}
	}

	static func samplePassage(_ grade: BrailleGrade) -> String {
		switch grade.languageTag {
		case "es": "el camino al mar"
		case "de": "der weg zum meer"
		case "nl": "de weg naar zee"
		default: "the quick brown fox"
		}
	}

	static func validate(_ target: URL, grade: BrailleGrade, passage: String, repeated: String) async throws {
		let paragraph = try await LiblouisBridge.shared.translate(repeated, grade: grade)
		let args = [target.path, "--table", grade.tableName]
		let report = try runScript("validate-ebraille", args + ["--expect-paragraph", passage])
		try verify(report.contains("source paragraph matched in both directions"))
		for width in [20, 32, 40, 80] {
			let preview = try runScript("preview-ebraille-layout", args + ["--braille", "--width", String(width)])
			try checkLayout(preview, width: width, grade: grade, paragraph: paragraph)
		}
	}

	private static func runScript(_ name: String, _ arguments: [String]) throws -> String {
		let process = Process()
		process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
		process.arguments = ["python3", "-B", "Scripts/\(name).py"] + arguments
		let pipe = Pipe()
		process.standardOutput = pipe
		process.standardError = pipe
		try process.run()
		let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
		process.waitUntilExit()
		try verify(process.terminationStatus == 0, "\(name) \(arguments)\n\(output)")
		return output
	}

	private static func checkLayout(_ preview: String, width: Int, grade: BrailleGrade, paragraph: String) throws {
		let context = "\(grade.tableName), \(width) cells"
		var starts = Set<String>()
		var continuations = Set<String>()
		var paragraphs = [String]()
		var previous = ""
		var runover = 0
		for line in preview.split(separator: "\n").dropFirst() {
			let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
			guard fields.count == 3 else { throw CheckFailure() }
			let cells = fields[2]
			let margin = cells.prefix { $0 == "\u{2800}" }.count
			try verify(cells.count <= width, context)
			switch fields[0] {
			case "center":
				try verify(fields[1] == "h1" && (0...1).contains(width - cells.count - margin), context)
				starts.insert("center")
			case "continue":
				try verify(margin >= runover, context)
				if previous == "p 3-1" {
					paragraphs[paragraphs.count - 1] += "\u{2800}" + cells.dropFirst(runover)
				}
				continuations.insert(previous)
			default:
				let positions = fields[0].split(separator: "-").compactMap { Int($0) }
				// The US underline indicator includes its own leading blank cell.
				try verify(positions.count == 2 && margin >= positions[0] - 1, "\(context) \(line)")
				runover = positions[1] - 1
				previous = "\(fields[1]) \(fields[0])"
				if previous == "p 3-1" { paragraphs.append(String(cells.dropFirst(2))) }
				starts.insert(previous)
			}
		}
		try verify(paragraphs.contains(paragraph), "Wrapped paragraph changed at \(context)")
		for key in ["center", "h2 5-5", "h3 7-7", "h4 7-7", "h5 7-7", "h6 7-7", "p 3-1", "p 5-3", "li 1-5", "li 3-5", "pre 3-3"] {
			try verify(starts.contains(key), "\(context) missing \(key) in \(starts)")
		}
		for key in ["p 3-1", "li 1-5", "li 3-5"] {
			try verify(continuations.contains(key), "\(context) no continuation for \(key)")
		}
	}
}
