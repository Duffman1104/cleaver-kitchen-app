import Foundation

/// What `AutoTagger` reads. Plain values so it runs (and is tested) without
/// SwiftData; `Recipe.autoTagInput` / `RecipeDraft.autoTagInput` build one.
public struct AutoTagInput: Sendable, Equatable {
    public var title: String
    public var summary: String?
    /// Full ingredient lines ("2 tbsp unsalted butter").
    public var ingredients: [String]
    public var steps: [String]
    public var prepMinutes: Int?
    public var cookMinutes: Int?
    /// A site's own total, when it gave one (drafts only).
    public var totalMinutes: Int?
    /// The recipe's own (user / imported) tags.
    public var userTags: [String]
    /// `RecipeCourse.rawValue` ("main", "dessert"…), if known.
    public var course: String?

    public init(
        title: String,
        summary: String? = nil,
        ingredients: [String] = [],
        steps: [String] = [],
        prepMinutes: Int? = nil,
        cookMinutes: Int? = nil,
        totalMinutes: Int? = nil,
        userTags: [String] = [],
        course: String? = nil
    ) {
        self.title = title
        self.summary = summary
        self.ingredients = ingredients
        self.steps = steps
        self.prepMinutes = prepMinutes
        self.cookMinutes = cookMinutes
        self.totalMinutes = totalMinutes
        self.userTags = userTags
        self.course = course
    }
}

/// Keyword / heuristic tagging. Deliberately conservative: a wrong auto tag
/// is worse than a missing one (the user can always add their own), so
/// cuisine comes from the title and tags first, only a handful of very
/// distinctive ingredients count, there is at most one main protein, and
/// "Vegetarian"/"Vegan" need a real ingredient list with nothing animal in
/// it (and aren't put on desserts, drinks or breads, where they'd be noise).
public enum AutoTagger {
    /// Bump when the rules change so saved `Recipe.autoTags` are recomputed
    /// (`Recipe.autoTagsVersion`).
    public static let version = 1

    /// Total time at or under this is "Quick".
    public static let quickMinutes = 30

    public static func tags(for input: AutoTagInput) -> [AutoTag] {
        let title = Haystack(input.title)
        let userKeys = Set(input.userTags.map(TagName.key))
        let tagText = Haystack(input.userTags.joined(separator: " , "))
        let summary = Haystack(input.summary ?? "")
        let ingredients = Haystack(input.ingredients.joined(separator: " , "))
        let steps = Haystack(input.steps.joined(separator: " , "))
        let course = input.course?.lowercased()

        var result = Set<AutoTag>()

        // The user's (or the site's) own tags that already mean an auto tag.
        for tag in AutoTag.allCases where tag.aliases.contains(where: userKeys.contains) {
            result.insert(tag)
        }

        // Meal
        let titleAndTags = [title, tagText]
        if Rules.breakfast.matches(any: titleAndTags) { result.insert(.breakfast) }
        if Rules.drink.matches(any: titleAndTags) { result.insert(.drink) }
        if Rules.snack.matches(any: titleAndTags) { result.insert(.snack) }
        if Rules.bread.matches(any: [title]), !Rules.notBread.matches(any: [title]) { result.insert(.bread) }

        // Cuisine
        result.formUnion(cuisines(title: title, tags: tagText, summary: summary, ingredients: ingredients, existing: result))

        let sweetTitle = Rules.dessertWords.matches(any: [title.removing(Rules.savoryDessertLookalikes)])
            && !Rules.proteins.contains(where: { $0.1.matches(any: [title.removing(Rules.notMeatPhrases)]) })
        let isSweetOrDrink = course == "dessert" || result.contains(.drink) || result.contains(.bread) || sweetTitle

        // Main protein (one at most), unless already given by a tag.
        if !isSweetOrDrink, !result.contains(where: { $0.group == .protein }),
           let protein = mainProtein(title: title, ingredients: ingredients) {
            result.insert(protein)
        }

        // Diet
        let explicitVegan = Rules.veganWords.matches(any: [title, tagText])
        let explicitVegetarian = explicitVegan || Rules.vegetarianWords.matches(any: [title, tagText])
        if explicitVegan { result.insert(.vegan) }
        if explicitVegetarian { result.insert(.vegetarian) }
        if !isSweetOrDrink, !result.contains(where: { $0.group == .protein }),
           input.ingredients.filter({ !$0.trimmingCharacters(in: .whitespaces).isEmpty }).count >= 3 {
            let meatless = !hasMeat(title) && !hasMeat(ingredients)
            if meatless {
                result.insert(.vegetarian)
                if !hasAnimalProduct(ingredients) && !hasAnimalProduct(title) { result.insert(.vegan) }
            }
        }
        if result.contains(.vegan) { result.insert(.vegetarian) }
        if result.contains(.vegetarian) { result.subtract(AutoTag.allCases.filter { $0.group == .protein && $0 != .seafood }) }
        if result.contains(.vegetarian), result.contains(.seafood), !explicitVegetarian { result.remove(.vegetarian); result.remove(.vegan) }

        // Time
        if let total = totalMinutes(input), total <= quickMinutes { result.insert(.quick) }
        if let stated = Rules.statedMinutes(in: input.title), stated <= quickMinutes { result.insert(.quick) }

        // Method (title, tags and steps; ingredient lines like "BBQ sauce" don't count)
        let methodText = [title, tagText, steps]
        if Rules.slowCooker.matches(any: methodText) { result.insert(.slowCooker) }
        if Rules.pressureCooker.matches(any: methodText) { result.insert(.pressureCooker) }
        if Rules.airFryer.matches(any: methodText) { result.insert(.airFryer) }
        if Rules.grillTitle.matches(any: [title, tagText]) && !Rules.notGrill.matches(any: [title]) {
            result.insert(.grill)
        } else if Rules.grillSteps.matches(any: [steps]) && !Rules.notGrill.matches(any: [title, steps]) {
            result.insert(.grill)
        }
        if Rules.onePot.matches(any: [title, tagText]) { result.insert(.onePot) }
        if Rules.sheetPan.matches(any: [title, tagText]) { result.insert(.sheetPan) }

        // Occasion
        if Rules.holiday.matches(any: [title, tagText, summary]) { result.insert(.holiday) }

        return AutoTag.allCases.filter(result.contains)
    }

