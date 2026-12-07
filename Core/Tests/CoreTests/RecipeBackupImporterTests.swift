import Foundation
import Testing
@testable import Core

@Suite("RecipeBackupImporter")
struct RecipeBackupImporterTests {
    private func makeRecipe() -> Recipe {
        let recipe = Recipe(
            title: "Weeknight Fried Rice",
            summary: "Fast and uses up leftover rice.",
            sourceURL: URL(string: "https://example.com/fried-rice"),
            sourceName: "YouTube",
            servings: 4,
            tags: ["quick", "weeknight"],
            course: .main
        )
        recipe.isFavorite = true
        recipe.rating = 4
        recipe.personalNotes = "Used sesame oil."
        recipe.ingredients = [
            Ingredient(order: 0, originalText: "2 cups cooked rice", quantity: 2, unit: "cups", item: "cooked rice"),
            Ingredient(order: 1, originalText: "2 eggs", quantity: 2, item: "eggs"),
        ]
        recipe.steps = [
            Step(order: 0, text: "Heat oil in a wok."),
            Step(order: 1, text: "Scramble eggs and set aside."),
        ]
        return recipe
    }

    @Test("Round-trips a recipe through export and restore, preserving its id")
    func roundTrips() throws {
        let original = makeRecipe()
        let data = try RecipeExporter.jsonData(for: [original])

        let result = try RecipeBackupImporter.recipes(fromJSON: data)
        #expect(result.imported.count == 1)
        #expect(result.skippedDuplicateTitles.isEmpty)

        let restored = try #require(result.imported.first)
        #expect(restored.id == original.id)
        #expect(restored.title == original.title)
        #expect(restored.summary == original.summary)
        #expect(restored.sourceURL == original.sourceURL)
        #expect(restored.tags == original.tags)
        #expect(restored.course == .main)
        #expect(restored.isFavorite == true)
        #expect(restored.rating == 4)
        #expect(restored.personalNotes == "Used sesame oil.")
        #expect(restored.ingredients?.count == 2)
        #expect(restored.ingredients?.sorted(by: { $0.order < $1.order }).map(\.item) == ["cooked rice", "eggs"])
        #expect(restored.steps?.sorted(by: { $0.order < $1.order }).map(\.text) == ["Heat oil in a wok.", "Scramble eggs and set aside."])
    }

    @Test("Mints a fresh id for a backup file written before ids were exported")
    func missingIDGetsFreshOne() throws {
        let json = """
        {"exportedAt":"2026-01-01T00:00:00Z","recipes":[{"title":"Old Backup Recipe","servings":4,"tags":[],"isFavorite":false,"timesCooked":0,"ingredients":[],"steps":[]}]}
        """.data(using: .utf8)!

        let result = try RecipeBackupImporter.recipes(fromJSON: json)
        #expect(result.imported.count == 1)
        #expect(result.imported[0].title == "Old Backup Recipe")
    }

    @Test("Skips a recipe that already exists (matched by title + source URL)")
    func skipsDuplicates() throws {
        let original = makeRecipe()
        let data = try RecipeExporter.jsonData(for: [original])

        let result = try RecipeBackupImporter.recipes(fromJSON: data, existing: [original])
        #expect(result.imported.isEmpty)
        #expect(result.skippedDuplicateTitles == ["Weeknight Fried Rice"])
    }

    @Test("Throws a friendly error for a file that isn't a Cleaver Kitchen backup")
    func throwsForMalformedData() {
        let garbage = "{\"not\": \"a backup\"}".data(using: .utf8)!
        #expect(throws: ImportError.self) {
            try RecipeBackupImporter.recipes(fromJSON: garbage)
        }
    }

    @Test("Restoring an empty document produces no recipes and no error")
    func restoresEmptyDocument() throws {
        let data = try RecipeExporter.jsonData(for: [])
        let result = try RecipeBackupImporter.recipes(fromJSON: data)
        #expect(result.imported.isEmpty)
        #expect(result.skippedDuplicateTitles.isEmpty)
    }

    @Test("CK-11: the photo is backed up and restored; timers come back from step text")
    func restoresPhotoAndTimers() throws {
        let original = makeRecipe()
        original.heroImage = Data([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3])
        original.steps = [Step(order: 0, text: "Simmer for 1.5 hours.")]
        let data = try RecipeExporter.jsonData(for: [original])
        let restored = try #require(try RecipeBackupImporter.recipes(fromJSON: data).imported.first)
        #expect(restored.heroImage == original.heroImage)
        #expect(restored.steps?.first?.timers.map(\.seconds) == [5400])
    }

    @Test("CK-11: export can leave photos out")
    func exportWithoutPhotos() throws {
        let original = makeRecipe()
        original.heroImage = Data([1, 2, 3])
        let data = try RecipeExporter.jsonData(for: [original], includePhotos: false)
        let restored = try #require(try RecipeBackupImporter.recipes(fromJSON: data).imported.first)
        #expect(restored.heroImage == nil)
    }
}
