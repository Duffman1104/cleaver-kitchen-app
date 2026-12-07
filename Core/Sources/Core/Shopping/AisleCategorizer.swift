import Foundation

/// Dictionary-based aisle guesser (spec §5.6).
///
/// 2.4.0 (Fix & Polish 3.9): a much larger dictionary, whole-word matching
/// (so "eggplant" is no longer Dairy because it contains "egg"), simple
/// plurals, and a store-walk `order` for sections. When several keywords
/// match, the longest phrase wins ("bell pepper" over "pepper", "peanut
/// butter" over "butter"); on a tie the one later in the name wins, because
/// the last word is usually the thing itself ("chicken broth" is broth).
/// "frozen …" always files under Frozen.
public enum AisleCategorizer {
    public static let other = "Other"

    /// Store-walk order used to sort aisle sections. Unknown names sort
    /// after these, alphabetically, then "Other" last.
    public static let order: [String] = [
        "Produce", "Bakery", "Meat & Seafood", "Deli", "Dairy", "Frozen",
        "Pantry", "Baking", "Spices", "Condiments", "International",
        "Snacks", "Beverages", "Household", other,
    ]

    static let keywordsByAisle: [(aisle: String, keywords: [String])] = [
        ("Produce", [
            "onion", "red onion", "yellow onion", "green onion", "garlic", "tomato", "cherry tomato", "potato",
            "sweet potato", "carrot", "celery", "bell pepper", "jalapeno", "jalapeño", "serrano", "poblano",
            "habanero", "lettuce", "romaine", "spinach", "kale", "cabbage", "cucumber", "lemon", "lime", "orange",
            "apple", "banana", "avocado", "parsley", "cilantro", "basil", "fresh basil", "mint", "dill",
            "mushroom", "broccoli", "cauliflower", "zucchini", "squash", "butternut squash", "pumpkin", "ginger",
            "scallion", "shallot", "leek", "arugula", "chives", "eggplant", "asparagus", "green bean", "pea",
            "corn", "beet", "radish", "turnip", "parsnip", "fennel", "berry", "strawberry", "blueberry",
            "raspberry", "blackberry", "grape", "peach", "pear", "plum", "cherry", "mango", "pineapple",
            "melon", "watermelon", "kiwi", "pomegranate", "cranberry", "fresh herb", "sprout", "bok choy",
            "fresh thyme", "fresh rosemary", "lemongrass", "okra", "artichoke", "brussels sprout",
        ]),
        ("Bakery", [
            "bread", "baguette", "tortilla", "bun", "hamburger bun", "hot dog bun", "dinner roll", "roll",
            "croissant", "bagel", "pita", "naan", "english muffin", "brioche", "sourdough", "ciabatta",
        ]),
        ("Meat & Seafood", [
            "chicken", "chicken breast", "chicken thigh", "beef", "ground beef", "pork", "pork chop", "turkey",
            "ground turkey", "bacon", "sausage", "shrimp", "salmon", "fish", "tilapia", "cod", "tuna steak",
            "steak", "lamb", "veal", "brisket", "ribs", "short rib", "chorizo", "scallop", "crab", "lobster",
            "mussel", "clam", "ham", "duck",
        ]),
        ("Deli", ["prosciutto", "salami", "pepperoni", "deli turkey", "deli ham", "hummus", "pancetta"]),
        ("Dairy", [
            "milk", "cream", "heavy cream", "whipping cream", "butter", "cheese", "cheddar", "mozzarella",
            "parmesan", "feta", "ricotta", "cream cheese", "goat cheese", "gruyere", "yogurt", "greek yogurt",
            "egg", "sour cream", "half and half", "buttermilk", "cottage cheese", "mascarpone", "ghee",
        ]),
        ("Frozen", ["frozen", "ice cream", "puff pastry", "frozen pea", "frozen corn", "pie crust", "sorbet"]),
        ("Pantry", [
            "rice", "pasta", "spaghetti", "penne", "macaroni", "noodle", "lasagna noodle", "egg noodle",
            "olive oil", "vegetable oil", "canola oil", "coconut oil", "sesame oil", "oil", "vinegar",
            "balsamic vinegar", "bean", "black bean", "kidney bean", "chickpea", "lentil", "broth",
            "chicken broth", "beef broth", "vegetable broth", "stock", "canned", "canned tomato", "tomato paste",
            "tomato sauce", "crushed tomato", "diced tomato", "cereal", "oats", "rolled oats", "quinoa",
            "couscous", "breadcrumb", "panko", "peanut butter", "almond butter", "jam", "jelly", "nut",
            "almond", "walnut", "pecan", "cashew", "peanut", "raisin", "coconut milk", "tuna", "cracker",
        ]),
        ("Baking", [
            "flour", "all-purpose flour", "sugar", "brown sugar", "powdered sugar", "baking powder",
            "baking soda", "yeast", "cornstarch", "vanilla", "vanilla extract", "chocolate chip", "cocoa",
            "cocoa powder", "chocolate", "sprinkle", "gelatin", "molasses", "condensed milk", "evaporated milk",
            "shortening", "food coloring",
        ]),
        ("Spices", [
            "salt", "kosher salt", "sea salt", "pepper", "black pepper", "cumin", "paprika", "smoked paprika",
            "cinnamon", "oregano", "thyme", "rosemary", "chili powder", "nutmeg", "clove", "bay leaf",
            "cayenne", "turmeric", "garlic powder", "onion powder", "red pepper flake", "italian seasoning",
            "curry powder", "garam masala", "coriander", "ginger powder", "ground ginger", "allspice",
            "cardamom", "sage", "dried basil", "dried oregano", "seasoning", "spice", "everything bagel seasoning",
            "dried thyme", "mustard seed", "fennel seed", "sesame seed",
        ]),
        ("Condiments", [
            "ketchup", "mustard", "dijon mustard", "mayonnaise", "mayo", "soy sauce", "hot sauce", "salsa",
            "honey", "syrup", "maple syrup", "worcestershire", "worcestershire sauce", "bbq sauce",
            "barbecue sauce", "ranch", "dressing", "pickle", "relish", "olive", "caper", "sriracha",
            "teriyaki", "pesto", "marinara",
        ]),
        ("International", [
            "fish sauce", "oyster sauce", "hoisin", "gochujang", "miso", "curry paste", "rice vinegar",
            "mirin", "tahini", "coconut cream", "rice paper", "wonton wrapper", "taco shell", "enchilada sauce",
            "chipotle", "harissa", "nori",
        ]),
        ("Snacks", ["chip", "tortilla chip", "potato chip", "pretzel", "popcorn", "granola bar", "cookie"]),
        ("Beverages", [
            "coffee", "ground coffee", "coffee bean", "espresso", "tea", "juice", "orange juice", "soda", "sparkling water",
            "water", "wine", "red wine", "white wine", "beer", "bourbon", "rum", "vodka", "tequila", "kombucha",
            "seltzer", "lemonade",
        ]),
        ("Household", [
            "paper towel", "foil", "aluminum foil", "plastic wrap", "parchment paper", "parchment",
            "zip bag", "trash bag", "dish soap", "napkin", "toilet paper", "sponge",
        ]),
    ]

