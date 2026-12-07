import Foundation

/// One recipe's need for one ingredient, the input to `ShoppingMerger`.
/// Callers scale `quantity` by the recipe's current servings multiplier
/// before merging.
public struct ShoppingMergeInput: Sendable {
    public var recipeID: UUID
    public var item: String
    public var quantity: Double?
    public var unit: String?

    public init(recipeID: UUID, item: String, quantity: Double? = nil, unit: String? = nil) {
        self.recipeID = recipeID
        self.item = item
        self.quantity = quantity
        self.unit = unit
    }
}

public struct MergedShoppingItem: Sendable, Equatable {
    public var item: String
    public var quantity: Double?
    public var unit: String?
    public var aisle: String
    public var sourceRecipeIDs: [UUID]

    public init(item: String, quantity: Double?, unit: String?, aisle: String, sourceRecipeIDs: [UUID]) {
        self.item = item
        self.quantity = quantity
        self.unit = unit
        self.aisle = aisle
        self.sourceRecipeIDs = sourceRecipeIDs
    }
}

/// Merges duplicate items across recipes into one shopping-list line with a
/// combined quantity and the set of recipes that need it (spec §5.6).
///
/// Matching is case/whitespace-insensitive exact-name matching — "yellow
/// onion" from two recipes merges, "onion" and "yellow onion" do not.
/// Amounts are added by `ShoppingAmount` (CK-05): same-family units convert
/// (2 tbsp + 1 cup = 1⅛ cup); amounts that can't be added are kept side by
/// side ("1 + 1 cup") instead of being dropped.
public struct ShoppingMerger: Sendable {
    public init() {}

    public func merge(_ inputs: [ShoppingMergeInput]) -> [MergedShoppingItem] {
        var order: [String] = []
        var groups: [String: [ShoppingMergeInput]] = [:]

        for input in inputs {
            let key = input.item.trimmingCharacters(in: .whitespaces).lowercased()
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(input)
        }

        return order.map { key in
            let group = groups[key]!
            let displayItem = group.first!.item.trimmingCharacters(in: .whitespaces)
            let recipeIDs = uniquePreservingOrder(group.map(\.recipeID))
            let aisle = AisleCategorizer.aisle(forItem: displayItem)
            // CK-05: "no unit" is its own unit, same-family units convert,
            // and amounts that still can't add are kept side by side.
            let terms = group.flatMap { ShoppingAmount.terms(quantity: $0.quantity, unit: $0.unit) }
            let amount = ShoppingAmount.stored(ShoppingAmount.combine(terms))
            return MergedShoppingItem(
                item: displayItem,
                quantity: amount.quantity,
                unit: amount.unit,
                aisle: aisle,
                sourceRecipeIDs: recipeIDs
            )
        }
    }

    private func uniquePreservingOrder(_ ids: [UUID]) -> [UUID] {
        var seen = Set<UUID>()
        var result: [UUID] = []
        for id in ids where seen.insert(id).inserted {
            result.append(id)
        }
        return result
    }
}
