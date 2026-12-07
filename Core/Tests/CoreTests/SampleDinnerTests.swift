import Foundation
import SwiftData
import Testing
@testable import Core

@Suite("SampleDinner")
struct SampleDinnerTests {
    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: SharedModelContainer.schema,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        return ModelContext(container)
    }

    private func count(_ context: ModelContext) throws -> Int {
        try context.fetchCount(FetchDescriptor<Recipe>())
    }

    @Test("Seeding adds a main and a side, flagged as samples, with ingredients and steps")
    func seeds() throws {
        let context = try makeContext()
        let recipes = try SampleDinner.seed(in: context, photos: ["salmon": Data([1, 2, 3])])
        #expect(recipes.count == 2)
        #expect(recipes.map(\.effectiveCourse) == [.main, .side])
        #expect(recipes.allSatisfy { $0.isSampleRecipe })
        #expect(recipes.allSatisfy { !($0.ingredients ?? []).isEmpty && ($0.steps ?? []).count >= 3 })
        #expect(recipes[0].heroImage == Data([1, 2, 3]))
        #expect(recipes[1].heroImage == nil, "a dish without a supplied photo just has none")
    }

    @Test("Tapping twice never duplicates; the same recipes come back")
    func idempotent() throws {
        let context = try makeContext()
        let first = try SampleDinner.seed(in: context)
        let second = try SampleDinner.seed(in: context)
        do { let v = try count(context); #expect(v == 2) }
        #expect(first.map(\.id) == second.map(\.id))
    }

    @Test("If one sample was deleted, seeding restores only the missing one")
    func restoresMissing() throws {
        let context = try makeContext()
        let first = try SampleDinner.seed(in: context)
        context.delete(first[1])
        try context.save()
        do { let v = try count(context); #expect(v == 1) }
        let again = try SampleDinner.seed(in: context)
        do { let v = try count(context); #expect(v == 2) }
        #expect(again[0].id == first[0].id)
    }

    @Test("Removing samples deletes only samples — never the user's own recipes — and their children")
    func removeOnlySamples() throws {
        let context = try makeContext()
        let mine = Recipe(title: "Grandma's Chili")
        mine.steps = [Step(order: 0, text: "Simmer for 30 minutes.")]
        context.insert(mine)
        try context.save()
        try SampleDinner.seed(in: context)
        do { let v = try count(context); #expect(v == 3) }

        let removed = try SampleDinner.removeAll(in: context)
        #expect(removed == 2)
        let left = try context.fetch(FetchDescriptor<Recipe>())
        #expect(left.map(\.title) == ["Grandma's Chili"])
        do { let v = try context.fetchCount(FetchDescriptor<Step>()); #expect(v == 1, "sample steps were deleted with their recipes") }
        do { let v = try context.fetchCount(FetchDescriptor<Ingredient>()); #expect(v == 0) }
        do { let v = try SampleDinner.removeAll(in: context); #expect(v == 0) }
    }

    @Test("Recipes created before the isSample field existed (nil) are not samples")
    func legacyRecipeIsNotSample() throws {
        let context = try makeContext()
        let legacy = Recipe(title: "Old recipe")
        context.insert(legacy)
        try context.save()
        #expect(legacy.isSample == nil)
        #expect(!legacy.isSampleRecipe)
        let none = try SampleDinner.samples(in: context)
        #expect(none.isEmpty)
    }

    @Test("Samples don't count toward the 15-recipe free cap")
    func capExclusion() throws {
        let context = try makeContext()
        for i in 1...14 { context.insert(Recipe(title: "Mine \(i)")) }
        try SampleDinner.seed(in: context)
        let all = try context.fetch(FetchDescriptor<Recipe>())
        #expect(all.count == 16)
        #expect(FreeTier.countedRecipeCount(all) == 14)
        #expect(FreeTier.canAddRecipe(existingCount: FreeTier.countedRecipeCount(all), isPro: false), "14 of the user's own recipes + 2 samples can still add the 15th")
        context.insert(Recipe(title: "Mine 15"))
        let full = try context.fetch(FetchDescriptor<Recipe>())
        #expect(!FreeTier.canAddRecipe(existingCount: FreeTier.countedRecipeCount(full), isPro: false), "the cap still applies to the user's own recipes")
        #expect(FreeTier.allowedCount(adding: 5, existingCount: FreeTier.countedRecipeCount(all), isPro: false) == 1)
        #expect(FreeTier.countedRecipeCount(total: 17, samples: 2) == 15)
        #expect(FreeTier.countedRecipeCount(total: 1, samples: 2) == 0)
    }

    @Test("The sample dinner is exactly within the free Cook Together limit and each dish has one timed, hands-off step")
    func withinFreeLimit() {
        #expect(SampleDinner.dishes.count == 2)
        #expect(CookPlanLimits.allows(dishCount: SampleDinner.dishes.count, isPro: false))
        for dish in SampleDinner.dishes {
            let recipe = SampleDinner.makeRecipe(dish, photo: nil)
            let timers = (recipe.steps ?? []).flatMap(\.timers)
            #expect(timers.count == 1, "\(dish.title) should have exactly one timer")
            #expect((timers.first?.seconds ?? 0) >= 10 * 60)
        }
        #expect(Set(SampleDinner.dishes.map(\.title)).count == 2)
        #expect(SampleDinner.dishes.map(\.course) == [.main, .side])
    }

    @Test("refreshPhotos swaps the photo on existing samples only, and only when it differs")
    func refreshPhotosSwapsOnlyChanged() throws {
        let context = try makeContext()
        let old = Data([1, 2, 3])
        try SampleDinner.seed(in: context, photos: ["salmon": old, "potatoes": old])
        let own = Recipe(title: "My own recipe")
        context.insert(own)
        try context.save()
        let new = Data([9, 9, 9])
        #expect(try SampleDinner.refreshPhotos(in: context, photos: ["salmon": new]) == 1)
        #expect(try SampleDinner.refreshPhotos(in: context, photos: ["salmon": new]) == 0)
        let samples = try SampleDinner.samples(in: context)
        #expect(samples.first { $0.title == SampleDinner.dishes[0].title }?.heroImage == new)
        #expect(samples.first { $0.title == SampleDinner.dishes[1].title }?.heroImage == old)
        #expect(own.heroImage == nil)
    }
}
