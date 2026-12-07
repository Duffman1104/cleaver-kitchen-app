import Foundation

// 2.4.0: Plan This Week builds a balanced week (main + side, optional
// dessert) with no repeats while the library allows it. Pure and
// deterministic given an RNG, so it is unit-tested without SwiftData.
// No schema change: repeats are derived from the plan, not stored.

/// Course used for planning. An explicit `Recipe.course` always wins; an
/// unset one is inferred from the title (and tags): dessert/soup/salad/
/// appetizer via `CourseClassifier`, then side-dish words, otherwise main.
public enum PlanningCourse {
    static let sideKeywords: [String] = [
        "side", "mashed", "potatoes", "potato", "fries", "rice pilaf", "pilaf", "fried rice",
        "roasted vegetables", "roasted veggies", "green beans", "brussels", "asparagus",
        "broccoli", "carrots", "cauliflower", "corn", "coleslaw", "garlic bread", "bread",
        "rolls", "biscuits", "cornbread", "stuffing", "dressing", "gravy", "cranberry sauce",
        "mac and cheese", "mac & cheese", "baked beans", "risotto", "couscous", "quinoa",
        "polenta", "sweet potato", "squash", "zucchini", "spinach", "greens", "slaw",
    ]
    static let mainHints: [String] = [
        "chicken", "beef", "steak", "pork", "salmon", "fish", "shrimp", "turkey", "lamb",
        "pasta", "spaghetti", "lasagna", "tacos", "burger", "curry", "chili", "casserole",
        "stir fry", "stir-fry", "pizza", "roast", "meatballs", "enchiladas",
    ]

    public static func course(explicit: RecipeCourse?, title: String, tags: [String]) -> RecipeCourse {
        if let explicit { return explicit }
        for tag in tags {
            if let c = RecipeCourse(rawValue: tag.lowercased()) { return c }
            if tag.lowercased() == "side dish" || tag.lowercased() == "sides" { return .side }
            if tag.lowercased() == "main dish" || tag.lowercased() == "dinner" || tag.lowercased() == "entree" { return .main }
        }
        if let guessed = CourseClassifier.course(forTitle: title) { return guessed }
        let lower = title.lowercased()
        // "Lemon Chicken with Roasted Potatoes" is a main: a protein/main hint
        // beats a side word.
        if mainHints.contains(where: { lower.contains($0) }) { return .main }
        if sideKeywords.contains(where: { lower.contains($0) }) { return .side }
        return .main
    }
}

/// Coarse protein and cuisine guesses used only to avoid serving the same
/// thing two days running.
public enum DishTraits {
    static let proteins: [(String, [String])] = [
        ("chicken", ["chicken"]), ("turkey", ["turkey"]),
        ("beef", ["beef", "steak", "burger", "meatball", "brisket", "short rib"]),
        ("pork", ["pork", "bacon", "ham", "sausage", "carnitas", "chorizo"]),
        ("lamb", ["lamb"]),
        ("seafood", ["salmon", "fish", "cod", "tuna", "shrimp", "prawn", "halibut", "tilapia", "scallop", "crab", "lobster"]),
        ("vegetarian", ["tofu", "lentil", "chickpea", "bean", "vegetarian", "vegan", "mushroom", "eggplant"]),
    ]
    static let cuisines: [(String, [String])] = [
        ("italian", ["italian", "pasta", "spaghetti", "lasagna", "risotto", "pizza", "tuscan", "parmesan", "marinara", "pesto"]),
        ("mexican", ["mexican", "taco", "enchilada", "burrito", "quesadilla", "fajita", "salsa", "carnitas"]),
        ("asian", ["asian", "chinese", "thai", "japanese", "korean", "stir fry", "stir-fry", "teriyaki", "curry", "ramen", "soy", "sesame", "pho", "vietnamese"]),
        ("indian", ["indian", "tikka", "masala", "dal", "tandoori"]),
        ("mediterranean", ["greek", "mediterranean", "middle eastern", "shawarma", "falafel", "hummus"]),
    ]

    static func match(_ table: [(String, [String])], _ text: String) -> String? {
        table.first { $0.1.contains(where: { text.contains($0) }) }?.0
    }

    public static func protein(title: String, tags: [String]) -> String? {
        match(proteins, ([title] + tags).joined(separator: " ").lowercased())
    }

    public static func cuisine(title: String, tags: [String]) -> String? {
        match(cuisines, ([title] + tags).joined(separator: " ").lowercased())
    }
}

public struct WeekPlanDay: Sendable {
    public var existing: [MealPlanItem]
    /// false for days before `earliest` (the past): never planned.
    public var isPlannable: Bool

    public init(existing: [MealPlanItem], isPlannable: Bool) {
        self.existing = existing
        self.isPlannable = isPlannable
    }
}

public struct WeekPlanGenerator: Sendable {
    public var includeSides: Bool
    public var includeDessert: Bool

    public init(includeSides: Bool = true, includeDessert: Bool = false) {
        self.includeSides = includeSides
        self.includeDessert = includeDessert
    }

