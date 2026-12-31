import SwiftUI

struct AcknowledgmentsView: View {
	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			LibraryNotice(
				name: "ZIPFoundation",
				version: "0.9.20",
				purpose: String(localized: "Reads and writes ZIP archives for document import and export."),
				project: "https://github.com/weichsel/ZIPFoundation",
				license: String(localized: "MIT License"),
				resource: "ZIPFoundation"
			)
			Divider()
			LibraryNotice(
				name: "Liblouis",
				version: "3.40.0",
				purpose: String(localized: "Translates text into braille for eBraille and Braille Ready Format exports."),
				project: "https://github.com/liblouis/liblouis",
				license: String(localized: "GNU Lesser General Public License, version 2.1 or later"),
				resource: "LICENSE-LGPL-2.1"
			)
		}
		.padding(GhostSpace.margin)
		.frame(width: GhostSize.acknowledgmentsWidth, alignment: .leading)
		.fixedSize(horizontal: false, vertical: true)
		.foregroundStyle(GhostPalette.text)
		.background(GhostPalette.page)
	}
}

private struct LibraryNotice: View {
	let name: String
	let version: String
	let purpose: String
	let project: String
	let license: String
	let resource: String
	@State private var expanded = false

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.row) {
			Text(verbatim: name).ghostHeading()
			Text("Version \(version)")
			Text(verbatim: purpose)
			if let url = URL(string: project) {
				Link("\(name) on GitHub", destination: url)
					.tint(GhostPalette.link)
			}
			DisclosureGroup(isExpanded: $expanded) {
				if let text = licenseText {
					ScrollView {
						Text(verbatim: text)
							.textSelection(.enabled)
							.fixedSize(horizontal: false, vertical: true)
							.frame(maxWidth: .infinity, alignment: .leading)
							.padding(GhostSpace.row)
					}
					.frame(height: GhostSize.licenseAreaHeight)
					.background(GhostPalette.panel)
					.accessibilityLabel(Text("\(name) License"))
				} else {
					Text("The \(name) license couldn’t be opened. Visit \(name) on GitHub to read it.")
				}
			} label: {
				Text(verbatim: license)
			}
			.ghostControl()
		}
	}

	private var licenseText: String? {
		guard let file = Bundle.main.url(forResource: resource, withExtension: "txt") else { return nil }
		return try? String(contentsOf: file, encoding: .utf8)
	}
}
