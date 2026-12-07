import Foundation

/// Last line of defence for recipes built from raw page text (no JSON-LD, no
/// recognisable recipe region): drops obvious page chrome from the steps,
/// moves "to taste" / "for serving" lines back to the ingredients, and flags
/// a still-suspicious result with a "Please check" review notice.
public enum ImportQualityGate {
    public static let pageTextNotice =
        "This page has no recipe card, so Cleaver read the page text. Check the ingredients and steps before saving."

    public struct Report: Equatable, Sendable {
        public var removedSteps: Int
        public var movedToIngredients: Int
        public var flagged: Bool
    }

    /// Steps above this count are almost always a whole page, not a recipe.
    public static let maxPlausibleSteps = 25

    @discardableResult
    public static func apply(to draft: inout RecipeDraft) -> Report {
        let originalStepCount = draft.steps.count
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let parser = IngredientParser()
        var kept: [StepDraft] = []
        var removed = 0
        var moved = 0
        var seen = Set<String>()

        for step in draft.steps {
            let text = step.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = text.lowercased()
            if text.isEmpty || lower == title
                || RecipeLineClassifier.isJunk(text)
                || RecipeLineClassifier.isMeta(text)
                || isHeadingCue(lower)
                || !seen.insert(lower).inserted {
                removed += 1
                continue
            }
            if !RecipeLineClassifier.startsWithImperative(text),
               RecipeLineClassifier.wordCount(text) <= 8,
               RecipeLineClassifier.isIngredientLike(text) {
                draft.ingredients.append(parser.parse(RecipeLineClassifier.normalizedIngredientText(text), order: draft.ingredients.count))
                moved += 1
                continue
            }
            kept.append(step)
        }
        draft.steps = kept.enumerated().map { index, step in
            var step = step
            step.order = index
            return step
        }

        let ratioTooHigh = draft.steps.count > max(12, draft.ingredients.count * 3)
        let flagged = originalStepCount > maxPlausibleSteps
            || draft.ingredients.isEmpty
            || removed >= 3
            || ratioTooHigh
        if flagged {
            var notices = draft.reviewNotices ?? []
            if !notices.contains(pageTextNotice) { notices.append(pageTextNotice) }
            draft.reviewNotices = notices
        }
        return Report(removedSteps: removed, movedToIngredients: moved, flagged: flagged)
    }

    private static let cuePattern = try! NSRegularExpression(
        pattern: #"^(?:full recipe|ingredients?|instructions?|directions?|method|preparation|steps?)\s*[:;.]?$"#
    )

    private static func isHeadingCue(_ lower: String) -> Bool {
        cuePattern.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)) != nil
    }
}
