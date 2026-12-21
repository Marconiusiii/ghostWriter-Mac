import Foundation
import ZIPFoundation

nonisolated enum WordPackage {
	static let maximumFileSize = 128 * 1024 * 1024
	static let maximumEntrySize: UInt32 = 32 * 1024 * 1024
	static let maximumTotalSize: UInt64 = 96 * 1024 * 1024

	static func create(entries: [String: Data], checkCancellation: () throws -> Void = { try Task.checkCancellation() }) throws -> Data {
		try checkCancellation()
		let archive = try Archive(accessMode: .create)
		for path in entries.keys.sorted() {
			try checkCancellation()
			guard let data = entries[path] else { continue }
			try archive.addEntry(
				with: path,
				type: .file,
				uncompressedSize: Int64(data.count),
				compressionMethod: .deflate,
				provider: { position, size in
					try checkCancellation()
					let start = Int(position)
					return data.subdata(in: start..<(start + size))
				}
			)
		}
		guard let data = archive.data else {
			throw WordConversionError.couldNotCreateDocument
		}
		return data
	}

	static func entries(from data: Data, paths: Set<String>) throws -> [String: Data] {
		guard data.count <= maximumFileSize else { throw WordConversionError.oversizedDocument }
		try Task.checkCancellation()
		let archive: Archive
		do {
			archive = try Archive(data: data, accessMode: .read)
		} catch {
			throw WordConversionError.invalidPackage
		}

		if archive["EncryptedPackage"] != nil || archive["EncryptionInfo"] != nil {
			throw WordConversionError.unsupportedEncryptedDocument
		}

		var pathsSeen = Set<String>()
		for entry in archive {
			try Task.checkCancellation()
			guard pathsSeen.count < 4096 else { throw WordConversionError.oversizedDocument }
			guard pathsSeen.insert(entry.path).inserted else { throw WordConversionError.invalidPackage }
		}
		var total: UInt64 = 0
		var result: [String: Data] = [:]
		for path in paths {
			guard let entry = archive[path] else { continue }
			guard entry.type == .file else { throw WordConversionError.invalidPackage }
			guard entry.uncompressedSize <= maximumEntrySize else {
				throw WordConversionError.oversizedDocument
			}
			guard total <= maximumTotalSize else {
				throw WordConversionError.oversizedDocument
			}

			var contents = Data()
			contents.reserveCapacity(Int(entry.uncompressedSize))
			let checksum = try archive.extract(entry) { chunk in
				try Task.checkCancellation()
				guard contents.count + chunk.count <= Int(maximumEntrySize),
						total + UInt64(contents.count + chunk.count) <= maximumTotalSize else {
					throw WordConversionError.oversizedDocument
				}
				contents.append(chunk)
			}
			guard checksum == entry.checksum, contents.count == Int(entry.uncompressedSize) else {
				throw WordConversionError.invalidPackage
			}
			total += UInt64(contents.count)
			result[path] = contents
		}
		return result
	}

	static func entries(from data: Data, withPrefix prefix: String, maximumTotalBytes: UInt64 = maximumTotalSize) throws -> [String: Data] {
		guard data.count <= maximumFileSize else { throw WordConversionError.oversizedDocument }
		try Task.checkCancellation()
		let archive: Archive
		do {
			archive = try Archive(data: data, accessMode: .read)
		} catch {
			throw WordConversionError.invalidPackage
		}

		if archive["EncryptedPackage"] != nil || archive["EncryptionInfo"] != nil {
			throw WordConversionError.unsupportedEncryptedDocument
		}

		var pathsSeen = Set<String>()
		for entry in archive {
			try Task.checkCancellation()
			guard pathsSeen.count < 4096 else { throw WordConversionError.oversizedDocument }
			guard pathsSeen.insert(entry.path).inserted else { throw WordConversionError.invalidPackage }
		}
		var total: UInt64 = 0
		var result: [String: Data] = [:]
		for entry in archive where entry.type == .file && entry.path.hasPrefix(prefix) {
			guard entry.uncompressedSize <= maximumEntrySize else {
				throw WordConversionError.oversizedDocument
			}
			guard total <= maximumTotalBytes else {
				throw WordConversionError.oversizedDocument
			}
			var contents = Data()
			contents.reserveCapacity(Int(entry.uncompressedSize))
			let checksum = try archive.extract(entry) { chunk in
				try Task.checkCancellation()
				guard contents.count + chunk.count <= Int(maximumEntrySize),
						total + UInt64(contents.count + chunk.count) <= maximumTotalBytes else {
					throw WordConversionError.oversizedDocument
				}
				contents.append(chunk)
			}
			guard checksum == entry.checksum, contents.count == Int(entry.uncompressedSize) else {
				throw WordConversionError.invalidPackage
			}
			total += UInt64(contents.count)
			result[entry.path] = contents
		}
		return result
	}
}

