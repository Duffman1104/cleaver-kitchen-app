import Foundation

/// Maps the many spellings a recipe author might use for a unit to a single
/// normalized form (used for scaling and unit conversion — spec §5.2).
enum UnitDictionary {
    static let aliasToCanonical: [String: String] = [
        "cup": "cup", "cups": "cup", "c": "cup",
        "tablespoon": "tbsp", "tablespoons": "tbsp", "tbsp": "tbsp", "tbsp.": "tbsp", "tbs": "tbsp",
        "teaspoon": "tsp", "teaspoons": "tsp", "tsp": "tsp", "tsp.": "tsp",
        "ounce": "oz", "ounces": "oz", "oz": "oz", "oz.": "oz",
        "pound": "lb", "pounds": "lb", "lb": "lb", "lbs": "lb", "lb.": "lb",
        "gram": "g", "grams": "g", "g": "g", "gr": "g",
        "kilogram": "kg", "kilograms": "kg", "kg": "kg",
        "milliliter": "ml", "milliliters": "ml", "millilitre": "ml", "millilitres": "ml", "ml": "ml",
        "liter": "l", "liters": "l", "litre": "l", "litres": "l", "l": "l",
        "quart": "qt", "quarts": "qt", "qt": "qt",
        "pint": "pt", "pints": "pt", "pt": "pt",
        "gallon": "gal", "gallons": "gal", "gal": "gal",
        "pinch": "pinch", "pinches": "pinch",
        "dash": "dash", "dashes": "dash",
        "clove": "clove", "cloves": "clove",
        "can": "can", "cans": "can",
        "jar": "jar", "jars": "jar",
        "package": "package", "packages": "package", "pkg": "package",
        "stick": "stick", "sticks": "stick",
        "slice": "slice", "slices": "slice",
        "piece": "piece", "pieces": "piece",
        "bunch": "bunch", "bunches": "bunch",
        "head": "head", "heads": "head",
        "sprig": "sprig", "sprigs": "sprig",
        "stalk": "stalk", "stalks": "stalk",
    ]

    static func canonicalUnit(for token: String) -> String? {
        // CK-04: case matters for the one-letter spoon abbreviations, so
        // check them before lowercasing: "T"/"Tb"/"Tbs" = tablespoon,
        // "t" = teaspoon.
        var caseSensitive = token
        if caseSensitive.hasSuffix(".") { caseSensitive.removeLast() }
        switch caseSensitive {
        case "T", "Tb", "Tbs", "TB", "TBS", "TBSP": return "tbsp"
        case "t", "ts", "TSP": return "tsp"
        default: break
        }
        var normalized = token.lowercased()
        if normalized.hasSuffix(".") { normalized.removeLast() }
        return aliasToCanonical[normalized]
    }
}
