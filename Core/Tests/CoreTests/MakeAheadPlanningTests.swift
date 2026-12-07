import Foundation
import Testing
@testable import Core

@Suite("Make-ahead steps and duration sanity (2.4.0)")
struct MakeAheadPlanningTests {
    let builder = CookPlanDishBuilder()

    private func casserole() -> CookPlanDishInput {
        builder.dish(title: "Sausage & Bacon Breakfast Casserole", steps: [
            CookPlanRecipeStep(text: "Brown the sausage and bacon in a skillet, about 10 minutes. Drain.", timers: []),
            CookPlanRecipeStep(text: "Layer bread cubes, meat and cheese in a greased 9x13 dish.", timers: []),
            CookPlanRecipeStep(text: "Whisk eggs, milk, mustard and salt; pour over the top.", timers: []),
            CookPlanRecipeStep(text: "Cover and refrigerate overnight, 8 to 24 hours.", timers: []),
            CookPlanRecipeStep(text: "Preheat the oven to 350°F and let the casserole stand 30 minutes.", timers: []),
            CookPlanRecipeStep(text: "Bake uncovered 45 to 50 minutes, until set.", timers: []),
        ])
    }

    @Test("regular ranges keep the high end; make-ahead ranges use the low end")
    func rangeEnds() {
        let dish = casserole()
        #expect(dish.steps[5].durationSeconds == 50 * 60)
        #expect(dish.steps[3].durationSeconds == 8 * 3600)
        let marinade = builder.dish(title: "Chicken", steps: [
            CookPlanRecipeStep(text: "Marinate in the fridge 4 to 12 hours.", timers: []),
        ])
        #expect(marinade.steps[0].isMakeAhead)
        #expect(marinade.steps[0].durationSeconds == 4 * 3600)
    }

    @Test("overnight chill is make-ahead, scheduled 8 h not 24 h")
    func overnight() {
        let dish = casserole()
        #expect(dish.steps[3].isMakeAhead)
        #expect(dish.steps[3].kind == .passive)
        #expect(dish.steps[3].durationSeconds == 8 * 3600)
        #expect(dish.steps.filter(\.isMakeAhead).count == 1)
    }

    @Test("cooking time excludes the make-ahead phase; total does not")
    func cookingTime() {
        let dish = casserole()
        #expect(dish.cookingSeconds == 30 * 60 + 50 * 60)
        #expect(dish.cookingSeconds < 2 * 3600)
        #expect(dish.totalSeconds > 8 * 3600)
        let planner = CookPlanner()
        let serve = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let plan = planner.plan(dishes: [dish], serveTime: serve)
        #expect(plan.hasMakeAhead)
        #expect(plan.cookingDuration == TimeInterval(dish.cookingSeconds))
        #expect(plan.startTime < serve.addingTimeInterval(-8 * 3600))   // chill sits the night before
        #expect(planner.cookingDuration(dishes: [dish]) < 2 * 3600)
        #expect(planner.earliestServeTime(now: serve, dishes: [dish]) == serve.addingTimeInterval(TimeInterval(dish.cookingSeconds)))
    }

    @Test("note wording")
    func note() {
        #expect(CookPlanMakeAhead.note(steps: casserole().makeAheadSteps) == "plus overnight chill (make ahead)")
        let marinade = builder.dish(title: "Steak", steps: [
            CookPlanRecipeStep(text: "Marinate the steak in the fridge for 4 hours.", timers: []),
            CookPlanRecipeStep(text: "Grill 5 minutes per side.", timers: []),
        ])
        #expect(CookPlanMakeAhead.note(steps: marinade.makeAheadSteps) == "plus 4 hr marinate (make ahead)")
        #expect(CookPlanMakeAhead.note(steps: []) == nil)
    }

