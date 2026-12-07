import Foundation

/// A lightweight, `Sendable` stand-in for `Recipe` — `MealPlanSuggester`
/// works on these rather than SwiftData models directly, same reasoning as
/// `ShoppingMergeInput`: keeps the pairing logic pure and unit-testable
/// without a `ModelContext`.
public struct MealPlanCandidate: Sendable, Identifiable, Equatable {
    public var id: UUID
    public var title: String
    public var tags: [String]
    public var course: RecipeCourse
    public var isFavorite: Bool

    public init(id: UUID, title: String, tags: [String], course: RecipeCourse, isFavorite: Bool) {
        self.id = id
        self.title = title
        self.tags = tags
        self.course = course
        self.isFavorite = isFavorite
    }
}

/// Suggests one recipe at a time for a given course, from the user's own
/// library — no external recipe database, just what's already there. The
/// meal plan itself (how many mains/sides/desserts, what's already been
/// picked) is state the caller owns; this only answers "what's a good next
/// pick for this slot," which is what lets the same call serve "suggest a
/// starting plan," "add another side," and "reroll this one."
///
/// Two preferences drive a pick, in order:
/// 1. Favorites over non-favorites, within the course being filled.
/// 2. If paired against another dish's tags, recipes that share a tag
///    (e.g. both tagged "Italian") over ones that don't — a cheap proxy for
///    "goes well together" using data the user already provides, rather
///    than a cuisine-pairing model this app has no data to run.
/// Ties within the resulting pool are broken at random.
public struct MealPlanSuggester: Sendable {
    public init() {}

    /// - Parameters:
    ///   - course: only candidates tagged with this course are considered.
    ///   - pairingWithTags: e.g. the chosen main's tags, when suggesting a
    ///     side or dessert to go with it. Empty means no pairing preference.
    ///   - excludedIDs: recipes to leave out — already picked for this
    ///     slot, so "add another side" or "reroll" doesn't repeat one.
    public func suggest(
        course: RecipeCourse,
        from candidates: [MealPlanCandidate],
        pairingWithTags: [String] = [],
        excluding excludedIDs: Set<UUID> = [],
        using rng: inout some RandomNumberGenerator
    ) -> MealPlanCandidate? {
        let pool = candidates.filter { $0.course == course && !excludedIDs.contains($0.id) }
        guard !pool.isEmpty else { return nil }

        let favorites = pool.filter(\.isFavorite)
        let eligible = favorites.isEmpty ? pool : favorites

        guard !pairingWithTags.isEmpty else { return eligible.randomElement(using: &rng) }

        let pairSet = Set(pairingWithTags.map { $0.lowercased() })
        let overlap = { (candidate: MealPlanCandidate) in
            Set(candidate.tags.map { $0.lowercased() }).intersection(pairSet).count
        }
        let bestScore = eligible.map(overlap).max() ?? 0
        let bestMatches = bestScore > 0 ? eligible.filter { overlap($0) == bestScore } : eligible
        return bestMatches.randomElement(using: &rng)
    }
}
