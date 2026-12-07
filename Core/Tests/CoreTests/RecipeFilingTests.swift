import Foundation
import SwiftData
import Testing
@testable import Core

@Suite("Smart A–Z filing")
struct RecipeFilingTests {
    @Test("leading modifiers are skipped", arguments: [
        ("Burnt Basque Cheesecake", "C"),
        ("The Best Chili", "C"),
        ("Chicken Tikka Masala", "C"),
        ("Easy One-Pan Pasta", "P"),
        ("Easy One Pan Pasta", "P"),
        ("Crispy Roasted Potatoes", "P"),
        ("Grilled Corn", "C"),
        ("Slow-Cooked Short Ribs", "S"),
        ("Slow Cooker Pulled Pork", "P"),
        ("Sheet-Pan Gnocchi", "G"),
        ("Classic Homemade Lasagna", "L"),
        ("The Ultimate Chocolate Chip Cookies", "C"),
        ("Authentic Thai Green Curry", "G"),
        ("Tex-Mex Migas", "M"),
        ("Spicy Korean Fried Chicken", "C"),
        ("Best-Ever Brownies", "B"),
        ("Best Ever Brownies", "B"),
        ("30-Minute Ramen", "R"),
        ("5 Ingredient Peanut Butter Cookies", "P"),
        ("Gluten-Free Banana Bread", "B"),
        ("New York Cheesecake", "C"),
        ("Pan-Seared Scallops", "S"),
        ("Crème Brûlée", "C"),
        ("Sautéed Spinach", "S"),
        ("Mom's Meatloaf", "M"),
    ])
    func smartFiling(title: String, letter: String) {
        #expect(RecipeGrouping.sectionLetter(for: title) == letter)
    }

    @Test("dish names that start with an excluded or protected word keep it", arguments: [
        ("Sweet Potato Casserole", "S"),
        ("Hot Dogs", "H"),
        ("Green Bean Casserole", "G"),
        ("Mashed Potatoes", "M"),
        ("Roast Chicken", "R"),
        ("French Toast", "F"),
        ("Classic French Toast", "F"),
        ("French Onion Soup", "F"),
        ("Fried Rice", "F"),
        ("Baked Alaska", "B"),
        ("Apple Pie", "A"),
        ("Bestia Pasta", "B"),
    ])
    func keptWords(title: String, letter: String) {
        #expect(RecipeGrouping.sectionLetter(for: title) == letter)
    }

    @Test("at least one word is always kept")
    func neverEmpty() {
        #expect(RecipeGrouping.sectionLetter(for: "Fried") == "F")
        #expect(RecipeGrouping.sectionLetter(for: "Easy Thai") == "T")
        #expect(RecipeGrouping.sectionLetter(for: "The Best") == "B")
        #expect(RecipeGrouping.sortKey(for: "Spicy") == "spicy")
    }

    @Test("A, articles and non-Latin starts")
    func edges() {
        #expect(RecipeGrouping.sectionLetter(for: "A") == "A")
        #expect(RecipeGrouping.sectionLetter(for: "A-1 Steak Sauce") == "A")
        #expect(RecipeGrouping.sectionLetter(for: "🍕") == "#")
        #expect(RecipeGrouping.sectionLetter(for: "🍕 Pizza Night") == "P")
        #expect(RecipeGrouping.sectionLetter(for: "7-Layer Dip") == "#")
        #expect(RecipeGrouping.sectionLetter(for: "Easy 7-Layer Dip") == "#")
        #expect(RecipeGrouping.sectionLetter(for: "100 Layer Lasagna") == "#")
        #expect(RecipeGrouping.sectionLetter(for: "寿司") == "#")
        #expect(RecipeGrouping.sectionLetter(for: "Spicy 麻婆豆腐") == "#")
        #expect(RecipeGrouping.sectionLetter(for: "") == "#")
    }

    @Test("override letters are normalized; junk means automatic")
    func normalization() {
        #expect(RecipeGrouping.normalizedFilingLetter("c") == "C")
        #expect(RecipeGrouping.normalizedFilingLetter(" Z ") == "Z")
        #expect(RecipeGrouping.normalizedFilingLetter("#") == "#")
        #expect(RecipeGrouping.normalizedFilingLetter(nil) == nil)
        #expect(RecipeGrouping.normalizedFilingLetter("") == nil)
        #expect(RecipeGrouping.normalizedFilingLetter("CH") == nil)
        #expect(RecipeGrouping.normalizedFilingLetter("É") == nil)
        #expect(RecipeGrouping.normalizedFilingLetter("1") == nil)
        #expect(RecipeGrouping.allLetters.count == 27)
        #expect(RecipeGrouping.allLetters.last == "#")
    }

