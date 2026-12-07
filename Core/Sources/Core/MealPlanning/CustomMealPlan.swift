import Foundation

/// Pure helpers for free-text meal-plan entries ("Pizza", "Taco Tuesday")
/// and for any call site that used to assume every `MealPlanItem` has a
/// recipe. Kept in Core so the rules are unit-tested on Linux without
/// SwiftData or UI.
public enum CustomMealPlan {
    /// Built-in quick titles (English source strings; the app localizes
    /// them for display). Enough to cover the common "I know what we're
    /// eating, I just don't have a recipe" cases.
    public static let suggestionTitles: [String] = [
        "Pizza",
        "Taco Tuesday",
        "Eat out",
        "Leftovers",
        "Takeout",
    ]

    public static func normalizedTitle(_ title: String?) -> String {
        title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    public static func normalizedNote(_ note: String?) -> String? {
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    public static func isValidTitle(_ title: String) -> Bool {
        !normalizedTitle(title).isEmpty
    }

    /// A new custom item, or `nil` when the title is blank.
    public static func makeItem(
        title: String,
        note: String? = nil,
        course: RecipeCourse = .main,
        id: UUID = UUID()
    ) -> MealPlanItem? {
        let trimmed = normalizedTitle(title)
        guard !trimmed.isEmpty else { return nil }
        return MealPlanItem(id: id, recipeID: nil, course: course, customTitle: trimmed, note: normalizedNote(note))
    }

    /// Stable uniqueness key: a linked recipe + course, or a custom title
    /// (case-insensitive) + course. Used when copying a day, merging
    /// iCloud duplicates, and refusing to add the same custom meal twice.
    public static func identityKey(for item: MealPlanItem) -> String {
        if let recipeID = item.recipeID {
            return "r|\(recipeID.uuidString)|\(item.course.rawValue)"
        }
        return "c|\(normalizedTitle(item.customTitle).lowercased())|\(item.course.rawValue)"
    }

    public static func isDuplicate(_ item: MealPlanItem, of existing: [MealPlanItem]) -> Bool {
        let key = identityKey(for: item)
        return existing.contains { identityKey(for: $0) == key }
    }

    /// Title to show for `item`. Prefers the live recipe title when the
    /// item is linked and that recipe is still around; otherwise the
    /// custom title. `nil` means "this was a recipe that's since been
    /// deleted" — the UI shows its localized "Removed recipe" string.
    public static func displayTitle(for item: MealPlanItem, recipeTitle: String?) -> String? {
        if let recipeTitle {
            let trimmed = recipeTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        let custom = normalizedTitle(item.customTitle)
        if !custom.isEmpty { return custom }
        return nil
    }

    /// Convenience when the caller has a id→title map (widgets, Siri,
    /// shopping) rather than a resolved `Recipe`.
    public static func displayTitle(for item: MealPlanItem, recipeTitles: [UUID: String]) -> String? {
        let recipeTitle = item.recipeID.flatMap { recipeTitles[$0] }
        return displayTitle(for: item, recipeTitle: recipeTitle)
    }

    /// Recipe IDs that can be added to a shopping list, in plan order.
    /// Custom entries (and links whose recipe is gone) are skipped.
    public static func shoppableRecipeIDs(in items: [MealPlanItem], knownIDs: Set<UUID>? = nil) -> [UUID] {
        var seen = Set<UUID>()
        var result: [UUID] = []
        for item in items {
            guard let id = item.recipeID, seen.insert(id).inserted else { continue }
            if let knownIDs, !knownIDs.contains(id) { continue }
            result.append(id)
        }
        return result
    }

    /// Attach a recipe to a custom (or already-linked) entry. Keeps the
    /// title and note so unlinking later, or a later recipe deletion,
    /// still has something to show.
    public static func linking(_ item: MealPlanItem, to recipeID: UUID) -> MealPlanItem {
        var next = item
        next.recipeID = recipeID
        return next
    }

    public static func unlinking(_ item: MealPlanItem) -> MealPlanItem {
        var next = item
        next.recipeID = nil
        return next
    }

    /// Items of several plans for the same day, combined: every item kept
    /// once (by item id, then by recipe+course or custom title+course),
    /// in first-seen order.
    public static func mergedItems(_ lists: [[MealPlanItem]]) -> [MealPlanItem] {
        var seenIDs = Set<UUID>()
        var seenKeys = Set<String>()
        var result: [MealPlanItem] = []
        for item in lists.flatMap({ $0 }) {
            let key = identityKey(for: item)
            guard !seenIDs.contains(item.id), !seenKeys.contains(key) else { continue }
            seenIDs.insert(item.id)
            seenKeys.insert(key)
            result.append(item)
        }
        return result
    }
}
