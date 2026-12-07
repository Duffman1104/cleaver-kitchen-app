import Foundation
import Testing
@testable import Core

/// Text copied from website recipe cards: "Prep Time" / "15 minutes mins".
@Suite("Recipe-card times in pasted text")
struct RecipeCardTimesTests {
    private let boursin = """
    Boursin Stuffed Chicken Breasts

    Prep Time
    15 minutes mins
    Cook Time
    35 minutes mins
    Total Time 50 minutes mins

    Ingredients
    - 4 chicken breasts
    - 1 package Boursin cheese
    - 2 cups fresh spinach

    Instructions
    1. Heat the oven to 400F.
    2. Stuff the chicken with Boursin and spinach.
    3. Bake for 35 minutes.
    """

    @Test("split label/value lines become the recipe's times, not notes")
    func splitTimes() {
        let parse = SocialPostRecipeParser.parse(boursin)
        #expect(parse.prepMinutes == 15)
        #expect(parse.cookMinutes == 35)
        #expect(!parse.notes.contains { $0.localizedCaseInsensitiveContains("mins") })
        #expect(!parse.notes.contains { $0.localizedCaseInsensitiveContains("prep time") })
        #expect(parse.ingredients.count == 3)
        #expect(parse.steps.count == 3)
    }

    @Test("a doubled unit is collapsed wherever it appears")
    func doubledUnits() {
        let parse = SocialPostRecipeParser.parse("""
        Quick Soup

        Ingredients
        - 1 onion
        - 2 cups stock

        Instructions
        1. Simmer for 20 minutes mins.
        2. Rest 1 hour hr before serving.

        Tip: chill 2 hours hrs for best flavor.
        """)
        let all = (parse.steps.map(\.text) + parse.notes).joined(separator: "\n")
        #expect(!all.contains("minutes mins"))
        #expect(!all.contains("hour hr"))
        #expect(!all.contains("hours hrs"))
        #expect(all.contains("20 minutes"))
    }

    @Test("ordinary text with 'min' words is untouched")
    func untouched() {
        let parse = SocialPostRecipeParser.parse("""
        Mint Tea

        Ingredients
        - 10 mint leaves
        - 2 cups water

        Instructions
        1. Steep for 5 minutes, minimum.
        """)
        #expect(parse.steps.first?.text.contains("5 minutes, minimum") == true)
    }
}
