import Foundation
import Testing
@testable import Core

/// Real blog pages with no Recipe JSON-LD, saved verbatim (fetched with the
/// app's iPhone Safari user agent) under Fixtures/HTML.
private func fixture(_ name: String) throws -> String {
    let dir = try #require(Bundle.module.url(forResource: "HTML", withExtension: nil))
    return try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)
}

private let pageChrome = [
    "Skip to content", "Menu", "Home", "PRIVACY POLICY", "CONTACT", "Pin", "Share", "Tweet", "Categories",
    "Leave a Comment", "Hi, I", "COPYRIGHT", "Recent Recipes", "Footer", "by Carol", "Full Recipe", "Prep Time",
]

@Suite("HTML fallback — recipesbycarol (the bad 2.1.4 import)")
struct CarolHTMLFallbackTests {
    let url = URL(string: "https://recipesbycarol.com/chinese-ground-beef-and-cabbage-stir-fry/")!

    @Test func pageHasNoRecipeJSONLD() throws {
        let html = try fixture("recipesbycarol-chinese-ground-beef-cabbage.html")
        #expect(throws: (any Error).self) { try JSONLDImporter().importHTML(html, sourceURL: url) }
    }

    @Test func extractsExactIngredientsAndSteps() throws {
        let draft = try #require(HTMLRecipeExtractor.extract(fromHTML: try fixture("recipesbycarol-chinese-ground-beef-cabbage.html"), sourceURL: url))
        #expect(draft.title == "Chinese Ground Beef and Cabbage Stir-Fry")
        #expect(draft.ingredients.map(\.originalText) == [
            "1 pound ground beef",
            "4 cups green cabbage, sliced",
            "1 cup shiitake mushrooms, sliced (or any preferred mushrooms)",
            "4 green onions, chopped (plus additional for garnish)",
            "2 cloves garlic, minced",
            "1 inch ginger, minced",
            "3 tablespoons soy sauce",
            "1 tablespoon oyster sauce (optional)",
            "1 tablespoon sesame oil",
            "1 tablespoon vegetable oil (for cooking)",
            "Salt and pepper to taste",
            "Cooked rice (for serving)",
        ])
        #expect(draft.steps.map(\.text) == [
            "Heat vegetable oil in a large skillet or wok over medium high heat.",
            "Add minced garlic and ginger, sautéing for about 30 seconds until fragrant.",
            "Add the ground beef, breaking it apart with a spatula. Cook for 5-7 minutes until browned.",
            "Stir in the sliced mushrooms and cook for another 3-4 minutes until softened.",
            "Add the cabbage and stir until it wilts, about 5-7 more minutes.",
            "Pour in soy sauce, oyster sauce (if using), and sesame oil. Stir well to combine. Season with salt and pepper to taste.",
            "Remove from heat and mix in chopped green onions.",
            "Serve hot over cooked rice, garnishing with extra green onions if desired.",
        ])
        #expect(draft.steps.map(\.order) == Array(0..<8))
    }

    @Test func introGoesToSummaryAndMetaIsParsed() throws {
        let draft = try #require(HTMLRecipeExtractor.extract(fromHTML: try fixture("recipesbycarol-chinese-ground-beef-cabbage.html"), sourceURL: url))
        let summary = try #require(draft.summary)
        #expect(summary.hasPrefix("This Chinese Ground Beef and Cabbage Stir-Fry is a perfect fusion"))
        #expect(summary.contains("Perfect for busy weeknights"))
        #expect(draft.prepMinutes == 10)
        #expect(draft.cookMinutes == 15)
        #expect(draft.totalMinutes == 25)
        #expect(draft.servings == 4)
        #expect(draft.sourceName == "recipesbycarol.com")
        #expect(draft.reviewNotices == nil)
    }

    @Test func noPageChromeAnywhere() throws {
        let draft = try #require(HTMLRecipeExtractor.extract(fromHTML: try fixture("recipesbycarol-chinese-ground-beef-cabbage.html"), sourceURL: url))
        let all = draft.steps.map(\.text) + draft.ingredients.map(\.originalText) + [draft.notes ?? ""]
        for junk in pageChrome {
            #expect(!all.contains { $0.hasPrefix(junk) || $0 == junk }, "page chrome leaked: \(junk)")
        }
    }

    @Test func thirtySecondsIsASecondsTimerNotZeroMinutes() throws {
        let draft = try #require(HTMLRecipeExtractor.extract(fromHTML: try fixture("recipesbycarol-chinese-ground-beef-cabbage.html"), sourceURL: url))
        let timer = try #require(draft.steps[1].timers.first)
        #expect(timer.seconds == 30)
        #expect(timer.durationLabel == "30 sec")
        #expect(draft.steps.flatMap(\.timers).allSatisfy { $0.seconds > 0 && !$0.durationLabel.hasPrefix("0 ") })
        #expect(draft.steps[2].timers.first?.durationLabel == "5-7 min")
    }

    @Test func visibleTextDropsNavFooterAndBio() throws {
        let text = HTMLRecipeExtractor.visibleText(fromHTML: try fixture("recipesbycarol-chinese-ground-beef-cabbage.html"))
        let lines = text.components(separatedBy: "\n")
        #expect(lines.contains("1 pound ground beef"))
        for junk in ["Skip to content", "Menu", "PRIVACY POLICY", "Leave a Comment"] {
            #expect(!lines.contains(junk), "\(junk)")
        }
        #expect(!lines.contains { $0.hasPrefix("Hi, I") })
    }
}

