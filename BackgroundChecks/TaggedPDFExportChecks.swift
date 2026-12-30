import CoreGraphics
import Foundation
import PDFKit

enum TaggedPDFExportChecks {
	private static func require<T>(_ value: T?, line: Int = #line) throws -> T {
		guard let value else {
			print("Missing PDF value at line \(line)")
			throw CheckFailure()
		}
		return value
	}

	static func text(_ data: Data) throws -> String {
		try require(PDFDocument(data: data)?.string)
	}

	static func run(root: URL) throws {
		try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
		let target = root.appendingPathComponent("Guide.pdf")
		var options = DocumentExporter()
		options.format = .pdf
		func export(_ markdown: String) throws -> Data {
			try options.write(source: nil, to: target, language: "fr_CA", snapshot: Data(markdown.utf8), title: "Routes & maps")
			return try Data(contentsOf: target)
		}

		let sample = """
		# Café

		## Routes

		### Directions

		###### Arrival

		1. Station
			- Stairs
			- Elevator
		2. Platform

		| Destination | Line |
		| --- | --- |
		| Montréal | Green |

		> See [details](https://example.org) before leaving.

		---

		~~~swift
		let greeting = "Hello"
		~~~

		日本語
		"""
		let data = try export(sample)
		try checkStructure(data)
		let syntax = String(decoding: data, as: UTF8.self)
		for token in ["/H1", "/H2", "/H3", "/H6", "/ListNumbering /Decimal", "/ListNumbering /Disc",
			"/LI", "/Lbl", "/LBody", "/Table", "/THead", "/TH", "/TR", "/TD", "/Scope /Column",
			"/BlockQuote", "/Code", "/ActualText", "/Artifact"] {
			try verify(syntax.contains(token), token)
		}
		try verify(try checkLinkAssociations(data) == 1)
		let visible = try text(data)
		try verify(visible.contains("Café") && visible.contains("Montréal") && !visible.contains("Table of Contents"))
		let empty = try require(PDFDocument(data: export("")))
		try verify(empty.pageCount == 1)

		let lead = String(repeating: "Route notes.\n\n", count: 24)
		let supplies = try export(lead + "## Supplies\n\n- Jacket\n- Compass\n- Water\n- Torch\n\n## Stops\n\n1. Station\n2. Bridge\n3. Cabin\n4. Lake")
		let book = try require(PDFDocument(data: supplies))
		try checkLists(supplies, styles: ["Disc", "Decimal"], count: 4)
		try verify(book.pageCount == 2)
		let next = try require(book.page(at: 1)?.string)
		for word in ["Supplies", "Jacket", "Compass", "Water", "Torch"] {
			try verify(next.contains(word), word)
		}
		let nested = (1...45).map { index in
			"- Start\(index) " + String(repeating: "trail notes ", count: 16) + "End\(index)\n\t- Stop\(index)"
		}.joined(separator: "\n")
		let trips = try require(PDFDocument(data: export(nested)))
		try verify(trips.pageCount > 1)
		let pages = (0..<trips.pageCount).map { trips.page(at: $0)?.string ?? "" }
		for index in 1...45 {
			let page = try require(pages.first { $0.contains("Start\(index) ") })
			try verify(page.contains("End\(index)") && page.contains("Stop\(index)"))
		}
		let links = try export("- Árbol\n- [Visit](https://example.org) and **read**")
		try verify(String(decoding: links, as: UTF8.self).contains("/ActualText <FEFF00C100720062006F006C>"))
		try verify(try checkLinkAssociations(links) == 1)
		try verify(!syntax.contains("/S /Caption"))

		let filler = String(repeating: "This paragraph moves the second reference onto a later page.\n\n", count: 45)
		let notes = try export("First[^a].\n\n\(filler)Second[^a].\n\n[^a]: One note.")
		try verify(try checkLinkAssociations(notes) == 4)
		let notePDF = try require(PDFDocument(data: notes))
		let notePage = try require(notePDF.findString("One note.").first?.pages.first)
		let firstReference = try require(notePDF.findString("First").first?.pages.first)
		let secondReference = try require(notePDF.findString("Second").first?.pages.first)
		try verify(firstReference != secondReference)
		let returns = notePage.annotations.filter { $0.contents?.hasPrefix("Return to ") == true }
		try verify(returns.compactMap { ($0.action as? PDFActionGoTo)?.destination.page ?? $0.destination?.page }
			== [firstReference, secondReference])
		let code = String(repeating: "longCodeToken ", count: 800)
		let wrapped = try require(PDFDocument(data: export("~~~\n\(code)LastCodeToken\n~~~")))
		try verify(wrapped.pageCount > 1 && wrapped.string?.contains("LastCodeToken") == true)
		let words = String(repeating: "wide column ", count: 600)
		let table = try require(PDFDocument(data: export("| First | Second |\n| --- | --- |\n| \(words) CellEnd | OtherEnd |")))
		try verify(table.pageCount > 1)
		for marker in ["CellEnd", "OtherEnd"] {
			let match = try require(table.findString(marker).first)
			let page = try require(match.pages.first)
			try verify(page.bounds(for: .mediaBox).contains(match.bounds(for: page)))
		}

		options.includesTableOfContents = true
		let contents = try export("# Guide\n\n## Departure\n\n\(filler)## Arrival\n\nEnd.")
		try verify(try checkLinkAssociations(contents) == 2)
		let pdf = try require(PDFDocument(data: contents))
		let first = try require(pdf.page(at: 0))
		try verify(first.string?.contains("Table of Contents") == true)
		let destinations = first.annotations.compactMap { ($0.action as? PDFActionGoTo)?.destination.page ?? $0.destination?.page }
		try verify(destinations.count == 2 && destinations[0] != destinations[1])
		for (label, page) in zip(["Departure", "Arrival"], destinations) {
			try verify(page.string?.contains(label) == true)
			try verify(first.string?.contains("\(label), page \(pdf.index(for: page) + 1)") == true)
		}
		try checkImages(root: root, options: options)
		print("Tagged PDF structure, links, footnotes, pagination, contents, images and recovery passed")
	}

