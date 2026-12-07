import Foundation

/// 2.5.0: Siri dictation drops commas — a real-device log had
/// `"Milk butter eggs"` and `"Milk butter and eggs"` — so a run of words has to
/// be split into items by recognising grocery names. Common groceries here,
/// plus whatever has been on the user's own list (passed in by the app).
public enum GroceryVocabulary {
    public static let common: [String] = [
        // dairy & eggs
        "milk", "eggs", "egg", "butter", "cheese", "yogurt", "cream", "sour cream", "cream cheese", "half and half",
        "heavy cream", "whipped cream", "cottage cheese", "parmesan", "mozzarella", "cheddar", "feta", "almond milk", "oat milk",
        // bakery & dry goods
        "bread", "bagels", "tortillas", "buns", "rolls", "muffins", "flour", "sugar", "brown sugar", "rice", "pasta",
        "spaghetti", "noodles", "oats", "oatmeal", "cereal", "crackers", "chips", "cookies", "granola", "honey",
        "peanut butter", "jelly", "jam", "syrup", "maple syrup", "baking soda", "baking powder", "yeast", "vanilla",
        "beans", "black beans", "lentils", "quinoa", "breadcrumbs", "nuts", "almonds", "walnuts", "pecans", "popcorn",
        // meat & fish
        "chicken", "chicken breasts", "chicken thighs", "ground beef", "beef", "steak", "pork", "pork chops", "bacon",
        "ham", "sausage", "turkey", "ground turkey", "salmon", "shrimp", "tuna", "fish", "hot dogs", "lunch meat",
        // produce
        "apples", "bananas", "oranges", "lemons", "limes", "grapes", "strawberries", "blueberries", "raspberries",
        "berries", "peaches", "pears", "pineapple", "watermelon", "avocados", "tomatoes", "potatoes", "sweet potatoes",
        "onions", "red onion", "garlic", "ginger", "carrots", "celery", "lettuce", "spinach", "kale", "broccoli",
        "cauliflower", "cucumbers", "peppers", "bell peppers", "jalapenos", "mushrooms", "zucchini", "corn", "peas",
        "green beans", "cabbage", "asparagus", "cilantro", "parsley", "basil", "salad", "green onions", "scallions",
        // pantry, drinks, household
        "olive oil", "oil", "vegetable oil", "vinegar", "salt", "pepper", "black pepper", "ketchup", "mustard", "mayo",
        "mayonnaise", "salsa", "soy sauce", "hot sauce", "barbecue sauce", "tomato sauce", "pasta sauce", "broth",
        "chicken broth", "stock", "soup", "coffee", "tea", "juice", "orange juice", "apple juice", "water", "sparkling water",
        "soda", "coke", "coca cola", "diet coke", "pepsi", "sprite", "beer", "wine", "ice cream", "ice", "frozen pizza", "pizza",
        "paper towels", "toilet paper", "napkins", "dish soap", "detergent", "laundry detergent", "trash bags",
        "aluminum foil", "foil", "plastic wrap", "sponges", "soap", "shampoo", "toothpaste", "dog food", "cat food",
    ]

    /// Lower-cased, singular/plural-tolerant lookup key.
    public static func key(_ s: String) -> String {
        var k = s.lowercased().trimmingCharacters(in: .whitespaces)
        if k.hasSuffix("es"), k.count > 4, ["oes", "hes", "ses"].contains(where: k.hasSuffix) { k.removeLast(2) }
        else if k.hasSuffix("s"), k.count > 3, !k.hasSuffix("ss") { k.removeLast() }
        return k
    }

    /// Siri dictation glues spoken words together ("butter, milk" →
    /// "Buttermilk"). If an unrecognised word is exactly two known items
    /// back to back, return them; a word that is itself known (common list or
    /// the user's history — e.g. they really buy buttermilk) is left alone.
    public static func splitCompound(_ word: String, vocab: Set<String>) -> [String]? {
        let w = word.lowercased()
        guard w.count >= 6, !w.contains(" "), !vocab.contains(key(w)) else { return nil }
        for i in 3...(w.count - 3) {
            let a = String(w.prefix(i)), b = String(w.dropFirst(i))
            if vocab.contains(key(a)), vocab.contains(key(b)) { return [a, b] }
        }
        return nil
    }

    public static func keys(for words: [String]) -> Set<String> { Set(words.map(key)) }
    public static let commonKeys: Set<String> = keys(for: common)
}
