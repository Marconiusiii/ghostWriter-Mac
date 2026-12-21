import Foundation

/// Converts prose only. Each chunk retains its formatting and protected chunks
/// supply context without being edited. Quote state is local to one paragraph.
nonisolated enum SmartPunctuation {
	struct Chunk {
		var text: String
		var protected = false
	}

	static func convert(_ chunks: [Chunk]) -> [String] {
		let characters = chunks.flatMap { Array($0.text) }
		var protected = chunks.flatMap { Array(repeating: $0.protected, count: $0.text.count) }
		// Bare URLs can occur in ordinary prose, not only parsed links.
		var tokenStart = 0
		for end in 0...characters.count where end == characters.count || characters[end].isWhitespace {
			let token = String(characters[tokenStart..<end])
			if token.contains("://") || token.hasPrefix("mailto:") || token.hasPrefix("www.") {
				for index in tokenStart..<end { protected[index] = true }
			}
			tokenStart = end + 1
		}
		var output = characters.map(String.init)
		var singleOpen = false
		var doubleOpen = false
		for index in characters.indices where !protected[index] {
			if characters[index] == ".", index + 2 < characters.count,
				(index == 0 || characters[index - 1] != "."),
				characters[index + 1] == ".", characters[index + 2] == ".",
				(index + 3 == characters.count || characters[index + 3] != "."),
				!protected[index + 1], !protected[index + 2] {
				output[index] = "…"
				output[index + 1] = ""
				output[index + 2] = ""
			}
			let mark = characters[index]
			guard mark == "'" || mark == "\"" || "‘’“”".contains(mark) else { continue }
			let before: Character? = index > 0 ? characters[index - 1] : nil
			let after: Character? = index + 1 < characters.count ? characters[index + 1] : nil
			if mark == "“" { doubleOpen = true; continue }
			if mark == "”" { doubleOpen = false; continue }
			if mark == "‘" { singleOpen = true; continue }
			if mark == "’" {
				if before?.isLetter != true || after?.isLetter != true { singleOpen = false }
				continue
			}
			if mark == "'" {
				if before?.isLetter == true && after?.isLetter == true {
					output[index] = "’"; continue
				}
				let suffix = String(characters.dropFirst(index + 1).prefix(6)).lowercased()
				let decade = suffix.prefix(while: { $0.isNumber })
				let isDecade = (decade.count == 2 || decade.count == 4) && suffix.dropFirst(decade.count).first == "s"
				let leadingElision = before?.isLetter != true && before?.isNumber != true
					&& (isDecade || ["tis", "twas", "twere", "em", "cause"].contains { word in
						suffix.hasPrefix(word) && (suffix.count == word.count || !Array(suffix)[word.count].isLetter)
					})
				if leadingElision { output[index] = "’"; continue }
				// A number followed by a mark may be a measurement. Keep it
				// literal unless it closes an already-open quotation.
				if before?.isNumber == true && !singleOpen { continue }
				let opens = !singleOpen && (before == nil || before!.isWhitespace || "([{—–\"“".contains(before!)) && after?.isWhitespace == false
				output[index] = opens ? "‘" : "’"
				singleOpen = opens
			} else {
				if before?.isNumber == true && !doubleOpen { continue }
				let opens = !doubleOpen && (before == nil || before!.isWhitespace || "([{—–‘".contains(before!)) && after?.isWhitespace == false
				output[index] = opens ? "“" : "”"
				doubleOpen = opens
			}
		}
		var offset = 0
		return chunks.map { chunk in
			defer { offset += chunk.text.count }
			return output[offset..<(offset + chunk.text.count)].joined()
		}
	}

	static func wordBlocks(_ values: [WordBlock]) throws -> [WordBlock] {
		try values.map { value in
			try Task.checkCancellation()
			switch value {
			case .paragraph(var paragraph):
				guard !paragraph.isCodeBlock, !paragraph.isThematicSeparator else { return value }
				let texts = convert(paragraph.runs.map { Chunk(text: $0.text, protected: $0.inlineCode || $0.image != nil) })
				for index in paragraph.runs.indices { paragraph.runs[index].text = texts[index] }
				return .paragraph(paragraph)
			case .table(var table):
				for row in table.rows.indices {
					table.rows[row].cells = try table.rows[row].cells.map(wordBlocks)
				}
				return .table(table)
			}
		}
	}
}
