import Core
import SwiftUI

/// Spec §5.4 — Duo closed (outer ~5.4" screen): compact single-column
/// step view. Timers stay chip-tappable here; Live Activity / Dynamic
/// Island is the lock-screen surface (already wired via TimerStore).
///
/// Specialized layout — not ArrangementView. Avoid placing chrome in
/// reserved occlusion regions (outer camera / Dynamic Island).
struct ClosedOuterCookingView: View {
    let recipe: Recipe
    let steps: [Step]
    @Binding var currentStepIndex: Int
    @ObservedObject var timerStore: TimerStore
    var voiceBar: AnyView?

    var body: some View {
        GeometryReader { geo in
            let topOcclusion = occlusionTopInset(in: geo)
            VStack(spacing: 0) {
                if steps.indices.contains(currentStepIndex) {
                    let step = steps[currentStepIndex]
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            CookingStepHeader(
                                stepIndex: currentStepIndex,
                                stepCount: steps.count,
                                text: step.text,
                                nextText: currentStepIndex + 1 < steps.count ? steps[currentStepIndex + 1].text : nil
                            )
                            InlineStepIngredients(ingredients: CookingModeHelpers.matchedStepIngredients(forStepIndex: currentStepIndex, in: recipe))
                            CookingTimerRow(
                                step: step,
                                recipeTitle: recipe.title,
                                stepNumber: currentStepIndex + 1,
                                timerStore: timerStore
                            )
                            Text("Timers also show on Lock Screen / Dynamic Island.")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .padding()
                        .padding(.top, topOcclusion)
                    }
                    Divider()
                    if let voiceBar {
                        voiceBar
                            .padding(.horizontal)
                            .padding(.top, 8)
                    }
                    CookingNavButtons(
                        canGoBack: currentStepIndex > 0,
                        canGoForward: currentStepIndex < steps.count - 1,
                        knuckleSized: true,
                        onBack: { currentStepIndex = max(0, currentStepIndex - 1) },
                        onForward: { currentStepIndex = min(steps.count - 1, currentStepIndex + 1) }
                    )
                    .padding()
                } else {
                    ContentUnavailableView("No Steps", systemImage: "list.bullet")
                }
            }
        }
    }

    /// Extra top inset only for content — not for nav chrome (system bars
    /// already avoid the island). Soft-pad when an active occlusion overlaps
    /// the top of our content area.
    private func occlusionTopInset(in geo: GeometryProxy) -> CGFloat {
#if DUO_SDK
        if #available(iOS 27.1, *) {
            let occlusions = geo.reservedRegions(kind: .occlusion)
            let topHits = occlusions.filter { region in
                region.isActive && region.frame.minY < 80
            }
            let extra = topHits.map { $0.frame.maxY }.max() ?? 0
            // Cap so we don't double-count safeArea + island aggressively.
            return min(max(0, extra - geo.safeAreaInsets.top), 24)
        }
#endif
        _ = geo
        return 0
    }
}
