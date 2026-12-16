import Foundation

enum SupportStoreChecks {
    @MainActor static func run(defaults: UserDefaults) async throws {
        let store = SupportStore(defaults: defaults, listensForTransactions: false)
        let identifiers = ["littleBoo", "bigBoo", "spookyWail", "startlingScream"]
            .map { "com.marconius.ghostwriter.support." + $0 }
        try verify(SupportStore.supportOptions.map(\.productID) == identifiers)
        try verify(store.latestThankYou == nil && store.products.isEmpty)
        try verify(store.recordSuccessfulSupport(productID: "unknown", purchaseDate: .now, transactionID: "0") == nil)
        for (index, option) in SupportStore.supportOptions.enumerated() {
            try verify(!store.isAvailable(option) && store.displayPrice(for: option) == nil)
            let thanks = store.recordSuccessfulSupport(productID: option.id, purchaseDate: .now,
                                                        transactionID: String(index + 1))
            try verify(thanks?.supportName == option.fallbackName)
        }
        let reopened = SupportStore(defaults: defaults, listensForTransactions: false)
        try verify(reopened.latestThankYou == store.latestThankYou)
        print("Four support product identifiers, unavailable prices and local thank-you persistence passed")
    }
}