	static func checkLists(_ data: Data, styles: [String], count: Int) throws {
		// Walk the live structure, not every dictionary left in the PDF file.
		let provider = try require(CGDataProvider(data: data as CFData))
		let document = try require(CGPDFDocument(provider))
		var rootRef: CGPDFDictionaryRef?
		try verify(CGPDFDictionaryGetDictionary(try require(document.catalog), "StructTreeRoot", &rootRef))
		func name(_ element: CGPDFDictionaryRef, _ key: String) -> String? {
			var value: UnsafePointer<CChar>?
			guard CGPDFDictionaryGetName(element, key, &value), let value else { return nil }
			return String(cString: value)
		}
		func children(_ element: CGPDFDictionaryRef) -> [CGPDFDictionaryRef] {
			var single: CGPDFDictionaryRef?
			if CGPDFDictionaryGetDictionary(element, "K", &single), let single { return [single] }
			var array: CGPDFArrayRef?
			guard CGPDFDictionaryGetArray(element, "K", &array), let array else { return [] }
			return (0..<CGPDFArrayGetCount(array)).compactMap { index in
				var child: CGPDFDictionaryRef?
				return CGPDFArrayGetDictionary(array, index, &child) ? child : nil
			}
		}
		var lists: [String] = []
		var visited = Set<CGPDFDictionaryRef>()
		func visit(_ node: CGPDFDictionaryRef) throws {
			guard visited.insert(node).inserted else {
				throw CheckFailure()
			}
			let items = children(node)
			if name(node, "S") == "L" {
				var attributes: CGPDFDictionaryRef?
				try verify(CGPDFDictionaryGetDictionary(node, "A", &attributes))
				let style = try require(attributes)
				lists.append(try require(name(style, "ListNumbering")))
				try verify(items.count == count)
				for item in items {
					try verify(name(item, "S") == "LI")
					let parts = children(item)
					try verify(parts.compactMap { name($0, "S") } == ["Lbl", "LBody"])
					let body = try require(parts.last)
					var mcid: CGPDFInteger = 0
					var actual: CGPDFStringRef?
					try verify(CGPDFDictionaryGetInteger(body, "K", &mcid))
					try verify(CGPDFDictionaryGetString(body, "ActualText", &actual))
				}
			}
			for child in items { try visit(child) }
		}
		try visit(try require(rootRef))
		try verify(lists == styles)
	}

