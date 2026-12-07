import Foundation

/// Works out which ingredients a recipe step uses by reading the step text,
/// for Cooking Mode's per-step ingredient panel.
///
/// Rules (in order, per step):
/// 1. Explicit tags (`Ingredient.stepIndices`) win: an ingredient that has any
///    explicit tags is listed exactly on those steps and is never text-matched.
/// 2. Names are normalized: lowercased, accents folded, quantities/units and
///    prep/size words ("cup", "fresh", "chopped", "large"…) dropped, plurals
///    folded ("tomatoes" = "tomato", "anchovies" = "anchovy"), hyphenated
///    words joined ("sun-dried" → "sundried"). Lines such as "salt and pepper"
///    are split into separate names.
/// 3. Whole multi-word names are matched first, longest first, and the words
///    they cover are used up ("chicken broth" claims "chicken" so it can't
///    also pull in "chicken breast").
/// 4. Head noun (last word): "Boil the rigatoni" → "12 oz rigatoni",
///    "Stir in cream" → "heavy cream". Weak heads (sauce, powder, juice, zest…)
///    only count when one of the name's other words is also in the step.
/// 5. Distinctive modifier words: "sprinkle with parmesan" → "grated Parmesan
///    cheese", "sear the chicken" → "chicken breast". If several ingredients
///    share the word and none of them matched otherwise, only the first
///    listed one gets it. Colours, "vegetable", "herb" etc. never match alone.
/// 6. Generic staples (salt, pepper, water, oil) only match when the step
///    names them: "kosher salt"/"olive oil"/"black pepper" match "salt"/"oil"/
///    "pepper", but "season with salt and pepper" does not pull in "red bell
///    pepper", "oil" doesn't pull in "sesame oil", "salted water" doesn't pull
///    in "salt", and "pepper jack" never matches on "pepper".
///
/// When nothing matches a step, callers fall back to the full ingredient list
/// (labelled "Ingredients", not "This step").
public enum StepIngredientMatcher {
    public struct Candidate: Sendable, Equatable {
        public var name: String
        public var explicitSteps: [Int]

        public init(name: String, explicitSteps: [Int] = []) {
            self.name = name
            self.explicitSteps = explicitSteps
        }
    }

    /// Indices into `ingredients` used by step `stepIndex` (ascending).
    /// Empty means "no match": show the full list as a fallback.
    public static func ingredientIndices(
        forStep stepIndex: Int,
        steps: [String],
        ingredients: [Candidate]
    ) -> [Int] {
        guard steps.indices.contains(stepIndex) else { return [] }
        var result = Set<Int>()
        let explicit = Set(ingredients.indices.filter { !ingredients[$0].explicitSteps.isEmpty })
        for index in explicit where ingredients[index].explicitSteps.contains(stepIndex) {
            result.insert(index)
        }
        let textMatched = matchedIndices(stepText: steps[stepIndex], ingredientNames: ingredients.map(\.name))
        for index in textMatched where !explicit.contains(index) {
            result.insert(index)
        }
        return result.sorted()
    }

    /// For every ingredient, the steps that use it (same order as input).
    public static func stepIndices(steps: [String], ingredients: [Candidate]) -> [[Int]] {
        var perIngredient = Array(repeating: [Int](), count: ingredients.count)
        for step in steps.indices {
            for index in ingredientIndices(forStep: step, steps: steps, ingredients: ingredients) {
                perIngredient[index].append(step)
            }
        }
        return perIngredient
    }

