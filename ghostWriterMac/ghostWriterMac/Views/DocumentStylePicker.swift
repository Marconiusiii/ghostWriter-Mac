import SwiftUI
import UniformTypeIdentifiers

struct DocumentStylePicker: View {
    let title: LocalizedStringKey
    @Binding var style: DocumentStyle?
    var inherited: DocumentStyle?
    let reportError: (String) -> Void

    var body: some View {
        Picker(title, selection: Binding(get: { style?.choice }, set: select)) {
            if let inherited {
                Text("Default (\(inherited.choice.label))").tag(DocumentStyle.Choice?.none)
            }
            ForEach(DocumentStyle.Choice.allCases, id: \.self) { choice in
                Text(choice.label).tag(Optional(choice))
            }
        }
        if case .custom(let file) = style {
            Text(verbatim: file.filename)
                .fixedSize(horizontal: false, vertical: true)
            Button("Change Stylesheet...", action: chooseFile)
        }
    }

    private func select(_ choice: DocumentStyle.Choice?) {
        switch choice {
        case nil: style = nil
        case .ghostWriter: style = .ghostWriter
        case .standard: style = .standard
        case .some(.none): style = DocumentStyle.none
        case .custom: chooseFile()
        }
    }

    private func chooseFile() {
        guard let window = NSApp.keyWindow else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose Stylesheet"
        panel.allowedContentTypes = [UTType(filenameExtension: "css") ?? .plainText]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            Task {
                do {
                    let file = try await Task.detached(priority: .userInitiated) {
                        try CustomStylesheet(url: url)
                    }.value
                    style = .custom(file)
                } catch { reportError(error.localizedDescription) }
            }
        }
    }
}
