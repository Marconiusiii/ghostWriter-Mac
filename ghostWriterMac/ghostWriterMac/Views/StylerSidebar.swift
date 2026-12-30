import SwiftUI

struct StylerSidebar: View {
	enum Category: String, CaseIterable, Identifiable {
		case powerPoint = "PowerPoint"
		case word = "Microsoft Word"
		var id: Self { self }
	}
	@Binding var selection: Category?
	@FocusState.Binding var isFocused: Bool

	var body: some View {
		List(Category.allCases, selection: $selection) { category in
			Text(category.rawValue).ghostRow()
		}
		.listStyle(.sidebar)
		.focused($isFocused)
		.ghostList("Categories")
		.frame(minWidth: GhostSize.stylerSidebar, idealWidth: GhostSize.sidebar, maxWidth: GhostSize.list)
	}
}