    /// Indices of `ingredientNames` that the step text mentions (text rules only).
    public static func matchedIndices(stepText: String, ingredientNames: [String]) -> [Int] {
        let step = tokens(stepText)
        guard !step.isEmpty else { return [] }
        var consumed = Array(repeating: false, count: step.count)
        let parsed = ingredientNames.map(names(in:))
        var matched = Set<Int>()

        // Pass 1: whole multi-word names (and their tails ending in the head,
        // "bell pepper" of "red bell pepper"), longest first.
        var usedWords: [String] = []
        var phrases: [(Int, [String])] = []
        for (index, ingredientNames) in parsed.enumerated() {
            for name in ingredientNames where name.phrase.count >= 2 {
                for start in 0..<(name.phrase.count - 1) {
                    phrases.append((index, Array(name.phrase[start...])))
                }
            }
        }
        // Longest first; stable for equal lengths.
        let order: [Int] = phrases.indices.sorted { lhs, rhs in
            let l = phrases[lhs].1.count, r = phrases[rhs].1.count
            return l != r ? l > r : lhs < rhs
        }
        phrases = order.map { phrases[$0] }
        for (index, phrase) in phrases {
            var start = 0
            while let range = find(phrase, in: step, from: start, consumed: consumed) {
                for position in range { consumed[position] = true }
                matched.insert(index)
                start = range.upperBound
            }
        }

        // Pass 2: head nouns.
        for index in parsed.indices where !matched.contains(index) {
            for name in parsed[index] {
                if name.isGeneric && !name.isPlainGeneric { continue }
                guard contains(name.head, in: step, consumed: consumed) else { continue }
                if isWeakHead(name.head) && !name.modifiers.isEmpty {
                    guard let support = name.modifiers.first(where: { contains($0, in: step, consumed: nil) }) else { continue }
                    usedWords.append(support)
                }
                usedWords.append(name.head)
                matched.insert(index)
                break
            }
        }

        // Pass 3: distinctive modifier words.
        for index in parsed.indices where !matched.contains(index) {
            outer: for name in parsed[index] {
                for word in name.modifiers where isDistinctiveModifier(word, of: name) {
                    guard contains(word, in: step, consumed: consumed) else { continue }
                    let owners = parsed.indices.filter { owner in
                        parsed[owner].contains { other in other.phrase.contains { same($0, word) } }
                    }
                    // A shared word ("chicken" of breast and broth) goes to the
                    // first listed owner that hasn't matched, and only if another
                    // match hasn't already relied on it ("zest the lemon").
                    if owners.count > 1 {
                        if usedWords.contains(where: { same($0, word) }) { continue }
                        if owners.first(where: { !matched.contains($0) }) != index { continue }
                    }
                    usedWords.append(word)
                    matched.insert(index)
                    break outer
                }
            }
        }
        return matched.sorted()
    }

    // MARK: - Names

    struct Name: Equatable {
        /// Significant words in order (units, sizes, prep words removed).
        let phrase: [String]
        var head: String { phrase[phrase.count - 1] }
        var modifiers: [String] { Array(phrase.dropLast()) }
        var isGeneric: Bool { StepIngredientMatcher.isGeneric(head) }
        /// "kosher salt", "extra-virgin olive oil", "freshly ground black pepper", "water".
        var isPlainGeneric: Bool {
            isGeneric && modifiers.allSatisfy { StepIngredientMatcher.isGenericQualifier($0) }
        }
    }

    static func names(in raw: String) -> [Name] {
        var text = raw
        // Drop parenthetical notes ("(about 1 large)").
        while let range = text.range(of: #"\([^)]*\)"#, options: .regularExpression) {
            text.removeSubrange(range)
        }
        // Everything after a comma is prep ("onion, diced").
        if let comma = text.firstIndex(of: ",") { text = String(text[..<comma]) }
        var groups: [[String]] = [[]]
        for word in tokens(text) {
            if ["and", "or", "plus", "with"].contains(word) {
                groups.append([])
            } else {
                groups[groups.count - 1].append(word)
            }
        }
        return groups.compactMap { group in
            let significant = group.filter { $0.count >= 3 && !isIgnored($0) }
            return significant.isEmpty ? nil : Name(phrase: significant)
        }
    }

    // MARK: - Tokens

    static func tokens(_ text: String) -> [String] {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
        let characters = Array(folded)
        var cleaned = ""
        for (offset, character) in characters.enumerated() {
            if character.isLetter {
                cleaned.append(character)
            } else if "-'’".contains(character),
                      offset > 0, offset + 1 < characters.count,
                      characters[offset - 1].isLetter, characters[offset + 1].isLetter {
                continue // "sun-dried" → "sundried"
            } else {
                cleaned.append(" ")
            }
        }
        return cleaned.split(separator: " ").map(String.init)
    }

    /// Singular/plural variants a word could stand for.
    static func forms(_ word: String) -> Set<String> {
        var result: Set<String> = [word]
        let length = word.count
        if length > 3, word.hasSuffix("s"), !word.hasSuffix("ss"), !word.hasSuffix("us"), !word.hasSuffix("is") {
            result.insert(String(word.dropLast()))
        }
        if length > 4, word.hasSuffix("es") {
            result.insert(String(word.dropLast(2)))
        }
        if length > 4, word.hasSuffix("ies") {
            let stem = String(word.dropLast(3))
            result.insert(stem + "y")
            result.insert(stem + "ie")
        }
        if length > 4, word.hasSuffix("ves") {
            let stem = String(word.dropLast(3))
            result.insert(stem + "f")
            result.insert(stem + "fe")
        }
        return result
    }

    static func same(_ lhs: String, _ rhs: String) -> Bool {
        lhs == rhs || !forms(lhs).isDisjoint(with: forms(rhs))
    }

    private static func inSet(_ word: String, _ set: Set<String>) -> Bool {
        !forms(word).isDisjoint(with: set)
    }