nonisolated final class WordXMLNode: @unchecked Sendable {
	let name: String
	let attributes: [String: String]
	var text = ""
	var children: [WordXMLNode] = []

	init(name: String, attributes: [String: String]) {
		self.name = name
		self.attributes = attributes
	}

	func child(_ name: String) -> WordXMLNode? {
		children.first { $0.name == name }
	}

	func children(named name: String) -> [WordXMLNode] {
		children.filter { $0.name == name }
	}

	func descendants(named name: String) -> [WordXMLNode] {
		children.flatMap { child in
			(child.name == name ? [child] : []) + child.descendants(named: name)
		}
	}

	func attribute(_ localName: String) -> String? {
		attributes[localName]
			?? attributes.first { $0.key.split(separator: ":").last == Substring(localName) }?.value
	}
}

nonisolated final class WordXMLTreeParser: NSObject, XMLParserDelegate, @unchecked Sendable {
	private var stack: [WordXMLNode] = []
	private var root: WordXMLNode?
	private var parseError: Error?
	private var elementCount = 0
	private var textBytes = 0

	static func parse(_ data: Data, partName: String) throws -> WordXMLNode {
		let delegate = WordXMLTreeParser()
		let parser = XMLParser(data: data)
		parser.shouldProcessNamespaces = true
		parser.shouldResolveExternalEntities = false
		parser.delegate = delegate
		let parsed = parser.parse()
		try Task.checkCancellation()
		guard parsed, delegate.parseError == nil, let root = delegate.root else {
			throw WordConversionError.invalidXML(partName)
		}
		return root
	}

	func parser(
		_ parser: XMLParser,
		didStartElement elementName: String,
		namespaceURI: String?,
		qualifiedName qName: String?,
		attributes attributeDict: [String: String] = [:]
	) {
		elementCount += 1
		guard !Task.isCancelled, stack.count < 64, elementCount <= 150_000 else {
			parser.abortParsing()
			return
		}
		let node = WordXMLNode(name: elementName, attributes: attributeDict)
		if let parent = stack.last {
			parent.children.append(node)
		} else {
			root = node
		}
		stack.append(node)
	}

	func parser(_ parser: XMLParser, foundCharacters string: String) {
		textBytes += string.utf8.count
		guard textBytes <= 8 * 1024 * 1024, !Task.isCancelled else { parser.abortParsing(); return }
		stack.last?.text += string
	}

	func parser(
		_ parser: XMLParser,
		didEndElement elementName: String,
		namespaceURI: String?,
		qualifiedName qName: String?
	) {
		_ = stack.popLast()
	}

	func parser(_ parser: XMLParser, foundCDATA data: Data) {
		self.parser(parser, foundCharacters: String(decoding: data, as: UTF8.self))
	}

	func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName: String, value: String?) { parser.abortParsing() }
	func parser(_ parser: XMLParser, foundExternalEntityDeclarationWithName: String, publicID: String?, systemID: String?) { parser.abortParsing() }
	func parser(_ parser: XMLParser, resolveExternalEntityName: String, systemID: String?) -> Data? { parser.abortParsing(); return nil }

	func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
		self.parseError = parseError
	}
}