    /// Prep + cook (or the site's total), `nil` when neither is known.
    static func totalMinutes(_ input: AutoTagInput) -> Int? {
        if input.prepMinutes != nil || input.cookMinutes != nil {
            let sum = (input.prepMinutes ?? 0) + (input.cookMinutes ?? 0)
            return sum > 0 ? sum : nil
        }
        if let total = input.totalMinutes, total > 0 { return total }
        return nil
    }

    static func cuisines(title: Haystack, tags: Haystack, summary: Haystack, ingredients: Haystack, existing: Set<AutoTag>) -> Set<AutoTag> {
        if existing.contains(where: { $0.group == .cuisine }) {
            return []
        }
        // 1. A cuisine named outright ("Korean beef bowls", "Easy Thai…").
        let named = Set(Rules.cuisineNames.compactMap { $0.1.matches(any: [title, tags, summary]) ? $0.0 : nil })
        if !named.isEmpty { return named }
        // 2. A dish that belongs to one ("Chicken Enchiladas", "Pad Thai").
        let dishes = Set(Rules.cuisineDishes.compactMap { $0.1.matches(any: [title, tags]) ? $0.0 : nil })
        if !dishes.isEmpty { return dishes.count <= 2 ? dishes : [] }
        // 3. A distinctive ingredient (gochujang, garam masala, mirin…).
        let signatures = Set(Rules.cuisineIngredients.compactMap { $0.1.matches(any: [ingredients]) ? $0.0 : nil })
        if signatures.count == 1 { return signatures }
        if Rules.tortilla.matches(any: [ingredients]) && Rules.mexicanSpice.matches(any: [ingredients]) { return [.mexican] }
        return []
    }

    static func mainProtein(title: Haystack, ingredients: Haystack) -> AutoTag? {
        let titleClean = title.removing(Rules.notMeatPhrases)
        if let hit = Rules.proteins.first(where: { $0.1.matches(any: [titleClean]) }) { return hit.0 }
        // A meat that's only a flavoring (bacon bits, broth) isn't the main protein.
        let ingredientsClean = ingredients.removing(Rules.notMeatPhrases + Rules.minorMeatPhrases)
        // Earliest-listed main protein wins.
        var best: (AutoTag, Int)?
        for (tag, rule) in Rules.proteins {
            if let position = rule.firstPosition(in: ingredientsClean), position < (best?.1 ?? .max) {
                best = (tag, position)
            }
        }
        return best?.0
    }

