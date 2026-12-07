import Core
import Foundation

/// Best-effort recipe structuring for text with no JSON-LD behind it — OCR'd
/// photos and a browsed page that didn't have structured data. This is a
/// stand-in for spec §8's Supabase Edge Function → Claude API extractor:
/// swap in a real `LLMRecipeExtractor` conformer backed by that endpoint
/// later and no call site needs to change.
///
/// Heuristic, not ML: the rules live in Core's `PhotoRecipeText` (headers,
/// numbered steps, quantity-led and short bare ingredients, wrapped-line
/// joining, servings/times, headnote and tips to notes, UI noise dropped),
/// so they're unit-tested and shared with the photo "Tag Lines" view.
struct HeuristicTextRecipeExtractor: LLMRecipeExtractor {
    func extractRecipe(fromText text: String) async throws -> RecipeDraft {
        var draft = PhotoRecipeText.draft(fromText: text)
        guard !draft.title.isEmpty || !draft.ingredients.isEmpty || !draft.steps.isEmpty else {
            throw ImportError.noRecipeFound
        }
        if draft.title.isEmpty { draft.title = String(localized: "Untitled Recipe") }
        return draft
    }
}
