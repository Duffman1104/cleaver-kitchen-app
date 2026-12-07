import StoreKit
import SwiftUI

/// Spec §11: monthly / yearly / lifetime. Presented from Settings
/// or when the free tier's 15-recipe cap is hit (`LibraryView`).
///
/// Copy rule: only claim what the code gates. Pro today = no 15-recipe import
/// cap (`LibraryView.startImport`) + Cook Together with 3+ dishes
/// (`CookPlanLimits`). Photo import, voice control, export/backup and all
/// other features are free; iCloud sync is not enabled (see `CleaverApp.swift`).
///
/// Guideline 3.1.2(c): auto-renewable purchase UI must show title, length,
/// price, and functional Privacy Policy + Terms of Use (EULA) links.
/// What the paywall leads with.
enum PaywallFocus: Equatable {
    /// Plan list only (Settings, free-cap upsell).
    case standard
    /// After finishing the free Thanksgiving sample: "Plan Your Own
    /// Thanksgiving", leading with Pro Yearly and its free trial.
    case thanksgivingYearlyTrial
}

struct PaywallView: View {
    /// CK-12: grows with the Text Size setting instead of a fixed point size.
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 56
    var focus: PaywallFocus = .standard
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var subscriptions: SubscriptionManager
    @State private var isPurchasing = false
    @State private var restoreInFlight = false
    @State private var isShowingOfferCodeSheet = false

