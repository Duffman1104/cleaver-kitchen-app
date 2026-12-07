import Core
import SwiftUI

/// Spec §5.4 — Duo fully open (flat): left scrolling step list with the
/// current step highlighted; right ingredients + timers.
///
/// On iOS 27.1+ (DUO_SDK): horizontal `ArrangementView` split. Fallback: HStack.
struct FlatOpenCookingView: View {
    let recipe: Recipe
    let steps: [Step]
    @Binding var currentStepIndex: Int
    @ObservedObject var timerStore: TimerStore
    var voiceBar: AnyView?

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
        // Horizontal-only: when the canvas is taller than wide the arrangement
        // shows primary alone; when wide (flat open / landscape) both panes.
        ArrangementView {
            stepList
        } secondary: {
            detailPane
        }
        .arrangementViewStyle(.split.axes(.horizontal))
    }
#endif

    private var legacySplitBody: some View {
        HStack(spacing: 0) {
            stepList
                .frame(maxWidth: .infinity)
            Divider()
            detailPane
                .frame(maxWidth: .infinity)
        }
    }

    private var stepList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(steps.enumerated()), id: \.element.persistentModelID) { index, step in
                        Button {
                            currentStepIndex = index
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Step \(index + 1)")
                                    .font(.caption)
                                    .foregroundStyle(index == currentStepIndex ? .white.opacity(0.85) : .secondary)
                                Text(step.text)
                                    .font(.body.weight(index == currentStepIndex ? .semibold : .regular))
                                    .foregroundStyle(index == currentStepIndex ? .white : .primary)
                                    .multilineTextAlignment(.leading)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(index == currentStepIndex ? Color.accentColor : Color(.secondarySystemBackground))
                            )
                        }
                        .buttonStyle(.plain)
                        .id(index)
                    }
                }
                .padding()
            }
            .onChange(of: currentStepIndex) { _, newValue in
                withAnimation { proxy.scrollTo(newValue, anchor: .center) }
            }
        }
    }

    private var detailPane: some View {
        VStack(spacing: 0) {
            if steps.indices.contains(currentStepIndex) {
                let step = steps[currentStepIndex]
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        CookingStepHeader(
                            stepIndex: currentStepIndex,
                            stepCount: steps.count,
                            text: step.text,
                            nextText: currentStepIndex + 1 < steps.count ? steps[currentStepIndex + 1].text : nil
                        )
                        CookingStepPhoto(step: step)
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
                    knuckleSized: false,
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