    /// Items to append to each day (same order as `days`). A day that
    /// already has a main is left alone, as before.
    public func plan(
        days: [WeekPlanDay],
        candidates: [MealPlanCandidate],
        using rng: inout some RandomNumberGenerator
    ) -> [[MealPlanItem]] {
        var additions = Array(repeating: [MealPlanItem](), count: days.count)
        var uses: [UUID: [Int]] = [:]
        var mainByDay: [Int: MealPlanCandidate] = [:]
        let byID = Dictionary(candidates.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for (index, day) in days.enumerated() {
            for item in day.existing {
                guard let recipeID = item.recipeID else { continue }
                uses[recipeID, default: []].append(index)
                if item.course == .main, mainByDay[index] == nil, let c = byID[recipeID] { mainByDay[index] = c }
            }
        }

        let mains = candidates.filter { $0.course == .main }
        let sides = candidates.filter { $0.course == .side || $0.course == .salad }
        let desserts = candidates.filter { $0.course == .dessert }

        for (index, day) in days.enumerated() where day.isPlannable && !day.existing.contains(where: { $0.course == .main }) {
            guard let main = pick(from: mains, day: index, uses: uses, neighbours: neighbours(of: index, in: mainByDay), pairingTags: [], rng: &rng) else { continue }
            additions[index].append(MealPlanItem(recipeID: main.id, course: .main))
            uses[main.id, default: []].append(index)
            mainByDay[index] = main

            if includeSides, !day.existing.contains(where: { $0.course == .side || $0.course == .salad }),
               let side = pick(from: sides, day: index, uses: uses, neighbours: [], pairingTags: main.tags, rng: &rng) {
                additions[index].append(MealPlanItem(recipeID: side.id, course: side.course))
                uses[side.id, default: []].append(index)
            }
            if includeDessert, !day.existing.contains(where: { $0.course == .dessert }),
               let dessert = pick(from: desserts, day: index, uses: uses, neighbours: [], pairingTags: main.tags, rng: &rng) {
                additions[index].append(MealPlanItem(recipeID: dessert.id, course: .dessert))
                uses[dessert.id, default: []].append(index)
            }
        }
        return additions
    }

    private func neighbours(of index: Int, in mains: [Int: MealPlanCandidate]) -> [MealPlanCandidate] {
        [mains[index - 1], mains[index + 1]].compactMap { $0 }
    }

    /// Lowest score wins; ties broken at random.
    /// Order: unused first; if all used, the one used fewest times and
    /// farthest from this day; then variety vs. neighbouring mains; then
    /// favorites; then shared tags with the main (sides/desserts).
    private func pick(
        from pool: [MealPlanCandidate],
        day: Int,
        uses: [UUID: [Int]],
        neighbours: [MealPlanCandidate],
        pairingTags: [String],
        rng: inout some RandomNumberGenerator
    ) -> MealPlanCandidate? {
        guard !pool.isEmpty else { return nil }
        let pairSet = Set(pairingTags.map { $0.lowercased() })
        let neighbourProteins = Set(neighbours.compactMap { DishTraits.protein(title: $0.title, tags: $0.tags) })
        let neighbourCuisines = Set(neighbours.compactMap { DishTraits.cuisine(title: $0.title, tags: $0.tags) })

        // Proteins with several unused recipes go first, so the week doesn't
        // end with two of the same back to back.
        var unusedByProtein: [String: Int] = [:]
        for c in pool where (uses[c.id] ?? []).isEmpty {
            if let p = DishTraits.protein(title: c.title, tags: c.tags) { unusedByProtein[p, default: 0] += 1 }
        }

        func score(_ c: MealPlanCandidate) -> [Int] {
            let used = uses[c.id] ?? []
            let nearest = used.map { abs($0 - day) }.min() ?? Int.max
            var variety = 0
            if let p = DishTraits.protein(title: c.title, tags: c.tags), neighbourProteins.contains(p) { variety += 1 }
            if let k = DishTraits.cuisine(title: c.title, tags: c.tags), neighbourCuisines.contains(k) { variety += 1 }
            let overlap = Set(c.tags.map { $0.lowercased() }).intersection(pairSet).count
            let crowd = DishTraits.protein(title: c.title, tags: c.tags).flatMap { unusedByProtein[$0] } ?? 0
            return [used.count, used.isEmpty ? 0 : -min(nearest, 1000), variety, c.isFavorite ? 0 : 1, crowd >= 2 ? -crowd : 0, -overlap]
        }
        let scored = pool.map { ($0, score($0)) }
        let best = scored.map(\.1).min { $0.lexicographicallyPrecedes($1) }!
        return scored.filter { $0.1 == best }.map(\.0).randomElement(using: &rng)
    }

    /// Items whose recipe already appeared earlier in the week, for a
    /// "Repeat" mark. Input is each day's items in day order.
    public static func repeatedItemIDs(in week: [[MealPlanItem]]) -> Set<UUID> {
        var seen = Set<UUID>()
        var repeats = Set<UUID>()
        for day in week {
            for item in day {
                guard let recipeID = item.recipeID else { continue }
                if seen.contains(recipeID) { repeats.insert(item.id) } else { seen.insert(recipeID) }
            }
        }
        return repeats
    }
}

/// The friendly "your library is a bit thin" note on the Meal Plan screen.
public enum LibraryVarietyAdvice {
    public static let targetMains = 7
    public static let targetSides = 3

    /// nil when the library has enough variety (or is empty: the empty
    /// states already cover that).
    public static func message(mains: Int, sides: Int) -> String? {
        guard mains + sides > 0 else { return nil }
        let missingMains = max(0, targetMains - mains)
        let needSides = sides < targetSides
        switch (missingMains, needSides) {
        case (0, false): return nil
        case (0, true): return "Add a few side dishes so each day gets a side."
        case (let n, false): return "Add \(n) more main dish\(n == 1 ? "" : "es") so your week doesn't repeat."
        case (let n, true): return "Add \(n) more main dish\(n == 1 ? "" : "es") and a few sides for more variety."
        }
    }
}