    static func hasMeat(_ text: Haystack) -> Bool {
        let cleaned = text.removing(Rules.meatFreePhrases)
        return Rules.meat.matches(any: [cleaned])
    }

    static func hasAnimalProduct(_ text: Haystack) -> Bool {
        let cleaned = text.removing(Rules.dairyFreePhrases + Rules.meatFreePhrases)
        return Rules.animalProducts.matches(any: [cleaned])
    }
}

// MARK: - Matching

/// Lowercased, accent-folded text split into words, padded with spaces so
/// a phrase match is always whole words ("ham" never matches "hamburger",
/// "egg" never matches "eggplant").
struct Haystack {
    let padded: String

    init(_ text: String) {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        var words: [String] = []
        var current = ""
        for scalar in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                current.unicodeScalars.append(scalar)
            } else {
                if !current.isEmpty { words.append(current); current = "" }
                // Keep list boundaries so a phrase never spans two ingredient lines.
                if scalar == "," || scalar == ";" || scalar == "\n" { words.append("|") }
            }
        }
        if !current.isEmpty { words.append(current) }
        padded = " " + words.joined(separator: " ") + " "
    }

    private init(padded: String) { self.padded = padded }

    func contains(_ phrase: String) -> Bool { padded.contains(phrase) }

    /// Copy with each phrase blanked out (so "fish sauce" can be ignored
    /// when looking for fish).
    func removing(_ phrases: [String]) -> Haystack {
        var text = padded
        for phrase in phrases {
            let needle = " " + Haystack(phrase).padded.trimmingCharacters(in: .whitespaces) + " "
            guard needle.count > 2 else { continue }
            text = text.replacingOccurrences(of: needle, with: " ~ ")
            // Overlapping hits ("x x") need a second pass.
            text = text.replacingOccurrences(of: needle, with: " ~ ")
        }
        return Haystack(padded: text)
    }
}

/// A list of words or phrases, each also tried with a plural "s" / "es".
struct KeywordRule {
    let needles: [String]

    init(_ phrases: [String]) {
        var needles: [String] = []
        for phrase in phrases {
            let base = Haystack(phrase).padded.trimmingCharacters(in: .whitespaces)
            guard !base.isEmpty else { continue }
            needles.append(" \(base) ")
            if !base.hasSuffix("s") {
                needles.append(" \(base)s ")
                needles.append(" \(base)es ")
            }
        }
        self.needles = needles
    }

    func matches(any texts: [Haystack]) -> Bool {
        texts.contains { text in needles.contains(where: text.contains) }
    }

    func firstPosition(in text: Haystack) -> Int? {
        needles.compactMap { needle in
            text.padded.range(of: needle).map { text.padded.distance(from: text.padded.startIndex, to: $0.lowerBound) }
        }.min()
    }
}

enum Rules {
    // Meal
    static let breakfast = KeywordRule([
        "breakfast", "brunch", "pancake", "waffle", "french toast", "omelet", "omelette", "frittata",
        "granola", "oatmeal", "overnight oats", "porridge", "scrambled eggs", "eggs benedict", "hash brown",
        "breakfast burrito", "smoothie bowl", "huevos rancheros", "chilaquiles", "bagel", "scone",
        "cinnamon roll", "dutch baby", "parfait", "shakshuka", "desayuno", "hotcake",
    ])
    static let drink = KeywordRule([
        "cocktail", "mocktail", "smoothie", "lemonade", "limeade", "sangria", "margarita", "mojito",
        "martini", "spritz", "eggnog", "iced tea", "hot chocolate", "hot cocoa", "latte", "milkshake",
        "agua fresca", "horchata", "punch", "bebida", "licuado", "coctel",
    ])
    static let snack = KeywordRule([
        "snack", "energy bites", "energy balls", "protein balls", "trail mix", "popcorn", "granola bar",
        "roasted chickpeas", "botana",
    ])
    static let bread = KeywordRule([
        "bread", "sourdough", "focaccia", "baguette", "brioche", "challah", "cornbread", "biscuit",
        "dinner rolls", "flatbread", "naan", "pretzel", "bolillo", "pan de", "bagel",
    ])
    static let notBread = KeywordRule(["bread pudding", "breadcrumbs", "bread crumbs", "breaded", "shortbread", "gingerbread", "pan de muerto"])
    static let dessertWords = KeywordRule([
        "cake", "cupcake", "cookie", "brownie", "blondie", "cheesecake", "pudding", "tart", "cobbler",
        "crumble", "fudge", "ice cream", "sorbet", "gelato", "tiramisu", "panna cotta", "mousse", "flan",
        "macaron", "truffle", "pie", "cannoli", "churro", "postre", "pastel",
    ])

