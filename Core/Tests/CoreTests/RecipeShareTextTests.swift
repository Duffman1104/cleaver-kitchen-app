import Foundation
import Testing
@testable import Core

@Suite("RecipeShareText")
struct RecipeShareTextTests {
    @Test("Formats title, summary, servings, times, ingredients, steps, source, and footer")
    func formatsFullRecipe() {
        let text = RecipeShareText.plainText(
            title: "Weeknight Fried Rice",
            summary: "Fast and uses up leftover rice.",
            servings: 4,
            prepMinutes: 10,
            cookMinutes: 20,
            ingredientSections: [(nil, ["2 cups cooked rice", "2 eggs"])],
            stepSections: [(nil, ["Heat oil in a wok.", "Scramble eggs and set aside."])],
            sourceName: "YouTube",
            sourceURL: URL(string: "https://example.com/fried-rice")
        )

        #expect(text.hasPrefix("Weeknight Fried Rice\n\nFast and uses up leftover rice.\n\n"))
        #expect(text.contains("4 servings"))
        #expect(text.contains("10 min prep"))
        #expect(text.contains("20 min cook"))
        #expect(text.contains("Ingredients\n• 2 cups cooked rice\n• 2 eggs"))
        #expect(text.contains("Steps\n1. Heat oil in a wok.\n2. Scramble eggs and set aside."))
        #expect(text.contains("Source: YouTube\nhttps://example.com/fried-rice"))
        #expect(text.contains("Shared from Cleaver Kitchen\n\(RecipeShareText.appStoreURL.absoluteString)"))
        #expect(text.hasSuffix(RecipeShareText.appStoreURL.absoluteString))
        #expect(!text.contains("personalNotes"))
        #expect(!text.contains("rating"))
    }

    @Test("A title-only recipe still includes the footer and omits empty sections")
    func formatsMinimalRecipe() {
        let text = RecipeShareText.plainText(title: "Toast", servings: 0)

        #expect(text.hasPrefix("Toast\n\nShared from Cleaver Kitchen\n"))
        #expect(text.contains(RecipeShareText.appStoreURL.absoluteString))
        #expect(!text.contains("Ingredients"))
        #expect(!text.contains("Steps"))
        #expect(!text.contains("Source"))
        #expect(!text.contains("servings"))
        #expect(!text.contains("prep"))
        #expect(!text.contains("cook"))
    }

