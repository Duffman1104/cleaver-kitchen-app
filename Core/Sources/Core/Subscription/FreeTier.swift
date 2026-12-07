import Foundation

/// Spec §11 free tier: a non-Pro library holds at most `recipeLimit`
/// recipes. `existingCount` must be the *whole* library, archived recipes
/// included — archiving isn't a way to dodge the cap. Shared by every
/// import path (Library menu, share-extension hand-off, backup restore) so
/// they can't drift apart.
public enum FreeTier {
    public static let recipeLimit = 15

    /// Whether another recipe may be added right now.
    public static func canAddRecipe(existingCount: Int, isPro: Bool) -> Bool {
        isPro || existingCount < recipeLimit
    }

    /// How many of `incoming` new recipes fit: all of them for Pro,
    /// otherwise only up to the free cap (never negative).
    public static func allowedCount(adding incoming: Int, existingCount: Int, isPro: Bool) -> Int {
        guard !isPro else { return incoming }
        return min(incoming, max(0, recipeLimit - existingCount))
    }

    /// How many recipes count toward the free cap: the whole library —
    /// archived included — *except* the built-in sample recipes, which are
    /// there to demo the app and must never use up a free slot.
    public static func countedRecipeCount(_ recipes: [Recipe]) -> Int {
        recipes.reduce(0) { $0 + ($1.isSampleRecipe ? 0 : 1) }
    }

    /// Same as `countedRecipeCount(_:)` for counts already in hand.
    public static func countedRecipeCount(total: Int, samples: Int) -> Int {
        max(0, total - samples)
    }
}
