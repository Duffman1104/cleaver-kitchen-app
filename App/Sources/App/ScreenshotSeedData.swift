#if DEBUG
import Core
import SwiftData
import UIKit

/// Demo library used only when launched with `-UITestScreenshots`.
/// Always replaces existing store contents so App Store captures don't
/// keep leftover placeholder cards from a previous run.
enum ScreenshotSeedData {
    static func seedIfNeeded(in container: ModelContainer) {
        let context = ModelContext(container)
        wipe(context)

        let pasta = makeRecipe(
            asset: "pasta",
            title: "Tuscan Chicken Pasta",
            summary: "Creamy sun-dried tomato pasta with spinach and parmesan.",
            servings: 4, prep: 15, cook: 25,
            tags: ["Italian", "Weeknight"],
            course: .main, favorite: true, rating: 5, cooked: 8,
            createdAt: Date().addingTimeInterval(-3600),
            ingredients: [
                "12 oz rigatoni",
                "1 lb chicken breast, sliced",
                "3 cloves garlic, minced",
                "1/2 cup sun-dried tomatoes",
                "2 cups baby spinach",
                "1 cup heavy cream",
                "1/2 cup parmesan"
            ],
            steps: [
                "Boil the rigatoni in salted water until al dente, 10 to 12 minutes.",
                "Season and sear the chicken until golden, about 6 minutes.",
                "Add garlic and sun-dried tomatoes; cook for 2 minutes.",
                "Stir in cream, spinach, and parmesan. Simmer for 5 minutes.",
                "Toss with pasta and serve with fresh parmesan."
            ]
        )
        let salmon = makeRecipe(
            asset: "salmon",
            title: "Maple Dijon Salmon",
            summary: "A bright, caramelized salmon dinner ready in under 30 minutes.",
            servings: 4, prep: 10, cook: 18,
            tags: ["Healthy", "Quick"],
            course: .main, favorite: true, rating: 5, cooked: 5,
            createdAt: Date().addingTimeInterval(-7200),
            ingredients: [
                "4 salmon fillets",
                "2 tbsp Dijon mustard",
                "2 tbsp maple syrup",
                "1 lemon",
                "1 tbsp olive oil",
                "1/2 tsp kosher salt"
            ],
            steps: ProcessInfo.processInfo.arguments.contains("-UITestMakeAheadDemo") ? [
                "Whisk Dijon, maple syrup, olive oil, and lemon juice.",
                "Coat the salmon in half the glaze, cover, and marinate overnight in the fridge.",
                "Heat the oven to 425°F.",
                "Brush salmon with the remaining glaze and roast for 12 to 15 minutes.",
                "Rest for 3 minutes, then finish with lemon."
            ] : [
                "Heat the oven to 425°F.",
                "Whisk Dijon, maple syrup, olive oil, and lemon juice.",
                "Brush salmon with glaze and roast for 12 to 15 minutes.",
                "Rest for 3 minutes, then finish with lemon."
            ]
        )
        let potatoes = makeRecipe(
            asset: "potatoes",
            title: "Crispy Herb Potatoes",
            summary: "Golden roasted potatoes with rosemary, garlic, and flaky salt.",
            servings: 6, prep: 10, cook: 40,
            tags: ["Side", "Crowd Favorite"],
            course: .side, favorite: false, rating: 4, cooked: 11,
            createdAt: Date().addingTimeInterval(-10800),
            ingredients: [
                "2 lb baby potatoes",
                "3 tbsp olive oil",
                "2 sprigs rosemary",
                "4 cloves garlic",
                "flaky salt"
            ],
            steps: [
                "Halve the potatoes and toss with olive oil, garlic, and rosemary.",
                "Roast cut-side down for 30 minutes.",
                "Flip and roast for 10 minutes until crisp."
            ]
        )
        let dessert = makeRecipe(
            asset: "apple",
            title: "Skillet Apple Crisp",
            summary: "Warm cinnamon apples under a buttery oat topping.",
            servings: 6, prep: 15, cook: 35,
            tags: ["Dessert", "Cozy"],
            course: .dessert, favorite: true, rating: 5, cooked: 4,
            createdAt: Date().addingTimeInterval(-14400),
            ingredients: [
                "5 apples, sliced",
                "1 tsp cinnamon",
                "3/4 cup rolled oats",
                "1/2 cup brown sugar",
                "6 tbsp butter"
            ],
            steps: [
                "Toss apples with cinnamon and brown sugar.",
                "Mix oats, flour, and butter into a crumbly topping.",
                "Bake at 375°F for 30 to 35 minutes until bubbling."
            ]
        )
        let soup = makeRecipe(
            asset: "soup",
            title: "Roasted Tomato Soup",
            summary: "Slow-roasted tomatoes blended with garlic, basil, and cream.",
            servings: 4, prep: 15, cook: 45,
            tags: ["Soup", "Cozy"],
            course: .soup, favorite: true, rating: 4, cooked: 6,
            createdAt: Date().addingTimeInterval(-18000),
            ingredients: [
                "2 lb roma tomatoes",
                "1 yellow onion, quartered",
                "4 cloves garlic",
                "2 cups vegetable broth",
                "1/2 cup heavy cream",
                "fresh basil"
            ],
            steps: [
                "Roast tomatoes, onion, and garlic at 400°F for 35 minutes.",
                "Blend with broth until smooth, then simmer for 10 minutes.",
                "Stir in cream and tear in basil just before serving."
            ]
        )
        let salad = makeRecipe(
            asset: "salad",
            title: "Chopped Garden Salad",
            summary: "Crunchy vegetables, herbs, and a lemon vinaigrette.",
            servings: 4, prep: 20, cook: 0,
            tags: ["Salad", "Healthy"],
            course: .salad, favorite: false, rating: 4, cooked: 9,
            createdAt: Date().addingTimeInterval(-21600),
            ingredients: [
                "1 head romaine, chopped",
                "1 cucumber, diced",
                "1 cup cherry tomatoes",
                "1/4 cup olive oil",
                "1 lemon",
                "fresh parsley"
            ],
            steps: [
                "Chop the vegetables and herbs.",
                "Whisk olive oil with lemon juice, salt, and pepper.",
                "Toss everything together just before serving."
            ]
        )

        [pasta, salmon, potatoes, dessert, soup, salad].forEach(context.insert)

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        context.insert(MealPlanDay(date: today, items: [
            MealPlanItem(recipeID: soup.id, course: .soup),
            MealPlanItem(recipeID: pasta.id, course: .main),
            MealPlanItem(recipeID: potatoes.id, course: .side),
            MealPlanItem(recipeID: dessert.id, course: .dessert),
        ]))
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) {
            context.insert(MealPlanDay(date: tomorrow, items: [
                MealPlanItem(recipeID: salmon.id, course: .main),
                MealPlanItem(recipeID: salad.id, course: .salad),
            ]))
        }

