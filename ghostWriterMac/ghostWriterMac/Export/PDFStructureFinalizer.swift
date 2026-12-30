//
//  PDFStructureFinalizer.swift
//  ghostWriter
//
//  Completes structure information that Core Graphics references but does not
//  serialize: the parent tree, page and link annotation parent keys, Link
//  object references, and Figure alt text. Writes a single cross-reference table
//  for the finished document.
//

import CoreGraphics
import Foundation

nonisolated enum PDFStructureFinalizer {
	struct LinkAnnotation {
		let name: String
		let rectangles: [CGRect]
		let sourceID: String?
		let targetID: String?
	}

	static func finalizing(
		_ data: Data,
		language: String,
		figureAlternativeTexts: [String],
		actualTexts: [String],
		pageLinks: [Int: [LinkAnnotation]] = [:],
		headingDestinations: [[String]],
		orderedLists: [Bool],
		noteIDs: [String],
		continuedDepths: [Int],
		sectionLanguages: [String] = []
	) throws -> Data {
		guard let result = completeStructure(
			data, language: language,
			figureAlternativeTexts: figureAlternativeTexts,
			actualTexts: actualTexts,
			pageLinks: pageLinks,
			headingDestinations: headingDestinations,
			orderedLists: orderedLists,
			noteIDs: noteIDs,
			continuedDepths: continuedDepths,
			sectionLanguages: sectionLanguages
		) else { throw PDFExportError.couldNotCreateDocument }
		return result
	}

	private struct PDFObject {
		let number: Int
		let generation: Int
		let body: String
	}

	private struct Replacement {
		let number: Int
		let generation: Int
		let body: String
	}

	private static func completeStructure(
		_ data: Data,
		language: String,
		figureAlternativeTexts: [String],
		actualTexts: [String],
		pageLinks: [Int: [LinkAnnotation]] = [:],
		headingDestinations: [[String]],
		orderedLists: [Bool],
		noteIDs: [String],
		continuedDepths: [Int],
		sectionLanguages: [String]
	) -> Data? {
		let objects = dictionaryObjects(in: data)
		guard let structureRoot = objects.first(where: {
			hasName("StructTreeRoot", for: "Type", in: $0.body)
		}) else { return nil }

		let pages = objects.filter {
			hasName("Page", for: "Type", in: $0.body)
		}
		guard !pages.isEmpty else { return nil }

		let text = String(decoding: data, as: UTF8.self)
		guard let trailer = lastTrailer(in: text),
				let previousOffset = lastStartXref(in: text),
				let rootReference = indirectReference("/Root", in: trailer)
		else { return nil }

		let oldSize = dictionaryValue("/Size", in: trailer).flatMap(Int.init)
			?? ((objects.map(\.number).max() ?? 0) + 1)
		let parentTreeNumber = indirectReference(
			"/ParentTree",
			in: structureRoot.body
		).flatMap { Int($0.split(separator: " ").first ?? "") } ?? oldSize

		let byID = Dictionary(uniqueKeysWithValues: objects.map { ($0.number, $0) })
		guard let joins = continuations(root: structureRoot, objects: byID, depths: continuedDepths) else { return nil }
		func owner(_ id: Int) -> Int { joins[id] ?? id }

		// A simple item's text belongs directly to LBody. Keep compound and
		// continued bodies intact, including links, figures and nested lists.
		let continued = Set(joins.keys).union(joins.values)
		var directBodies: [Int: PDFObject] = [:]
		for body in objects where hasName("LBody", for: "S", in: body.body) {
			guard !continued.contains(body.number), let children = childIDs(body),
				children.count == 1, let id = children.first, !continued.contains(id),
				let span = byID[id], hasName("Span", for: "S", in: span.body),
				integerValue("/K", in: span.body) != nil,
				indirectReference("/Pg", in: span.body) != nil else { continue }
			directBodies[id] = body
		}

		let pageIndexByObject = Dictionary(
			uniqueKeysWithValues: pages.enumerated().map { ($0.element.number, $0.offset) }
		)
		let artifacts = objects.filter { hasName("NonStruct", for: "S", in: $0.body) }
		let artifactObjects = Set(artifacts.map(\.number))
		var artifactMCIDs: [Int: Set<Int>] = [:]
		for artifact in artifacts {
			guard let page = indirectReference("/Pg", in: artifact.body)?.split(separator: " ").first.flatMap({ Int($0) }),
					let index = pageIndexByObject[page], let mcid = integerValue("/K", in: artifact.body) else { return nil }
			artifactMCIDs[index, default: []].insert(mcid)
		}
		var parentEntries = [[Int: String]](repeating: [:], count: pages.count)

		for object in objects where hasName("StructElem", for: "Type", in: object.body) {
			guard let pageReference = indirectReference("/Pg", in: object.body),
					let pageNumber = Int(pageReference.split(separator: " ").first ?? ""),
					let pageIndex = pageIndexByObject[pageNumber],
					let markedContentID = integerValue("/K", in: object.body)
			else { continue }
			if artifactObjects.contains(object.number) { continue }
			let leaf = directBodies[object.number] ?? object
			parentEntries[pageIndex][markedContentID] = "\(owner(leaf.number)) \(leaf.generation) R"
		}

		guard let catalog = objects.first(where: { hasName("Catalog", for: "Type", in: $0.body) }) else { return nil }
		let languageTag = language.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
		// The file header declares the final version. Quartz may leave its
		// earlier version in the catalog even after PDF 2.0 tags are added.
		let catalogBody = catalog.body.replacingOccurrences(of: #"/Version\s*/\d+\.\d+\b"#,
															with: "", options: .regularExpression)
		var replacements = [Replacement(number: catalog.number, generation: catalog.generation,
										body: catalogBody + " /Lang (\(languageTag)) /ViewerPreferences << /DisplayDocTitle true >>")]
		var targets: [String: Int] = [:]
		guard let documentRef = indirectReference("/K", in: structureRoot.body),
				let documentID = Int(documentRef.prefix { $0.isNumber }),
				let document = byID[documentID], hasName("Document", for: "S", in: document.body) else { return nil }

		// Match logical elements in reading order, including nested lists. Quartz
		// object numbers describe serialization order and can differ from this order.
		var pending = [documentID]
		var visited = Set<Int>()
		var headings: [PDFObject] = []
		var sections: [PDFObject] = []
		var lists: [PDFObject] = []
		while let id = pending.popLast() {
			guard visited.insert(id).inserted, let element = byID[id] else { return nil }
			if let children = childIDs(element) { pending.append(contentsOf: children.reversed()) }
			guard owner(id) == id else { continue }
			if hasName("Sect", for: "S", in: element.body) { sections.append(element) }
			if hasName("L", for: "S", in: element.body) { lists.append(element) }
			if element.body.range(of: #"/S\s*/H[1-6]\b"#, options: .regularExpression) != nil {
				headings.append(element)
			}
		}
		guard headings.count == headingDestinations.count, lists.count == orderedLists.count,
			sections.count == sectionLanguages.count else { return nil }
		// Only the first fragment of each section survives the page-continuation merge.
		for (section, language) in zip(sections, sectionLanguages) {
			replacements.append(Replacement(number: section.number, generation: section.generation,
				body: replacingPDFString("/Lang", with: language, in: section.body)))
		}
		for (heading, identifiers) in zip(headings, headingDestinations) {
			for id in identifiers { targets[id] = heading.number }
		}
		for (list, ordered) in zip(lists, orderedLists) {
			let numbering = ordered ? "Decimal" : "Disc"
			replacements.append(Replacement(number: list.number, generation: list.generation,
				body: list.body + " /A << /O /List /ListNumbering /\(numbering) >>"))
		}
		let notes = objects.filter { hasName("Note", for: "S", in: $0.body) }
		guard notes.count == noteIDs.count else { return nil }
		for (note, id) in zip(notes, noteIDs) { targets[id] = owner(note.number) }
		let namespace = oldSize + 2
		var citationsByNote: [Int: [Int]] = [:]
		// Both footnote references and annotations follow the marked content
		// order within a page. Index once, even for documents with many pages.
		var leaves: [String: [(order: Int, link: PDFObject)]] = [:]
		for object in objects {
			guard hasName("Link", for: "S", in: object.body),
				hasName("StructElem", for: "Type", in: object.body),
				let order = integerValue("/K", in: object.body),
				let page = indirectReference("/Pg", in: object.body) else { continue }
			leaves[page, default: []].append((order, object))
		}
		let pageLeaves = leaves.mapValues { $0.sorted { $0.order < $1.order }.map(\.link) }
		for (index, page) in pages.enumerated() {
			let links = pageLeaves["\(page.number) \(page.generation) R"] ?? []
			for (entry, link) in zip(pageLinks[index + 1] ?? [], links) {
				guard let id = entry.sourceID else { continue }
				guard let parent = indirectReference("/P", in: link.body),
						let number = Int(parent.prefix { $0.isNumber }),
						let reference = byID[number],
						hasName("Reference", for: "S", in: reference.body) else { return nil }
				guard let noteID = entry.targetID, let note = targets[noteID] else { return nil }
				let citation = owner(reference.number)
				if targets[id] == nil {
					citationsByNote[note, default: []].append(citation)
					guard let canonical = byID[citation] else { return nil }
					replacements.append(Replacement(number: citation, generation: canonical.generation,
						body: canonical.body + " /Ref [ \(note) 0 R ]"))
				}
				targets[id] = citation
			}
		}
		for header in objects where hasName("TH", for: "S", in: header.body) {
			replacements.append(Replacement(number: header.number, generation: header.generation,
											body: header.body + " /A << /O /Table /Scope /Column >>"))
		}
		for (index, page) in pages.enumerated() {
			replacements.append(Replacement(
				number: page.number,
				generation: page.generation,
				body: replacingInteger("/StructParents", with: index, in: page.body)
					+ (page.body.contains("/Tabs") ? "" : " /Tabs /S")
			))
		}

		// CGPDFContext emits one Link leaf for each linked text fragment and
		// appends its annotation in drawing order. Match within each page,
		// using MCID order for the leaves and Annots order for the annotations.
		// Never guess a pairing if the page has a different number of each.
		// Keep the same viewport for readers using the structural destination
		// and readers following its page destination.
		var destinationViews: [String: String] = [:]
		if !targets.isEmpty {
			let source = text as NSString
			let pattern = #"(?m)^(\d+)\s+(\d+)\s+obj\s*\[\s*\d+\s+\d+\s+R\s+(/XYZ\s+[-.\d]+\s+[-.\d]+\s+[-.\d]+)\s*\]"#
			guard let expression = try? NSRegularExpression(pattern: pattern) else { return nil }
			for match in expression.matches(in: text, range: NSRange(location: 0, length: source.length)) {
				let number = source.substring(with: match.range(at: 1))
				let generation = source.substring(with: match.range(at: 2))
				destinationViews["\(number) \(generation) R"] = source.substring(with: match.range(at: 3))
			}
		}
		var objectReferences: [Int: String] = [:]
		var annotationParents: [String] = []
		for (index, page) in pages.enumerated() {
			let pageReference = "\(page.number) \(page.generation) R"
			let links = pageLeaves[pageReference] ?? []
			let annotations = annotationReferences(in: page.body, documentText: text).compactMap { number in
				byID[number]
			}.filter { hasName("Link", for: "Subtype", in: $0.body) }
			guard links.count == annotations.count else { return nil }
			let metadata = pageLinks[index + 1] ?? []
			guard metadata.count == links.count else { return nil }
			for (offset, pair) in zip(links, annotations).enumerated() {
				let (link, annotation) = pair
				guard let mcid = integerValue("/K", in: link.body) else { continue }
				let key = pages.count + annotationParents.count
				let reference = "\(annotation.number) \(annotation.generation) R"
				let objectReference = "<< /Type /OBJR /Obj \(reference) /Pg \(pageReference) >>"
				objectReferences[link.number] = objectReference
				let children = "/K [ \(mcid) \(objectReference) ]"
				var body = link.body.replacingOccurrences(
					of: #"/K\s+\d+"#, with: children, options: .regularExpression
				)
				var annotationBody = replacingInteger("/StructParent", with: key, in: annotation.body)
				let entry = metadata[offset]
				if entry.sourceID != nil {
					body = replacingPDFString("/Alt", with: entry.name, in: body)
				} else {
					annotationBody = replacingPDFString("/Contents", with: entry.name, in: annotationBody)
				}
				if entry.rectangles.count > 1 {
					let points = entry.rectangles.flatMap { rect in
						[rect.minX, rect.minY, rect.maxX, rect.minY,
							rect.maxX, rect.maxY, rect.minX, rect.maxY]
					}.map { String(format: "%.4f", Double($0)) }.joined(separator: " ")
					annotationBody += " /QuadPoints [ \(points) ]"
				}
				if let target = indirectReference("/Dest", in: annotationBody) {
					var structure = ""
					if let id = entry.targetID, let element = targets[id] {
						guard let view = destinationViews[target] else { return nil }
						structure = " /SD [ \(element) 0 R \(view) ]"
					}
					annotationBody = removingReference("/Dest", from: annotationBody)
						+ " /A << /S /GoTo /D \(target)\(structure) >>"
				}
				replacements.append(Replacement(number: link.number, generation: link.generation, body: body))
				replacements.append(Replacement(
					number: annotation.number, generation: annotation.generation,
					body: annotationBody
				))
				annotationParents.append("\(key) \(owner(link.number)) \(link.generation) R")
			}
		}

		let pageNumberTree = parentEntries.enumerated().map { pageIndex, entries in
			let maximum = entries.keys.max() ?? -1
			let references = maximum >= 0
				? (0...maximum).map { entries[$0] ?? "null" }.joined(separator: " ")
				: ""
			return "\(pageIndex) [ \(references) ]"
		}.joined(separator: " ")
		let numberTree = ([pageNumberTree] + annotationParents).joined(separator: " ")
		replacements.append(Replacement(
			number: parentTreeNumber,
			generation: 0,
			body: "/Nums [ \(numberTree) ]"
		))

		var rootBody = structureRoot.body
		rootBody = replacingReference(
			"/ParentTree",
			with: "\(parentTreeNumber) 0 R",
			in: rootBody
		)
		rootBody = replacingInteger(
			"/ParentTreeNextKey",
			with: pages.count + annotationParents.count,
			in: rootBody
		)
		rootBody = removingReference("/IDTree", from: rootBody)
		replacements.append(Replacement(number: namespace, generation: 0,
			body: "/Type /Namespace /NS (http://iso.org/pdf2/ssn)"))
		replacements.append(Replacement(number: documentID, generation: document.generation,
			body: document.body + " /NS \(namespace) 0 R"))
		rootBody += " /Namespaces [ \(namespace) 0 R ]"
		if !notes.isEmpty {
			let idTree = oldSize + 1
			var names: [String] = []
			for id in Set(noteIDs).sorted() {
				guard let number = targets[id], let note = byID[number] else { return nil }
				names.append("(\(id)) \(number) 0 R")
				let citations = (citationsByNote[number] ?? []).map { "\($0) 0 R" }.joined(separator: " ")
				let body = note.body.replacingOccurrences(of: #"/S\s*/Note\b"#, with: "/S /FENote", options: .regularExpression)
				replacements.append(Replacement(number: number, generation: note.generation,
					body: body + " /NS \(namespace) 0 R /ID (\(id)) /Ref [ \(citations) ]"))
			}
			replacements.append(Replacement(number: idTree, generation: 0, body: "/Names [ " + names.joined(separator: " ") + " ]"))
			rootBody += " /IDTree \(idTree) 0 R"
		}
		replacements.append(Replacement(
			number: structureRoot.number,
			generation: structureRoot.generation,
			body: rootBody
		))

		let figures = objects.filter {
			hasName("StructElem", for: "Type", in: $0.body)
				&& hasName("Figure", for: "S", in: $0.body)
		}
		for (figure, alternativeText) in zip(figures, figureAlternativeTexts) {
			replacements.append(Replacement(
				number: figure.number,
				generation: figure.generation,
				body: replacingPDFString(
					"/Alt",
					with: alternativeText,
					in: figure.body
				)
			))
		}

		// Core Graphics writes the Span structure elements but discards their
		// ActualText properties. Republish those leaves with Unicode text so
		// assistive technology does not have to reverse font-subset glyphs,
		// especially for right-to-left and non-Latin scripts.
		let spans = objects.filter {
			hasName("StructElem", for: "Type", in: $0.body)
				&& hasName("Span", for: "S", in: $0.body)
		}
		for (span, actualText) in zip(spans, actualTexts) {
			let leaf = directBodies[span.number] ?? span
			var body = leaf.body
			if leaf.number != span.number {
				guard let page = indirectReference("/Pg", in: span.body),
					let mcid = integerValue("/K", in: span.body) else { return nil }
				body = body.replacingOccurrences(of: #"/K\s*\[[^\]]*\]"#,
					with: "/Pg \(page) /K \(mcid)", options: .regularExpression)
			}
			replacements.append(Replacement(number: leaf.number, generation: leaf.generation,
				body: replacingPDFString("/ActualText", with: actualText, in: body)))
		}

		if !joins.isEmpty || !artifacts.isEmpty {
			// Quartz closes page-local tags. Rejoin only the tags that were open
			// across that exact break, preserving each physical page's MCIDs and annotations.
			var updates = Dictionary(uniqueKeysWithValues: replacements.map { ($0.number, $0) })
			let spanText = Dictionary(uniqueKeysWithValues: zip(spans.map(\.number), actualTexts))
			let elements = objects.filter { hasName("StructElem", for: "Type", in: $0.body) }
			let groups = Dictionary(grouping: elements, by: { owner($0.number) })
			for (id, members) in groups {
				guard let original = byID[id] else { return nil }
				var body = updates[id]?.body ?? original.body
				if let parent = indirectReference("/P", in: body)?.split(separator: " ").first.flatMap({ Int($0) }),
					owner(parent) != parent {
					body = replacingReference("/P", with: "\(owner(parent)) 0 R", in: body)
				}
				var children: [String] = []
				var seen = Set<Int>()
				var rewrite = members.count > 1
				for member in members {
					if let ids = childIDs(member) {
						for child in ids {
							if artifactObjects.contains(child) { rewrite = true; continue }
							let canonical = owner(child)
							if seen.insert(canonical).inserted { children.append("\(canonical) 0 R") }
							if canonical != child { rewrite = true }
						}
					} else if members.count > 1 {
						guard let mcid = integerValue("/K", in: member.body),
								let page = indirectReference("/Pg", in: member.body) else { return nil }
						children.append("<< /Type /MCR /Pg \(page) /MCID \(mcid) >>")
						if let ref = objectReferences[member.number] { children.append(ref) }
					}
				}
				if rewrite {
					let kids = "/K [ " + children.joined(separator: " ") + " ]"
					body = body.replacingOccurrences(of: #"/K\s+(?:\[[^\]]*\]|\d+)"#, with: kids, options: .regularExpression)
					if members.count > 1, spanText[id] != nil {
						body = replacingPDFString("/ActualText", with: members.compactMap { spanText[$0.number] }.joined(), in: body)
					}
				}
				if body != original.body { updates[id] = Replacement(number: id, generation: original.generation, body: body) }
			}
			replacements = Array(updates.values)
		}

		guard let provider = CGDataProvider(data: data as CFData), let original = CGPDFDocument(provider) else { return nil }
		var streams: [Int: Data] = [:]
		for (index, page) in pages.enumerated() {
			guard let pageDict = original.page(at: index + 1)?.dictionary,
					let streamID = indirectReference("/Contents", in: page.body)?.split(separator: " ").first.flatMap({ Int($0) }) else { return nil }
			var stream: CGPDFStreamRef?
			guard CGPDFDictionaryGetStream(pageDict, "Contents", &stream), let stream else { return nil }
			var format = CGPDFDataFormat.raw
			guard let decoded = CGPDFStreamCopyData(stream, &format), format == .raw,
					let cleaned = cleanContent(decoded as Data, parents: parentEntries[index],
												artifacts: artifactMCIDs[index] ?? []) else { return nil }
			streams[streamID] = cleaned
		}
		// Quartz reserves object numbers for structure dictionaries that it
		// never writes. Rebuild the table from real offsets so readers never
		// try to parse the PDF header at offset zero as an indirect object.
		guard data.indices.contains(previousOffset) else { return nil }
		let originalTable = String(decoding: data[previousOffset...], as: UTF8.self)
		var rows = originalTable.split(whereSeparator: \.isNewline).makeIterator()
		guard rows.next() == "xref" else { return nil }
		var originalEntries: [(number: Int, generation: Int, offset: Int)] = []
		while let row = rows.next(), row != "trailer" {
			let fields = row.split(whereSeparator: \.isWhitespace)
			guard fields.count == 2, let first = Int(fields[0]), let count = Int(fields[1]), count >= 0 else { return nil }
			for i in 0..<count {
				guard let line = rows.next() else { return nil }
				let entry = line.split(whereSeparator: \.isWhitespace)
				guard entry.count == 3, let offset = Int(entry[0]), let generation = Int(entry[1]) else { return nil }
				if entry[2] == "n", offset > 0, offset < previousOffset {
					originalEntries.append((first + i, generation, offset))
				}
			}
		}
		originalEntries.sort { $0.offset < $1.offset }
		guard let first = originalEntries.first else { return nil }
		var output = Data(data[..<first.offset])
		guard output.starts(with: Data("%PDF-1.".utf8)) else { return nil }
		output.replaceSubrange(5..<8, with: "2.0".utf8)
		let rewritten = Set(replacements.map(\.number)).union(streams.keys).union(directBodies.keys)
		var offsets: [(number: Int, generation: Int, offset: Int)] = []
		for (index, entry) in originalEntries.enumerated() where !rewritten.contains(entry.number) {
			let end = index + 1 < originalEntries.count ? originalEntries[index + 1].offset : previousOffset
			offsets.append((entry.number, entry.generation, output.count))
			output.append(data[entry.offset..<end])
		}
		for (number, stream) in streams {
			offsets.append((number, 0, output.count))
			output.append(Data("\(number) 0 obj\n<< /Length \(stream.count) >>\nstream\n".utf8))
			output.append(stream)
			output.append(Data("\nendstream\nendobj\n".utf8))
		}
		for replacement in replacements {
			offsets.append((replacement.number, replacement.generation, output.count))
			output.append(Data(
				"\(replacement.number) \(replacement.generation) obj\n<< \(replacement.body) >>\nendobj\n".utf8
			))
		}
		let xrefOffset = output.count
		let newSize = max(oldSize, (offsets.map(\.number).max() ?? 0) + 1)
		let live = Dictionary(uniqueKeysWithValues: offsets.map { ($0.number, $0) })
		var nextFree = 0
		var rowsByNumber = Array(repeating: "", count: newSize)
		for id in (0..<newSize).reversed() {
			if let entry = live[id] {
				rowsByNumber[id] = String(format: "%010d %05d n \n", entry.offset, entry.generation)
			} else {
				rowsByNumber[id] = String(format: "%010d %05d f \n", nextFree, id == 0 ? 65535 : 0)
				nextFree = id
			}
		}
		var xref = "xref\n0 \(newSize)\n" + rowsByNumber.joined()
		let identifier = dictionaryValue("/ID", in: trailer).map { " /ID \($0)" } ?? ""
		let info = indirectReference("/Info", in: trailer).map { " /Info \($0)" } ?? ""
		xref += "trailer\n"
		xref += "<< /Size \(newSize) /Root \(rootReference)\(info)\(identifier)"
		xref += " >>\n"
		xref += "startxref\n\(xrefOffset)\n%%EOF\n"
		output.append(Data(xref.utf8))
		return output
	}

	/// Quartz emits structural wrappers around the tagged leaves. Drop the
	/// wrappers that have no structural parent and mark decorative paint as
	/// artifacts. Copy text literals and graphics operands byte for byte.
	private static func cleanContent(_ data: Data, parents: [Int: String], artifacts: Set<Int>) -> Data? {
		let bytes = [UInt8](data)
		var output = Data()
		var copied = 0
		var index = 0
		var stack: [Bool] = []
		var recent: [Range<Int>] = []
		func replace(_ range: Range<Int>, with text: String) {
			output.append(contentsOf: bytes[copied..<range.lowerBound])
			output.append(contentsOf: text.utf8)
			copied = range.upperBound
		}
		func delimiter(_ c: UInt8) -> Bool { isPDFWhitespace(c) || [37,40,41,47,60,62,91,93].contains(c) }
		while index < bytes.count {
			let start = index
			let c = bytes[index]
			index += 1
			if isPDFWhitespace(c) { continue }
			if c == 37 {
				while index < bytes.count, ![10,13].contains(bytes[index]) { index += 1 }
				continue
			}
			if c == 40 {
				var depth = 1
				while index < bytes.count, depth > 0 {
					let byte = bytes[index]; index += 1
					if byte == 92 { index = min(index + 1, bytes.count) }
					else if byte == 40 { depth += 1 }
					else if byte == 41 { depth -= 1 }
				}
			} else if c == 60, index < bytes.count, bytes[index] != 60 {
				while index < bytes.count, bytes[index] != 62 { index += 1 }
				index = min(index + 1, bytes.count)
			} else if (c == 60 || c == 62), index < bytes.count, bytes[index] == c {
				index += 1
			} else if c == 47 || !delimiter(c) {
				while index < bytes.count, !delimiter(bytes[index]) { index += 1 }
			}
			let range = start..<index
			let token = bytes[range]
			if token.elementsEqual("BDC".utf8) {
				var removed = false
				if recent.count == 5, bytes[recent[1]].elementsEqual("<<".utf8),
					bytes[recent[2]].elementsEqual("/MCID".utf8), bytes[recent[4]].elementsEqual(">>".utf8),
					let id = Int(String(decoding: bytes[recent[3]], as: UTF8.self)) {
					if artifacts.contains(id) { replace(recent[0].lowerBound..<index, with: "/Artifact BMC") }
					else if parents[id] == nil { replace(recent[0].lowerBound..<index, with: " "); removed = true }
				}
				stack.append(removed)
			} else if token.elementsEqual("BMC".utf8) { stack.append(false) }
			else if token.elementsEqual("EMC".utf8) {
				guard let removed = stack.popLast() else { return nil }
				if removed { replace(range, with: " ") }
			} else if token.elementsEqual("BI".utf8) {
				// The writer embeds images as XObjects. Never tokenize inline image data.
				return nil
			}
			if recent.count == 5 { recent.removeFirst() }
			recent.append(range)
		}
		guard stack.isEmpty else { return nil }
		output.append(contentsOf: bytes[copied...])
		return output
	}

	private static func childIDs(_ object: PDFObject) -> [Int]? {
		guard let array = captureGroups(#"/K\s*\[([^\]]*)\]"#, in: object.body)?.first else { return nil }
		return array.matches(of: /([0-9]+)\s+0\s+R/).compactMap { Int($0.1) }
	}

	private static func continuations(root: PDFObject, objects: [Int: PDFObject], depths: [Int]) -> [Int: Int]? {
		guard !depths.isEmpty else { return [:] }
		guard let rootID = indirectReference("/K", in: root.body)?.split(separator: " ").first.flatMap({ Int($0) }),
				let document = objects[rootID], let pageRoots = childIDs(document),
				pageRoots.count == depths.count + 1 else { return nil }
		var joins: [Int: Int] = [:]
		for (index, depth) in depths.enumerated() {
			var previous: Int? = pageRoots[index]
			var next: Int? = pageRoots[index + 1]
			for _ in 0..<depth {
				guard let left = previous.flatMap({ objects[$0] }), let right = next.flatMap({ objects[$0] }),
						let type = captureGroups(#"/S\s*/(\w+)"#, in: left.body)?.first,
						hasName(type, for: "S", in: right.body) else { return nil }
				joins[right.number] = joins[left.number] ?? left.number
				previous = childIDs(left)?.last
				next = childIDs(right)?.first
			}
		}
		return joins
	}

	private static func dictionaryObjects(in data: Data) -> [PDFObject] {
		let bytes = [UInt8](data)
		let objectMarker = Array(" obj".utf8)
		var objects: [Int: PDFObject] = [:]
		var searchStart = 0

		while searchStart < bytes.count,
				let marker = bytes[searchStart...].firstRange(of: objectMarker) {
			var headerStart = marker.lowerBound
			while headerStart > 0,
					bytes[headerStart - 1] != 0x0A,
					bytes[headerStart - 1] != 0x0D {
				headerStart -= 1
			}
			let header = String(
				decoding: bytes[headerStart..<marker.lowerBound],
				as: UTF8.self
			).split(whereSeparator: \.isWhitespace)
			searchStart = marker.upperBound
			var bodyStart = marker.upperBound
			while bodyStart < bytes.count, isPDFWhitespace(bytes[bodyStart]) {
				bodyStart += 1
			}
			guard header.count == 2,
					let number = Int(header[0]),
					let generation = Int(header[1]),
					bodyStart + 1 < bytes.count,
					bytes[bodyStart] == 0x3C,
					bytes[bodyStart + 1] == 0x3C,
					let close = matchingDictionaryClose(bytes, openingAt: bodyStart)
			else { continue }

			let body = String(
				decoding: bytes[(bodyStart + 2)..<close],
				as: UTF8.self
			).trimmingCharacters(in: .whitespacesAndNewlines)
			objects[number] = PDFObject(
				number: number,
				generation: generation,
				body: body
			)
			searchStart = close + 2
		}

		return objects.values.sorted { $0.number < $1.number }
	}

	private static func annotationReferences(in pageBody: String, documentText: String) -> [Int] {
		let array: String?
		if let reference = indirectReference("/Annots", in: pageBody) {
			let parts = reference.split(separator: " ")
			array = captureGroups(
				"(?m)^\(parts[0])\\s+\(parts[1])\\s+obj\\s*\\[([^\\]]*)\\]",
				in: documentText
			)?.first
		} else {
			array = captureGroups(#"/Annots\s*\[([^\]]*)\]"#, in: pageBody)?.first
		}
		guard let array,
				let expression = try? NSRegularExpression(pattern: #"(\d+)\s+\d+\s+R"#)
		else { return [] }
		return expression.matches(in: array, range: NSRange(array.startIndex..., in: array)).compactMap {
			guard let range = Range($0.range(at: 1), in: array) else { return nil }
			return Int(array[range])
		}
	}

	private static func isPDFWhitespace(_ byte: UInt8) -> Bool {
		byte == 0x00 || byte == 0x09 || byte == 0x0A
			|| byte == 0x0C || byte == 0x0D || byte == 0x20
	}

	private static func matchingDictionaryClose(
		_ bytes: [UInt8],
		openingAt open: Int
	) -> Int? {
		var depth = 0
		var index = open
		while index < bytes.count - 1 {
			if bytes[index] == 0x3C, bytes[index + 1] == 0x3C {
				depth += 1
				index += 2
			} else if bytes[index] == 0x3E, bytes[index + 1] == 0x3E {
				depth -= 1
				if depth == 0 { return index }
				index += 2
			} else {
				index += 1
			}
		}
		return nil
	}

	private static func hasName(
		_ value: String,
		for key: String,
		in body: String
	) -> Bool {
		body.range(
			of: #"/\#(key)\s*/\#(value)(?![A-Za-z0-9])"#,
			options: .regularExpression
		) != nil
	}

	private static func indirectReference(_ key: String, in value: String) -> String? {
		let pattern = "\(NSRegularExpression.escapedPattern(for: key))\\s+(\\d+)\\s+(\\d+)\\s+R"
		guard let groups = captureGroups(pattern, in: value), groups.count == 2 else {
			return nil
		}
		return "\(groups[0]) \(groups[1]) R"
	}

	private static func integerValue(_ key: String, in value: String) -> Int? {
		let pattern = "\(NSRegularExpression.escapedPattern(for: key))\\s+(\\d+)(?!\\d|\\s+\\d+\\s+R)"
		return captureGroups(pattern, in: value)?.first.flatMap(Int.init)
	}

	private static func captureGroups(_ pattern: String, in value: String) -> [String]? {
		guard let expression = try? NSRegularExpression(pattern: pattern),
				let match = expression.firstMatch(
				in: value,
				range: NSRange(value.startIndex..., in: value)
				) else { return nil }
		return (1..<match.numberOfRanges).compactMap { index in
			guard let range = Range(match.range(at: index), in: value) else { return nil }
			return String(value[range])
		}
	}

	private static func replacingInteger(
		_ key: String,
		with value: Int,
		in body: String
	) -> String {
		let pattern = "\(NSRegularExpression.escapedPattern(for: key))\\s+\\d+"
		if body.range(of: pattern, options: .regularExpression) != nil {
			return body.replacingOccurrences(
				of: pattern,
				with: "\(key) \(value)",
				options: .regularExpression
			)
		}
		return body + " \(key) \(value)"
	}

	private static func replacingReference(
		_ key: String,
		with reference: String,
		in body: String
	) -> String {
		let pattern = "\(NSRegularExpression.escapedPattern(for: key))\\s+\\d+\\s+\\d+\\s+R"
		if body.range(of: pattern, options: .regularExpression) != nil {
			return body.replacingOccurrences(
				of: pattern,
				with: "\(key) \(reference)",
				options: .regularExpression
			)
		}
		return body + " \(key) \(reference)"
	}

	private static func removingReference(_ key: String, from body: String) -> String {
		body.replacingOccurrences(
			of: "\\s*\(NSRegularExpression.escapedPattern(for: key))\\s+\\d+\\s+\\d+\\s+R",
			with: "",
			options: .regularExpression
		)
	}

	private static func replacingPDFString(
		_ key: String,
		with value: String,
		in body: String
	) -> String {
		let encoded = "<FEFF" + value.utf16.map {
			String(format: "%04X", $0)
		}.joined() + ">"
		let literalPattern = "\(NSRegularExpression.escapedPattern(for: key))\\s+(?:\\((?:\\\\.|[^)])*\\)|<[^>]*>)"
		if body.range(of: literalPattern, options: .regularExpression) != nil {
			return body.replacingOccurrences(
				of: literalPattern,
				with: "\(key) \(encoded)",
				options: .regularExpression
			)
		}
		return body + " \(key) \(encoded)"
	}

	private static func lastTrailer(in text: String) -> String? {
		guard let range = text.range(of: "trailer", options: .backwards) else { return nil }
		return String(text[range.upperBound...])
	}

	private static func lastStartXref(in text: String) -> Int? {
		guard let range = text.range(of: "startxref", options: .backwards) else { return nil }
		let remainder = text[range.upperBound...]
		let lines = remainder.split(whereSeparator: { $0 == "\n" || $0 == "\r" })
		guard let first = lines.first else { return nil }
		let value = first.trimmingCharacters(in: .whitespaces)
		return Int(value)
	}

	private static func dictionaryValue(_ key: String, in trailer: String) -> String? {
		guard let range = trailer.range(of: key) else { return nil }
		let remainder = trailer[range.upperBound...].drop { $0 == " " }
		if remainder.first == "[" {
			guard let end = remainder.firstIndex(of: "]") else { return nil }
			return String(remainder[...end])
		}
		return String(remainder.prefix { !$0.isWhitespace })
	}
}
