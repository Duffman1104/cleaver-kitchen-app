import StoreKit

/// Spec §11 monetization: monthly/yearly/lifetime, free tier capped at 15
/// recipes. One instance lives at the app root (`RootView`) and is shared
/// via `.environmentObject` so Settings and the paywall — and the
/// recipe-count gate in `LibraryView` — all see the same purchase state.
@MainActor
final class SubscriptionManager: ObservableObject {
    static let monthlyProductID = "com.bradwikholm.cleaver.monthly"
    static let yearlyProductID = "com.bradwikholm.cleaver.yearly"
    static let lifetimeProductID = "com.bradwikholm.cleaver.lifetime"
    static let allProductIDs = [monthlyProductID, yearlyProductID, lifetimeProductID]

    @Published private(set) var products: [Product] = []
    @Published private(set) var isSubscribed = false
    @Published private(set) var isLoadingProducts = false
    @Published var errorMessage: String?
    /// CK-13: non-error status for the paywall, e.g. an Ask to Buy purchase
    /// waiting for a parent's approval.
    @Published var purchaseNotice: String?

    /// Whether Pro-only features (Cook Together with 3+ dishes) are
    /// unlocked. Same as `isSubscribed`, except DEBUG builds launched with
    /// `-UITestForcePro` are treated as Pro so UI tests can cover the Pro
    /// path without a StoreKit purchase. Compiled out of Release.
    var hasProAccess: Bool {
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-UITestForcePro") { return true }
#endif
        return isSubscribed
    }

    private var transactionUpdatesTask: Task<Void, Never>?

    init() {
        transactionUpdatesTask = Task { [weak self] in
            for await update in Transaction.updates {
                await self?.handle(update)
            }
        }
        Task { await self.loadProducts() }
        Task { await self.refreshEntitlements() }
    }

    deinit {
        transactionUpdatesTask?.cancel()
    }

    /// `Product.products(for:)` returning an empty array (no thrown error)
    /// is the common case when there's nothing to find it — no App Store
    /// Connect products configured, or (on a physical device) no active
    /// sandbox session — and previously looked identical to "still
    /// loading," so the paywall spun forever with no way to tell the two
    /// apart. `isLoadingProducts` gives callers a definite "done" signal
    /// regardless of how many products came back.
    func loadProducts() async {
        isLoadingProducts = true
        defer { isLoadingProducts = false }
        do {
            products = try await Product.products(for: Self.allProductIDs)
        } catch {
            errorMessage = String(localized: "Couldn't load subscription options: \(error.localizedDescription)")
        }
    }

    func purchase(_ product: Product) async {
        errorMessage = nil
        purchaseNotice = nil
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                await handle(verification)
            case .pending:
                // CK-13: Ask to Buy (or an SCA step). The approved purchase
                // arrives later through `Transaction.updates`.
                purchaseNotice = String(localized: "Waiting for approval. Pro unlocks as soon as the purchase is approved.")
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            errorMessage = String(localized: "Purchase failed: \(error.localizedDescription)")
        }
    }

    enum RestoreOutcome: Equatable {
        case restored
        case nothingToRestore
        case failed
        case cancelled
    }

    /// What the paywall shows under "Restore Purchases" (nil = nothing yet).
    @Published private(set) var restoreMessage: String?
    @Published private(set) var isRestoring = false

    func clearRestoreMessage() { if !isRestoring { restoreMessage = nil } }

    /// Asks the App Store to re-sync purchases, then re-reads entitlements.
    /// Sets `restoreMessage` so the user always gets feedback.
    @discardableResult
    func restorePurchases() async -> RestoreOutcome {
        guard !isRestoring else { return .cancelled }
        isRestoring = true
        restoreMessage = nil
        defer { isRestoring = false }
#if DEBUG
        // UI tests: stand in for the App Store round trip (the simulator would
        // otherwise stop at an Apple ID sign-in prompt).
        if let simulated = ProcessInfo.processInfo.arguments.firstIndex(of: "-UITestRestoreSimulates").flatMap({ i in
            ProcessInfo.processInfo.arguments.indices.contains(i + 1) ? ProcessInfo.processInfo.arguments[i + 1] : nil
        }) {
            try? await Task.sleep(for: .milliseconds(2000))
            switch simulated {
            case "pro":
                isSubscribed = true
                restoreMessage = String(localized: "Pro restored")
                return .restored
            case "offline":
                restoreMessage = String(localized: "Couldn\u{2019}t reach the App Store to restore purchases. Check your connection and try again.")
                return .failed
            default:
                restoreMessage = String(localized: "No purchases found to restore")
                return .nothingToRestore
            }
        }
#endif
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            // They dismissed the Apple ID sign-in: nothing to report.
            return .cancelled
        } catch {
            restoreMessage = String(localized: "Couldn\u{2019}t reach the App Store to restore purchases. Check your connection and try again.")
            return .failed
        }
        await refreshEntitlements()
        if isSubscribed {
            restoreMessage = String(localized: "Pro restored")
            return .restored
        }
        restoreMessage = String(localized: "No purchases found to restore")
        return .nothingToRestore
    }

    private func handle(_ verification: VerificationResult<Transaction>) async {
        guard case .verified(let transaction) = verification else { return }
        await transaction.finish()
        await refreshEntitlements()
    }

    func refreshEntitlements() async {
        var active = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  Self.allProductIDs.contains(transaction.productID) else { continue }
            active = true
        }
        isSubscribed = active
    }
}
