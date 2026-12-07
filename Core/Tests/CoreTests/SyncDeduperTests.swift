import Foundation
import SwiftData
import Testing
@testable import Core

@Suite("SyncDeduper")
struct SyncDeduperTests {
    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: SharedModelContainer.schema,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        return ModelContext(container)
    }

    /// Simulates a copy of a sample that arrived from another device.
    private func remoteSampleCopy(_ dish: SampleDinner.Dish, id: UUID = UUID(), createdAt: Date) -> Recipe {
        let recipe = SampleDinner.makeRecipe(dish, photo: nil)
        recipe.id = id
        recipe.createdAt = createdAt
        return recipe
    }

    @Test("Samples get the same stable id on every device")
    func stableIDs() throws {
        let a = try SampleDinner.seed(in: makeContext())
        let b = try SampleDinner.seed(in: makeContext())
        #expect(a.map(\.id) == b.map(\.id))
        #expect(Set(a.map(\.id)).count == 2)
    }

    @Test("A second device's sample dinner collapses to one copy per dish")
    func secondDevice() throws {
        let context = try makeContext()
        try SampleDinner.seed(in: context)
        // The other device's copies sync in (same stable ids).
        for dish in SampleDinner.dishes {
            context.insert(remoteSampleCopy(dish, id: SampleDinner.stableID(for: dish), createdAt: .distantPast))
        }
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<Recipe>()) == 4)
        let result = try SyncDeduper.run(in: context)
        #expect(result.removedSampleCopies == 2)
        let left = try context.fetch(FetchDescriptor<Recipe>())
        #expect(left.count == 2)
        #expect(Set(left.map(\.title)) == Set(SampleDinner.dishes.map(\.title)))
    }

    @Test("A pre-2.2 sample (random id) is replaced by the stable-id copy, on every device alike")
    func legacySampleAfterReinstall() throws {
        let context = try makeContext()
        let legacy = remoteSampleCopy(SampleDinner.dishes[0], createdAt: .distantPast)
        context.insert(legacy)
        try SampleDinner.seed(in: context) // new install seeds again before iCloud finished
        // seed() matched by title, so no duplicate was made at all
        #expect(try context.fetchCount(FetchDescriptor<Recipe>()) == 2)
        // ...but if the old copy only arrives after seeding:
        let context2 = try makeContext()
        try SampleDinner.seed(in: context2)
        context2.insert(remoteSampleCopy(SampleDinner.dishes[0], createdAt: .distantPast))
        try context2.save()
        let removed = SyncDeduper.redundantSamples(in: try context2.fetch(FetchDescriptor<Recipe>()))
        #expect(removed.count == 1)
        #expect(removed[0].id != SampleDinner.stableID(for: SampleDinner.dishes[0]), "the stable copy is the keeper")
    }

    @Test("User recipes are never removed, even with a sample's title")
    func userRecipesUntouched() throws {
        let context = try makeContext()
        try SampleDinner.seed(in: context)
        let mine = Recipe(title: SampleDinner.dishes[0].title)
        let mine2 = Recipe(title: SampleDinner.dishes[0].title)
        context.insert(mine); context.insert(mine2)
        try context.save()
        let result = try SyncDeduper.run(in: context)
        #expect(result.removedSampleCopies == 0)
        #expect(try context.fetchCount(FetchDescriptor<Recipe>()) == 4)
    }

    @Test("Free tier: duplicated samples never count; synced own recipes do")
    func freeTierWithSyncedRecipes() throws {
        let context = try makeContext()
        try SampleDinner.seed(in: context)
        for dish in SampleDinner.dishes { context.insert(remoteSampleCopy(dish, createdAt: .distantPast)) }
        for i in 0..<14 { context.insert(Recipe(title: "Synced \(i)")) }
        try context.save()
        let all = try context.fetch(FetchDescriptor<Recipe>())
        #expect(FreeTier.countedRecipeCount(all) == 14)
        #expect(FreeTier.canAddRecipe(existingCount: 14, isPro: false))
        context.insert(Recipe(title: "From the iPad"))
        try context.save()
        let count = FreeTier.countedRecipeCount(try context.fetch(FetchDescriptor<Recipe>()))
        #expect(count == 15)
        #expect(!FreeTier.canAddRecipe(existingCount: count, isPro: false))
        #expect(FreeTier.canAddRecipe(existingCount: count, isPro: true))
        try SyncDeduper.run(in: context)
        #expect(FreeTier.countedRecipeCount(try context.fetch(FetchDescriptor<Recipe>())) == 15, "dedupe doesn't change the count")
    }

    @Test("Two plans for the same day merge without losing or doubling items")
    func mealPlanMerge() throws {
        let context = try makeContext()
        let day = Calendar.current.startOfDay(for: Date())
        let r1 = UUID(), r2 = UUID(), r3 = UUID()
        let shared = MealPlanItem(recipeID: r1, course: .main)
        context.insert(MealPlanDay(date: day, items: [shared, MealPlanItem(recipeID: r2, course: .side)]))
        context.insert(MealPlanDay(date: day.addingTimeInterval(3600), items: [shared, MealPlanItem(recipeID: r3, course: .dessert), MealPlanItem(recipeID: r2, course: .side)]))
        context.insert(MealPlanDay(date: Calendar.current.date(byAdding: .day, value: 1, to: day)!, items: [MealPlanItem(recipeID: r1, course: .main)]))
        try context.save()
        let result = try SyncDeduper.run(in: context)
        #expect(result.mergedMealPlanDays == 1)
        let days = try context.fetch(FetchDescriptor<MealPlanDay>(sortBy: [SortDescriptor(\.date)]))
        #expect(days.count == 2)
        #expect(days[0].items.compactMap(\.recipeID) == [r1, r2, r3])
    }

    @Test("Pantries merge into one")
    func pantryMerge() throws {
        let context = try makeContext()
        context.insert(Pantry(stapleItems: ["salt", "Olive oil"]))
        context.insert(Pantry(stapleItems: ["olive oil", "pepper"]))
        try context.save()
        try SyncDeduper.run(in: context)
        let pantries = try context.fetch(FetchDescriptor<Pantry>())
        #expect(pantries.count == 1)
        #expect(Set(pantries[0].stapleItems.map { $0.lowercased() }) == ["salt", "olive oil", "pepper"])
    }

    @Test("Nothing to do is a no-op")
    func noop() throws {
        let context = try makeContext()
        try SampleDinner.seed(in: context)
        #expect(try SyncDeduper.run(in: context).changed == false)
    }
}
