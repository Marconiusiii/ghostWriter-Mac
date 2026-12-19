import Foundation

nonisolated struct WordDocumentImport {
	let markdown: String
	let resources: DocumentAssets.Collection

	init(data: Data, project: ProjectResourceResolver.Project, includeImages: Bool) throws {
		// Password-protected Office documents use a compound file instead of a ZIP package.
		if data.starts(with: [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]) {
			if let marker = "EncryptedPackage".data(using: .utf16LittleEndian), data.range(of: marker) != nil {
				throw WordConversionError.unsupportedEncryptedDocument
			}
			throw WordConversionError.invalidPackage
		}
		var document: WordDocumentModel
		do {
			document = try WordprocessingMLReader.read(data: data, includeImages: includeImages)
		} catch let error as WordConversionError {
			throw error
		} catch {
			try Task.checkCancellation()
			throw WordConversionError.invalidPackage
		}
		var embedded: DocumentAssets.Images = [:]
		let budget = ExportImageResource.Budget()
		let prefix = DocumentAssets.newName()

		func prepareRuns(_ runs: inout [WordRun]) throws {
			for index in runs.indices {
				guard var image = runs[index].image else { continue }
				try Task.checkCancellation()
				let ext = (image.fileName as NSString).pathExtension
				if let target = image.externalTarget,
					ProjectResourceResolver.Reference(target) != nil || ["http", "https"].contains(URL(string: target)?.scheme?.lowercased() ?? "") {
					image.fileName = target
				} else if includeImages, let bytes = image.data,
					let type = ExportImageResource.mediaType(for: ext),
					ExportImageResource.isValidDocumentImage(bytes, extension: ext) {
					guard budget.include(bytes) else { throw WordConversionError.oversizedDocument }
					let key = "\(prefix)/\(embedded.count).\(ext)"
					embedded[key] = .init(data: bytes, mediaType: type, fileName: image.fileName)
					image.fileName = key
				} else {
					runs[index].image = nil
					runs[index].text = image.isDecorative ? "" : image.alternativeText ?? "[Image]"
					continue
				}
				image.data = nil
				runs[index].image = image
			}
		}

		func prepare(_ blocks: inout [WordBlock]) throws {
			for index in blocks.indices {
				try Task.checkCancellation()
				switch blocks[index] {
				case .paragraph(var paragraph):
					try prepareRuns(&paragraph.runs)
					blocks[index] = .paragraph(paragraph)
				case .table(var table):
					for row in table.rows.indices {
						for cell in table.rows[row].cells.indices {
							try prepare(&table.rows[row].cells[cell])
						}
					}
					blocks[index] = .table(table)
				}
			}
		}

		try prepare(&document.blocks)
		for key in document.footnotes.keys {
			if var note = document.footnotes[key] {
				try prepare(&note)
				document.footnotes[key] = note
			}
		}
		markdown = WordToMarkdownConverter.markdown(from: document)
		try Task.checkCancellation()
		if includeImages {
			let links = DocumentAssets.localSources(markdown).subtracting(embedded.keys)
			var collection = DocumentAssets.collect(links, project: project, budget: budget)
			collection.images.merge(embedded) { _, image in image }
			resources = collection
		} else {
			resources = DocumentAssets.Collection()
		}
	}
}
