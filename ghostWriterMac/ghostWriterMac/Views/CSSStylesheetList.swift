import SwiftUI
import UniformTypeIdentifiers

struct CSSStylesheetList: View {
	let entries: [DocumentStyle.Entry]
	@Binding var selection: DocumentStyle.Key?
	@Environment(AppSettings.self) private var settings
	@State private var importing = false
	@State private var busy = false
	@State private var draft: CustomStylesheet.Draft?
	@State private var removing: DocumentStyle.Entry?
	@State private var failure: String?

	private var idle: Bool { !busy && !importing && draft == nil && removing == nil && failure == nil }

	private func row(_ entry: DocumentStyle.Entry) -> some View {
		let label = settings.defaultStyle.key == entry.id ? String(localized: "\(entry.name), Default") : entry.name
		return Text(verbatim: label)
			.ghostRow()
			.tag(entry.id)
			.accessibilityActions { CSSStylesheetActions(commands: commands(for: entry.id)) }
	}

	var body: some View {
		let actions = commands(for: selection)
		VStack(alignment: .leading, spacing: GhostSpace.section) {
			HStack {
				Text("CSS Stylesheets").ghostHeading()
				Spacer()
				Button("Import Stylesheet…", action: actions.startImport).ghostPrimary()
			}
			VStack(spacing: 0) {
				let personal = entries.filter { $0.style.choice == .custom }
				List(selection: $selection) {
					Section {
						ForEach(entries.filter { $0.style.choice != .custom }) { entry in row(entry) }
					} header: { Text("Built-in Styles").ghostHeading() }
					if !personal.isEmpty {
						Section {
							ForEach(personal) { entry in row(entry) }
						} header: { Text("Custom Styles").ghostHeading() }
					}
				}
				.ghostList("CSS Stylesheets")
				.onDeleteCommand(perform: idle ? actions.remove : nil)
				.contextMenu(forSelectionType: DocumentStyle.Key.self) { ids in
					if let id = ids.first { CSSStylesheetActions(commands: commands(for: id)) }
				}
				if actions.setDefault != nil || actions.remove != nil {
					Divider()
					let styleActions = HStack(spacing: GhostSpace.row) {
						if let use = actions.setDefault { Button("Set as Default", action: use).ghostSecondary() }
						if let edit = actions.editDetails { Button("Edit Details…", action: edit).ghostSecondary() }
					}
					let fileActions = HStack(spacing: GhostSpace.row) {
						if let reveal = actions.reveal { Button("Show in Finder", action: reveal).ghostSecondary() }
						if let remove = actions.remove { Button("Remove from Styler…", action: remove).ghostSecondary() }
					}
					ViewThatFits(in: .horizontal) {
						HStack(spacing: GhostSpace.row) {
							styleActions
							fileActions
						}
						VStack(alignment: .leading, spacing: GhostSpace.row) {
							styleActions
							fileActions
						}
					}
					.frame(maxWidth: .infinity, alignment: .leading)
					.padding(GhostSpace.row)
				}
				if let problem = settings.stylesheetLibrary.problem {
					Text(verbatim: problem).fixedSize(horizontal: false, vertical: true).padding(GhostSpace.row)
				}
				if let description = entries.first(where: { $0.id == selection })?.style.styleDescription {
					Divider()
					ThemeDescription(text: description)
				}
			}
			.background(GhostPalette.panel)
		}
		.padding(GhostSpace.margin)
		.frame(minWidth: GhostSize.settings, alignment: .topLeading)
		.foregroundStyle(GhostPalette.text)
		.ghostPage()
		.disabled(busy)
		.focusedSceneValue(\.cssStylesheets, idle ? actions : nil)
		.onAppear {
			if selection == nil { selectDefault() }
		}
		.onChange(of: entries.map(\.id)) {
			if !entries.contains(where: { $0.id == selection }) { selectDefault() }
		}
		.fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: "css") ?? .plainText]) { result in
			perform { draft = try await settings.prepareStylesheet(result.get()) }
		}
		.sheet(item: $draft) { item in
			CSSStylesheetDetailsSheet(draft: item) { selection = $0 }
		}
		.sheet(item: $removing) { entry in
			RemoveCSSStylesheetSheet(entry: entry, isDefault: settings.defaultStyle.key == entry.id,
				cloud: settings.stylesheetLibrary.cloud) {
				try await settings.removeStylesheet(entry.style)
				if selection == entry.id { selectDefault() }
			}
		}
		.alert("Could not update CSS stylesheets", isPresented: Binding(
			get: { failure != nil }, set: { if !$0 { failure = nil } }
		)) { Button("OK") {} } message: { Text(failure ?? "") }
	}

	private func selectDefault() {
		let key = settings.defaultStyle.key
		selection = entries.contains(where: { $0.id == key }) ? key : .ghostWriter
	}

	private func perform(_ work: @escaping @MainActor () async throws -> Void) {
		guard !busy else { return }
		busy = true
		Task {
			defer { busy = false }
			do { try await work() }
			catch is CancellationError {}
			catch { failure = error.localizedDescription }
		}
	}

	private func commands(for id: DocumentStyle.Key?) -> CSSStylesheetCommands {
		var actions = CSSStylesheetCommands(startImport: { importing = true })
		guard let entry = entries.first(where: { $0.id == id }) else { return actions }
		if settings.defaultStyle.key != entry.id {
			actions.setDefault = {
				perform {
					let style = try await Task.detached {
						var style = entry.style
						_ = try style.resolve()
						return style
					}.value
					settings.defaultStyle = style
					selection = entry.id
				}
			}
		}
		if case .custom(let file) = entry.style {
			actions.editDetails = { draft = .init(file: file, name: entry.name, importing: false) }
			if file.hasSource {
				actions.reveal = {
					do {
						try file.withFile { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
					} catch { failure = error.localizedDescription }
				}
			}
			actions.remove = { removing = entry }
		}
		return actions
	}
}