    /// Savory dishes whose names contain a dessert word.
    static let savoryDessertLookalikes = [
        "pot pie", "shepherd s pie", "shepherds pie", "cottage pie", "tamale pie", "meat pie", "pizza pie",
        "tortilla pie", "crab cake", "crab cakes", "fish cake", "fish cakes", "potato cake", "potato cakes",
        "rice cake", "rice cakes", "salmon cakes", "corn cakes", "yorkshire pudding", "corn pudding",
        "blood pudding", "black pudding", "savory tart", "tomato tart", "onion tart", "cheese tart",
    ]

    // Cuisine
    static let cuisineNames: [(AutoTag, KeywordRule)] = [
        (.italian, KeywordRule(["italian", "italiana", "italiano", "tuscan", "sicilian", "neapolitan", "roman style"])),
        (.mexican, KeywordRule(["mexican", "mexicana", "mexicano", "tex mex", "oaxacan", "yucatan"])),
        (.chinese, KeywordRule(["chinese", "szechuan", "sichuan", "cantonese", "hunan", "china"])),
        (.japanese, KeywordRule(["japanese", "japonesa", "japones"])),
        (.korean, KeywordRule(["korean", "coreana", "coreano"])),
        (.thai, KeywordRule(["thai", "tailandesa", "tailandes"])),
        (.vietnamese, KeywordRule(["vietnamese", "vietnamita"])),
        (.indian, KeywordRule(["indian", "india", "punjabi", "goan", "south indian"])),
        (.french, KeywordRule(["french", "francesa", "frances", "provencal", "parisian"])),
        (.mediterranean, KeywordRule(["mediterranean", "mediterranea", "mediterraneo", "greek", "griega", "griego"])),
        (.middleEastern, KeywordRule(["middle eastern", "lebanese", "persian", "moroccan", "turkish", "israeli", "syrian", "libanesa", "marroqui"])),
        (.cajun, KeywordRule(["cajun", "creole", "louisiana", "new orleans", "nola"])),
    ]
    static let cuisineDishes: [(AutoTag, KeywordRule)] = [
        (.italian, KeywordRule([
            "pasta", "spaghetti", "lasagna", "lasagne", "risotto", "pizza", "gnocchi", "carbonara", "bolognese",
            "marinara", "pesto", "parmigiana", "fettuccine", "fettuccini", "alfredo", "penne", "ravioli", "tortellini",
            "linguine", "rigatoni", "bruschetta", "focaccia", "tiramisu", "cacciatore", "piccata", "marsala",
            "minestrone", "ziti", "osso buco", "panna cotta", "arancini", "caprese", "calzone", "stromboli",
            "cannoli", "pappardelle", "orecchiette", "bucatini", "cacio e pepe", "saltimbocca", "polenta", "frittata",
        ])),
        (.mexican, KeywordRule([
            "taco", "enchilada", "burrito", "quesadilla", "fajita", "tamale", "tamal", "tamales", "tostada", "carnitas",
            "chilaquiles", "pozole", "posole", "mole", "guacamole", "elote", "churro", "carne asada", "al pastor",
            "birria", "nachos", "queso fundido", "barbacoa", "sopes", "horchata", "tortilla soup", "huevos rancheros",
            "chile relleno", "chiles rellenos", "salsa verde", "pico de gallo", "flautas", "taquitos", "menudo",
        ])),
        (.chinese, KeywordRule([
            "lo mein", "chow mein", "fried rice", "kung pao", "general tso", "orange chicken", "mapo", "wonton",
            "dim sum", "char siu", "egg roll", "sweet and sour", "moo shu", "potsticker", "bao", "dan dan",
            "chow fun", "egg foo young", "hot and sour soup", "sesame chicken", "mongolian beef", "beef and broccoli",
        ])),
        (.japanese, KeywordRule([
            "sushi", "teriyaki", "ramen", "udon", "soba", "tempura", "katsu", "miso soup", "yakitori", "donburi",
            "onigiri", "gyoza", "tonkatsu", "sukiyaki", "okonomiyaki", "matcha", "karaage", "yakisoba", "poke",
        ])),
        (.korean, KeywordRule([
            "bibimbap", "bulgogi", "kimchi", "japchae", "galbi", "kalbi", "tteokbokki", "korean bbq", "gochujang",
            "kimbap", "sundubu",
        ])),
        (.thai, KeywordRule([
            "pad thai", "tom yum", "tom kha", "green curry", "red curry", "yellow curry", "massaman", "panang",
            "larb", "pad see ew", "drunken noodles", "pad kra pao", "khao soi",
        ])),
        (.vietnamese, KeywordRule(["pho", "banh mi", "bun cha", "bun bo", "vermicelli bowl", "goi cuon"])),
        (.indian, KeywordRule([
            "tikka", "masala", "tandoori", "biryani", "korma", "vindaloo", "dal", "dahl", "daal", "naan", "samosa",
            "paneer", "chana", "saag", "aloo", "pakora", "butter chicken", "rogan josh", "raita", "dosa",
            "chapati", "paratha", "khichdi", "palak",
        ])),
        (.french, KeywordRule([
            "coq au vin", "ratatouille", "bouillabaisse", "quiche", "croissant", "crepe", "souffle", "bourguignon",
            "cassoulet", "au gratin", "gratin dauphinois", "croque monsieur", "croque madame", "nicoise",
            "madeleine", "creme brulee", "beurre blanc", "tarte tatin", "gougeres", "french onion soup", "vichyssoise",
            "steak frites", "clafoutis", "profiterole", "blanquette",
        ])),
        (.mediterranean, KeywordRule([
            "gyro", "souvlaki", "tzatziki", "moussaka", "spanakopita", "greek salad", "horiatiki", "pastitsio",
            "avgolemono", "dolmades", "baklava",
        ])),
        (.middleEastern, KeywordRule([
            "shawarma", "falafel", "hummus", "tabbouleh", "tabouli", "shakshuka", "baba ganoush", "fattoush",
            "kofta", "kefta", "tagine", "mujadara", "manakish", "labneh", "kibbeh", "zaatar",
        ])),
        (.cajun, KeywordRule([
            "gumbo", "jambalaya", "etouffee", "po boy", "dirty rice", "red beans and rice", "beignet", "blackened",
            "crawfish boil", "muffuletta", "boudin",
        ])),
    ]
    static let cuisineIngredients: [(AutoTag, KeywordRule)] = [
        (.indian, KeywordRule(["garam masala", "paneer", "curry leaves", "asafoetida", "tandoori masala", "chaat masala"])),
        (.korean, KeywordRule(["gochujang", "gochugaru", "kimchi"])),
        (.japanese, KeywordRule(["mirin", "dashi", "bonito flakes", "furikake"])),
        (.thai, KeywordRule(["thai curry paste", "red curry paste", "green curry paste", "kaffir lime", "makrut lime", "thai basil", "galangal"])),
        (.chinese, KeywordRule(["shaoxing", "hoisin", "chinese five spice", "five spice", "doubanjiang", "black bean sauce", "oyster sauce"])),
        (.middleEastern, KeywordRule(["zaatar", "sumac", "tahini", "pomegranate molasses", "harissa", "ras el hanout"])),
        (.cajun, KeywordRule(["andouille", "cajun seasoning", "creole seasoning", "file powder"])),
    ]
    static let tortilla = KeywordRule(["tortilla", "corn tortillas", "flour tortillas"])
    static let mexicanSpice = KeywordRule(["cumin", "chipotle", "jalapeno", "ancho", "guajillo", "cotija", "queso fresco", "enchilada sauce", "taco seasoning", "salsa"])