@Suite("HTML fallback — other real non-JSON-LD pages")
struct OtherBlogHTMLFallbackTests {
    @Test func forkingFoodieListsWithSectionsAndMethodParagraphs() throws {
        let draft = try #require(HTMLRecipeExtractor.extract(
            fromHTML: try fixture("forkingfoodie-sri-lankan-chicken-curry.html"),
            sourceURL: URL(string: "https://www.forkingfoodie.com/2014/03/sri-lankan-chicken-curry.html?m=1")))
        #expect(draft.title == "Sri Lankan Chicken Curry")
        #expect(draft.ingredients.count == 27)
        #expect(draft.ingredients.first?.originalText == "25g cumin seeds")
        #expect(draft.ingredients.last?.originalText == "200ml (half a tin) coconut milk/light coconut milk")
        #expect(draft.ingredients.contains { $0.section == "Chicken curry" })
        #expect(draft.steps.count == 3)
        #expect(draft.steps[0].text.hasPrefix("If you’re not using pre-made curry powder"))
        #expect(draft.steps[1].text.hasPrefix("Heat the oil in the pan"))
        #expect(draft.steps[1].section == "To make the curry")
        #expect(draft.steps[2].timers.first?.seconds == 1800)
        #expect(draft.notes?.hasPrefix("If you're cooking gluten free") == true)
        #expect(!draft.steps.contains { $0.text.contains("Post a Comment") || $0.text.contains("Share") })
        // "[94]" calorie brackets are not part of the ingredient.
        let bracketed = draft.ingredients.map(\.originalText).filter { $0.range(of: #"\[\d+\]$"#, options: .regularExpression) != nil }
        #expect(bracketed.isEmpty, "\(bracketed)")
    }

    @Test func rainbowDiaryPlainLinesWithLabelsAndCommentary() throws {
        let draft = try #require(HTMLRecipeExtractor.extract(
            fromHTML: try fixture("rainbowdiary-sayur-lodeh.html"),
            sourceURL: URL(string: "https://rainbowdiary.blogspot.com/2011/04/mixed-vegetables-curry.html?m=1")))
        #expect(draft.title == "Mixed Vegetables Curry (Sayur Lodeh)")
        #expect(draft.servings == 5)
        #expect(draft.ingredients.first?.originalText == "Handful of dried chilies, about 50 grams")
        #expect(draft.ingredients.contains { $0.originalText == "100 grams of long beans, cut into inch length" && $0.section == "Vegetables" })
        #expect(draft.ingredients.contains { $0.originalText == "10 fish balls (2 for each person)" && $0.section == "Other Ingredients" })
        // The photo caption "belacan or dried shrimp paste" is not an ingredient.
        #expect(!draft.ingredients.contains { $0.originalText == "belacan or dried shrimp paste" })
        #expect(draft.steps.map(\.text) == [
            "Blend the chilli ingredients into a paste (except coconut milk).",
            "In a wok, heat the oil till fragrant in medium heat and fry the paste till fragrant. Takes a couple of minutes.",
            "Add 1 litre of water and bring to a boil.",
            "Add the cabbage and long beans and cooked for a couple of minutes.",
            "Finally add the fish balls, eggs and yong tau fu",
            "Add coconut milk and a teaspoon of salt to taste",
            "I boil noodles separately. put in a serving boil and pour in the curry gravy.",
        ])
        #expect(draft.notes?.contains("video") == true)
    }

    @Test func luv4CukingDashQuantitiesAndParts() throws {
        let draft = try #require(HTMLRecipeExtractor.extract(
            fromHTML: try fixture("luv4cuking-spinach-chicken-curry.html"),
            sourceURL: URL(string: "https://luv4cuking.wordpress.com/spinach-chicken-curry/")))
        #expect(draft.title == "Spinach & Chicken Curry")
        #expect(draft.ingredients.count == 12)
        #expect(draft.ingredients.first?.originalText == "2 lbs Chicken")
        #expect(draft.ingredients.first?.quantity == 2)
        #expect(draft.ingredients.contains { $0.originalText == "salt, as per the taste" })
        #expect(draft.steps.count == 6)
        #expect(draft.steps.first?.section == "Part 1")
        #expect(draft.steps.last?.section == "Part 3")
        #expect(draft.steps[3].timers.first?.seconds == 300)
        #expect(draft.notes?.hasPrefix("Enjoy this spinach chicken curry") == true)
        #expect(!draft.steps.contains { $0.text.hasPrefix("Enjoy") })
    }

    @Test func wikibooksGuacamoleHeadingsAndLists() throws {
        let draft = try #require(HTMLRecipeExtractor.extract(
            fromHTML: try fixture("wikibooks-guacamole.html"),
            sourceURL: URL(string: "https://en.m.wikibooks.org/wiki/Cookbook:Guacamole_I")))
        #expect(draft.ingredients.first?.originalText == "4 avocados")
        #expect(draft.ingredients.count == 9)
        #expect(draft.steps.count == 7)
        #expect(draft.steps.first?.text == "Halve and pit the avocados.")
        #expect(draft.steps.last?.text == "Garnish with a sprig of cilantro.")
        #expect(draft.notes?.hasPrefix("Guacamole is a dip") == true)
        #expect(draft.notes?.contains("edit") == false || draft.notes?.hasPrefix("edit") == false)
    }

    @Test func nonRecipeArticleReturnsNil() throws {
        #expect(HTMLRecipeExtractor.extract(
            fromHTML: try fixture("wikibooks-chili-article-not-a-recipe.html"),
            sourceURL: URL(string: "https://en.m.wikibooks.org/wiki/Cookbook:Chili_Pepper")) == nil)
    }

    @Test func recipeCardMicrodataStillWins() {
        let html = """
        <html><body><nav><a>Home</a><a>Recipes</a></nav>
        <div itemscope itemtype="https://schema.org/Recipe"><h2 itemprop="name">Toast</h2>
        <ul><li itemprop="recipeIngredient">2 slices bread</li><li itemprop="recipeIngredient">1 tbsp butter</li></ul>
        <ol><li itemprop="recipeInstructions">Toast the bread for 2 minutes.</li><li itemprop="recipeInstructions">Spread with butter.</li></ol></div>
        <footer>© 2026 Toast Blog</footer></body></html>
        """
        let draft = HTMLRecipeExtractor.extract(fromHTML: html, sourceURL: URL(string: "https://toast.example/"))
        #expect(draft?.ingredients.map(\.originalText) == ["2 slices bread", "1 tbsp butter"])
        #expect(draft?.steps.map(\.text) == ["Toast the bread for 2 minutes.", "Spread with butter."])
    }
}

