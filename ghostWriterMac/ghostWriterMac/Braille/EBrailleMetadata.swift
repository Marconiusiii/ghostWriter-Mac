import Foundation

nonisolated struct EBrailleMetadata: Equatable, Sendable {

	static let formatIdentifier = "eBraille 1.0"
	static let cellType = "6"

	var creator = ""
	var transcriber = ""
	var grade: BrailleGrade = .grade2
	var copyrightYear = ""
	var isCompleteTranscription = true

	var source = ""
	var publisher = ""
	var rights = ""
	var subject = ""
	var descriptionText = ""
	var educationLevel = ""

	var effectiveCreator: String {
		creator.trimmed
	}

	var effectiveProducers: [String] {
		let transcriber = transcriber.trimmed
		return transcriber.isEmpty ? [] : [transcriber]
	}

	var effectiveCopyrightYear: String? {
		Self.normalizedCopyrightDate(copyrightYear)
	}

	static func normalizedCopyrightDate(_ date: String) -> String? {
		let cleaned = date.trimmed.replacingOccurrences(
			of: "[/.]",
			with: "-",
			options: .regularExpression
		)
		guard !cleaned.isEmpty else { return nil }

		let parts = cleaned.split(separator: "-", omittingEmptySubsequences: false)
			.map(String.init)
		guard parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }),
				parts.dropFirst().allSatisfy({ $0.count <= 2 }),
				let yearPart = parts.first,
				yearPart.count == 4,
				let year = Int(yearPart),
				year > 0
		else { return nil }

		let yearText = String(format: "%04d", year)
		guard parts.count > 1 else { return yearText }

		guard parts.count <= 3,
				let month = Int(parts[1]), (1...12).contains(month) else { return nil }
		let monthText = String(format: "%02d", month)
		guard parts.count > 2 else { return "\(yearText)-\(monthText)" }

		guard let day = Int(parts[2]), (1...31).contains(day) else { return nil }

		var components = DateComponents()
		components.year = year
		components.month = month
		components.day = day
		let calendar = Calendar(identifier: .gregorian)
		guard let resolved = calendar.date(from: components),
				calendar.component(.year, from: resolved) == year,
				calendar.component(.month, from: resolved) == month,
				calendar.component(.day, from: resolved) == day
		else {
			return nil
		}

		return "\(yearText)-\(monthText)-\(String(format: "%02d", day))"
	}

	var validationMessage: String? {
		if effectiveCreator.isEmpty {
			return String(localized: "Enter the author or enter Unknown when the author is not known.")
		}
		if effectiveProducers.isEmpty {
			return String(localized: "Enter the person or organization producing this braille edition.")
		}
		if effectiveCopyrightYear == nil {
			return String(localized: "Enter a copyright date as a year, year and month, or full date.")
		}
		return nil
	}
}

private extension String {
	nonisolated var trimmed: String {
		trimmingCharacters(in: .whitespacesAndNewlines)
	}
}
