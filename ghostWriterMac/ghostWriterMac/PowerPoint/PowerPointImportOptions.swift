import Foundation

nonisolated struct PowerPointImportOptions: Codable, Equatable, Sendable {
	var slideText = true
	var tables = true
	var images = true
	var speakerNotes = true
	var textFormatting = true
	var links = true
	var hiddenSlides = false
	var decorativeImages = false
	var slideNumbers = false
	var dates = false
	var footers = false
}

nonisolated enum PowerPointImportError: LocalizedError, Equatable {
	case invalidPackage
	case encrypted
	case limitExceeded(PowerPointImportLimit)
	case invalidXML
	case noSlides

	var errorDescription: String? {
		switch self {
		case .invalidPackage:
			return String(localized: "Could not read the presentation. Save a new .pptx copy in PowerPoint and import it again.")
		case .encrypted:
			return String(localized: "Save a copy without password protection in PowerPoint and import that copy.")
		case .limitExceeded(let limit):
			return limit.description + String(localized: " Split the presentation into smaller files and import them separately.")
		case .invalidXML:
			return String(localized: "The presentation contains unreadable content. Save a new .pptx copy and import it again.")
		case .noSlides:
			return String(localized: "No slides were available. Check Hidden Slides in PowerPoint Options and try again.")
		}
	}
}

nonisolated enum PowerPointImportLimit: Equatable, Sendable {
	case fileSize, packageEntries, slides, documentPart, documentContent
	case imageSize, imageContent, imageCount, imageDimensions
	case xmlElements, xmlDepth, xmlText

	var description: String {
		switch self {
		case .fileSize:
			return String(localized: "The presentation exceeds the file-size limit of about 537 MB.")
		case .packageEntries:
			return String(localized: "The presentation exceeds the limit of 4,096 internal files and folders.")
		case .slides:
			return String(localized: "The presentation exceeds the limit of 500 slides, including hidden slides.")
		case .documentPart:
			return String(localized: "An internal document part exceeds the limit of about 8 MB.")
		case .documentContent:
			return String(localized: "The unpacked document content exceeds the limit of about 101 MB, excluding images.")
		case .imageSize:
			return String(localized: "An image exceeds the limit of about 10 MB.")
		case .imageContent:
			return String(localized: "The unpacked images exceed the separate image limit of about 101 MB.")
		case .imageCount:
			return String(localized: "The presentation exceeds the import limit of 128 unique images.")
		case .imageDimensions:
			return String(localized: "An image exceeds the limit of 40 million pixels.")
		case .xmlElements:
			return String(localized: "A section of the presentation contains too many elements.")
		case .xmlDepth:
			return String(localized: "A section of the presentation has too many nested groups.")
		case .xmlText:
			return String(localized: "A section of the presentation contains more than about 8 MB of text.")
		}
	}
}