    private static func contains(_ word: String, in step: [String], consumed: [Bool]?) -> Bool {
        step.indices.contains { position in
            (consumed.map { !$0[position] } ?? true) && same(step[position], word)
        }
    }

    private static func find(_ phrase: [String], in step: [String], from start: Int, consumed: [Bool]) -> Range<Int>? {
        guard phrase.count <= step.count, start <= step.count - phrase.count else { return nil }
        for begin in start...(step.count - phrase.count) {
            let range = begin..<(begin + phrase.count)
            if range.allSatisfy({ !consumed[$0] }),
               zip(range, phrase).allSatisfy({ same(step[$0.0], $0.1) }) {
                return range
            }
        }
        return nil
    }

    // MARK: - Word lists

    static func isIgnored(_ word: String) -> Bool { inSet(word, ignoredWords) }
    static func isGeneric(_ word: String) -> Bool { inSet(word, genericStaples) }
    static func isGenericQualifier(_ word: String) -> Bool { inSet(word, genericQualifiers) }
    static func isWeakHead(_ word: String) -> Bool { inSet(word, weakHeads) }

    static func isDistinctiveModifier(_ word: String, of name: Name) -> Bool {
        if isGeneric(word) { return false }                         // "pepper jack", "water chestnuts"
        if name.isGeneric && isGenericQualifier(word) { return false } // "olive" of "olive oil"
        return !inSet(word, nonDistinctiveModifiers)
    }

    /// Generic staples: only matched when the step names them.
    static let genericStaples: Set<String> = ["salt", "pepper", "water", "oil"]

    /// Words that still make a staple "plain": "kosher salt", "olive oil".
    static let genericQualifiers: Set<String> = [
        "kosher", "sea", "table", "fine", "coarse", "flaky", "black", "white", "cracked",
        "olive", "vegetable", "canola", "neutral", "cooking", "sunflower", "avocado",
        "iced", "tap", "filtered", "peppercorn",
    ]

    /// Heads that need a supporting word: "sauce" alone shouldn't pull in "soy sauce".
    static let weakHeads: Set<String> = [
        "sauce", "powder", "paste", "flake", "seed", "extract", "leaf", "zest", "juice", "mix", "blend",
    ]

    /// Modifiers too vague to match an ingredient on their own.
    static let nonDistinctiveModifiers: Set<String> = [
        "vegetable", "herb", "mixed", "red", "green", "yellow", "white", "black", "brown", "orange",
        "purple", "golden", "sweet", "hot", "spicy", "mild", "dark", "italian", "french", "greek",
        "mexican", "asian", "regular", "favorite", "fat", "sauce", "powder",
    ]

    /// Quantities, units, sizes, prep and filler words: never matched.
    static let ignoredWords: Set<String> = [
        // units / containers
        "cup", "tablespoon", "teaspoon", "tbsp", "tbs", "tsp", "ounce", "pound", "gram", "kilogram",
        "milliliter", "millilitre", "liter", "litre", "quart", "pint", "gallon", "pinch", "dash",
        "handful", "can", "jar", "package", "pkg", "packet", "bag", "box", "bunch", "clove", "sprig",
        "stalk", "stick", "head", "slice", "piece", "inch", "container", "bottle", "drop", "splash",
        "scoop", "heaping", "level", "rib", "knob", "dozen", "half", "quarter", "third",
        // sizes / states / prep
        "large", "medium", "small", "big", "extra", "jumbo", "fresh", "freshly", "dried", "dry",
        "ground", "chopped", "diced", "minced", "sliced", "grated", "shredded", "crushed", "peeled",
        "seeded", "deseeded", "divided", "packed", "softened", "melted", "beaten", "whisked", "room",
        "temperature", "finely", "roughly", "coarsely", "thinly", "thickly", "thick", "thin", "trimmed",
        "halved", "quartered", "cubed", "rinsed", "drained", "toasted", "zested", "juiced", "cut",
        "torn", "cold", "warm", "lukewarm", "boiling", "hot", "virgin", "extravirgin", "boneless",
        "skinless", "low", "sodium", "reduced", "unsalted", "salted", "heavy", "light", "lite", "ripe",
        "cooked", "uncooked", "raw", "frozen", "thawed", "canned", "good", "quality", "store",
        "storebought", "bought", "homemade", "plain", "organic", "baby", "rolled", "pure", "optional",
        "loosely", "firmly", "lightly", "very", "about", "approximately", "more", "less", "for",
        "serving", "garnish", "taste", "needed", "the", "your", "some", "few", "each", "into",
        "whole", "any", "other", "such", "like", "from", "pieces", "chunk", "bite", "size",
        "sized", "inchthick",
    ]
}