	private static func checkStructure(_ data: Data) throws {
		let document = try require(CGPDFDocument(require(CGDataProvider(data: data as CFData))))
		let catalog = try require(document.catalog)
		var info: CGPDFDictionaryRef?
		var marked: CGPDFBoolean = 0
		try verify(CGPDFDictionaryGetDictionary(catalog, "MarkInfo", &info))
		try verify(CGPDFDictionaryGetBoolean(try require(info), "Marked", &marked) && marked != 0)
		var language: CGPDFStringRef?
		try verify(CGPDFDictionaryGetString(catalog, "Lang", &language))
		try verify(try require(CGPDFStringCopyTextString(require(language))) as String == "fr-CA")
		var stream: CGPDFStreamRef?
		try verify(CGPDFDictionaryGetStream(catalog, "Metadata", &stream))
		var format = CGPDFDataFormat.raw
		let xml = try require(CGPDFStreamCopyData(require(stream), &format)) as Data
		try verify(String(decoding: xml, as: UTF8.self).contains("Routes &amp; maps"))
		let pdf = try require(PDFDocument(data: data))
		try verify(pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String == "Routes & maps")
		try verify(pdf.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 612, height: 792))
	}

	private static func checkImages(root: URL, options: DocumentExporter) throws {
		let source = root.appendingPathComponent("Story.md")
		let target = root.appendingPathComponent("Story.pdf")
		let image = root.appendingPathComponent("map.png")
		let png = try require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="))
		try png.write(to: image)
		try Data("Original".utf8).write(to: source)
		let project = ProjectResourceResolver.Project(document: source, folders: [try ProjectFolder(root)], websiteRoot: root)
		func prepare(_ text: String, project: ProjectResourceResolver.Project?) throws -> ExportResourceWriter {
			try options.prepare(source: source, to: target, language: "en", snapshot: Data(text.utf8), project: project)
		}
		let body = "# Story\n\n## Map\n\n![A blue square][map]\n\n[map]: map.png\n\n![](\(image.absoluteString))\n\nInline ![Route](/map.png) end."
		let plan = try prepare(body, project: project)
		try verify(!plan.review.required && plan.folder == nil, "\(plan.review)")
		let syntax = String(decoding: plan.data, as: UTF8.self)
		try verify(syntax.contains("/Alt <FEFF004100200062006C007500650020007300710075006100720065>"))
		try verify(syntax.components(separatedBy: "/Figure").count == 3)
		let companion = root.appendingPathComponent("Story-images", isDirectory: true)
		try FileManager.default.createDirectory(at: companion, withIntermediateDirectories: false)
		try png.write(to: companion.appendingPathComponent("map.png"))
		try DocumentAssetNaming.record(["map.png"]).write(to: companion.appendingPathComponent(DocumentAssetNaming.marker))
		let library = try prepare("![Map](Story-images/map.png)", project: nil)
		try verify(!library.review.required && String(decoding: library.data, as: UTF8.self).contains("/Figure"))
		let missing = "![Map](map.png)\n\n![Remote](https://example.org/remote.png)"
		let denied = try prepare(missing, project: nil)
		try verify(denied.review.missingImages == ["map.png"])
		let recovered = try DocumentAssets.$selected.withValue(["map.png": .init(data: png, mediaType: "image/png", fileName: "map.png")]) {
			try prepare(missing, project: nil)
		}
		try verify(!recovered.review.required && String(decoding: recovered.data, as: UTF8.self).contains("/Figure"))
		let repeated = "## Repeated\n\n" + String(repeating: "![Map](map.png)\n\n", count: 65)
		let multiplePasses = try prepare(repeated, project: project)
		try verify(!multiplePasses.review.required)
		try verify(String(decoding: multiplePasses.data, as: UTF8.self).components(separatedBy: "/Figure").count == 66)
		try verify(try String(contentsOf: source, encoding: .utf8) == "Original")
	}

	/// Resolve the final cross-reference table, rather than searching old
	/// object revisions in the byte stream. Check both directions of every
	/// annotation/tag relationship and retain the marked-content child.
	static func checkLinkAssociations(_ data: Data) throws -> Int {
		let provider = try require(CGDataProvider(data: data as CFData))
		let document = try require(CGPDFDocument(provider))
		var root: CGPDFDictionaryRef?
		try verify(CGPDFDictionaryGetDictionary(try require(document.catalog), "StructTreeRoot", &root))
		var tree: CGPDFDictionaryRef?
		try verify(CGPDFDictionaryGetDictionary(try require(root), "ParentTree", &tree))
		var numsRef: CGPDFArrayRef?
		try verify(CGPDFDictionaryGetArray(try require(tree), "Nums", &numsRef))
		let nums = try require(numsRef)
		var markers: [String: CGPDFDictionaryRef] = [:]
		var returns: [String: CGPDFDictionaryRef] = [:]
		var seenKeys = Set<Int>()
		var count = 0
		for pageNumber in 1...document.numberOfPages {
			let page = try require(document.page(at: pageNumber)?.dictionary)
			var annotsRef: CGPDFArrayRef?
			guard CGPDFDictionaryGetArray(page, "Annots", &annotsRef), let annots = annotsRef else { continue }
			for index in 0..<CGPDFArrayGetCount(annots) {
				var annotationRef: CGPDFDictionaryRef?
				try verify(CGPDFArrayGetDictionary(annots, index, &annotationRef))
				let annotation = try require(annotationRef)
				var subtype: UnsafePointer<CChar>?
				guard CGPDFDictionaryGetName(annotation, "Subtype", &subtype),
						subtype.map({ String(cString: $0) }) == "Link" else { continue }
				count += 1
				var key: CGPDFInteger = -1
				try verify(CGPDFDictionaryGetInteger(annotation, "StructParent", &key))
				try verify(key >= document.numberOfPages)
				try verify(seenKeys.insert(key).inserted)
				var linkRef: CGPDFDictionaryRef?
				for entry in stride(from: 0, to: CGPDFArrayGetCount(nums), by: 2) {
					var candidate: CGPDFInteger = -1
					try verify(CGPDFArrayGetInteger(nums, entry, &candidate))
					if candidate == key {
						try verify(CGPDFArrayGetDictionary(nums, entry + 1, &linkRef))
					}
				}
				let link = try require(linkRef)
				var role: UnsafePointer<CChar>?
				try verify(CGPDFDictionaryGetName(link, "S", &role))
				try verify(role.map { String(cString: $0) } == "Link")
				var parent: CGPDFDictionaryRef?
				try verify(CGPDFDictionaryGetDictionary(link, "P", &parent))
				var roleOfParent: UnsafePointer<CChar>?
				try verify(CGPDFDictionaryGetName(try require(parent), "S", &roleOfParent))
				try verify(roleOfParent.map { String(cString: $0) } != "Span")
				if roleOfParent.map({ String(cString: $0) }) == "Reference" {
					var alt: CGPDFStringRef?
					try verify(CGPDFDictionaryGetString(link, "Alt", &alt))
					let markerString = try require(alt)
					let marker = try require(CGPDFStringCopyTextString(markerString)) as String
					let citation = try require(parent)
					markers[marker] = citation
					var references: CGPDFArrayRef?
					try verify(CGPDFDictionaryGetArray(citation, "Ref", &references))
					let citedNotes = try require(references)
					try verify(CGPDFArrayGetCount(citedNotes) == 1)
					var noteRef: CGPDFDictionaryRef?
					try verify(CGPDFArrayGetDictionary(citedNotes, 0, &noteRef))
					let note = try require(noteRef)
					var action: CGPDFDictionaryRef?
					var destination: CGPDFArrayRef?
					var linkedNote: CGPDFDictionaryRef?
					try verify(CGPDFDictionaryGetDictionary(annotation, "A", &action))
					try verify(CGPDFDictionaryGetArray(try require(action), "SD", &destination))
					try verify(CGPDFArrayGetDictionary(try require(destination), 0, &linkedNote))
					try verify(linkedNote == note)
					var type: UnsafePointer<CChar>?
					try verify(CGPDFDictionaryGetName(note, "S", &type))
					try verify(type.map { String(cString: $0) } == "FENote")
					var reverseRef: CGPDFArrayRef?
					try verify(CGPDFDictionaryGetArray(note, "Ref", &reverseRef))
					let citations = try require(reverseRef)
					let matches = (0..<CGPDFArrayGetCount(citations)).filter { index in
						var member: CGPDFDictionaryRef?
						return CGPDFArrayGetDictionary(citations, index, &member) && member == citation
					}
					try verify(matches.count == 1)
				}
				var contents: CGPDFStringRef?
				if CGPDFDictionaryGetString(annotation, "Contents", &contents), let contents,
					let name = CGPDFStringCopyTextString(contents) as String?, name.hasPrefix("Return to ") {
					var action: CGPDFDictionaryRef?
					var destination: CGPDFArrayRef?
					var target: CGPDFDictionaryRef?
					try verify(CGPDFDictionaryGetDictionary(annotation, "A", &action))
					try verify(CGPDFDictionaryGetArray(try require(action), "SD", &destination))
					try verify(CGPDFArrayGetDictionary(try require(destination), 0, &target))
					returns[String(name.dropFirst("Return to ".count))] = try require(target)
				}
				var childrenRef: CGPDFArrayRef?
				try verify(CGPDFDictionaryGetArray(link, "K", &childrenRef))
				let children = try require(childrenRef)
				try verify(CGPDFArrayGetCount(children) == 2)
				var mcid: CGPDFInteger = -1
				try verify(CGPDFArrayGetInteger(children, 0, &mcid))
				try verify(mcid >= 0)
				var objectRef: CGPDFDictionaryRef?
				try verify(CGPDFArrayGetDictionary(children, 1, &objectRef))
				let object = try require(objectRef)
				var kind: UnsafePointer<CChar>?
				try verify(CGPDFDictionaryGetName(object, "Type", &kind))
				try verify(kind.map { String(cString: $0) } == "OBJR")
				var target: CGPDFDictionaryRef?
				try verify(CGPDFDictionaryGetDictionary(object, "Obj", &target))
				try verify(target == annotation)
				var targetPage: CGPDFDictionaryRef?
				try verify(CGPDFDictionaryGetDictionary(object, "Pg", &targetPage))
				try verify(targetPage == page)
				// The page's existing MCID mapping must still reference this Link.
				var pageKey: CGPDFInteger = -1
				try verify(CGPDFDictionaryGetInteger(page, "StructParents", &pageKey))
				var pageParentsRef: CGPDFArrayRef?
				try verify(CGPDFArrayGetArray(nums, pageKey * 2 + 1, &pageParentsRef))
				var contentParent: CGPDFDictionaryRef?
				try verify(CGPDFArrayGetDictionary(try require(pageParentsRef), mcid, &contentParent))
				try verify(contentParent == link)
			}
		}
		try verify(returns == markers)
		return count
	}
}