    @Test("Groups ingredient and step sections, numbering steps across the recipe")
    func groupsSections() {
        struct Item { var section: String?; var text: String }
        let ingredients = RecipeShareText.groupedLines(
            [
                Item(section: "For the sauce", text: "1 cup soy sauce"),
                Item(section: "For the sauce", text: "2 cloves garlic"),
                Item(section: "For the noodles", text: "8 oz ramen"),
            ],
            section: \.section,
            line: \.text
        )
        let steps = RecipeShareText.groupedLines(
            [
                Item(section: "Sauce", text: "Simmer the sauce."),
                Item(section: "Noodles", text: "Boil the noodles."),
                Item(section: "Noodles", text: "Combine and serve."),
            ],
            section: \.section,
            line: \.text
        )

        let text = RecipeShareText.plainText(
            title: "Ramen",
            servings: 2,
            ingredientSections: ingredients,
            stepSections: steps
        )

        #expect(text.contains("""
        Ingredients

        For the sauce
        • 1 cup soy sauce
        • 2 cloves garlic

        For the noodles
        • 8 oz ramen
        """))
        #expect(text.contains("""
        Steps

        Sauce
        1. Simmer the sauce.

        Noodles
        2. Boil the noodles.
        3. Combine and serve.
        """))
    }

    @Test("Uses ingredient originalText, falling back to quantity, unit, and item")
    func ingredientFallback() {
        #expect(RecipeShareText.ingredientLine(originalText: "2 cups cooked rice") == "2 cups cooked rice")
        #expect(
            RecipeShareText.ingredientLine(originalText: "  ", quantity: 2, unit: "cups", item: "broth", prep: "warmed")
            == "2 cups broth (warmed)"
        )
        #expect(RecipeShareText.plainText(title: "Soup", servings: 1).contains("1 serving\n"))
    }

    @Test("Omits missing times and includes a source URL without a name")
    func optionalFields() {
        let text = RecipeShareText.plainText(
            title: "Salad",
            servings: 2,
            cookMinutes: 0,
            sourceURL: URL(string: "https://example.com/salad")
        )
        #expect(text.contains("2 servings"))
        #expect(text.contains("0 min cook"))
        #expect(!text.contains("prep"))
        #expect(text.contains("Source: https://example.com/salad"))
    }

    @Test("Source name alone, and an empty title, still format cleanly")
    func sourceNameAndEmptyTitle() {
        let named = RecipeShareText.plainText(title: "Pie", servings: 8, sourceName: "Grandma")
        #expect(named.contains("Source: Grandma\n\nShared from Cleaver Kitchen"))
        #expect(!named.contains("example.com"))

        let untitled = RecipeShareText.plainText(title: "   ")
        #expect(untitled.hasPrefix("Untitled recipe\n\n"))
    }

    @Test("Custom labels replace every English heading and footer")
    func customLabels() {
        let labels = RecipeShareText.Labels(
            servings: { "\($0) porciones" },
            prep: { "\($0) min de preparación" },
            cook: { "\($0) min de cocción" },
            ingredientsHeading: "Ingredientes",
            stepsHeading: "Pasos",
            sourceLabel: "Fuente",
            footer: "Compartido desde Cleaver Kitchen",
            untitled: "Receta sin título"
        )
        let text = RecipeShareText.plainText(
            title: "Salsa",
            servings: 4,
            prepMinutes: 15,
            cookMinutes: 5,
            ingredientSections: [(nil, ["4 tomatoes"])],
            stepSections: [(nil, ["Chop and simmer."])],
            sourceName: "Casa",
            labels: labels
        )
        #expect(text.contains("4 porciones"))
        #expect(text.contains("15 min de preparación"))
        #expect(text.contains("5 min de cocción"))
        #expect(text.contains("Ingredientes\n• 4 tomatoes"))
        #expect(text.contains("Pasos\n1. Chop and simmer."))
        #expect(text.contains("Fuente: Casa"))
        #expect(text.contains("Compartido desde Cleaver Kitchen"))
        #expect(!text.contains("Ingredients"))
        #expect(!text.contains("Steps"))
        #expect(!text.contains("Source:"))
        #expect(!text.contains("Shared from Cleaver Kitchen"))
    }

    @Test("Reuses the existing App Store campaign link")
    func reusesExistingAppStoreLink() {
        #expect(RecipeShareText.appStoreURL.absoluteString == "https://apps.apple.com/app/apple-store/id6812535127?pt=129464690&ct=tg-share&mt=8")
    }

    @Test("The building-block API joins blocks with blank lines and drops empties")
    func buildingBlockAPI() {
        let text = RecipeShareText.plainText(
            title: "  Chili  ",
            summary: "  ",
            metaLines: ["6 servings", "", "30 min cook"],
            ingredientSections: [(nil, ["1 lb beef"]), ("Spice", [])],
            stepSections: [(nil, ["  ", "Simmer."])],
            sourceName: "  ",
            sourceURL: nil
        )
        #expect(text == """
        Chili

        6 servings
        30 min cook

        Ingredients
        • 1 lb beef

        Steps
        1. Simmer.

        Shared from Cleaver Kitchen
        \(RecipeShareText.appStoreURL.absoluteString)
        """)
    }

    @Test("groupedLines drops blank lines and keeps section order")
    func groupedLinesDropsBlanks() {
        struct Item { var section: String?; var text: String }
        let groups = RecipeShareText.groupedLines(
            [
                Item(section: "  ", text: "  "),
                Item(section: nil, text: "flour"),
                Item(section: nil, text: "  sugar  "),
                Item(section: "Icing", text: "butter"),
                Item(section: "Icing", text: ""),
                Item(section: "Icing", text: "sugar"),
            ],
            section: \.section,
            line: \.text
        )
        #expect(groups.count == 2)
        #expect(groups[0].0 == nil)
        #expect(groups[0].1 == ["flour", "sugar"])
        #expect(groups[1].0 == "Icing")
        #expect(groups[1].1 == ["butter", "sugar"])
    }
}