@Suite("Recipe line classifier")
struct RecipeLineClassifierTests {
    @Test func classifiesIngredientsStepsAndJunk() {
        #expect(RecipeLineClassifier.isIngredientLike("1 pound ground beef"))
        #expect(RecipeLineClassifier.isIngredientLike("Salt and pepper to taste"))
        #expect(RecipeLineClassifier.isIngredientLike("Cooked rice (for serving)"))
        #expect(RecipeLineClassifier.isIngredientLike("Chicken - 2 lbs"))
        #expect(RecipeLineClassifier.normalizedIngredientText("Chicken - 2 lbs") == "2 lbs Chicken")
        #expect(RecipeLineClassifier.isStepLike("Heat vegetable oil in a large skillet or wok over medium high heat."))
        #expect(!RecipeLineClassifier.isIngredientLike("Heat vegetable oil in a large skillet or wok over medium high heat."))
        for junk in ["Skip to content", "Menu", "PRIVACY POLICY", "Pin 72K Share Tweet 72K Shares", "February 9, 2025 by Carol", "© 2026 Example"] {
            #expect(RecipeLineClassifier.isJunk(junk), "\(junk)")
        }
        #expect(!RecipeLineClassifier.isJunk("Add the cabbage and stir until it wilts."))
        #expect(RecipeLineClassifier.isMeta("Prep Time: 10 minutes | Cooking Time: 15 minutes | Total Time: 25 minutes"))
    }
}

