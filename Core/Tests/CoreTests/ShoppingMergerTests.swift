import Foundation
import Testing
@testable import Core

@Suite("ShoppingMerger")
struct ShoppingMergerTests {
    let merger = ShoppingMerger()

    @Test("combines matching items across recipes")
    func combinesAcrossRecipes() {
        let recipeA = UUID()
        let recipeB = UUID()
        let recipeC = UUID()
        let inputs = [
            ShoppingMergeInput(recipeID: recipeA, item: "yellow onion", quantity: 1, unit: "cup"),
            ShoppingMergeInput(recipeID: recipeB, item: "Yellow Onion", quantity: 0.5, unit: "cup"),
            ShoppingMergeInput(recipeID: recipeC, item: "yellow onion  ", quantity: 2, unit: "cup"),
        ]

        let merged = merger.merge(inputs)

        #expect(merged.count == 1)
        #expect(merged[0].item == "yellow onion")
        #expect(merged[0].quantity == 3.5)
        #expect(merged[0].unit == "cup")
        #expect(merged[0].sourceRecipeIDs.count == 3)
        #expect(merged[0].aisle == "Produce")
    }

    @Test("keeps distinct items separate")
    func keepsDistinctItemsSeparate() {
        let recipe = UUID()
        let inputs = [
            ShoppingMergeInput(recipeID: recipe, item: "onion", quantity: 1, unit: "cup"),
            ShoppingMergeInput(recipeID: recipe, item: "garlic", quantity: 2, unit: "clove"),
        ]
        let merged = merger.merge(inputs)
        #expect(merged.count == 2)
    }

    @Test("CK-05: same-family units convert before adding")
    func mixedUnitsConvert() {
        let recipeA = UUID()
        let recipeB = UUID()
        let inputs = [
            ShoppingMergeInput(recipeID: recipeA, item: "butter", quantity: 1, unit: "cup"),
            ShoppingMergeInput(recipeID: recipeB, item: "butter", quantity: 2, unit: "tbsp"),
        ]
        let merged = merger.merge(inputs)
        #expect(merged.count == 1)
        #expect(merged[0].quantity == 1.125)
        #expect(merged[0].unit == "cup")
        #expect(merged[0].sourceRecipeIDs.count == 2)
    }

    @Test("CK-05: 'no unit' is its own unit; both amounts are kept")
    func unitlessKeptSeparate() {
        let inputs = [
            ShoppingMergeInput(recipeID: UUID(), item: "onion", quantity: 1, unit: nil),
            ShoppingMergeInput(recipeID: UUID(), item: "onion", quantity: 1, unit: "cup"),
        ]
        let merged = merger.merge(inputs)
        #expect(merged.count == 1)
        #expect(merged[0].quantity == nil)
        #expect(merged[0].unit == "1 + 1 cup")
    }

    @Test("CK-05: units that can't convert are kept side by side")
    func incompatibleKept() {
        let inputs = [
            ShoppingMergeInput(recipeID: UUID(), item: "butter", quantity: 2, unit: "tbsp"),
            ShoppingMergeInput(recipeID: UUID(), item: "butter", quantity: 0.5, unit: "lb"),
            ShoppingMergeInput(recipeID: UUID(), item: "butter", quantity: 1, unit: "tsp"),
        ]
        let merged = merger.merge(inputs)
        #expect(merged[0].unit == "2⅓ tbsp + ½ lb")
        #expect(merged[0].quantity == nil)
    }

    @Test("CK-05: a kept side-by-side amount keeps adding correctly")
    func addingToKeptAmount() {
        let first = ShoppingAmount.adding(quantity: 1, unit: "cup", to: 1, existingUnit: nil)
        #expect(first.quantity == nil && first.unit == "1 + 1 cup")
        let second = ShoppingAmount.adding(quantity: 2, unit: nil, to: first.quantity, existingUnit: first.unit)
        #expect(second.unit == "3 + 1 cup")
        let third = ShoppingAmount.adding(quantity: 8, unit: "tbsp", to: second.quantity, existingUnit: second.unit)
        #expect(third.unit == "3 + 1½ cup")
    }

    @Test("an item with no amount doesn't erase another recipe's amount")
    func amountlessDoesNotErase() {
        let inputs = [
            ShoppingMergeInput(recipeID: UUID(), item: "salt", quantity: nil, unit: nil),
            ShoppingMergeInput(recipeID: UUID(), item: "salt", quantity: 1, unit: "tsp"),
        ]
        let merged = merger.merge(inputs)
        #expect(merged[0].quantity == 1)
        #expect(merged[0].unit == "tsp")
    }

    @Test("a plain word unit is not read as a kept amount")
    func plainUnitWithoutQuantity() {
        #expect(ShoppingAmount.terms(quantity: nil, unit: "pinch").isEmpty)
    }

    @Test("a recipe appearing twice for the same item is not double counted in sourceRecipeIDs")
    func deduplicatesRecipeIDs() {
        let recipe = UUID()
        let inputs = [
            ShoppingMergeInput(recipeID: recipe, item: "salt", quantity: 1, unit: "tsp"),
            ShoppingMergeInput(recipeID: recipe, item: "salt", quantity: 1, unit: "tsp"),
        ]
        let merged = merger.merge(inputs)
        #expect(merged.count == 1)
        #expect(merged[0].sourceRecipeIDs == [recipe])
        #expect(merged[0].quantity == 2)
    }

    @Test("preserves first-seen order")
    func preservesOrder() {
        let recipe = UUID()
        let inputs = [
            ShoppingMergeInput(recipeID: recipe, item: "flour", quantity: 1, unit: "cup"),
            ShoppingMergeInput(recipeID: recipe, item: "eggs", quantity: 2),
            ShoppingMergeInput(recipeID: recipe, item: "flour", quantity: 1, unit: "cup"),
        ]
        let merged = merger.merge(inputs)
        #expect(merged.map(\.item) == ["flour", "eggs"])
    }
}
