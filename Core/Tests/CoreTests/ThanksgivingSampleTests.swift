import Foundation
import SwiftData
import Testing
@testable import Core

@Suite("Thanksgiving sample (2.3.0)")
struct ThanksgivingSampleTests {
    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: SharedModelContainer.schema,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        return ModelContext(container)
    }

    @Test("Five dishes: turkey, stuffing, mashed potatoes, green beans, pumpkin pie, all with steps and timers")
    func dishes() {
        let keys = SampleDinner.thanksgivingDishes.map(\.key)
        #expect(keys == ["turkey", "stuffing", "mashed", "greenbeans", "pie"])
        for dish in SampleDinner.thanksgivingDishes {
            let recipe = SampleDinner.makeRecipe(dish, photo: nil)
            #expect((recipe.ingredients ?? []).count >= 5, "\(dish.title)")
            #expect((recipe.steps ?? []).count >= 5, "\(dish.title)")
            #expect(!(recipe.steps ?? []).flatMap(\.timers).isEmpty, "\(dish.title) needs at least one timer")
        }
    }

    @Test("Stable, unique ids across every sample dish (iCloud dedupe)")
    func stableIDs() {
        let ids = SampleDinner.allDishes.map(SampleDinner.stableID(for:))
        #expect(Set(ids).count == SampleDinner.allDishes.count)
        #expect(!ids.contains(UUID(uuidString: "C1EA7E00-5A4D-4D00-8000-0000000000FF")!))
        #expect(Set(SampleDinner.allDishes.map(\.title)).count == SampleDinner.allDishes.count)
    }

    @Test("Turkey is the longest dish, and the whole plan is realistic (4 to 6 hours)")
    func timings() {
        let inputs = SampleDinner.thanksgivingDishes.map { SampleDinner.makeRecipe($0, photo: nil).cookPlanDish() }
        let turkey = inputs[0]
        for other in inputs.dropFirst() { #expect(turkey.totalSeconds > other.totalSeconds, "\(other.name)") }
        let total = CookPlanner().totalDuration(dishes: inputs)
        #expect(total >= 4 * 3600 && total <= 6 * 3600, "total \(total)")
        // Roast step reads as 2 h 45 min, passive.
        let roast = turkey.steps.first { $0.text.contains("roast for") }
        #expect(roast?.durationSeconds == 165 * 60)
        #expect(roast?.kind == .passive)
    }

    @Test("Seeding Thanksgiving twice never duplicates, keeps the weeknight samples separate")
    func idempotent() throws {
        let context = try makeContext()
        try SampleDinner.seed(in: context)
        let a = try SampleDinner.seed(.thanksgiving, in: context)
        let b = try SampleDinner.seed(.thanksgiving, in: context)
        #expect(a.map(\.id) == b.map(\.id))
        #expect(a.map(\.id) == SampleDinner.thanksgivingDishes.map(SampleDinner.stableID(for:)))
        #expect(try context.fetchCount(FetchDescriptor<Recipe>()) == 7)
    }

    @Test("Free tier: samples never count, so the 15-recipe cap is unaffected")
    func freeTier() throws {
        let context = try makeContext()
        for i in 0..<14 { context.insert(Recipe(title: "Mine \(i)")) }
        try context.save()
        try SampleDinner.seed(.thanksgiving, in: context)
        try SampleDinner.seed(.thanksgiving, in: context)
        try SampleDinner.seed(.dinner, in: context)
        let all = try context.fetch(FetchDescriptor<Recipe>())
        #expect(all.count == 21)
        #expect(FreeTier.countedRecipeCount(all) == 14)
    }

    @Test("SyncDeduper removes a second Thanksgiving copy and keeps the stable-id one")
    func dedupe() throws {
        let context = try makeContext()
        try SampleDinner.seed(.thanksgiving, in: context)
        let copy = SampleDinner.makeRecipe(SampleDinner.thanksgivingDishes[0], photo: nil)
        copy.id = UUID()
        context.insert(copy)
        try context.save()
        let result = try SyncDeduper.run(in: context)
        #expect(result.removedSampleCopies == 1)
        let left = try SampleDinner.samples(in: context)
        #expect(left.count == 5)
        #expect(left.contains { $0.id == SampleDinner.stableID(for: SampleDinner.thanksgivingDishes[0]) })
    }

    @Test("Sample-only plans are free whatever the dish count; own recipes keep the limit")
    func cookTogetherLimit() {
        #expect(CookPlanLimits.allows(dishCount: 5, isPro: false, onlySampleRecipes: true))
        #expect(!CookPlanLimits.allows(dishCount: 5, isPro: false, onlySampleRecipes: false))
    }

    @Test("Deep links parse to the right menu")
    func deepLinks() {
        #expect(SampleDinner.Menu(url: URL(string: "cleaver://sample/thanksgiving")!) == .thanksgiving)
        #expect(SampleDinner.Menu(url: URL(string: "cleaver://sample/dinner")!) == .dinner)
        #expect(SampleDinner.Menu(url: URL(string: "CLEAVER://sample/Thanksgiving")!) == .thanksgiving)
        #expect(SampleDinner.Menu(url: URL(string: "cleaver://sample/nope")!) == nil)
        #expect(SampleDinner.Menu(url: URL(string: "cleaver://import")!) == nil)
        #expect(SampleDinner.Menu.thanksgiving.deepLink.absoluteString == "cleaver://sample/thanksgiving")
    }
}
