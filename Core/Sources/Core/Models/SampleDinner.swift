import Foundation
import SwiftData

/// The two built-in recipes behind "Try a sample dinner" on the empty
/// Library: a main and a side that share a 425°F oven, each with one long
/// hands-off (passive) timer, so Cook Together has something real to
/// weave into one timeline within a minute of installing.
///
/// Sample recipes are flagged `Recipe.isSample`, don't count toward the free
/// 15-recipe cap (`FreeTier.countedRecipeCount`), are left out of backups,
/// and are removed with `removeAll(in:)`. Two dishes also sit exactly at the
/// free Cook Together limit (`CookPlanLimits.freeDishLimit`).
public enum SampleDinner {
    public struct Dish: Sendable {
        public let key: String          // stable id
        public let title: String
        public let summary: String
        public let course: RecipeCourse
        public let servings: Int
        public let prepMinutes: Int
        public let cookMinutes: Int
        public let tags: [String]
        public let ingredients: [String]
        public let steps: [String]
    }

    public static let dishes: [Dish] = [
        Dish(
            key: "salmon",
            title: "Lemon Garlic Sheet-Pan Salmon",
            summary: "Salmon fillets roasted on one pan with garlic, lemon and parsley.",
            course: .main, servings: 4, prepMinutes: 10, cookMinutes: 12,
            tags: ["Seafood", "Quick"],
            ingredients: [
                "4 salmon fillets",
                "2 tbsp olive oil",
                "3 cloves garlic, minced",
                "1 lemon, zested and cut into wedges",
                "1/2 tsp kosher salt",
                "2 tbsp chopped fresh parsley",
            ],
            steps: [
                "Heat the oven to 425°F and line a sheet pan with parchment.",
                "Stir together the olive oil, garlic, lemon zest, and salt.",
                "Pat the salmon dry, set it on the pan, and spoon the garlic oil over the top.",
                "Roast for 12 minutes, until the salmon flakes easily with a fork.",
                "Sprinkle with parsley and serve with lemon wedges.",
            ]
        ),
        Dish(
            key: "potatoes",
            title: "Rosemary Roasted Baby Potatoes",
            summary: "Crisp-edged baby potatoes with rosemary, roasted at the same oven temperature as the salmon.",
            course: .side, servings: 4, prepMinutes: 10, cookMinutes: 30,
            tags: ["Vegetarian"],
            ingredients: [
                "1.5 lb baby potatoes, halved",
                "2 tbsp olive oil",
                "1 tbsp chopped fresh rosemary",
                "3/4 tsp kosher salt",
                "1/2 tsp black pepper",
            ],
            steps: [
                "Heat the oven to 425°F.",
                "Toss the potatoes with the olive oil, rosemary, salt, and pepper on a sheet pan, cut side down.",
                "Roast for 30 minutes, stirring once halfway, until golden and crisp at the edges.",
                "Taste, add a pinch more salt if needed, and serve hot.",
            ]
        ),
    ]

    /// A built-in menu: the original weeknight sample dinner (`dinner`) or
    /// the Thanksgiving practice run (`thanksgiving`, 2.3.0). The raw value
    /// is the deep-link path: `cleaver://sample/<rawValue>`.
    public enum Menu: String, CaseIterable, Sendable, Identifiable {
        case dinner
        case thanksgiving
        public var id: String { rawValue }
        public var dishes: [Dish] {
            switch self {
            case .dinner: SampleDinner.dishes
            case .thanksgiving: SampleDinner.thanksgivingDishes
            }
        }
        public var title: String {
            switch self {
            case .dinner: "Sample Dinner"
            case .thanksgiving: "Thanksgiving Dinner"
            }
        }
        /// `cleaver://sample/dinner`, `cleaver://sample/thanksgiving`.
        public var deepLink: URL { URL(string: "cleaver://sample/\(rawValue)")! }
        /// The menu a `cleaver://sample/<name>` URL asks for, if any.
        public init?(url: URL) {
            guard url.scheme?.lowercased() == "cleaver", url.host?.lowercased() == "sample" else { return nil }
            let name = url.pathComponents.first { $0 != "/" }?.lowercased() ?? ""
            self.init(rawValue: name)
        }
    }

