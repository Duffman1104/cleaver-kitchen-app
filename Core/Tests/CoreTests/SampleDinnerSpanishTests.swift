import Foundation
import SwiftData
import Testing
@testable import Core

/// L10N-ES: the Spanish sample menus must be the same dishes as the English
/// ones and plan the same way in Cook Together (same step kinds, durations
/// and make-ahead flags), so a Spanish timeline matches the English one.
@Suite("Spanish sample menus (L10N-ES)")
struct SampleDinnerSpanishTests {
    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: SharedModelContainer.schema,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        return ModelContext(container)
    }

    private func planInput(_ recipe: Recipe) -> CookPlanDishInput {
        let steps = (recipe.steps ?? []).sorted { $0.order < $1.order }
            .map { CookPlanRecipeStep(text: $0.text, timers: $0.timers) }
        return CookPlanDishBuilder().dish(
            title: recipe.title, prepMinutes: recipe.prepMinutes, cookMinutes: recipe.cookMinutes, steps: steps
        )
    }

    @Test("Every sample dish has Spanish text with the same ingredient and step counts")
    func coverage() {
        for dish in SampleDinner.allDishes {
            let es = SampleDinnerSpanish.dish(forKey: dish.key)
            #expect(es != nil, "\(dish.key)")
            #expect(es?.ingredients.count == dish.ingredients.count, "\(dish.key) ingredients")
            #expect(es?.steps.count == dish.steps.count, "\(dish.key) steps")
            #expect(es?.title != dish.title, "\(dish.key) title translated")
        }
        #expect(Set(SampleDinner.allDishes.flatMap(SampleDinner.titles(for:))).count == SampleDinner.allDishes.count * 2)
    }

    @Test("A Spanish sample keeps the English quantities, units, aisles, timers and stable id")
    func sameData() {
        for dish in SampleDinner.allDishes {
            let en = SampleDinner.makeRecipe(dish, photo: nil)
            let es = SampleDinner.makeRecipe(dish, photo: nil, language: .spanish)
            #expect(es.id == en.id)
            #expect(es.title == SampleDinnerSpanish.dish(forKey: dish.key)?.title)
            #expect(es.sourceName == SampleDinnerSpanish.sourceName)
            let enIngredients = (en.ingredients ?? []).sorted { $0.order < $1.order }
            let esIngredients = (es.ingredients ?? []).sorted { $0.order < $1.order }
            #expect(enIngredients.map(\.quantity) == esIngredients.map(\.quantity), "\(dish.key)")
            #expect(enIngredients.map(\.unit) == esIngredients.map(\.unit), "\(dish.key)")
            #expect(enIngredients.map(\.aisle) == esIngredients.map(\.aisle), "\(dish.key)")
            let enSteps = (en.steps ?? []).sorted { $0.order < $1.order }
            let esSteps = (es.steps ?? []).sorted { $0.order < $1.order }
            #expect(enSteps.map { $0.timers.map(\.seconds) } == esSteps.map { $0.timers.map(\.seconds) }, "\(dish.key)")
            #expect(enSteps.map { $0.timers.map(\.rangeMaxSeconds) } == esSteps.map { $0.timers.map(\.rangeMaxSeconds) }, "\(dish.key)")
        }
    }

    @Test("Spanish steps plan exactly like the English ones in Cook Together")
    func samePlan() {
        for dish in SampleDinner.allDishes {
            let en = planInput(SampleDinner.makeRecipe(dish, photo: nil))
            let es = planInput(SampleDinner.makeRecipe(dish, photo: nil, language: .spanish))
            #expect(en.steps.count == es.steps.count, "\(dish.key)")
            for (index, (a, b)) in zip(en.steps, es.steps).enumerated() {
                #expect(a.kind == b.kind, "\(dish.key) step \(index + 1): \(b.text)")
                #expect(a.durationSeconds == b.durationSeconds, "\(dish.key) step \(index + 1): \(b.text)")
                #expect(a.isMakeAhead == b.isMakeAhead, "\(dish.key) step \(index + 1): \(b.text)")
            }
            #expect(en.totalSeconds == es.totalSeconds, "\(dish.key)")
        }
    }

    @Test("Seeding in Spanish then English (or the reverse) never duplicates")
    func noDuplicates() throws {
        let context = try makeContext()
        let a = try SampleDinner.seed(.thanksgiving, in: context, language: .spanish)
        let b = try SampleDinner.seed(.thanksgiving, in: context)
        #expect(a.map(\.id) == b.map(\.id))
        #expect(b.first?.title == "Pavo asado con mantequilla de hierbas")
        // An older English copy with a random id is still recognised.
        let old = SampleDinner.makeRecipe(SampleDinner.dishes[0], photo: nil)
        old.id = UUID()
        context.insert(old)
        try context.save()
        let c = try SampleDinner.seed(.dinner, in: context, language: .spanish)
        #expect(c.first?.id == old.id)
        #expect(SampleDinner.dish(for: b[0])?.key == "turkey")
    }

    @Test("Thanksgiving: the turkey roast is not a make-ahead step and the oven heats before it")
    func turkeyRoastNotMakeAhead() {
        let turkey = planInput(SampleDinner.makeRecipe(SampleDinner.thanksgivingDishes[0], photo: nil))
        let roast = turkey.steps.firstIndex { $0.text.contains("roast for") }
        let preheat = turkey.steps.firstIndex { $0.text.hasPrefix("Heat the oven") }
        #expect(roast != nil && preheat != nil)
        if let roast, let preheat {
            #expect(!turkey.steps[roast].isMakeAhead)
            #expect(preheat < roast)
        }
        // "so the filling sets" still makes the pie's 2-hour cool a make-ahead step.
        let pie = planInput(SampleDinner.makeRecipe(SampleDinner.thanksgivingDishes[4], photo: nil))
        #expect(pie.steps.contains { $0.isMakeAhead })
    }
}