    @Test("short rests and simmering are not make-ahead")
    func shortNotAhead() {
        let dish = builder.dish(title: "Soup", steps: [
            CookPlanRecipeStep(text: "Simmer for 1 hour.", timers: []),
            CookPlanRecipeStep(text: "Let rest 10 minutes.", timers: []),
            CookPlanRecipeStep(text: "Let the dough rise 1 hour.", timers: []),
        ])
        #expect(dish.steps.allSatisfy { !$0.isMakeAhead })
        #expect(dish.cookingSeconds == dish.totalSeconds)
    }

    @Test("long active-looking steps become passive and passive steps are capped")
    func caps() {
        let dish = builder.dish(title: "Pot Roast", steps: [
            CookPlanRecipeStep(text: "Cook on low for 3 hours.", timers: []),
            CookPlanRecipeStep(text: "Smoke the brisket for 18 hours.", timers: []),
        ])
        #expect(dish.steps[0].kind == .passive)
        #expect(dish.steps[1].durationSeconds == CookPlanDishBuilder.passiveCapSeconds)
    }

    @Test("parser: compound and range durations")
    func parser() {
        let ex = TimerExtractor()
        #expect(ex.extractTimers(from: "Bake 1 hr 25 min").first?.seconds == 85 * 60)
        let range = ex.extractTimers(from: "Refrigerate 8 to 24 hours").first
        #expect(range?.seconds == 8 * 3600)
        #expect(range?.rangeMaxSeconds == 24 * 3600)
        #expect(ex.extractTimers(from: "Bake 25 minutes").first?.seconds == 25 * 60)
    }

    // Sample casserole (on-device timeline): preheat first, then assembly, then chill.
    private func sampleCasserole() -> CookPlanDishInput {
        builder.dish(title: "Sausage & Bacon Breakfast Casserole", steps: [
            CookPlanRecipeStep(text: "Preheat oven to 375 degrees.", timers: []),
            CookPlanRecipeStep(text: "Grease your 9x12 baking dish and then layer torn bread in the bottom. Sprinkle cooked sausage and bacon over the bread. Set aside.", timers: []),
            CookPlanRecipeStep(text: "Whisk the eggs, milk and seasonings and pour over the bread.", timers: []),
            CookPlanRecipeStep(text: "Cover and refrigerate overnight.", timers: []),
            CookPlanRecipeStep(text: "Bake for 45 to 50 minutes until set.", timers: []),
        ])
    }

    @Test("assembly is Active, preheat Passive")
    func classification() {
        #expect(CookPlanDishBuilder.isPassive("grease your 9x12 baking dish and then layer torn bread in the bottom. sprinkle cooked sausage and bacon over the bread. set aside.") == false)
        #expect(CookPlanDishBuilder.isPassive("preheat oven to 375 degrees."))
        #expect(CookPlanDishBuilder.isPassive("whisk the eggs and pour over the bread.") == false)
        #expect(CookPlanDishBuilder.isPassive("layer the noodles and bake for 30 minutes."))
        #expect(CookPlanDishBuilder.isPassive("set aside to cool."))
    }

    @Test("preheat moves to the day of, right before the bake")
    func preheatDayOf() {
        let dish = sampleCasserole()
        #expect(dish.steps.map { String($0.text.prefix(5)) } == ["Greas", "Whisk", "Cover", "Prehe", "Bake "])
        #expect(dish.steps[0].kind == .active)
        #expect(dish.steps[3].kind == .passive)
        #expect(!dish.steps[3].isMakeAhead)
        #expect(dish.steps[2].isMakeAhead)
        let serve = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let plan = CookPlanner().plan(dishes: [dish], serveTime: serve)
        let preheat = plan.items.first { $0.stepText.hasPrefix("Preheat") }!
        let chill = plan.items.first(where: \.isMakeAhead)!
        #expect(preheat.start >= chill.end)
        #expect(!plan.isInMakeAheadPhase(preheat))
        // Header "make ahead: start" is the assembly, not the preheat.
        #expect(plan.startTime == plan.items.first { $0.stepText.hasPrefix("Grease") }!.start)
        #expect(plan.cookingDuration == TimeInterval(dish.cookingSeconds))
    }
}