    /// Every keyword as a word list, with its aisle.
    private static let entries: [(words: [String], aisle: String)] = keywordsByAisle.flatMap { entry in
        entry.keywords.map { (words(in: $0), entry.aisle) }
    }

    public static func aisle(forItem item: String) -> String {
        if let remembered = AisleMemory.lookup(item) { return remembered }
        return guessedAisle(forItem: item)
    }

    /// The dictionary guess alone, ignoring anything the user picked.
    public static func guessedAisle(forItem item: String) -> String {
        let itemWords = words(in: item)
        guard !itemWords.isEmpty else { return other }
        if itemWords.first == "frozen" { return "Frozen" }

        var best: (length: Int, end: Int, aisle: String)?
        for entry in entries {
            guard let end = lastMatchEnd(of: entry.words, in: itemWords) else { continue }
            let candidate = (entry.words.count, end, entry.aisle)
            if let current = best {
                if candidate.0 > current.length || (candidate.0 == current.length && candidate.1 > current.end) {
                    best = candidate
                }
            } else {
                best = candidate
            }
        }
        return best?.aisle ?? other
    }

    /// Sort comparator for aisle names using `order`.
    public static func areInStoreOrder(_ lhs: String, _ rhs: String) -> Bool {
        let l = rank(lhs), r = rank(rhs)
        return l != r ? l < r : lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
    }

    public static func rank(_ aisle: String) -> Int {
        if aisle == other { return order.count + 1 }
        // Aisle names are unchanged from earlier versions (items already on a
        // list keep their stored aisle), so old and new items group together.
        return order.firstIndex(of: aisle) ?? order.count
    }

    // MARK: - Matching

    static func words(in text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split(whereSeparator: { !($0.isLetter || $0.isNumber) })
            .map(String.init)
    }

    /// Index just past the last place `phrase` matches in `words`, with
    /// simple plurals ("tomatoes", "berries", "leaves" are not handled —
    /// fine for a guess) on each word.
    private static func lastMatchEnd(of phrase: [String], in words: [String]) -> Int? {
        guard !phrase.isEmpty, phrase.count <= words.count else { return nil }
        var found: Int?
        for start in 0...(words.count - phrase.count) {
            var matches = true
            for (offset, keyword) in phrase.enumerated() where !wordMatches(words[start + offset], keyword) {
                matches = false
                break
            }
            if matches { found = start + phrase.count }
        }
        return found
    }

    private static func wordMatches(_ word: String, _ keyword: String) -> Bool {
        if word == keyword { return true }
        if word == keyword + "s" || word == keyword + "es" { return true }
        if keyword.hasSuffix("y"), word == keyword.dropLast() + "ies" { return true }
        return false
    }
}