    /// Thanksgiving practice run (2.3.0): five dishes sharing one 350°F oven.
    /// The turkey is the longest dish, so Cook Together starts it first and
    /// fits the pie (baked and cooling), stuffing (in while the turkey
    /// rests) and the two stovetop sides around it. Our own recipes.
    public static let thanksgivingDishes: [Dish] = [
        Dish(
            key: "turkey",
            title: "Herb Butter Roast Turkey",
            summary: "A 12 to 14 lb turkey rubbed with sage and thyme butter and roasted at 350°F, then rested before carving.",
            course: .main, servings: 10, prepMinutes: 20, cookMinutes: 195,
            tags: ["Thanksgiving"],
            ingredients: [
                "1 whole turkey (12 to 14 lb), thawed, neck and giblets removed",
                "1/2 cup unsalted butter, softened",
                "2 tbsp chopped fresh sage",
                "1 tbsp chopped fresh thyme",
                "4 cloves garlic, minced",
                "1 tbsp kosher salt",
                "1 tsp black pepper",
                "1 onion, quartered",
                "1 lemon, halved",
                "2 cups chicken broth",
            ],
            steps: [
                "Take the turkey out of the fridge, remove the neck and giblets, and pat it very dry inside and out.",
                "Let the turkey stand for 1 hour at room temperature so it roasts evenly.",
                "Heat the oven to 350°F with a rack in the lowest position.",
                "Mix the butter with the sage, thyme, garlic, salt, and pepper. Rub it under and over the skin, and tuck the onion and lemon into the cavity.",
                "Set the turkey on a rack in a roasting pan, pour the broth into the pan, and roast for 2 hours 45 minutes, until a thermometer in the thickest part of the thigh reads 165°F. Baste with the pan juices now and then.",
                "Move the turkey to a board, tent it loosely with foil, and let it rest for 30 minutes before carving.",
                "Carve the turkey and serve with the pan juices.",
            ]
        ),
        Dish(
            key: "stuffing",
            title: "Classic Sage Stuffing",
            summary: "Bread stuffing with onion, celery and sage, baked in its own dish while the turkey rests.",
            course: .side, servings: 10, prepMinutes: 25, cookMinutes: 45,
            tags: ["Thanksgiving", "Vegetarian"],
            ingredients: [
                "1 lb sturdy white bread, cut into 3/4-inch cubes and dried overnight",
                "1/2 cup unsalted butter",
                "1 large onion, diced",
                "3 stalks celery, diced",
                "1 tbsp chopped fresh sage",
                "2 tsp chopped fresh thyme",
                "1 tsp kosher salt",
                "1/2 tsp black pepper",
                "2 large eggs",
                "2 1/2 cups vegetable broth",
                "1/4 cup chopped fresh parsley",
            ],
            steps: [
                "Butter a 9x13-inch baking dish. The oven is already at 350°F for the turkey.",
                "Melt the butter in a large skillet and cook the onion and celery for 8 minutes, until soft.",
                "Stir in the sage, thyme, salt, and pepper, then toss with the bread cubes and parsley in a large bowl.",
                "Whisk the eggs into the broth, pour it over the bread, and toss until evenly moistened. Spread it in the baking dish.",
                "Cover with foil and bake for 30 minutes.",
                "Uncover and bake for 15 minutes more, until golden and crisp on top.",
            ]
        ),
        Dish(
            key: "mashed",
            title: "Creamy Mashed Potatoes",
            summary: "Yukon Gold potatoes mashed with warm milk and butter.",
            course: .side, servings: 10, prepMinutes: 15, cookMinutes: 25,
            tags: ["Thanksgiving", "Vegetarian"],
            ingredients: [
                "4 lb Yukon Gold potatoes",
                "1 tbsp kosher salt, plus more to taste",
                "1 cup whole milk",
                "1/2 cup unsalted butter",
                "1/2 tsp black pepper",
            ],
            steps: [
                "Peel the potatoes and cut them into 2-inch chunks.",
                "Put the potatoes in a large pot, cover with cold water by an inch, add the salt, and bring to a boil, about 10 minutes.",
                "Boil gently for 15 minutes, until a knife slides in easily.",
                "Meanwhile, warm the milk and butter in a small saucepan until the butter melts, about 3 minutes.",
                "Drain the potatoes well, return them to the pot, and mash with the warm milk and butter. Season with salt and pepper and serve.",
            ]
        ),
        Dish(
            key: "greenbeans",
            title: "Lemony Green Beans with Almonds",
            summary: "Crisp-tender green beans tossed with shallot, garlic, lemon and toasted almonds.",
            course: .side, servings: 10, prepMinutes: 10, cookMinutes: 20,
            tags: ["Thanksgiving", "Vegetarian", "Quick"],
            ingredients: [
                "2 lb green beans",
                "3 tbsp unsalted butter",
                "1 shallot, thinly sliced",
                "2 cloves garlic, minced",
                "1 lemon, zested",
                "1/2 tsp kosher salt",
                "1/3 cup sliced almonds, toasted",
            ],
            steps: [
                "Bring a large pot of salted water to a boil, about 10 minutes.",
                "Trim the stem ends of the green beans.",
                "Boil the beans for 4 minutes, until bright green and crisp-tender, then drain.",
                "Melt the butter in a large skillet, add the shallot and garlic, and cook for 2 minutes.",
                "Add the beans and toss for 2 to 3 minutes until hot. Season with the lemon zest and salt, and top with the almonds.",
            ]
        ),
        Dish(
            key: "pie",
            title: "Pumpkin Pie",
            summary: "Spiced pumpkin custard pie, baked in the same 350°F oven and cooled so it slices cleanly.",
            course: .dessert, servings: 8, prepMinutes: 15, cookMinutes: 60,
            tags: ["Thanksgiving"],
            ingredients: [
                "1 unbaked 9-inch pie crust",
                "1 can (15 oz) pumpkin purée",
                "3/4 cup packed brown sugar",
                "2 large eggs",
                "1 can (12 oz) evaporated milk",
                "1 1/2 tsp ground cinnamon",
                "1/2 tsp ground ginger",
                "1/4 tsp ground nutmeg",
                "1/8 tsp ground cloves",
                "1/2 tsp kosher salt",
                "Whipped cream, for serving",
            ],
            steps: [
                "Heat the oven to 350°F and fit the crust into a 9-inch pie plate.",
                "Whisk the pumpkin, brown sugar, eggs, evaporated milk, spices, and salt until smooth.",
                "Pour the filling into the crust and bake for 60 minutes, until the edges are set and the center barely jiggles.",
                "Let the pie cool on a rack for 2 hours so the filling sets.",
                "Slice and serve with whipped cream.",
            ]
        ),
    ]