    // Protein (checked in this order; earlier wins in a title)
    static let proteins: [(AutoTag, KeywordRule)] = [
        (.turkey, KeywordRule(["turkey", "pavo"])),
        (.chicken, KeywordRule(["chicken", "pollo", "cornish hen", "chicken thigh", "chicken breast"])),
        (.lamb, KeywordRule(["lamb", "mutton", "cordero", "borrego"])),
        (.seafood, KeywordRule([
            "fish", "salmon", "tuna", "cod", "halibut", "tilapia", "trout", "mahi mahi", "snapper", "sea bass",
            "swordfish", "catfish", "haddock", "shrimp", "prawn", "scallop", "crab", "lobster", "clam", "mussel",
            "oyster", "squid", "calamari", "octopus", "sardine", "seafood", "crawfish", "pescado", "camaron",
            "camarones", "mariscos", "salmon", "atun", "pulpo",
        ])),
        (.beef, KeywordRule([
            "beef", "steak", "brisket", "short rib", "sirloin", "ribeye", "rib eye", "chuck roast", "flank steak",
            "skirt steak", "filet mignon", "pot roast", "hamburger", "burger", "meatball", "meatloaf", "carne asada",
            "barbacoa", "birria", "bulgogi", "res", "carne de res", "bistec", "veal", "oxtail", "prime rib",
        ])),
        (.pork, KeywordRule([
            "pork", "bacon", "ham", "prosciutto", "pancetta", "sausage", "chorizo", "carnitas", "al pastor",
            "pulled pork", "pork chop", "pork tenderloin", "cerdo", "puerco", "tocino", "jamon", "chicharron",
            "guanciale", "salami", "pepperoni", "kielbasa", "spare ribs", "baby back ribs", "bratwurst", "porchetta",
        ])),
    ]
    /// Plant-based stand-ins, so "vegan chicken" or "Beyond burger" isn't meat.
    static let meatFreePhrases: [String] = {
        var phrases = ["veggie burger", "black bean burger", "bean burger", "impossible burger", "beyond burger",
                       "eggplant", "mushroom bacon", "coconut bacon", "chicken of the woods", "hen of the woods"]
        for modifier in ["vegan", "plant based", "meatless", "veggie", "vegetarian", "beyond", "impossible", "faux", "mock", "imitation", "soy"] {
            for meat in ["chicken", "beef", "sausage", "sausages", "bacon", "burger", "burgers", "meatballs", "meatball", "ground", "ham", "turkey", "chorizo", "crumbles", "pepperoni", "fish", "shrimp"] {
                phrases.append("\(modifier) \(meat)")
            }
        }
        phrases += ["chicken flavored bouillon", "no chicken broth", "not chicken"]
        return phrases
    }()
    /// Words that look like a protein but aren't one.
    static let notMeatPhrases = [
        "fish sauce", "oyster sauce", "oyster mushroom", "oyster mushrooms", "oyster crackers", "crab apple",
        "hamburger bun", "hamburger buns", "burger bun", "burger buns", "turkey baster", "steak sauce", "steak seasoning",
        "chicken seasoning", "poultry seasoning", "ham hock seasoning",
    ] + meatFreePhrases
    /// Meat that only flavors a dish (or a broth), never "the" protein.
    static let minorMeatPhrases = [
        "chicken broth", "chicken stock", "chicken bouillon", "beef broth", "beef stock", "beef bouillon",
        "bone broth", "turkey stock", "turkey broth", "fish stock", "seafood stock", "anchovy", "anchovies",
        "anchovy paste", "bacon grease", "bacon fat", "bacon drippings", "worcestershire", "consome", "caldo de pollo",
    ]
    /// Anything that makes a dish not vegetarian.
    static let meat = KeywordRule(
        proteins.flatMap { $0.1.needles.map { $0.trimmingCharacters(in: .whitespaces) } }
        + ["anchovy", "anchovies", "fish sauce", "oyster sauce", "gelatin", "gelatine", "lard", "suet", "duck",
           "goose", "venison", "bison", "rabbit", "quail", "pheasant", "liver", "foie gras", "bone broth",
           "worcestershire", "bouillon", "drippings", "caldo de pollo", "consome", "carne", "meat"]
    )
    static let dairyFreePhrases: [String] = {
        var phrases = ["peanut butter", "almond butter", "cashew butter", "nut butter", "sunflower butter", "seed butter",
                       "cocoa butter", "apple butter", "shea butter", "butternut", "butternut squash", "butter beans",
                       "butter bean", "butter lettuce", "coconut milk", "coconut cream", "almond milk", "oat milk",
                       "soy milk", "rice milk", "cashew milk", "coconut yogurt", "cream of tartar", "egg free",
                       "eggless", "dairy free", "non dairy", "nondairy", "nutritional yeast", "flax egg", "chia egg",
                       "egg replacer", "milk chocolate free", "plant milk", "coconut butter", "cream of coconut"]
        for modifier in ["vegan", "plant based", "dairy free", "non dairy"] {
            for product in ["butter", "cheese", "cream", "cream cheese", "milk", "yogurt", "mayo", "mayonnaise", "parmesan", "mozzarella", "sour cream", "feta", "cheddar"] {
                phrases.append("\(modifier) \(product)")
            }
        }
        return phrases
    }()
    static let animalProducts = KeywordRule([
        "egg", "egg yolk", "egg white", "milk", "butter", "buttermilk", "cheese", "parmesan", "parmigiano",
        "mozzarella", "cheddar", "feta", "ricotta", "mascarpone", "gruyere", "pecorino", "gouda", "brie",
        "goat cheese", "cotija", "queso", "cream", "heavy cream", "sour cream", "half and half", "creme fraiche",
        "yogurt", "greek yogurt", "ghee", "honey", "mayonnaise", "mayo", "whey", "condensed milk",
        "evaporated milk", "ice cream", "paneer", "labneh", "huevo", "huevos", "leche", "mantequilla", "queso",
        "crema", "miel", "aioli", "custard",
    ])
    static let veganWords = KeywordRule(["vegan", "vegana", "vegano", "plant based"])
    static let vegetarianWords = KeywordRule(["vegetarian", "vegetariana", "vegetariano", "meatless", "veggie", "sin carne"])

