import Foundation
import Testing
@testable import Core

@Suite("StepIngredientMatcher")
struct StepIngredientMatcherTests {
    /// Parses lines the same way the app stores them (`Ingredient.item`).
    private func items(_ lines: [String]) -> [String] {
        let parser = IngredientParser()
        return lines.enumerated().map { parser.parse($0.element, order: $0.offset).item }
    }

    private func matched(_ step: String, _ lines: [String]) -> [String] {
        let names = items(lines)
        return StepIngredientMatcher.matchedIndices(stepText: step, ingredientNames: names).map { lines[$0] }
    }

    // MARK: - The rigatoni example (Tuscan Chicken Pasta, demo recipe)

    private let tuscanIngredients = [
        "12 oz rigatoni", "1 lb chicken breast, sliced", "3 cloves garlic, minced",
        "1/2 cup sun-dried tomatoes", "2 cups baby spinach", "1 cup heavy cream", "1/2 cup parmesan",
    ]
    private let tuscanSteps = [
        "Boil the rigatoni in salted water until al dente, 10 to 12 minutes.",
        "Season and sear the chicken until golden, about 6 minutes.",
        "Add garlic and sun-dried tomatoes; cook for 2 minutes.",
        "Stir in cream, spinach, and parmesan. Simmer for 5 minutes.",
        "Toss with pasta and serve with fresh parmesan.",
    ]

    @Test("Boil the rigatoni → only the rigatoni")
    func rigatoni() {
        #expect(matched(tuscanSteps[0], tuscanIngredients) == ["12 oz rigatoni"])
    }

    @Test("Every Tuscan Chicken Pasta step gets the right ingredients")
    func tuscanAllSteps() {
        let candidates = items(tuscanIngredients).map { StepIngredientMatcher.Candidate(name: $0) }
        let perStep = tuscanSteps.indices.map {
            StepIngredientMatcher.ingredientIndices(forStep: $0, steps: tuscanSteps, ingredients: candidates)
        }
        #expect(perStep == [[0], [1], [2, 3], [4, 5, 6], [6]])
    }

    // MARK: - Plurals

    @Test("Singular and plural forms match both ways")
    func plurals() {
        #expect(matched("Halve the potatoes.", ["2 lb baby potato"]) == ["2 lb baby potato"])
        #expect(matched("Dice the tomato.", ["3 tomatoes"]) == ["3 tomatoes"])
        #expect(matched("Rinse the anchovy.", ["4 anchovies"]) == ["4 anchovies"])
        #expect(matched("Tear the bay leaves.", ["1 bay leaf"]) == ["1 bay leaf"])
        #expect(matched("Add the eggs one at a time.", ["2 large eggs"]) == ["2 large eggs"])
        #expect(matched("Stir in the lentils.", ["1 cup dried lentils"]) == ["1 cup dried lentils"])
        #expect(matched("Peel the cloves of garlic.", ["6 garlic cloves"]) == ["6 garlic cloves"])
    }

    @Test("A plural fold never invents a match")
    func pluralNoFalseFriends() {
        #expect(matched("Slice the limes.", ["1 cup hummus"]).isEmpty)
        #expect(matched("Add the couscous.", ["1 cup couscous"]) == ["1 cup couscous"])
        #expect(matched("Simmer the stew.", ["1 tbsp molasses"]).isEmpty)
    }

    // MARK: - Multi-word names and head nouns

    @Test("Head noun and distinctive modifiers of multi-word names")
    func multiWord() {
        let lines = ["1 cup grated Parmesan cheese", "1 lb chicken breast", "1 yellow onion, diced"]
        #expect(matched("Sprinkle with parmesan.", lines) == ["1 cup grated Parmesan cheese"])
        #expect(matched("Top with the cheese.", lines) == ["1 cup grated Parmesan cheese"])
        #expect(matched("Sear the chicken.", lines) == ["1 lb chicken breast"])
        #expect(matched("Sear the chicken breasts.", lines) == ["1 lb chicken breast"])
        #expect(matched("Sweat the onion.", lines) == ["1 yellow onion, diced"])
    }

