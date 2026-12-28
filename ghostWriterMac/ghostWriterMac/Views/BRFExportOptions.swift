import SwiftUI

struct BRFExportOptions: View {
	@Binding var options: BRFWriter.Options

	var body: some View {
		Group {
			Picker("Braille Code", selection: $options.grade) {
				ForEach(BrailleGrade.allCases) { grade in
					Text(grade.displayName).tag(grade)
				}
			}
			Picker("Output", selection: $options.purpose) {
				Text("Braille Display").tag(BRFWriter.OutputPurpose.brailleDisplay)
				Text("Embossed Output").tag(BRFWriter.OutputPurpose.embossedPages)
			}
			if options.purpose == .embossedPages {
				Toggle("Include Braille Page Numbers", isOn: $options.includePageNumbers)
					.toggleStyle(.checkbox)
			}
			Picker("Layout", selection: $options.customLayout) {
				Text("Common Page, 40 Cells by 25 Lines").tag(false)
				Text("Custom Braille Page").tag(true)
			}
			if options.customLayout {
				Picker("Cells per Line", selection: $options.customPage.cellsPerLine) {
					ForEach(BRFWriter.PageSetup.cellChoices, id: \.self) { Text($0.formatted()) }
				}
				Picker("Lines per Page", selection: $options.customPage.linesPerPage) {
					ForEach(BRFWriter.PageSetup.lineChoices, id: \.self) { Text($0.formatted()) }
				}
			}
		}
		.pickerStyle(.menu)
		.ghostControl()
	}
}
