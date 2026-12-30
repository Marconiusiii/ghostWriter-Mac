import CoreGraphics
import Foundation
import PDFKit

enum CompilationPDFExportChecks {
	@MainActor static func run(root: URL) async throws {
		let originals = try CompilationTextExportChecks.chapters(in: root)
		let target = root.appendingPathComponent("Book.pdf")
		var options = DocumentExporter()
		options.format = .pdf
		func export(_ sources: [CompilationSource], pages: Bool, contents: Bool = false) async throws -> PDFDocument {
			var request = options
			request.includesTableOfContents = contents
			try await CompilationFileWriter.write(title: "Book", sources: sources, to: target, options: request,
				preservesHeadings: false, startsDocumentsOnNewPages: pages)
			let data = try Data(contentsOf: target)
			guard let pdf = PDFDocument(data: data) else { throw CheckFailure() }
			try verify(pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String == "Book")
			try checkSections(data, languages: sources.map(\.language))
			_ = try TaggedPDFExportChecks.checkLinkAssociations(data)
			return pdf
		}
		func chapter(_ index: Int, _ text: String) -> CompilationSource {
			let source = originals[index]
			return CompilationSource(sourceURL: source.sourceURL, markdown: text,
									language: source.language, libraryRoot: root)
		}
		let first = chapter(0, "# Opening\n\n[Next](../Second/Chapter.md#heading-1)")
		let second = chapter(1, "# Closing\n\n[Back](../First/Chapter.md)")
		for pages in [false, true] {
			let pdf = try await export([first, second], pages: pages)
			try verify(pdf.pageCount == (pages ? 2 : 1))
			for (index, name) in ["Next", "Back"].enumerated() {
				let page = pdf.page(at: pages ? index : 0)
				let link = page?.annotations.first { $0.contents == name }
				let destination = (link?.action as? PDFActionGoTo)?.destination.page ?? link?.destination?.page
				try verify(destination == pdf.page(at: pages ? 1 - index : 0), "Wrong destination for \(name)")
			}
		}

		let numbered = (1...60).map { "\($0). Station \($0)" }.joined(separator: "\n")
		let route = chapter(0, "# Opening\n\n" + numbered)
		let stations = try await export([route, second], pages: false)
		try verify(stations.pageCount > 1)
		try TaggedPDFExportChecks.checkLists(Data(contentsOf: target), styles: ["Decimal"], count: 60)

		let rich = try await export(originals, pages: true)
		let syntax = String(decoding: try Data(contentsOf: target), as: UTF8.self)
		for token in ["/H1", "/H2", "/Table", "/TH", "/TD", "/Figure", "/Alt", "/SD", "/FENote"] {
			try verify(syntax.contains(token), token)
		}
		try verify(rich.string?.contains("Second note") == true)
		let long = chapter(0, "# Guide\n\n## Departure\n\n" + String(repeating: "A long chapter.\n\n", count: 75))
		let pdf = try await export([long, second], pages: true, contents: true)
		guard let contents = pdf.page(at: 0) else { throw CheckFailure() }
		let targets = contents.annotations.compactMap { ($0.action as? PDFActionGoTo)?.destination.page ?? $0.destination?.page }
		try verify(targets.count == 2 && targets[0] != targets[1])
		for (label, page) in zip(["Departure", "Closing"], targets) {
			try verify(page.string?.contains(label) == true)
			try verify(contents.string?.contains("\(label), page \(pdf.index(for: page) + 1)") == true)
		}
		let titleOnly = try await export([chapter(0, "# Title"), second], pages: true, contents: true)
		try verify(titleOnly.pageCount == 2)
		try await CompilationWordExportChecks.checkInterruptedExports(originals, target: target, request: options)
		print("Compilation PDF section languages, tags, links, both page modes and contents destinations passed")
	}

	@discardableResult
	static func checkSections(_ data: Data, languages: [String]) throws -> [Int] {
		guard let provider = CGDataProvider(data: data as CFData), let pdf = CGPDFDocument(provider),
			let catalog = pdf.catalog else { throw CheckFailure() }
		func dictionary(_ parent: CGPDFDictionaryRef, _ key: String) throws -> CGPDFDictionaryRef {
			var value: CGPDFDictionaryRef?
			guard CGPDFDictionaryGetDictionary(parent, key, &value), let value else { throw CheckFailure() }
			return value
		}
		func language(_ node: CGPDFDictionaryRef) throws -> String {
			var string: CGPDFStringRef?
			guard CGPDFDictionaryGetString(node, "Lang", &string), let string,
				let value = CGPDFStringCopyTextString(string) else { throw CheckFailure() }
			return value as String
		}
		try verify(try language(catalog) == languages.first)
		let document = try dictionary(dictionary(catalog, "StructTreeRoot"), "K")
		var found = [String]()
		var headings = [Int]()
		func visit(_ parent: CGPDFDictionaryRef) throws {
			var kids: CGPDFArrayRef?
			guard CGPDFDictionaryGetArray(parent, "K", &kids), let kids else { return }
			for index in 0..<CGPDFArrayGetCount(kids) {
				var item: CGPDFDictionaryRef?
				var role: UnsafePointer<CChar>?
				guard CGPDFArrayGetDictionary(kids, index, &item), let item,
					CGPDFDictionaryGetName(item, "S", &role), let role else { continue }
				let tag = String(cString: role)
				if tag == "Sect" { found.append(try language(item)) }
				if tag.first == "H", let level = Int(tag.dropFirst()) { headings.append(level) }
				try visit(item)
			}
		}
		try visit(document)
		try verify(found == languages, "Unexpected PDF chapter languages: \(found)")
		return headings
	}
}
