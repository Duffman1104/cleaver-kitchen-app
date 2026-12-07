import Foundation

/// 2.6.0 tags rework: tags Cleaver adds on its own, worked out from the
/// recipe itself (title, ingredients, steps, times, the user's own tags) by
/// `AutoTagger`. They're shown with a sparkle so they read differently from
/// the tags the user typed, and the user can hide any of them on a recipe
/// (`Recipe.hiddenAutoTags`) or keep one as their own tag.
///
/// The raw value is the stable id saved on `Recipe.autoTags`, so never
/// rename one; add new cases instead. Course-style tags (Main, Side,
/// Dessert, Soup, Salad, Appetizer) aren't here on purpose: `RecipeCourse`
/// already covers them, with its own row of Library chips.
public enum AutoTag: String, CaseIterable, Codable, Sendable, Identifiable {
    // Meal
    case breakfast = "meal.breakfast"
    case snack = "meal.snack"
    case drink = "meal.drink"
    case bread = "meal.bread"
    // Cuisine
    case italian = "cuisine.italian"
    case mexican = "cuisine.mexican"
    case chinese = "cuisine.chinese"
    case japanese = "cuisine.japanese"
    case korean = "cuisine.korean"
    case thai = "cuisine.thai"
    case vietnamese = "cuisine.vietnamese"
    case indian = "cuisine.indian"
    case french = "cuisine.french"
    case mediterranean = "cuisine.mediterranean"
    case middleEastern = "cuisine.middleEastern"
    case cajun = "cuisine.cajun"
    // Main protein
    case chicken = "protein.chicken"
    case beef = "protein.beef"
    case pork = "protein.pork"
    case turkey = "protein.turkey"
    case lamb = "protein.lamb"
    case seafood = "protein.seafood"
    // Diet
    case vegetarian = "diet.vegetarian"
    case vegan = "diet.vegan"
    // Time
    case quick = "time.quick"
    // Method
    case slowCooker = "method.slowCooker"
    case pressureCooker = "method.pressureCooker"
    case airFryer = "method.airFryer"
    case grill = "method.grill"
    case onePot = "method.onePot"
    case sheetPan = "method.sheetPan"
    // Occasion
    case holiday = "occasion.holiday"

    public var id: String { rawValue }

    public var group: AutoTagGroup {
        switch self {
        case .breakfast, .snack, .drink, .bread: .meal
        case .italian, .mexican, .chinese, .japanese, .korean, .thai, .vietnamese, .indian,
             .french, .mediterranean, .middleEastern, .cajun: .cuisine
        case .chicken, .beef, .pork, .turkey, .lamb, .seafood: .protein
        case .vegetarian, .vegan: .diet
        case .quick: .time
        case .slowCooker, .pressureCooker, .airFryer, .grill, .onePot, .sheetPan: .method
        case .holiday: .occasion
        }
    }

    /// English display name. The app shows `localizedLabel` (Shared) instead.
    public var label: String {
        switch self {
        case .breakfast: "Breakfast"
        case .snack: "Snack"
        case .drink: "Drink"
        case .bread: "Bread"
        case .italian: "Italian"
        case .mexican: "Mexican"
        case .chinese: "Chinese"
        case .japanese: "Japanese"
        case .korean: "Korean"
        case .thai: "Thai"
        case .vietnamese: "Vietnamese"
        case .indian: "Indian"
        case .french: "French"
        case .mediterranean: "Mediterranean"
        case .middleEastern: "Middle Eastern"
        case .cajun: "Cajun & Creole"
        case .chicken: "Chicken"
        case .beef: "Beef"
        case .pork: "Pork"
        case .turkey: "Turkey"
        case .lamb: "Lamb"
        case .seafood: "Seafood"
        case .vegetarian: "Vegetarian"
        case .vegan: "Vegan"
        case .quick: "Quick"
        case .slowCooker: "Slow Cooker"
        case .pressureCooker: "Instant Pot"
        case .airFryer: "Air Fryer"
        case .grill: "Grill"
        case .onePot: "One Pot"
        case .sheetPan: "Sheet Pan"
        case .holiday: "Holiday"
        }
    }