    /// Every built-in sample dish, all menus.
    public static var allDishes: [Dish] { dishes + thanksgivingDishes }

    /// Language the sample text is written in when seeded (L10N-ES). The
    /// dishes, ids, quantities and timers are the same either way.
    public enum Language: Sendable, Equatable {
        case english, spanish
    }

    /// Every title a copy of `dish` may carry (English, Spanish), so an
    /// older or other-language copy is still recognised and never duplicated.
    public static func titles(for dish: Dish) -> [String] {
        [dish.title] + (SampleDinnerSpanish.dish(forKey: dish.key).map { [$0.title] } ?? [])
    }

    /// Whether `recipe` is a copy of `dish`: same stable id, or (older
    /// copies) one of the dish's titles.
    public static func isCopy(_ recipe: Recipe, of dish: Dish) -> Bool {
        recipe.id == stableID(for: dish) || titles(for: dish).contains(recipe.title)
    }

    /// Adds whichever sample recipes aren't in the library yet and returns
    /// both (new or already there), main first. Calling it again never makes
    /// duplicates. `photos` maps a dish `key` to JPEG data (optional; a
    /// dish without one simply has no photo).
    @discardableResult
    public static func seed(in context: ModelContext, photos: [String: Data] = [:]) throws -> [Recipe] {
        try seed(.dinner, in: context, photos: photos)
    }

    /// Same as `seed(in:photos:)` for any menu: adds the menu's missing
    /// dishes (found by stable id, or by title for older copies) and
    /// returns all of them in menu order. Never duplicates.
    @discardableResult
    public static func seed(
        _ menu: Menu, in context: ModelContext, photos: [String: Data] = [:], language: Language = .english
    ) throws -> [Recipe] {
        let existing = try samples(in: context)
        var result: [Recipe] = []
        for dish in menu.dishes {
            if let found = existing.first(where: { $0.id == stableID(for: dish) })
                ?? existing.first(where: { titles(for: dish).contains($0.title) }) {
                result.append(found)
                continue
            }
            let recipe = makeRecipe(dish, photo: photos[dish.key], language: language)
            context.insert(recipe)
            result.append(recipe)
        }
        try context.save()
        return result
    }

    /// Name of the bundled illustration for a dish (`sample-<key>.jpg`).
    public static func photoResourceName(for dish: Dish) -> String { "sample-\(dish.key)" }