    @Test("Whole names win over shared words")
    func phraseConsumesSharedWords() {
        let lines = ["1 lb chicken breast", "2 cups chicken broth"]
        #expect(matched("Pour in the chicken broth.", lines) == ["2 cups chicken broth"])
        #expect(matched("Brown the chicken breast.", lines) == ["1 lb chicken breast"])
        #expect(matched("Add the broth.", lines) == ["2 cups chicken broth"])
        // Only the shared word: the first listed ingredient gets it.
        #expect(matched("Season the chicken.", lines) == ["1 lb chicken breast"])
        #expect(matched("Add the chicken and the broth.", lines) == lines)
    }

    @Test("Hyphenated and accented names")
    func hyphensAndAccents() {
        #expect(matched("Add the sun-dried tomatoes.", ["1/2 cup sun-dried tomatoes"]) == ["1/2 cup sun-dried tomatoes"])
        #expect(matched("Add the tomatoes.", ["1/2 cup sun-dried tomatoes"]) == ["1/2 cup sun-dried tomatoes"])
        #expect(matched("Seed the jalapeno.", ["1 jalapeño"]) == ["1 jalapeño"])
        #expect(matched("Drizzle with extra-virgin olive oil.", ["3 tbsp extra-virgin olive oil"]) == ["3 tbsp extra-virgin olive oil"])
    }

    @Test("Weak heads need a supporting word")
    func weakHeads() {
        let lines = ["2 tbsp soy sauce", "1 tsp garlic powder", "1 lemon, juiced", "zest of 1 lemon"]
        #expect(matched("Spoon the sauce over the fish.", lines).isEmpty)
        #expect(matched("Whisk in the soy sauce.", lines) == ["2 tbsp soy sauce"])
        #expect(matched("Season with garlic powder.", lines) == ["1 tsp garlic powder"])
    }

    // MARK: - Quantities, units and common words

    @Test("Quantities, units and filler words never match")
    func commonWordsNeverMatch() {
        let lines = ["1 cup fresh basil", "2 tbsp chopped fresh parsley", "1 large egg", "1 package frozen peas"]
        #expect(matched("Measure 1 cup of the cooking liquid.", lines).isEmpty)
        #expect(matched("Use fresh, large, chopped pieces from the package.", lines).isEmpty)
        #expect(matched("Cook for 12 minutes, 2 tbsp at a time.", lines).isEmpty)
        #expect(matched("Garnish with basil.", lines) == ["1 cup fresh basil"])
    }

    // MARK: - Generic staples

