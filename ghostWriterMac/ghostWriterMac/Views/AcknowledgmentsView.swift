import SwiftUI

struct AcknowledgmentsView: View {
	@Environment(\.dismiss) private var dismiss

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text("Acknowledgments").ghostHeading()
			ScrollView {
				VStack(alignment: .leading, spacing: GhostSpace.section) {
					LibraryNotice(
						name: "ZIPFoundation",
						version: "0.9.20",
						purpose: "Reads and writes ZIP archives for document import and export.",
						project: "https://github.com/weichsel/ZIPFoundation",
						license: "MIT License",
						resource: "ZIPFoundation"
					)
					Divider()
					LibraryNotice(
						name: "Liblouis",
						version: "3.40.0",
						purpose: "Translates text into braille for eBraille and Braille Ready Format exports.",
						project: "https://github.com/liblouis/liblouis",
						license: "GNU Lesser General Public License, version 2.1 or later",
						resource: "LICENSE-LGPL-2.1"
					)
				}
				.frame(maxWidth: .infinity, alignment: .leading)
				.padding(.trailing, GhostSpace.section)
			}
			.accessibilityLabel("Third-Party Libraries")
			.frame(height: GhostSize.licenseAreaHeight)
			Button("Done") { dismiss() }
				.keyboardShortcut(.defaultAction)
				.ghostPrimary()
				.frame(maxWidth: .infinity, alignment: .trailing)
		}
		.multilineTextAlignment(.leading)
		.ghostSheet("Acknowledgments")
		.frame(width: GhostSize.acknowledgmentsWidth)
		.onExitCommand { dismiss() }
	}
}

private struct LibraryNotice: View {
	let name: String
	let version: String
	let purpose: String
	let project: String
	let license: String
	let resource: String

	var body: some View {
		VStack(alignment: .leading, spacing: GhostSpace.row) {
			Text(verbatim: name).ghostHeading()
			Text("Version \(version)")
			Text(verbatim: purpose)
			if let url = URL(string: project) {
				Link("\(name) on GitHub", destination: url)
					.tint(GhostPalette.link)
			}
			Text(verbatim: license)
			if let text = licenseText {
				Text(verbatim: text)
					.textSelection(.enabled)
					.fixedSize(horizontal: false, vertical: true)
			} else {
				Text("The \(name) license couldn’t be opened. Visit \(name) on GitHub to read it.")
			}
		}
	}

	private var licenseText: String? {
		guard let file = Bundle.main.url(forResource: resource, withExtension: "txt") else { return nil }
		return try? String(contentsOf: file, encoding: .utf8)
	}
}
