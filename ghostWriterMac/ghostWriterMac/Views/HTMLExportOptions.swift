import SwiftUI

struct HTMLExportOptions: View {
    @Binding var options: DocumentExporter
    let reportError: (String) -> Void

    var body: some View {
        Picker("Output", selection: $options.output) {
            Text("Complete Document").tag(HTMLExportOutput.completeDocument)
            Text("Content Only").tag(HTMLExportOutput.contentOnly)
        }
        .pickerStyle(.menu)
        .ghostControl()

        if options.output == .completeDocument {
            DocumentStylePicker(title: "Stylesheet", style: Binding(
                get: { options.style },
                set: { if let style = $0 { options.style = style } }
            ), reportError: reportError)
            .pickerStyle(.menu)
            .ghostControl()
        }

        Toggle("Include Table of Contents", isOn: $options.includesTableOfContents)
            .toggleStyle(.checkbox)
            .ghostControl()
    }
}
