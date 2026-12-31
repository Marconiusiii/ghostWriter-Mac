import SwiftUI

struct StylerSidebar: View {
	enum Category: String, CaseIterable, Identifiable {
		case powerPoint = "PowerPoint"
		case word = "Microsoft Word"
		case css = "CSS Stylesheets"
		var id: Self { self }
	}
	@Binding var selection: Category?

	var body: some View {
		List(Category.allCases, selection: $selection) { category in
			Text(NSLocalizedString(category.rawValue, comment: "")).ghostRow()
		}
		.listStyle(.sidebar)
		.ghostList("Categories")
		.frame(minWidth: GhostSize.stylerSidebar, idealWidth: GhostSize.sidebar, maxWidth: GhostSize.list)
	}
}