    /// Swaps the photo on sample recipes already in the library for `photos`
    /// (dish `key` → JPEG), when it differs. Samples are ours, never the
    /// user's own recipes. Returns how many were changed.
    @discardableResult
    public static func refreshPhotos(in context: ModelContext, photos: [String: Data]) throws -> Int {
        let existing = try samples(in: context)
        var changed = 0
        for dish in allDishes {
            guard let data = photos[dish.key], let found = existing.first(where: { isCopy($0, of: dish) }),
                  found.heroImage != data else { continue }
            found.heroImage = data
            changed += 1
        }
        if changed > 0 { try context.save() }
        return changed
    }

    /// Every sample recipe currently in the library.
    public static func samples(in context: ModelContext) throws -> [Recipe] {
        try context.fetch(FetchDescriptor<Recipe>()).filter(\.isSampleRecipe)
    }

    /// Deletes all sample recipes (never anything else). Returns how many.
    @discardableResult
    public static func removeAll(in context: ModelContext) throws -> Int {
        let found = try samples(in: context)
        found.forEach(context.delete)
        try context.save()
        return found.count
    }

    /// A fixed `Recipe.id` per dish, the same on every device and every
    /// install, so iCloud sync can recognise two copies of the same sample
    /// (`SyncDeduper`). Derived from the dish key, never random.
    public static func stableID(for dish: Dish) -> UUID {
        switch dish.key {
        case "salmon": UUID(uuidString: "C1EA7E00-5A4D-4D00-8000-000000000001")!
        case "potatoes": UUID(uuidString: "C1EA7E00-5A4D-4D00-8000-000000000002")!
        // Thanksgiving (2.3.0)
        case "turkey": UUID(uuidString: "C1EA7E00-5A4D-4D00-8000-000000000101")!
        case "stuffing": UUID(uuidString: "C1EA7E00-5A4D-4D00-8000-000000000102")!
        case "mashed": UUID(uuidString: "C1EA7E00-5A4D-4D00-8000-000000000103")!
        case "greenbeans": UUID(uuidString: "C1EA7E00-5A4D-4D00-8000-000000000104")!
        case "pie": UUID(uuidString: "C1EA7E00-5A4D-4D00-8000-000000000105")!
        default: UUID(uuidString: "C1EA7E00-5A4D-4D00-8000-0000000000FF")!
        }
    }

    /// The dish a sample recipe came from: by stable id, or by title for
    /// samples saved before 2.2.0 (random ids).
    public static func dish(for recipe: Recipe) -> Dish? {
        guard recipe.isSampleRecipe else { return nil }
        return allDishes.first { stableID(for: $0) == recipe.id }
            ?? allDishes.first { titles(for: $0).contains(recipe.title) }
    }

    /// Builds the recipe for `dish`. Quantities, units, aisles and timers
    /// always come from the English lines (the parsers are English); with
    /// `.spanish` the title, summary, tags, ingredient lines and step text are
    /// swapped for `SampleDinnerSpanish`'s, so both plan the same way.
    static func makeRecipe(_ dish: Dish, photo: Data?, language: Language = .english) -> Recipe {
        let spanish = language == .spanish ? SampleDinnerSpanish.dish(forKey: dish.key) : nil
        let recipe = Recipe(
            id: stableID(for: dish),
            title: spanish?.title ?? dish.title,
            summary: spanish?.summary ?? dish.summary,
            sourceName: spanish == nil ? "Cleaver Kitchen sample" : SampleDinnerSpanish.sourceName,
            heroImage: photo,
            servings: dish.servings,
            prepMinutes: dish.prepMinutes,
            cookMinutes: dish.cookMinutes,
            tags: spanish?.tags ?? dish.tags,
            course: dish.course,
            isSample: true
        )
        let parser = IngredientParser()
        recipe.ingredients = dish.ingredients.enumerated().map { index, text in
            let draft = parser.parse(text, order: index)
            let es = spanish.flatMap { $0.ingredients.indices.contains(index) ? $0.ingredients[index] : nil }
            return Ingredient(
                order: draft.order,
                originalText: es?.line ?? draft.originalText,
                quantity: draft.quantity,
                unit: draft.unit,
                item: es?.item ?? draft.item,
                prep: es == nil ? draft.prep : es?.prep,
                note: es == nil ? draft.note : nil,
                aisle: AisleCategorizer.aisle(forItem: draft.item)
            )
        }
        recipe.steps = dish.steps.enumerated().map { index, text in
            let shown = spanish.flatMap { $0.steps.indices.contains(index) ? $0.steps[index] : nil } ?? text
            return Step(order: index, text: shown, timers: TimerExtractor().extractTimers(from: text))
        }
        return recipe
    }
}