    private static let privacyURL = URL(string: "https://cleaverkitchen.com/privacy/")!
    private static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 8) {
                        Image(systemName: "fork.knife.circle.fill")
                            .font(.system(size: iconSize))
                            .foregroundStyle(.orange)
                            .accessibilityHidden(true)
                        Text(focus == .thanksgivingYearlyTrial ? "Plan Your Own Thanksgiving" : "Cleaver Kitchen Pro")
                            .font(.title.bold())
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier("paywall-title")
                        Text(focus == .thanksgivingYearlyTrial
                             ? "Bring in your family\u{2019}s recipes and Cook Together times the whole menu. Pro gives you unlimited recipes and Cook Together for 3 or more dishes at once."
                             : "Unlimited recipes, plus Cook Together for 3 or more dishes at once.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                    .padding(.top, 24)

                    if focus == .thanksgivingYearlyTrial, let yearly = yearlyProduct {
                        YearlyTrialCallToAction(product: yearly, isDisabled: isPurchasing) {
                            purchase(yearly)
                        }
                        .padding(.horizontal)
                    }

                    planList

                    if let notice = subscriptions.purchaseNotice, !useASCReviewMockPlans {
                        Text(notice)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                            .accessibilityIdentifier("paywall-purchase-notice")
                    }

                    if let errorMessage = subscriptions.errorMessage, !useASCReviewMockPlans {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding(.horizontal)
                    }

                    legalFooter

                    restoreSection
                }
                .padding(.bottom, 24)
            }
            .navigationTitle("Upgrade")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .onAppear { subscriptions.clearRestoreMessage() }
            .task {
                if subscriptions.products.isEmpty {
                    await subscriptions.loadProducts()
                }
            }
            .onChange(of: subscriptions.isSubscribed) { _, isSubscribed in
                // A restore shows "Pro restored" for a moment before closing.
                if isSubscribed, !restoreInFlight { dismiss() }
            }
        }
    }

    /// Restore Purchases with a spinner while it runs and a result message.
    private var restoreSection: some View {
        VStack(spacing: 6) {
            Button {
                restoreInFlight = true
                Task {
                    let outcome = await subscriptions.restorePurchases()
                    if outcome == .restored {
                        try? await Task.sleep(for: .milliseconds(1500))
                        dismiss()
                    }
                    restoreInFlight = false
                }
            } label: {
                HStack(spacing: 8) {
                    if subscriptions.isRestoring { ProgressView() }
                    Text(subscriptions.isRestoring ? "Restoring\u{2026}" : "Restore Purchases")
                }
            }
            .disabled(subscriptions.isRestoring)
            .font(.footnote)
            .accessibilityIdentifier("restore-purchases")

            // One-time offer codes (App Store Connect) redeem in Apple's own
            // sheet; the resulting transaction arrives via Transaction.updates.
            Button("Redeem Offer Code") { isShowingOfferCodeSheet = true }
                .font(.footnote)
                .accessibilityIdentifier("redeem-offer-code")
                .offerCodeRedemption(isPresented: $isShowingOfferCodeSheet) { _ in
                    Task { await subscriptions.refreshEntitlements() }
                }

            if let message = subscriptions.restoreMessage {
                Text(message)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(message == String(localized: "Pro restored") ? Color.green : Color.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                    .accessibilityIdentifier("restore-message")
            }
        }
        .padding(.top, 4)
    }

    /// Privacy + Terms must be tappable links (not plain text) for 3.1.2(c).
    private var legalFooter: some View {
        VStack(spacing: 8) {
            Text("Subscriptions auto-renew unless cancelled at least 24 hours before the end of the current period. Manage or cancel any time in the Settings app: tap your name, then Subscriptions.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            HStack(spacing: 16) {
                Link("Privacy Policy", destination: Self.privacyURL)
                Text(verbatim: "·")
                    .foregroundStyle(.secondary)
                Link("Terms of Use", destination: Self.termsURL)
            }
            .font(.footnote)
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private var planList: some View {
#if DEBUG
        if useASCReviewMockPlans {
            VStack(spacing: 12) {
                ForEach(ASCReviewPlan.all) { plan in
                    ASCReviewPlanButton(plan: plan)
                }
            }
            .padding(.horizontal)
        } else {
            storeKitPlanList
        }
#else
        storeKitPlanList
#endif
    }

    @ViewBuilder
    private var storeKitPlanList: some View {
        if subscriptions.isLoadingProducts {
            ProgressView("Loading plans\u{2026}")
                .padding(.top, 40)
        } else if subscriptions.products.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text(subscriptions.errorMessage ?? String(localized: "No subscription plans are available right now."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                Button("Try Again") {
                    Task { await subscriptions.loadProducts() }
                }
                .buttonStyle(.bordered)
            }
            .padding(.top, 40)
        } else {
            VStack(spacing: 12) {
                ForEach(sortedProducts) { product in
                    PlanButton(product: product, isDisabled: isPurchasing) {
                        purchase(product)
                    }
                }
            }
            .padding(.horizontal)
        }
    }

    /// StoreKit Testing can omit a subscription in a group; for ASC Review
    /// Information screenshots we force the three live ASC prices.
    private var useASCReviewMockPlans: Bool {
#if DEBUG
        ProcessInfo.processInfo.arguments.contains("-UITestShowPaywall")
#else
        false
#endif
    }

    private var yearlyProduct: Product? {
        subscriptions.products.first { $0.id == SubscriptionManager.yearlyProductID }
    }

    private var sortedProducts: [Product] {
        subscriptions.products.sorted { order(for: $0.id) < order(for: $1.id) }
    }

    private func order(for productID: String) -> Int {
        switch productID {
        case SubscriptionManager.yearlyProductID: 0
        case SubscriptionManager.monthlyProductID: 1
        case SubscriptionManager.lifetimeProductID: 2
        default: 3
        }
    }

    private func purchase(_ product: Product) {
        isPurchasing = true
        Task {
            await subscriptions.purchase(product)
            isPurchasing = false
        }
    }
}

private struct PlanButton: View {
    let product: Product
    let isDisabled: Bool
    let onTap: () -> Void

    private var isYearly: Bool {
        product.id == SubscriptionManager.yearlyProductID
    }

    /// e.g. "7-day free trial" — built from the product's actual introductory
    /// offer (App Store Connect), only when this Apple ID is still eligible,
    /// so the label can never promise a trial the store won't give.
    @State private var trialLabel: String?

    private static func trialLabel(for offer: Product.SubscriptionOffer) -> String? {
        freeTrialPeriod(offer)?.trialLabel
    }

    /// Human-readable length for 3.1.2(c) — "1 month", "1 year", or "One-time".
    private var lengthLabel: String {
        if let sub = product.subscription {
            return Self.formatPeriod(sub.subscriptionPeriod)
        }
        return String(localized: "One-time purchase")
    }

    private static func formatPeriod(_ period: Product.SubscriptionPeriod) -> String {
        let n = period.value
        switch period.unit {
        case .day: return String(localized: "\(n) days", comment: "Subscription length; plural on the count")
        case .week: return String(localized: "\(n) weeks", comment: "Subscription length; plural on the count")
        case .month: return String(localized: "\(n) months", comment: "Subscription length; plural on the count")
        case .year: return String(localized: "\(n) years", comment: "Subscription length; plural on the count")
        @unknown default: return String(localized: "Subscription")
        }
    }

    var body: some View {
        Button(action: onTap) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(product.displayName)
                            .font(.headline)
                        if isYearly {
                            Text("Best value")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.orange.opacity(0.2), in: Capsule())
                                .foregroundStyle(.orange)
                        }
                    }
                    Text(lengthLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let trialLabel {
                        Text(trialLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(product.displayPrice)
                        .font(.headline)
                    if product.subscription != nil {
                        Text(periodPriceHint)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding()
            .background(isYearly ? Color.orange.opacity(0.12) : Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isYearly ? Color.orange : Color.clear, lineWidth: 2)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .accessibilityLabel(String(localized: "\(product.displayName), \(lengthLabel), \(product.displayPrice)", comment: "Paywall plan accessibility label: plan name, length, price") + (trialLabel.map { ", \($0)" } ?? ""))
        .task {
            guard let sub = product.subscription,
                  let offer = sub.introductoryOffer,
                  await sub.isEligibleForIntroOffer else { return }
            trialLabel = Self.trialLabel(for: offer)
        }
    }

    private var periodPriceHint: String {
        guard let sub = product.subscription else { return "" }
        switch sub.subscriptionPeriod.unit {
        case .month: return String(localized: "per month")
        case .year: return String(localized: "per year")
        case .week: return String(localized: "per week")
        case .day: return String(localized: "per day")
        @unknown default: return ""
        }
    }
}

/// The length of a free-trial introductory offer (7 days, 1 month…), or nil
/// when the offer isn't a free trial. Always read from StoreKit; the
/// phrases below are localized (L10N-ES) with the number filled in.
private struct FreeTrialPeriod {
    enum Unit { case day, month, year }
    let count: Int
    let unit: Unit

    /// "7-day free trial"
    var trialLabel: String {
        switch unit {
        case .day: String(localized: "\(count)-day free trial", comment: "Free trial length; plural on the count")
        case .month: String(localized: "\(count)-month free trial", comment: "Free trial length; plural on the count")
        case .year: String(localized: "\(count)-year free trial", comment: "Free trial length; plural on the count")
        }
    }

    /// "Start 7-Day Free Trial"
    var startButtonTitle: String {
        switch unit {
        case .day: String(localized: "Start \(count)-Day Free Trial", comment: "Paywall button; plural on the count")
        case .month: String(localized: "Start \(count)-Month Free Trial", comment: "Paywall button; plural on the count")
        case .year: String(localized: "Start \(count)-Year Free Trial", comment: "Paywall button; plural on the count")
        }
    }

    /// "7-day free trial, then $29.99 per year. Cancel anytime."
    func thenYearlyPrice(_ price: String) -> String {
        switch unit {
        case .day: String(localized: "\(count)-day free trial, then \(price) per year. Cancel anytime.", comment: "Paywall terms; price comes from the App Store")
        case .month: String(localized: "\(count)-month free trial, then \(price) per year. Cancel anytime.", comment: "Paywall terms; price comes from the App Store")
        case .year: String(localized: "\(count)-year free trial, then \(price) per year. Cancel anytime.", comment: "Paywall terms; price comes from the App Store")
        }
    }
}

private func freeTrialPeriod(_ offer: Product.SubscriptionOffer) -> FreeTrialPeriod? {
    guard offer.paymentMode == .freeTrial else { return nil }
    let n = offer.period.value
    switch offer.period.unit {
    case .day: return FreeTrialPeriod(count: n, unit: .day)
    case .week: return FreeTrialPeriod(count: n * 7, unit: .day)
    case .month: return FreeTrialPeriod(count: n, unit: .month)
    case .year: return FreeTrialPeriod(count: n, unit: .year)
    @unknown default: return nil
    }
}

/// Thanksgiving-sample paywall's lead button for Pro Yearly. Offers the free
/// trial only when the product has one and this Apple Account is still
/// eligible (read from StoreKit, never assumed), and always states the price
/// that follows, per Guideline 3.1.2.
private struct YearlyTrialCallToAction: View {
    let product: Product
    let isDisabled: Bool
    let onTap: () -> Void
    @State private var trialPeriod: FreeTrialPeriod?

    var body: some View {
        VStack(spacing: 6) {
            Button(action: onTap) {
                Text(trialPeriod?.startButtonTitle ?? String(localized: "Get \(product.displayName)", comment: "Paywall button; product name comes from the App Store"))
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(.orange)
            .disabled(isDisabled)
            .accessibilityIdentifier("paywall-yearly-trial")
            Text(trialPeriod?.thenYearlyPrice(product.displayPrice)
                 ?? String(localized: "\(product.displayPrice) per year. Cancel anytime.", comment: "Paywall terms; price comes from the App Store"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .task {
            guard let sub = product.subscription,
                  let offer = sub.introductoryOffer,
                  await sub.isEligibleForIntroOffer else { return }
            trialPeriod = freeTrialPeriod(offer)
        }
    }
}

#if DEBUG
private struct ASCReviewPlan: Identifiable {
    let id: String
    let name: String
    let price: String
    let length: String
    let subtitle: String?
    let highlight: Bool

    static let all: [ASCReviewPlan] = [
        .init(id: "yearly", name: "Pro – Yearly", price: "$29.99", length: "1 year", subtitle: "7-day free trial", highlight: true),
        .init(id: "monthly", name: "Pro – Monthly", price: "$4.99", length: "1 month", subtitle: nil, highlight: false),
        .init(id: "lifetime", name: "Pro – Lifetime", price: "$79.99", length: "One-time purchase", subtitle: nil, highlight: false),
    ]
}

private struct ASCReviewPlanButton: View {
    let plan: ASCReviewPlan

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(plan.name)
                        .font(.headline)
                    if plan.highlight {
                        Text("Best value")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.orange.opacity(0.2), in: Capsule())
                            .foregroundStyle(.orange)
                    }
                }
                Text(plan.length)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let subtitle = plan.subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(plan.price)
                .font(.headline)
        }
        .padding()
        .background(plan.highlight ? Color.orange.opacity(0.12) : Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(plan.highlight ? Color.orange : Color.clear, lineWidth: 2)
        )
    }
}
#endif