@Suite("Import quality gate")
struct ImportQualityGateTests {
    private func draft(ingredients: [String], steps: [String]) -> RecipeDraft {
        let parser = IngredientParser()
        return RecipeDraft(
            title: "Chinese Ground Beef and Cabbage Stir-Fry",
            ingredients: ingredients.enumerated().map { parser.parse($1, order: $0) },
            steps: steps.enumerated().map { StepDraft(order: $0, text: $1) }
        )
    }

    @Test func dropsChromeMovesIngredientsAndFlags() {
        var d = draft(
            ingredients: ["1 pound ground beef", "4 cups green cabbage, sliced"],
            steps: ["Skip to content", "Menu", "Home", "Chinese Ground Beef and Cabbage Stir-Fry", "February 9, 2025 by Carol",
                    "Full Recipe:", "Salt and pepper to taste", "Cooked rice (for serving)",
                    "Heat vegetable oil in a large skillet or wok over medium high heat.",
                    "Add the cabbage and stir until it wilts, about 5-7 more minutes.",
                    "Pin 72K Share Tweet 72K Shares", "PRIVACY POLICY"]
        )
        let report = ImportQualityGate.apply(to: &d)
        #expect(d.steps.map(\.text) == [
            "Heat vegetable oil in a large skillet or wok over medium high heat.",
            "Add the cabbage and stir until it wilts, about 5-7 more minutes.",
        ])
        #expect(d.steps.map(\.order) == [0, 1])
        #expect(d.ingredients.map(\.originalText).suffix(2) == ["Salt and pepper to taste", "Cooked rice (for serving)"])
        #expect(report.movedToIngredients == 2)
        #expect(report.flagged)
        #expect(d.reviewNotices == [ImportQualityGate.pageTextNotice])
    }

    @Test func flagsHugeStepCountAndMissingIngredients() {
        var many = draft(ingredients: ["1 cup flour", "2 eggs"], steps: (1...30).map { "Stir the batter well, round \($0)." })
        #expect(ImportQualityGate.apply(to: &many).flagged)
        var none = draft(ingredients: [], steps: ["Mix everything together."])
        #expect(ImportQualityGate.apply(to: &none).flagged)
    }

    @Test func leavesCleanRecipeAlone() {
        var d = draft(ingredients: ["1 cup flour", "2 eggs", "1 cup milk"],
                      steps: ["Whisk the eggs and milk.", "Fold in the flour.", "Cook on a hot griddle for 2 minutes per side."])
        let before = d
        let report = ImportQualityGate.apply(to: &d)
        #expect(!report.flagged)
        #expect(d == before)
    }
}

@Suite("Timer duration labels")
struct TimerDurationLabelTests {
    @Test func subMinuteTimersNeverSayZeroMinutes() {
        #expect(TimerSpec.durationLabel(seconds: 30) == "30 sec")
        #expect(TimerSpec.durationLabel(seconds: 60) == "1 min")
        #expect(TimerSpec.durationLabel(seconds: 90) == "1 min 30 sec")
        #expect(TimerSpec.durationLabel(seconds: 1200) == "20 min")
        #expect(TimerSpec(label: "30-45 seconds", seconds: 30, rangeMaxSeconds: 45).durationLabel == "30-45 sec")
        #expect(TimerSpec(label: "5-7 minutes", seconds: 300, rangeMaxSeconds: 420).durationLabel == "5-7 min")
        #expect(TimerSpec(label: "45-90 seconds", seconds: 45, rangeMaxSeconds: 90).durationLabel == "45 sec-1 min 30 sec")
    }

    @Test func extractorParsesSecondsAndDropsZero() {
        let timers = TimerExtractor().extractTimers(from: "Sauté for about 30 seconds until fragrant.")
        #expect(timers.map(\.seconds) == [30])
        #expect(TimerExtractor().extractTimers(from: "Rest for 0 minutes.").isEmpty)
    }
}
