import Core
import Foundation
import SwiftData

/// Applies a recipe's ingredients to the persisted shopping list (spec
/// §5.6 "Add to list from any recipe"). Core's `ShoppingMerger` does the
/// actual quantity-combining math (same-family units convert and add;
/// amounts that can't add are kept side by side, CK-05) and is unit tested; this type is just the
/// SwiftData glue — find-or-create a `ShoppingItem` per ingredient name and
/// feed the old/new quantities through the merger rather than re-deriving
/// that logic here.
///
/// Adding a recipe twice is a no-op per ingredient (checked via
/// `sourceRecipeIDs`), so re-adding a recipe doesn't un-check items the user
/// already has. A *different* recipe merging into a checked line unchecks
/// it (CK-06): the new amount still has to be bought. Any
/// ingredient matching a name in `Pantry.stapleItems` (managed from
/// Settings → Pantry Staples) is skipped entirely — spec §5.6's "already
/// have it" toggle.
@MainActor
struct ShoppingListManager {
    let modelContext: ModelContext
    private let merger = ShoppingMerger()

    /// - Parameter servingsMultiplier: scales each ingredient's quantity,
    ///   e.g. 0.5 for half the recipe's default servings. Defaults to 1
    ///   (add the recipe's ingredients as imported).
    func addIngredients(from recipe: Recipe, servingsMultiplier: Double = 1) throws {
        let existingItems = try modelContext.fetch(FetchDescriptor<ShoppingItem>())
        var itemsByKey = Dictionary(
            existingItems.map { (normalize($0.item), $0) },
            uniquingKeysWith: { first, _ in first }
        )

        let staples = Set((try? modelContext.fetch(FetchDescriptor<Pantry>()))?.first?.stapleItems.map(normalize) ?? [])

        for ingredient in recipe.ingredients ?? [] where !ingredient.item.isEmpty {
            let key = normalize(ingredient.item)
            guard !staples.contains(key) else { continue }
            let scaledQuantity = ingredient.quantity.map { $0 * servingsMultiplier }

            if let existing = itemsByKey[key] {
                guard !existing.sourceRecipeIDs.contains(recipe.id) else { continue }
                let combined = merger.merge([
                    ShoppingMergeInput(recipeID: recipe.id, item: existing.item, quantity: existing.quantity, unit: existing.unit),
                    ShoppingMergeInput(recipeID: recipe.id, item: ingredient.item, quantity: scaledQuantity, unit: ingredient.unit),
                ]).first
                existing.quantity = combined?.quantity
                existing.unit = combined?.unit
                // CK-06: a new recipe needs this again — a line checked off
                // last week must not look already bought.
                existing.isChecked = false
                if !existing.sourceRecipeIDs.contains(recipe.id) {
                    existing.sourceRecipeIDs.append(recipe.id)
                }
            } else {
                let newItem = ShoppingItem(
                    item: ingredient.item,
                    quantity: scaledQuantity,
                    unit: ingredient.unit,
                    aisle: AisleCategorizer.aisle(forItem: ingredient.item),
                    sourceRecipeIDs: [recipe.id]
                )
                modelContext.insert(newItem)
                itemsByKey[key] = newItem
            }
        }

        try modelContext.save()
    }

    /// Spec §5.6's pantry toggle in reverse: when a staple runs out and gets
    /// removed from Pantry Staples (`PantryStaplesView`), it should show up
    /// as something to buy rather than just silently stop being excluded.
    /// A no-op if it's already on the list.
    ///
    /// - Parameter storeID: 2.3.1 store to file it under (`nil` = Any
    ///   store). If the item is already listed under Any store, it's moved
    ///   to that store instead of being added twice.
    func addManualItem(named itemName: String, storeID: UUID? = nil) throws {
        let key = normalize(itemName)
        if let existing = try modelContext.fetch(FetchDescriptor<ShoppingItem>()).first(where: { normalize($0.item) == key }) {
            // Adding it by hand makes it the user's too, so removing the
            // recipe it came from keeps it (RecipeItemRemoval).
            existing.isManual = true
            if let storeID, existing.storeID == nil {
                existing.storeID = storeID
            }
            try modelContext.save()
            return
        }

        let newItem = ShoppingItem(
            item: itemName,
            aisle: AisleCategorizer.aisle(forItem: itemName),
            isManual: true,
            storeID: storeID
        )
        modelContext.insert(newItem)
        try modelContext.save()
    }