        [
            ShoppingItem(item: "rigatoni", quantity: 12, unit: "oz", aisle: "Dry Goods", sourceRecipeIDs: [pasta.id]),
            ShoppingItem(item: "chicken breast", quantity: 1, unit: "lb", aisle: "Meat", sourceRecipeIDs: [pasta.id]),
            ShoppingItem(item: "baby spinach", quantity: 2, unit: "cup", aisle: "Produce", sourceRecipeIDs: [pasta.id]),
            ShoppingItem(item: "parmesan", quantity: 0.5, unit: "cup", aisle: "Dairy", sourceRecipeIDs: [pasta.id]),
            ShoppingItem(item: "heavy cream", quantity: 1.5, unit: "cup", aisle: "Dairy", sourceRecipeIDs: [pasta.id, soup.id]),
            ShoppingItem(item: "salmon fillets", quantity: 4, aisle: "Seafood", sourceRecipeIDs: [salmon.id]),
            ShoppingItem(item: "lemons", quantity: 2, aisle: "Produce", sourceRecipeIDs: [salmon.id, salad.id]),
            ShoppingItem(item: "baby potatoes", quantity: 2, unit: "lb", aisle: "Produce", sourceRecipeIDs: [potatoes.id]),
            ShoppingItem(item: "apples", quantity: 5, aisle: "Produce", isChecked: true, sourceRecipeIDs: [dessert.id]),
            ShoppingItem(item: "roma tomatoes", quantity: 2, unit: "lb", aisle: "Produce", sourceRecipeIDs: [soup.id]),
        ].forEach(context.insert)

