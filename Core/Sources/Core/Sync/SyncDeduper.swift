import Foundation
import SwiftData

/// iCloud sync (2.2.0) can bring back copies of records that are meant to be
/// one-of-a-kind: the built-in sample dinner seeded on two devices (or seeded
/// again after a reinstall, before the old copy came down from iCloud), the
/// same calendar day planned on two devices, and the single `Pantry`.
/// CloudKit-backed SwiftData can't enforce uniqueness (`@Attribute(.unique)`
/// isn't allowed), so the app tidies up after each sync instead.
///
/// Never touches a user's own recipes: only sample recipes are ever deleted,
/// and day plans / pantries are merged (contents unioned) before the extra
/// record is removed, so nothing a user entered is lost.
public enum SyncDeduper {
    public struct Result: Equatable, Sendable {
        public var removedSampleCopies = 0
        public var mergedMealPlanDays = 0
        public var mergedPantries = 0
        /// 2.3.1: same-name shopping stores from two devices.
        public var mergedStores = 0
        public var changed: Bool { removedSampleCopies + mergedMealPlanDays + mergedPantries + mergedStores > 0 }
        public init() {}
    }

    // MARK: Pure decisions (unit-tested)

    /// The sample recipes that are extra copies of a sample already kept.
    /// Per dish it keeps the copy with the stable id (2.2.0+), else the
    /// oldest; ties broken by id so every device picks the same one.
    public static func redundantSamples(in recipes: [Recipe]) -> [Recipe] {
        var groups: [String: [Recipe]] = [:]
        for recipe in recipes where recipe.isSampleRecipe {
            guard let dish = SampleDinner.dish(for: recipe) else { continue }
            groups[dish.key, default: []].append(recipe)
        }
        var redundant: [Recipe] = []
        for (key, copies) in groups where copies.count > 1 {
            let stable = SampleDinner.allDishes.first { $0.key == key }.map(SampleDinner.stableID(for:))
            let keeper = copies.min { a, b in
                let aStable = a.id == stable, bStable = b.id == stable
                if aStable != bStable { return aStable }
                if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
                return a.id.uuidString < b.id.uuidString
            }!
            redundant += copies.filter { $0 !== keeper }
        }
        return redundant
    }

    /// Items of several plans for the same day, combined: every item kept
    /// once (by item id, then by recipe + course), in first-seen order.
    public static func mergedItems(_ lists: [[MealPlanItem]]) -> [MealPlanItem] {
        CustomMealPlan.mergedItems(lists)
    }

    /// Staples from several pantries, unioned case-insensitively, order kept.
    public static func mergedStaples(_ lists: [[String]]) -> [String] {
        var seen = Set<String>()
        return lists.flatMap { $0 }.filter { seen.insert($0.lowercased()).inserted }
    }

    // MARK: Applying to a store

    /// Runs every rule against `context` and saves if anything changed.
    @discardableResult
    public static func run(in context: ModelContext, calendar: Calendar = .current) throws -> Result {
        var result = Result()

        let recipes = try context.fetch(FetchDescriptor<Recipe>())
        let extras = redundantSamples(in: recipes)
        extras.forEach(context.delete)
        result.removedSampleCopies = extras.count

        let days = try context.fetch(FetchDescriptor<MealPlanDay>(sortBy: [SortDescriptor(\.date)]))
        let byDay = Dictionary(grouping: days) { calendar.startOfDay(for: $0.date) }
        for (_, group) in byDay where group.count > 1 {
            let keeper = group[0]
            keeper.items = mergedItems(group.map(\.items))
            for extra in group.dropFirst() {
                context.delete(extra)
                result.mergedMealPlanDays += 1
            }
        }

        let pantries = try context.fetch(FetchDescriptor<Pantry>())
        if pantries.count > 1 {
            pantries[0].stapleItems = mergedStaples(pantries.map(\.stapleItems))
            for extra in pantries.dropFirst() {
                context.delete(extra)
                result.mergedPantries += 1
            }
        }

        let stores = try context.fetch(FetchDescriptor<ShoppingStore>())
        let duplicateStores = ShoppingStores.duplicates(in: stores)
        if !duplicateStores.isEmpty {
            let items = try context.fetch(FetchDescriptor<ShoppingItem>())
            for (extra, keeper) in duplicateStores {
                for item in items where item.storeID == extra.id { item.storeID = keeper.id }
                context.delete(extra)
                result.mergedStores += 1
            }
        }

        if result.changed { try context.save() }
        return result
    }
}
