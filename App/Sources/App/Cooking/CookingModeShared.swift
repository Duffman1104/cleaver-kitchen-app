import Core
import SwiftUI
import UIKit

/// Shared pieces used by every Cooking Mode pose layout (spec §5.4).
enum CookingModeHelpers {
    static func sortedSteps(for recipe: Recipe) -> [Step] {
        (recipe.steps ?? []).sorted { $0.order < $1.order }
    }

    /// The ingredients a step uses, for the per-step panel. Explicit
    /// `Ingredient.stepIndices` tags win; otherwise `StepIngredientMatcher`
    /// reads the step text. When nothing matches, the full list comes back
    /// with `isStepSpecific == false` so the panel says "Ingredients", not
    /// "This step".
    static func stepIngredients(forStepIndex stepIndex: Int, in recipe: Recipe) -> StepIngredients {
        let all = (recipe.ingredients ?? []).sorted { $0.order < $1.order }
        let steps = sortedSteps(for: recipe).map(\.text)
        let candidates = all.map {
            StepIngredientMatcher.Candidate(
                name: $0.item.isEmpty ? $0.originalText : $0.item,
                explicitSteps: $0.stepIndices
            )
        }
        let indices = StepIngredientMatcher.ingredientIndices(forStep: stepIndex, steps: steps, ingredients: candidates)
        if indices.isEmpty {
            return StepIngredients(ingredients: all, isStepSpecific: false)
        }
        return StepIngredients(ingredients: indices.map { all[$0] }, isStepSpecific: true)
    }

    /// A range timer ("8 to 10 minutes") becomes two tappable presets per
    /// spec §5.5. Ids are stable across body re-evaluations (derived from
    /// `TimerSpec.id`) so SwiftUI doesn't discard chip `@State`.
    static func timerChipSpecs(for step: Step) -> [TimerChipSpec] {
        step.timers.flatMap { timer -> [TimerChipSpec] in
            guard let rangeMax = timer.rangeMaxSeconds else {
                return [TimerChipSpec(id: "\(timer.id)-single", label: L10n.timerDuration(seconds: timer.seconds), seconds: timer.seconds)]
            }
            return [
                TimerChipSpec(id: "\(timer.id)-low", label: L10n.timerDuration(seconds: timer.seconds), seconds: timer.seconds),
                TimerChipSpec(id: "\(timer.id)-high", label: L10n.timerDuration(seconds: rangeMax), seconds: rangeMax),
            ]
        }
    }
}

struct StepIngredients {
    let ingredients: [Ingredient]
    /// false = no ingredient matched the step; `ingredients` is the full list.
    let isStepSpecific: Bool
}

struct TimerChipSpec: Identifiable {
    let id: String
    let label: String
    let seconds: Int
}

struct TimerChip: View {
    let spec: TimerChipSpec
    let onStart: () -> Void
    @State private var justStarted = false

