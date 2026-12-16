import SwiftUI

struct SupportView: View {
    let store: SupportStore

    @Environment(\.controlActiveState) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: GhostSpace.row) {
            Text("Support ghostWriter").ghostHeading()
            Text("ghostWriter has no ads or subscriptions. If it helps you write, you can support future updates with one of these optional friendly hauntings. Every option offers the same heartfelt thank-you.")
                .fixedSize(horizontal: false, vertical: true)
            ForEach(SupportStore.supportOptions) { option in
                let name = store.displayName(for: option)
                let price = store.displayPrice(for: option)
                Button(price.map { "\(name), \($0)" } ?? name) {
                    Task { await store.purchase(option) }
                }
                .ghostSecondary()
                .disabled(!store.isAvailable(option) || store.isPurchasing || store.status == .loading)
            }
            switch store.status {
            case .idle, .success:
                if let thanks = store.latestThankYou {
                    Text("Thank you for supporting ghostWriter with \(thanks.supportName) on \(thanks.date.formatted(date: .abbreviated, time: .omitted)).")
                }
            case .loading: ProgressView("Loading prices")
            case .purchasing(let name): ProgressView("Purchasing \(name)")
            case .pending: Text("Purchase pending approval.")
            case .productLoadFailed:
                Text("Some prices could not load. Check your App Store connection.")
                Button("Reload Prices") { Task { await store.loadProducts() } }.ghostSecondary()
            case .verificationFailed, .unexpected:
                Text("Could not verify the purchase. Check your App Store purchase history.")
            case .purchaseFailed:
                Text("Purchase failed. Check your Apple Account payment settings.")
            }
        }
        .ghostInfoWindow(alignment: .leading)
        .onChange(of: state, initial: true) { _, state in
            if state == .key { NSApp.keyWindow?.isExcludedFromWindowsMenu = true }
        }
        .task { if store.products.isEmpty { await store.loadProducts() } }
    }
}
