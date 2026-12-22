import SwiftUI

struct PresentationCommands {
	let canSave: Bool
	let save: () -> Void
	let read: () -> Void
}

private struct DesignerKey: FocusedValueKey {
	typealias Value = PresentationCommands
}

extension FocusedValues {
	var presentationCommands: PresentationCommands? {
		get { self[DesignerKey.self] }
		set { self[DesignerKey.self] = newValue }
	}
}

struct PowerPointStyleDesigner: View {
	static let windowID = "powerpoint-style-designer"
	let store: PresentationStyleStore
	private enum Tab { case typography, colors, layout }
	private enum Naming: String, Identifiable {
		case save = "Save Style", duplicate = "Duplicate Style", rename = "Rename Style"
		var id: String { rawValue }
	}

	@State private var tab = Tab.typography
	@State private var role = PresentationText.body
	@State private var color = PresentationColor.background
	@State private var drafts = [String: PresentationStyle]()
	@State private var naming: Naming?
	@State private var name = ""
	@State private var invalidColor = false
	@State private var deleting = false
	@State private var restoring = false

	private var style: PresentationStyle {
		get { drafts[store.selectedID] ?? store.selected.style }
		nonmutating set { drafts[store.selectedID] = newValue }
	}

	private var canSave: Bool { tab != .colors || !invalidColor }

	private var status: PresentationStyleEvaluator.Status {
		let evaluator = PresentationStyleEvaluator(style: style)
		switch tab {
		case .typography: return evaluator.typography(role)
		case .colors: return evaluator.contrast(color)
		case .layout: return evaluator.layout()
		}
	}

	var body: some View {
		let report = status
		let draft = Binding(get: { style }, set: { style = $0 })
		VStack(spacing: 0) {
			HStack(spacing: GhostSpace.section) {
				PresentationStylePicker(store: store)
				Button("Save Style", action: save).ghostPrimary().disabled(!canSave)
				actions
			}
			.padding(GhostSpace.margin)
			Divider()
			HStack(spacing: GhostSpace.section) {
				TabView(selection: $tab) {
					PresentationTypographyView(role: $role, type: draft[role])
						.designerPane()
						.tabItem { Text("Typography") }.tag(Tab.typography)
					PresentationColorsView(style: draft, role: $color, styleID: store.selectedID, invalid: $invalidColor)
						.designerPane()
						.tabItem { Text("Colors") }.tag(Tab.colors)
					PresentationLayoutView(layout: draft.layout)
						.designerPane()
						.tabItem { Text("Layout") }.tag(Tab.layout)
				}
				.frame(width: GhostSize.presentationControls)
				PresentationPreviewView(style: style)
			}
			.frame(minHeight: GhostSize.presentationHeight)
			.padding(GhostSpace.section)
			Divider()
			PresentationAccessibilityStatusBar(status: report)
		}
		.foregroundStyle(GhostPalette.text)
		.background(GhostPalette.page)
		.focusedSceneValue(\.presentationCommands, PresentationCommands(canSave: canSave, save: save, read: {
			if let window = NSApp.keyWindow { EditorAnnouncements.status(report.message, in: window) }
		}))
		.sheet(item: $naming) { action in nameSheet(action) }
		.alert("Delete “\(store.selected.name)”?", isPresented: $deleting) {
			Button("Delete", role: .destructive) {
				drafts[store.selectedID] = nil
				store.delete(store.selectedID)
			}
			Button("Cancel", role: .cancel) {}
		}
		.alert("Restore the default style settings?", isPresented: $restoring) {
			Button("Restore Defaults", role: .destructive) {
				var original = PresentationStyle()
				original.theme = store.selected.style.theme
				style = original
			}
			Button("Cancel", role: .cancel) {}
		}
	}

	private var actions: some View {
		Menu("Style Actions") {
			Button("Duplicate…") { startNaming(.duplicate) }.disabled(!canSave)
			Button("Rename…") { startNaming(.rename) }.disabled(store.selected.builtIn)
			Button("Delete…", role: .destructive) { deleting = true }.disabled(store.selected.builtIn)
			Divider()
			Button("Restore Defaults…") { restoring = true }
		}
		.fixedSize()
		.ghostControl()
	}

	private func save() {
		let entry = store.selected
		if entry.builtIn {
			startNaming(.save)
		} else if store.save(style, name: entry.name, replacing: entry.id) {
			drafts[entry.id] = nil
		}
	}

	private func startNaming(_ action: Naming) {
		name = action == .rename ? store.selected.name : ""
		naming = action
	}

	private func nameSheet(_ action: Naming) -> some View {
		let replacing = action == .rename ? store.selectedID : nil
		let valid = store.validName(name, renaming: replacing)
		return VStack(alignment: .leading, spacing: GhostSpace.section) {
			Text(action.rawValue).ghostHeading()
			LabeledContent("Style Name") {
				TextField("Style Name", text: $name).labelsHidden().ghostField()
			}
			if !valid && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
				Text("This style name is in use. Choose another name.")
			}
			HStack {
				Spacer()
				Button("Cancel") { naming = nil }.ghostSecondary().keyboardShortcut(.cancelAction)
				Button(action.rawValue) {
					let entry = store.selected
					if store.save(action == .rename ? entry.style : style, name: name, replacing: replacing) {
						if action == .save { drafts[entry.id] = nil }
						naming = nil
					}
				}
				.ghostPrimary()
				.keyboardShortcut(.defaultAction)
				.disabled(!valid)
			}
		}
		.ghostSheet(action.rawValue)
	}
}

private extension View {
	func designerPane() -> some View {
		padding(GhostSpace.section)
			.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
			.background(GhostPalette.panel)
	}
}
