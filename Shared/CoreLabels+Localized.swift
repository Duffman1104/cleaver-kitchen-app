import Core
import Foundation

// Core keeps its enum labels in English (they're also used as stable data,
// e.g. aisle names saved on shopping items, and Core is tested on Linux).
// The app and widget show these localized versions instead. Strings live in
// each target's Localizable.xcstrings.

extension RecipeCourse {
    /// Course name for display ("Main" / "Plato fuerte").
    var localizedLabel: String {
        switch self {
        case .appetizer: String(localized: "Appetizer", comment: "Recipe course")
        case .soup: String(localized: "Soup", comment: "Recipe course")
        case .salad: String(localized: "Salad", comment: "Recipe course")
        case .main: String(localized: "Main", comment: "Recipe course")
        case .side: String(localized: "Side", comment: "Recipe course")
        case .dessert: String(localized: "Dessert", comment: "Recipe course")
        case .other: String(localized: "Other", comment: "Recipe course or grocery aisle: anything else")
        }
    }
}

extension CookStepKind {
    /// "Active" / "Passive" step badge in Cook Together.
    var localizedLabel: String {
        switch self {
        case .active: String(localized: "Active", comment: "Cook Together step kind: needs the cook's hands")
        case .passive: String(localized: "Passive", comment: "Cook Together step kind: hands-off (oven, simmering, resting)")
        }
    }
}

enum AisleNames {
    /// Display name for a stored aisle. The built-in aisles are saved in
    /// English (`AisleCategorizer`); names the user typed pass through as-is.
    static func localized(_ aisle: String) -> String {
        switch aisle {
        case "Produce": String(localized: "Produce", comment: "Grocery aisle")
        case "Bakery": String(localized: "Bakery", comment: "Grocery aisle")
        case "Meat & Seafood": String(localized: "Meat & Seafood", comment: "Grocery aisle")
        case "Deli": String(localized: "Deli", comment: "Grocery aisle")
        case "Dairy": String(localized: "Dairy", comment: "Grocery aisle")
        case "Frozen": String(localized: "Frozen", comment: "Grocery aisle")
        case "Pantry": String(localized: "Pantry", comment: "Grocery aisle")
        case "Baking": String(localized: "Baking", comment: "Grocery aisle")
        case "Spices": String(localized: "Spices", comment: "Grocery aisle")
        case "Condiments": String(localized: "Condiments", comment: "Grocery aisle")
        case "International": String(localized: "International", comment: "Grocery aisle")
        case "Snacks": String(localized: "Snacks", comment: "Grocery aisle")
        case "Beverages": String(localized: "Beverages", comment: "Grocery aisle")
        case "Household": String(localized: "Household", comment: "Grocery aisle")
        case "Other": String(localized: "Other", comment: "Recipe course or grocery aisle: anything else")
        default: aisle
        }
    }
}

extension SampleDinner.Menu {
    /// "Sample Dinner" / "Thanksgiving Dinner", localized.
    var localizedTitle: String {
        switch self {
        case .dinner: String(localized: "Sample Dinner", comment: "Built-in sample menu")
        case .thanksgiving: String(localized: "Thanksgiving Dinner", comment: "Built-in sample menu")
        }
    }
}