    @Test("an override wins over automatic filing and sorts sensibly")
    func overrideSections() {
        struct Item { let title: String; let letter: String? }
        let items = [
            Item(title: "Burnt Basque Cheesecake", letter: "B"),
            Item(title: "Banana Bread", letter: nil),
            Item(title: "Bagels", letter: nil),
            Item(title: "Carrot Cake", letter: nil),
            Item(title: "Grandma's Secret Sauce", letter: "#"),
        ]
        let result = RecipeGrouping.sections(of: items, title: \.title, filingLetter: \.letter)
        #expect(result.map(\.letter) == ["B", "C", "#"])
        #expect(result[0].items.map(\.title) == ["Bagels", "Banana Bread", "Burnt Basque Cheesecake"])
        #expect(result[1].items.map(\.title) == ["Carrot Cake"])
        #expect(result[2].items.map(\.title) == ["Grandma's Secret Sauce"])
        #expect(RecipeGrouping.sortKey(for: "Burnt Basque Cheesecake", filingLetter: "B") == "burnt basque cheesecake")
        #expect(RecipeGrouping.sortKey(for: "Burnt Basque Cheesecake", filingLetter: "C") == "cheesecake")
        #expect(RecipeGrouping.sortKey(for: "Burnt Basque Cheesecake", filingLetter: "Q") == "burnt basque cheesecake")
        #expect(RecipeGrouping.sectionLetter(for: "Burnt Basque Cheesecake", filingLetter: "bogus") == "C")
    }

    // MARK: - Persisted override

    @MainActor
    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: SharedModelContainer.schema,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        return ModelContext(container)
    }

    @Test("new and existing recipes default to automatic")
    @MainActor
    func defaultsToAutomatic() throws {
        let context = try makeContext()
        let recipe = Recipe(title: "Burnt Basque Cheesecake")
        context.insert(recipe)
        try context.save()
        let fetched = try #require(try context.fetch(FetchDescriptor<Recipe>()).first)
        #expect(fetched.filingLetter == nil)
        #expect(!fetched.hasFilingOverride)
        #expect(fetched.effectiveFilingLetter == "C")
    }

    @Test("override sticks across saves and a title rename; clearing returns to auto")
    @MainActor
    func overrideLifecycle() throws {
        let context = try makeContext()
        let recipe = Recipe(title: "Burnt Basque Cheesecake")
        context.insert(recipe)
        recipe.setFilingLetter("b")
        try context.save()

        var fetched = try #require(try context.fetch(FetchDescriptor<Recipe>()).first)
        #expect(fetched.filingLetter == "B")
        #expect(fetched.effectiveFilingLetter == "B")

        fetched.title = "Smoky Tomato Soup"
        try context.save()
        fetched = try #require(try context.fetch(FetchDescriptor<Recipe>()).first)
        #expect(fetched.filingLetter == "B")
        #expect(fetched.effectiveFilingLetter == "B")

        fetched.setFilingLetter(nil)
        try context.save()
        fetched = try #require(try context.fetch(FetchDescriptor<Recipe>()).first)
        #expect(fetched.filingLetter == nil)
        #expect(fetched.effectiveFilingLetter == "T")

        fetched.setFilingLetter("not a letter")
        #expect(fetched.filingLetter == nil)
    }

    @Test("the letter picked on Review Import is saved with the recipe")
    func draftCarriesOverride() {
        var draft = RecipeDraft(title: "Burnt Basque Cheesecake")
        #expect(Recipe(draft: draft).filingLetter == nil)
        draft.filingLetter = "b"
        #expect(Recipe(draft: draft).filingLetter == "B")
        draft.filingLetter = "??"
        #expect(Recipe(draft: draft).filingLetter == nil)
    }

    @Test("drafts and backups without the field still decode; backups round-trip it")
    @MainActor
    func codableCompatibility() throws {
        let old = #"{"title":"Old Draft","tags":[],"ingredients":[],"steps":[]}"#
        let draft = try JSONDecoder().decode(RecipeDraft.self, from: Data(old.utf8))
        #expect(draft.filingLetter == nil)

        let context = try makeContext()
        let recipe = Recipe(title: "Burnt Basque Cheesecake")
        recipe.setFilingLetter("B")
        let plain = Recipe(title: "Carrot Cake")
        context.insert(recipe)
        context.insert(plain)
        try context.save()

        let data = try RecipeExporter.jsonData(for: [recipe, plain])
        let restored = try RecipeBackupImporter.recipes(fromJSON: data).imported
        #expect(restored.first { $0.title == "Burnt Basque Cheesecake" }?.filingLetter == "B")
        #expect(restored.first { $0.title == "Carrot Cake" }?.filingLetter == nil)
    }
}