    // Method
    static let slowCooker = KeywordRule(["slow cooker", "slow cook", "slow cooked", "crockpot", "crock pot", "olla de coccion lenta", "olla lenta"])
    static let pressureCooker = KeywordRule(["instant pot", "instantpot", "instapot", "pressure cooker", "pressure cook", "pressure cooked", "olla de presion", "olla a presion", "olla express"])
    static let airFryer = KeywordRule(["air fryer", "air fry", "air fried", "airfryer", "freidora de aire"])
    static let grillTitle = KeywordRule(["grill", "grilled", "grilling", "on the grill", "bbq", "barbecue", "barbecued", "a la parrilla", "asada", "kebab", "skewers"])
    static let grillSteps = KeywordRule(["preheat grill", "preheat the grill", "heat grill", "heat the grill", "on the grill", "grill grates", "outdoor grill", "charcoal grill", "gas grill", "grill over"])
    static let notGrill = KeywordRule(["grilled cheese", "grill pan", "bbq sauce", "barbecue sauce", "bbq seasoning"])
    static let onePot = KeywordRule(["one pot", "one pan", "one skillet", "one dish", "una olla", "un solo sarten"])
    static let sheetPan = KeywordRule(["sheet pan", "sheetpan", "traybake", "tray bake"])

    // Occasion
    static let holiday = KeywordRule([
        "thanksgiving", "friendsgiving", "christmas", "xmas", "easter", "hanukkah", "chanukah", "passover",
        "halloween", "new years", "new year s", "fourth of july", "4th of july", "independence day", "valentine",
        "valentines", "st patrick s", "diwali", "lunar new year", "eid", "navidad", "navideno", "navidena",
        "accion de gracias", "pascua", "dia de muertos", "ano nuevo", "holiday",
    ])

    /// "15-Minute Pasta", "30 minute chicken" → 15 / 30.
    static func statedMinutes(in title: String) -> Int? {
        let lower = title.lowercased()
        guard let regex = try? NSRegularExpression(pattern: #"(\d{1,3})\s*[- ]?\s*(minute|min|minuto)s?\b"#) else { return nil }
        let range = NSRange(lower.startIndex..., in: lower)
        guard let match = regex.firstMatch(in: lower, range: range),
              let numberRange = Range(match.range(at: 1), in: lower) else { return nil }
        return Int(lower[numberRange])
    }
}
