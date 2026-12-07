import Foundation
import SwiftData
import Testing
@testable import Core

@Suite("RecipeItemRemoval")
@MainActor
struct RecipeItemRemovalTests {
    let pasta = UUID()
    let soup = UUID()
    let kroger = UUID()

    private func context() throws -> ModelContext {
        let container = try ModelContainer(for: SharedModelContainer.schema,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        return ModelContext(container)
    }

    private func names(_ context: ModelContext) throws -> [String] {
        try context.fetch(FetchDescriptor<ShoppingItem>()).map(\.item).sorted()
    }

    /// One of each kind of item, linked to the pasta recipe unless noted.
    private func seed(_ context: ModelContext) throws {
        context.insert(ShoppingItem(item: "rigatoni", sourceRecipeIDs: [pasta]))
        context.insert(ShoppingItem(item: "parmesan", sourceRecipeIDs: [pasta], storeID: kroger))      // recipe + store
        context.insert(ShoppingItem(item: "basil", sourceRecipeIDs: [pasta], isManual: true))           // recipe + added by hand
        context.insert(ShoppingItem(item: "cream", sourceRecipeIDs: [pasta, soup]))                     // shared with soup
        context.insert(ShoppingItem(item: "paper towels", isManual: true, storeID: kroger))             // user's, no recipe
        context.insert(ShoppingItem(item: "bananas"))                                                    // legacy, no origin info
        context.insert(ShoppingItem(item: "tomatoes", sourceRecipeIDs: [soup]))
        try context.save()
    }

    @Test("Default keeps manual and store-assigned items, removes plain recipe items")
    func keepMyItems() throws {
        let context = try context()
        try seed(context)
        let result = try RecipeItemRemoval.apply(target: .recipes([pasta]), mode: .keepMyItems, in: context)
        let left0 = try names(context); #expect(left0 == ["bananas", "basil", "cream", "paper towels", "parmesan", "tomatoes"])
        #expect(result == .init(removed: 1, kept: 3))
        // Kept items are no longer pasta's, so a second removal is a no-op.
        let items = try context.fetch(FetchDescriptor<ShoppingItem>())
        #expect(items.allSatisfy { !$0.sourceRecipeIDs.contains(pasta) })
        #expect(items.first { $0.item == "parmesan" }?.storeID == kroger)
        #expect(items.first { $0.item == "cream" }?.sourceRecipeIDs == [soup])
        #expect(RecipeItemRemoval.plan(items: items, target: .recipes([pasta])).isEmpty)
    }

    @Test("Remove all deletes the recipe's items, even store-assigned or manual, but not another recipe's")
    func removeAll() throws {
        let context = try context()
        try seed(context)
        let result = try RecipeItemRemoval.apply(target: .recipes([pasta]), mode: .removeAll, in: context)
        let left0 = try names(context); #expect(left0 == ["bananas", "cream", "paper towels", "tomatoes"])
        #expect(result == .init(removed: 3, kept: 1))
    }

    @Test("All recipes: keeps the user's items and legacy items with no origin")
    func allRecipes() throws {
        let context = try context()
        try seed(context)
        try RecipeItemRemoval.apply(target: .allRecipes, mode: .keepMyItems, in: context)
        let left0 = try names(context); #expect(left0 == ["bananas", "basil", "paper towels", "parmesan"])
        let left = try context.fetch(FetchDescriptor<ShoppingItem>())
        #expect(left.allSatisfy { $0.sourceRecipeIDs.isEmpty })
    }

    @Test("All recipes, remove all: items without a recipe link are never removed")
    func allRecipesRemoveAll() throws {
        let context = try context()
        try seed(context)
        try RecipeItemRemoval.apply(target: .allRecipes, mode: .removeAll, in: context)
        let left0 = try names(context); #expect(left0 == ["bananas", "paper towels"])
    }

    @Test("Plan reports protected items for the confirmation copy")
    func planCounts() throws {
        let context = try context()
        try seed(context)
        let items = try context.fetch(FetchDescriptor<ShoppingItem>())
        let keep = RecipeItemRemoval.plan(items: items, target: .recipes([pasta]), mode: .keepMyItems)
        #expect(Set(keep.protected.map(\.item)) == ["parmesan", "basil"])
        #expect(keep.delete.map(\.item) == ["rigatoni"])
        let all = RecipeItemRemoval.plan(items: items, target: .recipes([pasta]), mode: .removeAll)
        #expect(Set(all.delete.map(\.item)) == ["rigatoni", "parmesan", "basil"])
        #expect(all.protected.isEmpty)
        #expect(RecipeItemRemoval.isProtected(ShoppingItem(item: "x", storeID: kroger)))
        #expect(!RecipeItemRemoval.isProtected(ShoppingItem(item: "x", sourceRecipeIDs: [pasta])))
    }
}