    var body: some View {
        Button {
            onStart()
            justStarted = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                justStarted = false
            }
        } label: {
            Label(justStarted ? String(localized: "Started", comment: "Timer chip right after tapping it") : spec.label, systemImage: justStarted ? "checkmark" : "timer")
                .font(.subheadline)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(justStarted ? AnyShapeStyle(.green.opacity(0.2)) : AnyShapeStyle(.thinMaterial), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(justStarted ? "Timer started" : "Start \(spec.label) timer")
        .animation(.default, value: justStarted)
    }
}

struct CookingStepHeader: View {
    let stepIndex: Int
    let stepCount: Int
    let text: String
    let nextText: String?
    var large: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Step \(stepIndex + 1) of \(stepCount)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(text)
                .font(large ? .largeTitle.weight(.semibold) : .title2)
            if let nextText {
                Text("Next: \(nextText)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The step's reference photo, when it has one. Steps without a photo render
/// nothing (no grey placeholder), so the step text, ingredients and timers
/// take that space in every pose layout.
struct CookingStepPhoto: View {
    let step: Step

    static func hasPhoto(_ step: Step) -> Bool {
        guard let data = step.imageData else { return false }
        return UIImage(data: data) != nil
    }

    var body: some View {
        if let data = step.imageData, let uiImage = UIImage(data: data) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityLabel("Step reference image")
                .accessibilityIdentifier("cooking-step-photo")
        }
    }
}

struct CookingIngredientList: View {
    let ingredients: [Ingredient]
    /// "This step" when the list is the step's own ingredients; "Ingredients"
    /// when it's the full-recipe fallback.
    let highlightStepOnly: Bool

    init(ingredients: [Ingredient], highlightStepOnly: Bool) {
        self.ingredients = ingredients
        self.highlightStepOnly = highlightStepOnly
    }

    init(step: StepIngredients) {
        self.init(ingredients: step.ingredients, highlightStepOnly: step.isStepSpecific)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(highlightStepOnly ? "This step" : "Ingredients")
                .font(.headline)
                .accessibilityIdentifier("cooking-step-ingredients-header")
            if ingredients.isEmpty {
                Text("No ingredients tagged for this step.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(ingredients, id: \.persistentModelID) { ingredient in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "circle")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text(ingredient.originalText.isEmpty ? ingredient.item : ingredient.originalText)
                            .font(.body)
                            .accessibilityIdentifier("cooking-step-ingredient")
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CookingNavButtons: View {
    let canGoBack: Bool
    let canGoForward: Bool
    let knuckleSized: Bool
    let onBack: () -> Void
    let onForward: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            Button(action: onBack) {
                Label("Prev", systemImage: "chevron.left")
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: knuckleSized ? 56 : 0)
            }
            .disabled(!canGoBack)
            .accessibilityLabel("Previous Step")
            .accessibilityInputLabels([Text("Prev"), Text("Previous"), Text("Previous Step"), Text("Back")])

            Button(action: onForward) {
                Label("Next", systemImage: "chevron.right")
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: knuckleSized ? 56 : 0)
            }
            .disabled(!canGoForward)
            .accessibilityLabel("Next Step")
            .accessibilityInputLabels([Text("Next"), Text("Next Step")])
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }
}

struct CookingTimerRow: View {
    let step: Step
    let recipeTitle: String
    let stepNumber: Int
    let timerStore: TimerStore

    var body: some View {
        let chips = CookingModeHelpers.timerChipSpecs(for: step)
        if !chips.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Timers")
                    .font(.headline)
                // Wraps onto more rows (range timers make 2+ chips, and large
                // Dynamic Type sizes would otherwise push chips off screen).
                FlowLayout(spacing: 8) {
                    ForEach(chips) { chip in
                        TimerChip(spec: chip) {
                            timerStore.start(
                                label: String(localized: "\(recipeTitle) — Step \(stepNumber)", comment: "Timer label: recipe name and step number"),
                                seconds: chip.seconds,
                                source: .cookingMode,
                                recipeTitle: recipeTitle,
                                detail: step.text
                            )
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Inline step ingredients (2.4.0)

extension CookingModeHelpers {
    /// Only the ingredients matched to this step (tags or matcher). Empty when
    /// nothing matched, so inline panels show nothing instead of the whole list.
    static func matchedStepIngredients(forStepIndex stepIndex: Int, in recipe: Recipe) -> [Ingredient] {
        let result = stepIngredients(forStepIndex: stepIndex, in: recipe)
        return result.isStepSpecific ? result.ingredients : []
    }

    /// Recipe step index for a Cook Together item. The planner drops blank
    /// steps, so map by text first and fall back to the planner index.
    static func recipeStepIndex(forPlanStepText text: String, planIndex: Int, in recipe: Recipe) -> Int? {
        let steps = sortedSteps(for: recipe)
        let target = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = steps.firstIndex(where: { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) == target }) {
            return match
        }
        return steps.indices.contains(planIndex) ? planIndex : nil
    }

    /// The line as written ("2 cups flour, sifted"), or built from parsed parts.
    static func ingredientLine(_ ingredient: Ingredient) -> String {
        let original = ingredient.originalText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !original.isEmpty { return original }
        var parts: [String] = []
        if let q = ingredient.quantity {
            parts.append(q.rounded() == q ? String(Int(q)) : String(format: "%g", q))
        }
        if let unit = ingredient.unit, !unit.isEmpty { parts.append(unit) }
        parts.append(ingredient.item)
        var line = parts.joined(separator: " ")
        if let prep = ingredient.prep, !prep.isEmpty { line += ", \(prep)" }
        return line
    }
}

/// Prominent "For this step" list shown right under the step text, with
/// amounts. Renders nothing when the step has no matched ingredients.
struct InlineStepIngredients: View {
    let ingredients: [Ingredient]
    var compact = false

    var body: some View {
        if !ingredients.isEmpty {
            VStack(alignment: .leading, spacing: compact ? 4 : 6) {
                Label("For this step", systemImage: "list.bullet")
                    .font((compact ? Font.caption : Font.subheadline).weight(.semibold))
                    .foregroundStyle(.orange)
                ForEach(ingredients, id: \.persistentModelID) { ingredient in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: "•").foregroundStyle(.orange).accessibilityHidden(true)
                        Text(CookingModeHelpers.ingredientLine(ingredient))
                            .font(compact ? .subheadline : .title3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityIdentifier("inline-step-ingredient")
                }
            }
            .padding(compact ? 8 : 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("inline-step-ingredients")
        }
    }
}
