import SwiftUI

extension FocusedValues {
	@Entry var libraryPresentation: Binding<LibraryPresentation>?
}

struct ViewCommands: Commands {
	@Bindable var settings: AppSettings
	private var designer: PresentationStyleWindowController? { PresentationStyleWindowController.windows.active }
	@FocusedValue(\.library) private var library
	@FocusedValue(\.libraryPresentation) private var focusedPresentation
	@FocusedValue(\.styler) private var styler
	let editors: EditorWindowManager
	private var unavailable: Bool { editors.active == nil || editors.active?.sheet != nil }

	private var zoomBinding: Binding<Int> {
		editors.renderFocused ? $settings.renderZoom : $settings.zoom
	}
	private var zoom: Int {
		get { zoomBinding.wrappedValue }
		nonmutating set { zoomBinding.wrappedValue = newValue }
	}

	var body: some Commands {
		CommandGroup(after: .toolbar) {
			if let library, case .folder = library.location, library.sheet == nil {
				let mode = focusedPresentation ?? Binding(get: { library.presentation }, set: library.setPresentation)
				Toggle("as List", isOn: Binding(
					get: { mode.wrappedValue == .list }, set: { _ in mode.wrappedValue = .list }
				))
				.keyboardShortcut("2")
				Toggle("as Columns", isOn: Binding(
					get: { mode.wrappedValue == .columns }, set: { _ in mode.wrappedValue = .columns }
				))
				.keyboardShortcut("3")
				Divider()
			}
			if let styler, let entry = styler.selected {
				Button("Preview Style") { styler.perform(.preview, entry) }
			}
			Divider()
			Button(settings.statusBarEnabled ? "Hide Status Bar" : "Show Status Bar") {
				settings.statusBarEnabled.toggle()
			}
			.keyboardShortcut("/")
			.disabled(unavailable || editors.renderActive)
			if let designer {
				Button("Read Accessibility Status", action: designer.read)
					.keyboardShortcut("/", modifiers: [.command, .option])
			} else {
				Button("Read Status Bar") {
					(NSApp.keyWindow?.windowController as? EditorWindowController)?.readStatusBar()
				}
				.keyboardShortcut("/", modifiers: [.command, .option])
				.disabled(unavailable || editors.renderActive)
			}
			Divider()
			Button("Document Outline") { editors.insertion?.showOutline() }
				.keyboardShortcut("o", modifiers: [.command, .shift])
				.disabled(editors.insertion == nil)
			Button("Jump to Line...") { editors.insertion?.showJumpToLine() }
				.keyboardShortcut("j", modifiers: [.command, .shift])
				.disabled(editors.insertion == nil)
			Button("Next Heading") { editors.insertion?.moveHeading(.next) }
				.keyboardShortcut(.downArrow, modifiers: [.command, .option])
				.disabled(editors.insertion == nil)
			Button("Previous Heading") { editors.insertion?.moveHeading(.previous) }
				.keyboardShortcut(.upArrow, modifiers: [.command, .option])
				.disabled(editors.insertion == nil)
			Divider()
			Button(editors.splitActive ? "Hide Split View" : "Show Split View") {
				editors.toggleSplit()
			}
			.keyboardShortcut("r", modifiers: [.command, .option])
			.disabled(unavailable)
			if editors.splitActive {
				Button("Move Focus to Render View") { editors.focusRender() }
					.disabled(unavailable || editors.renderFocused || editors.active?.render.page == nil)
			}
			Button(editors.splitActive ? "Move Focus to Markdown Editor" : "Show Editor") { editors.showEditor() }
				.keyboardShortcut("r", modifiers: [.command, .shift])
				.disabled(unavailable || !editors.renderFocused)
			Button("Render") {
				editors.active?.renderDocument(settings: settings)
			}
			.keyboardShortcut("r")
			.disabled(unavailable)
			if let session = editors.active {
				Menu("Document Style") {
					DocumentStylePicker(title: "Document Style", style: Binding(
						get: { session.details.style },
						set: { session.setStyle($0) }
					), inherited: settings.defaultStyle) { session.render.error = $0 }
					.environment(settings)
					.pickerStyle(.inline)
				}
				.disabled(unavailable)
			}
			Divider()
			Button("Zoom In") { zoom = TextZoom.step(zoom, by: 1) }
				.keyboardShortcut("+", modifiers: .command)
				.disabled(unavailable || zoom == TextZoom.levels.last)
			Button("Zoom Out") { zoom = TextZoom.step(zoom, by: -1) }
				.keyboardShortcut("-", modifiers: .command)
				.disabled(unavailable || zoom == TextZoom.levels.first)
			Button("Actual Size") { zoom = TextZoom.standard }
				.keyboardShortcut("0", modifiers: .command)
				.disabled(unavailable)
			Menu("Text Zoom") {
				Button("Increase Text Size") { zoom = TextZoom.step(zoom, by: 1) }
					.keyboardShortcut("=", modifiers: .command)
					.disabled(zoom == TextZoom.levels.last)
				Divider()
				Picker("Text Zoom", selection: zoomBinding) {
					ForEach(TextZoom.levels, id: \.self) { percent in
						Text("\(percent)%").tag(percent)
					}
				}
				.pickerStyle(.inline)
			}
			.disabled(unavailable)
		}
	}
}
