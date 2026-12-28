import Foundation

// Keep emphasis aligned with UTF-16 code units across nested Markdown spans.
nonisolated enum BrailleInlineTranslation {
	enum InlineUnit {
		case text(BrailleTranslationInput)
		case link(destination: String, input: BrailleTranslationInput)
		case image(ExportImage)
		case lineBreak
		case note(FootnoteMark.NavigationText)
	}

	static func inlineUnits(_ spans: [ExportInline], noteLanguage: String? = nil) -> [InlineUnit] {
		var units: [InlineUnit] = []
		var text = ""
		var typeforms: [BrailleTypeform] = []

		func append(_ input: BrailleTranslationInput) {
			text += input.text
			typeforms += input.typeforms
		}

		func flush() {
			guard !text.isEmpty else { return }
			units.append(.text(BrailleTranslationInput(text: text, typeforms: typeforms)))
			text = ""
			typeforms = []
		}

		func visit(_ spans: [ExportInline], form: BrailleTypeform) {
			for span in spans {
				switch span {
				case .emphasis(let children): visit(children, form: form.union(.italic))
				case .strong(let children): visit(children, form: form.union(.bold))
				case .underline(let children): visit(children, form: form.union(.underline))
				case .strikethrough(let children): visit(children, form: form)
				case .footnote(let mark):
					if let noteLanguage {
						flush()
						units += mark.navigationText(language: noteLanguage).map(InlineUnit.note)
					} else {
						append(flattened([span], form: form))
					}
				case .link(let destination, let children):
					flush()
					units.append(.link(destination: destination, input: flattened(children, form: form)))
				case .image(let image):
					flush()
					units.append(.image(image))
				case .lineBreak:
					flush()
					units.append(.lineBreak)
				default:
					append(flattened([span], form: form))
				}
			}
		}
		visit(spans, form: [])
		flush()
		return units
	}

	private static func flattened(
		_ spans: [ExportInline],
		form: BrailleTypeform = []
	) -> BrailleTranslationInput {
		var text = ""
		var typeforms: [BrailleTypeform] = []

		func append(_ value: String, using typeform: BrailleTypeform) {
			text += value
			typeforms.append(
				contentsOf: repeatElement(typeform, count: value.utf16.count)
			)
		}

		func visit(_ children: [ExportInline], using typeform: BrailleTypeform) {
			for child in children {
				switch child {
				case .html(_, let fallback): visit(fallback, using: typeform)
				case .text(let value): append(value, using: typeform)
				case .emphasis(let nested): visit(nested, using: typeform.union(.italic))
				case .strong(let nested): visit(nested, using: typeform.union(.bold))
				case .underline(let nested): visit(nested, using: typeform.union(.underline))
				case .strikethrough(let nested): visit(nested, using: typeform)
				case .code(let value): append(value, using: typeform.union(.noContract))
				case .link(_, let nested): visit(nested, using: typeform)
				case .image(let image): append(image.alternativeText ?? "", using: typeform)
				case .footnote(let mark): append(mark.text, using: typeform)
				case .lineBreak: append("\n", using: typeform)
				}
			}
		}

		visit(spans, using: form)
		return BrailleTranslationInput(text: text, typeforms: typeforms)
	}

	static func styledInput(
		_ text: String,
		adding form: BrailleTypeform
	) -> BrailleTranslationInput {
		BrailleTranslationInput(
			text: text,
			typeforms: Array(repeating: form, count: text.utf16.count)
		)
	}
}