    /// 2.5.0 Siri / Shortcuts. Like `addManualItem`, but an item already on
    /// the list that was checked off comes back unchecked (you need it again),
    /// and a spoken count bumps an existing plain count ("2 lemons" + "3
    /// lemons" = 5). Returns whether the item was new to the list.
    @discardableResult
    func addVoiceItem(named itemName: String, quantity: Double?) throws -> Bool {
        let key = normalize(itemName)
        guard !key.isEmpty else { return false }
        if let existing = try modelContext.fetch(FetchDescriptor<ShoppingItem>()).first(where: { normalize($0.item) == key }) {
            existing.isManual = true
            existing.isChecked = false
            if let quantity {
                if existing.unit == nil, let old = existing.quantity {
                    existing.quantity = old + quantity
                } else if existing.quantity == nil, existing.unit == nil {
                    existing.quantity = quantity
                }
            }
            try modelContext.save()
            return false
        }
        let newItem = ShoppingItem(
            item: itemName,
            quantity: quantity,
            aisle: AisleCategorizer.aisle(forItem: itemName),
            isManual: true
        )
        modelContext.insert(newItem)
        try modelContext.save()
        return true
    }

    /// 2.5.0 Siri "remove X from my list": checks the item off (same as
    /// tapping it in the list) rather than deleting, so it leaves the active
    /// list but nothing is lost and it can be un-checked. Plural-tolerant
    /// ("egg" matches "eggs"). Returns the names actually checked off.
    @discardableResult
    func checkOffVoiceItem(named itemName: String) throws -> [String] {
        let key = GroceryVocabulary.key(itemName)
        guard !key.isEmpty else { return [] }
        let matches = try modelContext.fetch(FetchDescriptor<ShoppingItem>())
            .filter { !$0.isChecked && GroceryVocabulary.key($0.item) == key }
        for m in matches { m.isChecked = true }
        if !matches.isEmpty { try modelContext.save() }
        return matches.map(\.item)
    }

    /// The other direction: when an item is newly marked a pantry staple,
    /// prune it from the shopping list if it's already sitting there from an
    /// earlier "Add to Shopping List" — no reason to keep it on the list to
    /// buy something you just said you always have. Returns whether
    /// anything was actually removed, so the caller can decide whether a
    /// "removed from your list" confirmation is worth showing.
    @discardableResult
    func removeItem(named itemName: String) throws -> Bool {
        let key = normalize(itemName)
        let matches = try modelContext.fetch(FetchDescriptor<ShoppingItem>()).filter { normalize($0.item) == key }
        guard !matches.isEmpty else { return false }
        for match in matches {
            modelContext.delete(match)
        }
        try modelContext.save()
        return true
    }

    private func normalize(_ item: String) -> String {
        item.trimmingCharacters(in: .whitespaces).lowercased()
    }

    // MARK: - Stores (2.3.1)

    enum StoreError: LocalizedError {
        case invalidName(String)
        var errorDescription: String? {
            switch self { case .invalidName(let why): why }
        }
    }

    private func allStores() throws -> [ShoppingStore] {
        try modelContext.fetch(FetchDescriptor<ShoppingStore>())
    }

    @discardableResult
    func createStore(named raw: String) throws -> ShoppingStore {
        let stores = try allStores()
        if let problem = ShoppingStores.localizedProblem(withName: raw, existing: stores) { throw StoreError.invalidName(problem) }
        let store = ShoppingStore(name: ShoppingStores.cleanName(raw), sortOrder: (stores.map(\.sortOrder).max() ?? -1) + 1)
        modelContext.insert(store)
        try modelContext.save()
        return store
    }

    func rename(_ store: ShoppingStore, to raw: String) throws {
        if let problem = ShoppingStores.localizedProblem(withName: raw, existing: try allStores(), excluding: store.id) {
            throw StoreError.invalidName(problem)
        }
        store.name = ShoppingStores.cleanName(raw)
        try modelContext.save()
    }

    /// Deletes the store; its items move to Any store (nothing is lost).
    func delete(_ store: ShoppingStore) throws {
        let id = store.id
        for item in try modelContext.fetch(FetchDescriptor<ShoppingItem>()) where item.storeID == id {
            item.storeID = nil
        }
        modelContext.delete(store)
        try modelContext.save()
    }

    /// Saves a new order (the given stores, top to bottom).
    func reorder(_ ordered: [ShoppingStore]) throws {
        for (index, store) in ordered.enumerated() where store.sortOrder != index {
            store.sortOrder = index
        }
        try modelContext.save()
    }

    func assign(_ item: ShoppingItem, to storeID: UUID?) {
        item.storeID = storeID
        try? modelContext.save()
    }
}