    /// Tag names (folded, see `TagName.key`) that mean this auto tag when
    /// the user or the source site already typed them, in English and
    /// Spanish. A recipe whose own tags include one of these gets the auto
    /// tag too (so filtering on it finds the recipe), and the recipe screen
    /// doesn't show the auto chip next to the user's own matching chip.
    public var aliases: [String] {
        let extra: [String]
        switch self {
        case .breakfast: extra = ["breakfast", "brunch", "desayuno"]
        case .snack: extra = ["snack", "snacks", "botana", "botanas", "bocadillo", "merienda"]
        case .drink: extra = ["drink", "drinks", "beverage", "beverages", "cocktail", "cocktails", "bebida", "bebidas", "coctel", "cocteles"]
        case .bread: extra = ["bread", "breads", "baking bread", "panes"]
        case .italian: extra = ["italian", "italiana", "italiano", "italian food"]
        case .mexican: extra = ["mexican", "mexicana", "mexicano", "tex-mex", "tex mex", "mexican food"]
        case .chinese: extra = ["chinese", "china", "chino", "chinese food"]
        case .japanese: extra = ["japanese", "japonesa", "japones"]
        case .korean: extra = ["korean", "coreana", "coreano"]
        case .thai: extra = ["thai", "tailandesa", "tailandes"]
        case .vietnamese: extra = ["vietnamese", "vietnamita"]
        case .indian: extra = ["indian", "india", "hindu"]
        case .french: extra = ["french", "francesa", "frances"]
        case .mediterranean: extra = ["mediterranean", "mediterranea", "mediterraneo", "greek", "griega", "griego"]
        case .middleEastern: extra = ["middle eastern", "medio oriente", "lebanese", "libanesa", "persian", "moroccan", "marroqui", "turkish"]
        case .cajun: extra = ["cajun", "creole", "criolla", "cajun & creole", "louisiana"]
        case .chicken: extra = ["chicken", "pollo"]
        case .beef: extra = ["beef", "res", "carne de res"]
        case .pork: extra = ["pork", "cerdo", "puerco"]
        case .turkey: extra = ["turkey", "pavo"]
        case .lamb: extra = ["lamb", "cordero"]
        case .seafood: extra = ["seafood", "fish", "mariscos", "pescado", "pescados y mariscos"]
        case .vegetarian: extra = ["vegetarian", "vegetariana", "vegetariano", "veggie", "meatless", "sin carne", "meatless monday"]
        case .vegan: extra = ["vegan", "vegana", "vegano", "plant-based", "plant based"]
        case .quick: extra = ["quick", "quick & easy", "quick and easy", "30 minutes or less", "30-minute", "30 minute", "under 30 minutes", "rapida", "rapido", "facil y rapido"]
        case .slowCooker: extra = ["slow cooker", "slow-cooker", "crockpot", "crock pot", "crock-pot", "olla de coccion lenta"]
        case .pressureCooker: extra = ["instant pot", "instantpot", "pressure cooker", "olla de presion", "olla a presion"]
        case .airFryer: extra = ["air fryer", "air-fryer", "freidora de aire"]
        case .grill: extra = ["grill", "grilled", "grilling", "bbq", "barbecue", "a la parrilla", "parrilla", "asado"]
        case .onePot: extra = ["one pot", "one-pot", "one pan", "one-pan", "una olla"]
        case .sheetPan: extra = ["sheet pan", "sheet-pan", "sheet pan dinner"]
        case .holiday: extra = ["holiday", "holidays", "christmas", "thanksgiving", "easter", "navidad", "dia festivo", "fiestas", "accion de gracias"]
        }
        return extra.map(TagName.key)
    }

    /// Decodes saved raw values, skipping any this build doesn't know
    /// (written by a newer build on another device).
    public static func decode(_ raw: [String]?) -> [AutoTag] {
        (raw ?? []).compactMap(AutoTag.init(rawValue:))
    }
}

/// How `AutoTag`s are grouped in the tag browser.
public enum AutoTagGroup: String, CaseIterable, Sendable, Identifiable {
    case meal, cuisine, protein, diet, time, method, occasion
    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .meal: "Meal"
        case .cuisine: "Cuisine"
        case .protein: "Main Protein"
        case .diet: "Diet"
        case .time: "Time"
        case .method: "Method"
        case .occasion: "Occasion"
        }
    }
}

/// Tag-name comparison: trimmed, lowercased, accents folded, inner runs of
/// spaces collapsed, so "Italian", " italian " and "ITALIAN" are one tag
/// and "Rápida" matches "rapida".
public enum TagName {
    public static func key(_ name: String) -> String {
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        return folded.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}
