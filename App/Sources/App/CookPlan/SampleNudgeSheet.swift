import Core
import SwiftUI

/// 2.3.1: shown once per sample menu after its Cook Together plan is
/// finished, inviting the cook to bring in their own recipes.
///
/// Thanksgiving (Apple Ads plan): a free user who finishes the Thanksgiving
/// sample is invited to "Plan Your Own Thanksgiving", which opens the
/// paywall led by Pro Yearly and its free trial (`onPlanWithPro`). A Pro
/// user goes straight to importing recipes.
struct SampleNudgeSheet: View {
    /// CK-12: grows with the Text Size setting instead of a fixed point size.
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 52
    let menu: SampleDinner.Menu
    let isPro: Bool
    let onAddRecipes: () -> Void
    let onPlanWithPro: () -> Void
    @Environment(\.dismiss) private var dismiss

    private var leadsToTrial: Bool { menu == .thanksgiving && !isPro }

    private var title: String {
        menu == .thanksgiving
            ? String(localized: "Plan your own Thanksgiving")
            : String(localized: "Ready for the real one?")
    }

    private var message: String {
        switch (menu, isPro) {
        case (.thanksgiving, false):
            String(localized: "You\u{2019}ve practiced the Thanksgiving dinner. Bring in your family\u{2019}s recipes and Cleaver Kitchen will time the whole menu the same way. Pro unlocks unlimited recipes and Cook Together for 3 or more dishes.")
        case (.thanksgiving, true):
            String(localized: "You\u{2019}ve practiced the Thanksgiving dinner. Add your own recipes and Cleaver Kitchen will plan them together the same way.")
        default:
            String(localized: "Add your own recipes and Cleaver Kitchen will plan them together the same way, from a link, pasted text or a photo.")
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: menu == .thanksgiving ? "fork.knife.circle.fill" : "flame.circle.fill")
                .font(.system(size: iconSize))
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(title)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("sample-nudge-title")
            Text(message)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                if leadsToTrial { onPlanWithPro() } else { onAddRecipes() }
                dismiss()
            } label: {
                Label(leadsToTrial ? "Plan My Thanksgiving" : "Add your recipes",
                      systemImage: leadsToTrial ? "calendar.badge.plus" : "plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityIdentifier(leadsToTrial ? "sample-nudge-plan-thanksgiving" : "sample-nudge-add-recipes")
            Button("Not Now") { dismiss() }
                .accessibilityIdentifier("sample-nudge-not-now")
        }
        .padding(24)
        .frame(maxWidth: 480)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