    @Test("Salt, pepper, water and oil only match when named")
    func genericGuard() {
        let lines = [
            "1 red bell pepper, sliced", "1 tsp kosher salt", "1/2 tsp freshly ground black pepper",
            "1 tbsp sesame oil", "2 tbsp olive oil", "4 cups water", "4 oz pepper jack cheese", "1 can water chestnuts",
        ]
        #expect(matched("Season with salt and pepper.", lines)
            == ["1 tsp kosher salt", "1/2 tsp freshly ground black pepper"])
        #expect(matched("Boil the pasta in salted water.", lines) == ["4 cups water"])
        #expect(matched("Heat the oil in a skillet.", lines) == ["2 tbsp olive oil"])
        #expect(matched("Finish with a drizzle of sesame oil.", lines) == ["1 tbsp sesame oil"])
        #expect(matched("Slice the bell pepper.", lines) == ["1 red bell pepper, sliced"])
        #expect(matched("Melt the cheese on top.", lines) == ["4 oz pepper jack cheese"])
        #expect(matched("Drain the chestnuts.", lines) == ["1 can water chestnuts"])
        #expect(matched("Bake until golden.", lines).isEmpty)
    }

    @Test("A combined 'salt and pepper' line matches either word")
    func combinedStapleLine() {
        let lines = ["Salt and pepper, to taste", "1 lb ground beef"]
        #expect(matched("Season the beef with salt.", lines) == lines)
        #expect(matched("Brown the beef.", lines) == ["1 lb ground beef"])
    }

    // MARK: - Fallback and explicit tags

    @Test("No match → empty result (callers show the full list as 'Ingredients')")
    func noMatchFallback() {
        let candidates = items(tuscanIngredients).map { StepIngredientMatcher.Candidate(name: $0) }
        let steps = ["Heat the oven to 425°F.", "Let it rest for 5 minutes."]
        #expect(StepIngredientMatcher.ingredientIndices(forStep: 0, steps: steps, ingredients: candidates).isEmpty)
        #expect(StepIngredientMatcher.ingredientIndices(forStep: 1, steps: steps, ingredients: candidates).isEmpty)
        #expect(StepIngredientMatcher.ingredientIndices(forStep: 7, steps: steps, ingredients: candidates).isEmpty)
        #expect(StepIngredientMatcher.ingredientIndices(forStep: 0, steps: steps, ingredients: []).isEmpty)
    }

    @Test("Explicit step tags are kept and override text matching for that ingredient")
    func explicitTags() {
        let steps = ["Boil the rigatoni.", "Make the sauce with the cream.", "Serve."]
        let candidates = [
            StepIngredientMatcher.Candidate(name: "rigatoni"),
            StepIngredientMatcher.Candidate(name: "heavy cream", explicitSteps: [2]),
        ]
        #expect(StepIngredientMatcher.stepIndices(steps: steps, ingredients: candidates) == [[0], [2]])
    }

    // MARK: - Demo and sample recipes

    @Test("Sample dinner dishes: every ingredient used somewhere, staples only where named")
    func sampleDinner() {
        for dish in SampleDinner.dishes {
            let names = items(dish.ingredients)
            let candidates = names.map { StepIngredientMatcher.Candidate(name: $0) }
            let perIngredient = StepIngredientMatcher.stepIndices(steps: dish.steps, ingredients: candidates)
            for (index, steps) in perIngredient.enumerated() {
                #expect(!steps.isEmpty, "\(dish.key): '\(dish.ingredients[index])' is never matched")
                for step in steps {
                    print("SIM-MATCH \(dish.key) step \(step + 1): \(dish.ingredients[index])")
                }
            }
            // "Heat the oven" names nothing.
            #expect(StepIngredientMatcher.ingredientIndices(forStep: 0, steps: dish.steps, ingredients: candidates).isEmpty)
        }
    }

    @Test("Salmon sample: garlic oil step and lemon wedges")
    func salmonSample() throws {
        let dish = try #require(SampleDinner.dishes.first { $0.key == "salmon" })
        let names = items(dish.ingredients)
        let candidates = names.map { StepIngredientMatcher.Candidate(name: $0) }
        func step(_ index: Int) -> [String] {
            StepIngredientMatcher.ingredientIndices(forStep: index, steps: dish.steps, ingredients: candidates)
                .map { dish.ingredients[$0] }
        }
        #expect(step(1) == ["2 tbsp olive oil", "3 cloves garlic, minced", "1 lemon, zested and cut into wedges", "1/2 tsp kosher salt"])
        #expect(step(3) == ["4 salmon fillets"])
        #expect(step(4) == ["1 lemon, zested and cut into wedges", "2 tbsp chopped fresh parsley"])
    }

    // MARK: - Demo (screenshot) recipes, copied from ScreenshotSeedData

    private static let demoRecipes: [(String, [String], [String])] = [
        ("Tuscan Chicken Pasta",
         ["12 oz rigatoni", "1 lb chicken breast, sliced", "3 cloves garlic, minced", "1/2 cup sun-dried tomatoes",
          "2 cups baby spinach", "1 cup heavy cream", "1/2 cup parmesan"],
         ["Boil the rigatoni in salted water until al dente, 10 to 12 minutes.",
          "Season and sear the chicken until golden, about 6 minutes.",
          "Add garlic and sun-dried tomatoes; cook for 2 minutes.",
          "Stir in cream, spinach, and parmesan. Simmer for 5 minutes.",
          "Toss with pasta and serve with fresh parmesan."]),
        ("Maple Dijon Salmon",
         ["4 salmon fillets", "2 tbsp Dijon mustard", "2 tbsp maple syrup", "1 lemon", "1 tbsp olive oil", "1/2 tsp kosher salt"],
         ["Heat the oven to 425°F.", "Whisk Dijon, maple syrup, olive oil, and lemon juice.",
          "Brush salmon with glaze and roast for 12 to 15 minutes.", "Rest for 3 minutes, then finish with lemon."]),
        ("Crispy Herb Potatoes",
         ["2 lb baby potatoes", "3 tbsp olive oil", "2 sprigs rosemary", "4 cloves garlic", "flaky salt"],
         ["Halve the potatoes and toss with olive oil, garlic, and rosemary.",
          "Roast cut-side down for 30 minutes.", "Flip and roast for 10 minutes until crisp."]),
        ("Skillet Apple Crisp",
         ["5 apples, sliced", "1 tsp cinnamon", "3/4 cup rolled oats", "1/2 cup brown sugar", "6 tbsp butter"],
         ["Toss apples with cinnamon and brown sugar.", "Mix oats, flour, and butter into a crumbly topping.",
          "Bake at 375°F for 30 to 35 minutes until bubbling."]),
        ("Roasted Tomato Soup",
         ["2 lb roma tomatoes", "1 yellow onion, quartered", "4 cloves garlic", "2 cups vegetable broth",
          "1/2 cup heavy cream", "fresh basil"],
         ["Roast tomatoes, onion, and garlic at 400°F for 35 minutes.",
          "Blend with broth until smooth, then simmer for 10 minutes.",
          "Stir in cream and tear in basil just before serving."]),
        ("Chopped Garden Salad",
         ["1 head romaine, chopped", "1 cucumber, diced", "1 cup cherry tomatoes", "1/4 cup olive oil", "1 lemon", "fresh parsley"],
         ["Chop the vegetables and herbs.", "Whisk olive oil with lemon juice, salt, and pepper.",
          "Toss everything together just before serving."]),
    ]

    @Test("Demo recipes: per-step panels (empty = full-list fallback)")
    func demoRecipes() {
        var table: [String: [[String]]] = [:]
        for (title, lines, steps) in Self.demoRecipes {
            let candidates = items(lines).map { StepIngredientMatcher.Candidate(name: $0) }
            table[title] = steps.indices.map { step in
                StepIngredientMatcher.ingredientIndices(forStep: step, steps: steps, ingredients: candidates).map { lines[$0] }
            }
            for (step, used) in table[title]!.enumerated() {
                print("DEMO-MATCH \(title) | step \(step + 1): \(used.isEmpty ? "— (fallback: all, 'Ingredients')" : used.joined(separator: "; "))")
            }
        }
        #expect(table["Maple Dijon Salmon"] == [
            [], ["2 tbsp Dijon mustard", "2 tbsp maple syrup", "1 lemon", "1 tbsp olive oil"], ["4 salmon fillets"], ["1 lemon"],
        ])
        #expect(table["Crispy Herb Potatoes"] == [
            ["2 lb baby potatoes", "3 tbsp olive oil", "2 sprigs rosemary", "4 cloves garlic"], [], [],
        ])
        #expect(table["Skillet Apple Crisp"] == [
            ["5 apples, sliced", "1 tsp cinnamon", "1/2 cup brown sugar"], ["3/4 cup rolled oats", "6 tbsp butter"], [],
        ])
        #expect(table["Roasted Tomato Soup"] == [
            ["2 lb roma tomatoes", "1 yellow onion, quartered", "4 cloves garlic"], ["2 cups vegetable broth"],
            ["1/2 cup heavy cream", "fresh basil"],
        ])
        #expect(table["Chopped Garden Salad"] == [[], ["1/4 cup olive oil", "1 lemon"], []])
    }
}
