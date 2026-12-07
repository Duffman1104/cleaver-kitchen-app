import Core
import SwiftUI

/// Spec §5.4 — Duo half-folded on the counter ("laptop" pose).
/// Top / primary: current step + optional reference image.
/// Bottom / secondary: this-step ingredients, timers, knuckle-sized Prev/Next.
///
/// On iOS 27.1+ (DUO_SDK): `ArrangementView` + `.split` so the system places
/// panes around the fold. Fallback: GeometryReader + hinge padding.
struct LaptopPoseCookingView: View {
    let recipe: Recipe
    let steps: [Step]
    @Binding var currentStepIndex: Int
    @ObservedObject var timerStore: TimerStore
    var voiceBar: AnyView?

    /// Approximate hinge band used only when ArrangementView / reserved regions
    /// are unavailable (pre-27.1 SDK or non-Duo).
    private let hingePadding: CGFloat = 28

    var body: some View {
#if DUO_SDK
        if #available(iOS 27.1, *) {
            duoArrangementBody
        } else {
            legacySplitBody
        }
#else
        legacySplitBody
#endif
    }

#if DUO_SDK
    @available(iOS 27.1, *)
    private var duoArrangementBody: some View {
        // Inside CookingModeView's NavigationStack — ArrangementView must not
        // own navigation. Split stacks primary on top when taller than wide,
        // which matches laptop fold (step/photo above, controls below).
        ArrangementView {
            topPane
        } secondary: {
            bottomPane
        }
        .arrangementViewStyle(.split)
    }
#endif

    private var legacySplitBody: some View {
        GeometryReader { geo in
            let topHeight = max(220, geo.size.height * 0.48)
            let foldPad = reservedDivisionPadding(in: geo)
            VStack(spacing: 0) {
                topPane
                    .frame(height: topHeight)
                    .padding(.bottom, foldPad / 2)

                hingeCrease

                bottomPane
                    .padding(.top, foldPad / 2)
                    .frame(maxHeight: .infinity)
            }
        }
    }

    private func reservedDivisionPadding(in geo: GeometryProxy) -> CGFloat {
#if DUO_SDK
        if #available(iOS 27.1, *) {
            let divisions = geo.reservedRegions(kind: .division)
            let height = divisions.map(\.frame.height).max() ?? 0
            if height > 0 { return max(hingePadding, height) }
        }
#endif
        return hingePadding
    }

    private var topPane: some View {
        Group {
            if steps.indices.contains(currentStepIndex) {
                let step = steps[currentStepIndex]
                let hasPhoto = CookingStepPhoto.hasPhoto(step)
                GeometryReader { geo in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            CookingStepHeader(
                                stepIndex: currentStepIndex,
                                stepCount: steps.count,
                                text: step.text,
                                nextText: currentStepIndex + 1 < steps.count ? steps[currentStepIndex + 1].text : nil,
                                large: true
                            )
                            CookingStepPhoto(step: step)
                        }
                        .padding()
                        // No photo: the step text owns the whole top half,
                        // centred above the fold instead of leaving a gap.
                        .frame(minHeight: hasPhoto ? 0 : geo.size.height,
                               alignment: hasPhoto ? .top : .center)
                    }
                }
            } else {
                ContentUnavailableView("No Steps", systemImage: "list.bullet")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
    }

    private var bottomPane: some View {
        VStack(spacing: 0) {
            if steps.indices.contains(currentStepIndex) {
                let step = steps[currentStepIndex]
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        CookingIngredientList(
                            step: CookingModeHelpers.stepIngredients(forStepIndex: currentStepIndex, in: recipe)
                        )
                        CookingTimerRow(
                            step: step,
                            recipeTitle: recipe.title,
                            stepNumber: currentStepIndex + 1,
                            timerStore: timerStore
                        )
                    }
                    .padding()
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
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.secondarySystemBackground))
    }

    private var hingeCrease: some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(Color.primary.opacity(0.12))
            .frame(height: 6)
            .padding(.horizontal, 24)
            .accessibilityHidden(true)
    }
}
