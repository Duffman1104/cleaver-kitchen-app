import Foundation
import Testing
@testable import Core

@Suite("RecipeExporter")
struct RecipeExporterTests {
    @Test("Exports a recipe's saved fields, ingredients, and steps in order")
    func exportsRecipe() throws {
        let recipe = Recipe(
            title: "Weeknight Fried Rice",
            summary: "Fast and uses up leftover rice.",
            sourceName: "YouTube",
            servings: 4,
            tags: ["quick", "weeknight"],
            course: .main
        )
        recipe.isFavorite = true
        recipe.timesCooked = 3
        recipe.rating = 4
        recipe.personalNotes = "Used sesame oil instead of vegetable oil."
        recipe.ingredients = [
            Ingredient(order: 1, originalText: "2 eggs", quantity: 2, item: "eggs"),
            Ingredient(order: 0, originalText: "2 cups cooked rice", quantity: 2, unit: "cups", item: "cooked rice"),
        ]
        recipe.steps = [
            Step(order: 0, text: "Heat oil in a wok."),
            Step(order: 1, text: "Scramble eggs and set aside."),
        ]

        let document = RecipeExporter.document(for: [recipe])
        #expect(document.recipes.count == 1)
        let export = document.recipes[0]

        #expect(export.title == "Weeknight Fried Rice")
        #expect(export.sourceName == "YouTube")
        #expect(export.tags == ["quick", "weeknight"])
        #expect(export.course == "main")
        #expect(export.isFavorite == true)
        #expect(export.timesCooked == 3)
        #expect(export.rating == 4)
        #expect(export.personalNotes == "Used sesame oil instead of vegetable oil.")

        // Sorted by `order`, not insertion order.
        #expect(export.ingredients.map(\.item) == ["cooked rice", "eggs"])
        #expect(export.steps.map(\.text) == ["Heat oil in a wok.", "Scramble eggs and set aside."])
    }

    @Test("Produces valid, round-trippable JSON")
    func producesValidJSON() throws {
        let recipe = Recipe(title: "Test Recipe")
        let data = try RecipeExporter.jsonData(for: [recipe])

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(RecipeExportDocument.self, from: data)
        #expect(decoded.recipes.count == 1)
        #expect(decoded.recipes[0].title == "Test Recipe")
    }

    @Test("Exports an empty library as an empty list, not an error")
    func exportsEmptyLibrary() throws {
        let data = try RecipeExporter.jsonData(for: [])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(RecipeExportDocument.self, from: data)
        #expect(decoded.recipes.isEmpty)
    }
}