        try? context.save()
    }

    /// Library-layout demo (`-UITestLibraryDemo`): a mixed bag of one- and
    /// two-line titles, photo and no-photo recipes, spread across the
    /// alphabet (plus a leading-article title and a digit title) so the
    /// grid alignment and A–Z grouping are easy to eyeball. `createdAt`
    /// is deliberately *not* alphabetical so "Recently added" differs.
    static func seedLibraryDemo(in container: ModelContainer) {
        let context = ModelContext(container)
        wipe(context)

        // (title, photo asset or nil, favorite, timesCooked, hours ago added)
        let demo: [(String, String?, Bool, Int, Double)] = [
            ("Apple Fritters", "apple", true, 3, 1),
            ("Applesauce", nil, false, 0, 2),
            ("Pico de Gallo", nil, false, 2, 3),
            ("Grilled Mexican Street Corn Salad", "salad", false, 0, 4),
            ("Slow Cooker Chicken and Rice", "pasta", true, 5, 5),
            ("Simple Macaroni and Cheese", nil, false, 0, 6),
            ("Banana Bread", nil, false, 4, 7),
            ("Baked Ziti with Italian Sausage", "pasta", false, 0, 8),
            ("The Best Chili", "soup", true, 7, 9),
            ("Crispy Herb Potatoes", "potatoes", false, 11, 10),
            ("Chocolate Chip Cookies", nil, false, 0, 11),
            ("Maple Dijon Salmon", "salmon", true, 5, 12),
            ("Roasted Tomato Soup", "soup", false, 6, 13),
            ("Skillet Apple Crisp", "apple", false, 0, 14),
            ("Lemon Bars", nil, false, 0, 15),
            ("7-Layer Dip", nil, false, 1, 16),
            ("Tuscan Chicken Pasta", "pasta", true, 8, 17),
            ("Zucchini Fritters", nil, false, 0, 18),
        ]
        for (title, asset, favorite, cooked, hoursAgo) in demo {
            context.insert(Recipe(
                title: title,
                heroImage: asset.flatMap(bundledHero(named:)),
                tags: [],
                isFavorite: favorite,
                timesCooked: cooked,
                createdAt: Date().addingTimeInterval(-hoursAgo * 3600)
            ))
        }
        try? context.save()
    }

    /// `-UITestFullFreeLibrary`: exactly `FreeTier.recipeLimit` plain recipes —
    /// a non-Pro user sitting right at the free cap.
    static func seedFullFreeLibrary(in container: ModelContainer) {
        let context = ModelContext(container)
        wipe(context)
        for index in 1...FreeTier.recipeLimit {
            context.insert(Recipe(
                title: "Cap Test Recipe \(index)",
                tags: [],
                createdAt: Date().addingTimeInterval(-Double(index) * 3600)
            ))
        }
        try? context.save()
    }

    /// `-UITestEmptyLibrary`: a clean slate (well under the free-tier cap)
    /// for import UI tests.
    static func seedEmptyLibrary(in container: ModelContainer) {
        wipe(ModelContext(container))
        // 2.3.1 shopping view choices start fresh too.
        UserDefaults.standard.removeObject(forKey: "shoppingStoreFilter")
        UserDefaults.standard.removeObject(forKey: "shoppingGrouping")
    }

    /// `-UITestRecipeShopping` (2.3.1): one recipe whose items are on the
    /// list in every flavour — recipe-only, recipe + Kroger, recipe + added
    /// by hand — plus a manual Kroger item and a legacy item with no origin.
    static func seedRecipeShopping(in container: ModelContainer) {
        let context = ModelContext(container)
        wipe(context)
        UserDefaults.standard.removeObject(forKey: "shoppingStoreFilter")
        UserDefaults.standard.removeObject(forKey: "shoppingGrouping")
        let recipe = Recipe(title: "Weeknight Rigatoni", servings: 4, course: .main)
        recipe.ingredients = [
            Ingredient(order: 0, originalText: "12 oz rigatoni", quantity: 12, unit: "oz", item: "rigatoni"),
            Ingredient(order: 1, originalText: "1/2 cup parmesan", quantity: 0.5, unit: "cup", item: "parmesan"),
            Ingredient(order: 2, originalText: "1 bunch basil", quantity: 1, item: "basil"),
        ]
        recipe.steps = [Step(order: 0, text: "Boil the rigatoni, toss with parmesan and basil.")]
        context.insert(recipe)
        let kroger = ShoppingStore(name: "Kroger", sortOrder: 0)
        context.insert(kroger)
        context.insert(ShoppingItem(item: "rigatoni", quantity: 12, unit: "oz", aisle: "Dry Goods", sourceRecipeIDs: [recipe.id]))
        context.insert(ShoppingItem(item: "parmesan", quantity: 0.5, unit: "cup", aisle: "Dairy", sourceRecipeIDs: [recipe.id], storeID: kroger.id))
        context.insert(ShoppingItem(item: "basil", quantity: 1, aisle: "Produce", sourceRecipeIDs: [recipe.id], isManual: true))
        context.insert(ShoppingItem(item: "paper towels", aisle: "Other", isManual: true, storeID: kroger.id))
        context.insert(ShoppingItem(item: "bananas", aisle: "Produce"))
        try? context.save()
    }

    private static func wipe(_ context: ModelContext) {
        for recipe in (try? context.fetch(FetchDescriptor<Recipe>())) ?? [] { context.delete(recipe) }
        for item in (try? context.fetch(FetchDescriptor<ShoppingItem>())) ?? [] { context.delete(item) }
        for day in (try? context.fetch(FetchDescriptor<MealPlanDay>())) ?? [] { context.delete(day) }
        for store in (try? context.fetch(FetchDescriptor<ShoppingStore>())) ?? [] { context.delete(store) }
        try? context.save()
    }

    private static func makeRecipe(
        asset: String,
        title: String,
        summary: String,
        servings: Int,
        prep: Int,
        cook: Int,
        tags: [String],
        course: RecipeCourse,
        favorite: Bool,
        rating: Int,
        cooked: Int,
        createdAt: Date,
        ingredients: [String],
        steps: [String]
    ) -> Recipe {
        let recipe = Recipe(
            title: title,
            summary: summary,
            sourceName: "Cleaver Kitchen",
            heroImage: bundledHero(named: asset),
            servings: servings,
            prepMinutes: prep,
            cookMinutes: cook == 0 ? nil : cook,
            tags: tags,
            course: course,
            isFavorite: favorite,
            timesCooked: cooked,
            createdAt: createdAt
        )
        recipe.rating = rating
        let parser = IngredientParser()
        recipe.ingredients = ingredients.enumerated().map { index, text in
            let draft = parser.parse(text, order: index)
            return Ingredient(
                order: draft.order,
                originalText: draft.originalText,
                quantity: draft.quantity,
                unit: draft.unit,
                item: draft.item,
                prep: draft.prep,
                note: draft.note,
                aisle: AisleCategorizer.aisle(forItem: draft.item)
            )
        }
        recipe.steps = steps.enumerated().map { index, text in
            Step(order: index, text: text, timers: TimerExtractor().extractTimers(from: text))
        }
        return recipe
    }

    private static func bundledHero(named name: String) -> Data? {
        // -UITestOwnedPhotosOnly: only images we own (the generated
        // sample-dinner illustrations in App/Resources/SampleDinner); every
        // other demo recipe shows the clean no-photo card.
        if ProcessInfo.processInfo.arguments.contains("-UITestOwnedPhotosOnly") {
            guard ["salmon", "potatoes"].contains(name),
                  let url = Bundle.main.url(forResource: "sample-\(name)", withExtension: "jpg") else { return nil }
            return try? Data(contentsOf: url)
        }
        let url = Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "ScreenshotHeroes")
            ?? Bundle.main.url(forResource: name, withExtension: "jpg")
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return data
    }
}
#endif
