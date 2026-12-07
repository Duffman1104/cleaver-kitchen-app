import Foundation
import Testing
@testable import Core

@Suite("CookPlanner")
struct CookPlannerTests {
    private let serve = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let planner = CookPlanner()

    private func step(_ text: String, min: Int, _ kind: CookStepKind) -> CookPlanStepInput {
        CookPlanStepInput(text: text, durationSeconds: min * 60, kind: kind)
    }

    private func overlaps(_ a: CookPlanItem, _ b: CookPlanItem) -> Bool {
        a.start < b.end && b.start < a.end
    }

    @Test("empty input yields an empty plan starting at serve time")
    func empty() {
        let plan = planner.plan(dishes: [], serveTime: serve)
        #expect(plan.isEmpty)
        #expect(plan.startTime == serve)
        #expect(plan.totalDuration == 0)
        #expect(plan.dishes.isEmpty)
    }

    @Test("dishes with no steps are ignored")
    func dishWithoutSteps() {
        let plan = planner.plan(dishes: [CookPlanDishInput(name: "Nothing", steps: [])], serveTime: serve)
        #expect(plan.isEmpty)
    }

    @Test("single dish runs back to back, ends at serve time, start time computed")
    func singleDish() {
        let dish = CookPlanDishInput(name: "Salmon", steps: [
            step("Preheat", min: 10, .passive),
            step("Glaze", min: 5, .active),
            step("Roast", min: 15, .passive),
            step("Plate", min: 2, .active),
        ])
        let plan = planner.plan(dishes: [dish], serveTime: serve)
        #expect(plan.items.count == 4)
        #expect(plan.items.map(\.stepIndex) == [0, 1, 2, 3])
        #expect(plan.items.last?.end == serve)
        #expect(plan.startTime == serve.addingTimeInterval(-32 * 60))
        for (a, b) in zip(plan.items, plan.items.dropFirst()) { #expect(a.end == b.start) }
    }

    @Test("two dishes whose last steps are passive finish at the same time")
    func finishTogether() {
        let roast = CookPlanDishInput(name: "Chicken", steps: [
            step("Season", min: 5, .active),
            step("Roast", min: 60, .passive),
        ])
        let potatoes = CookPlanDishInput(name: "Potatoes", steps: [
            step("Chop", min: 10, .active),
            step("Bake", min: 30, .passive),
        ])
        let plan = planner.plan(dishes: [roast, potatoes], serveTime: serve)
        #expect(plan.dishes.count == 2)
        #expect(plan.dishes.allSatisfy { $0.finish == serve })
        #expect(plan.finishSpread == 0)
        // Longest dish drives the start time.
        #expect(plan.startTime == serve.addingTimeInterval(-65 * 60))
    }

    @Test("active steps never overlap, even across dishes")
    func activeDoNotOverlap() {
        let a = CookPlanDishInput(name: "A", steps: [
            step("a1", min: 10, .active), step("a2", min: 20, .passive), step("a3", min: 5, .active),
        ])
        let b = CookPlanDishInput(name: "B", steps: [
            step("b1", min: 10, .active), step("b2", min: 20, .passive), step("b3", min: 5, .active),
        ])
        let c = CookPlanDishInput(name: "C", steps: [step("c1", min: 15, .active)])
        let plan = planner.plan(dishes: [a, b, c], serveTime: serve)
        let active = plan.items.filter { $0.kind == .active }
        #expect(active.count == 5)
        for (i, x) in active.enumerated() {
            for y in active[(i + 1)...] { #expect(!overlaps(x, y), "\(x.stepText) overlaps \(y.stepText)") }
        }
        #expect(plan.items.allSatisfy { $0.end <= serve })
    }

    @Test("steps of one dish stay in order with no overlap")
    func dishOrderPreserved() {
        let a = CookPlanDishInput(name: "A", steps: [
            step("a1", min: 4, .active), step("a2", min: 6, .passive), step("a3", min: 3, .active),
        ])
        let b = CookPlanDishInput(name: "B", steps: [
            step("b1", min: 8, .active), step("b2", min: 3, .active),
        ])
        let plan = planner.plan(dishes: [a, b], serveTime: serve)
        for dishID in [a.id, b.id] {
            let mine = plan.items.filter { $0.dishID == dishID }.sorted { $0.stepIndex < $1.stepIndex }
            for (x, y) in zip(mine, mine.dropFirst()) { #expect(x.end <= y.start) }
        }
    }

    @Test("passive steps of different dishes may overlap each other and active steps")
    func passiveOverlapAllowed() {
        let roast = CookPlanDishInput(name: "Roast", steps: [step("Roast", min: 60, .passive)])
        let soup = CookPlanDishInput(name: "Soup", steps: [
            step("Simmer", min: 40, .passive), step("Stir in cream", min: 3, .active),
        ])
        let plan = planner.plan(dishes: [roast, soup], serveTime: serve)
        let roastItem = plan.items.first { $0.dishName == "Roast" }!
        let simmer = plan.items.first { $0.stepText == "Simmer" }!
        let cream = plan.items.first { $0.stepText == "Stir in cream" }!
        #expect(overlaps(roastItem, simmer))
        #expect(overlaps(roastItem, cream))
        // Only the longer passive step sets the start.
        #expect(plan.startTime == roastItem.start)
        #expect(plan.startTime == serve.addingTimeInterval(-60 * 60))
    }

    @Test("two dishes ending in active steps: one ends at serve time, the other just before")
    func conflictingFinalActiveSteps() {
        let a = CookPlanDishInput(name: "A", steps: [step("a", min: 5, .active)])
        let b = CookPlanDishInput(name: "B", steps: [step("b", min: 3, .active)])
        let plan = planner.plan(dishes: [a, b], serveTime: serve)
        #expect(plan.items.map(\.end).max() == serve)
        #expect(plan.finishSpread > 0)
        #expect(!overlaps(plan.items[0], plan.items[1]))
    }

    @Test("items are sorted by start time and every item has a non-negative duration")
    func sorted() {
        let a = CookPlanDishInput(name: "A", steps: [step("a1", min: 5, .active), step("a2", min: 30, .passive)])
        let b = CookPlanDishInput(name: "B", steps: [step("b1", min: 12, .active), step("b2", min: 10, .passive)])
        let plan = planner.plan(dishes: [a, b], serveTime: serve)
        #expect(plan.items.map(\.start) == plan.items.map(\.start).sorted())
        #expect(plan.items.allSatisfy { $0.durationSeconds >= 0 })
        #expect(plan.items.first?.start == plan.startTime)
    }

    @Test("timer specs are carried through to timeline items")
    func timerCarried() {
        let spec = TimerSpec(label: "20 minutes", seconds: 1200)
        let dish = CookPlanDishInput(name: "A", steps: [CookPlanStepInput(text: "Bake", durationSeconds: 1200, kind: .passive, timer: spec)])
        let plan = planner.plan(dishes: [dish], serveTime: serve)
        #expect(plan.items.first?.timer == spec)
    }

    @Test("default serve time is now + duration rounded up to the next 5 minutes")
    func defaultServeTime() {
        let cal = Calendar(identifier: .gregorian)
        let now = cal.date(from: DateComponents(timeZone: TimeZone(identifier: "UTC"), year: 2026, month: 9, day: 30, hour: 16, minute: 1, second: 20))!
        let dish = CookPlanDishInput(name: "A", steps: [step("a", min: 32, .passive)])
        let serve = planner.defaultServeTime(now: now, dishes: [dish])
        let expected = cal.date(from: DateComponents(timeZone: TimeZone(identifier: "UTC"), year: 2026, month: 9, day: 30, hour: 16, minute: 35))!
        #expect(serve == expected)
        // Exact multiples are kept, not bumped.
        let exact = cal.date(from: DateComponents(timeZone: TimeZone(identifier: "UTC"), year: 2026, month: 9, day: 30, hour: 16, minute: 0))!
        let dish5 = CookPlanDishInput(name: "A", steps: [step("a", min: 5, .passive)])
        #expect(planner.defaultServeTime(now: exact, dishes: [dish5]) == exact.addingTimeInterval(300))
    }

    @Test("shifted moves everything together")
    func shifted() {
        let dish = CookPlanDishInput(name: "A", steps: [step("a", min: 5, .active)])
        let plan = planner.plan(dishes: [dish], serveTime: serve)
        let later = plan.shifted(by: 600)
        #expect(later.serveTime == serve.addingTimeInterval(600))
        #expect(later.startTime == plan.startTime.addingTimeInterval(600))
        #expect(later.items[0].start == plan.items[0].start.addingTimeInterval(600))
    }
}

@Suite("CookPlanDishBuilder")
struct CookPlanDishBuilderTests {
    private let builder = CookPlanDishBuilder()

    @Test("uses the timer in step text; ranges use the upper bound; longest wins")
    func timerFromText() {
        let dish = builder.dish(title: "T", steps: [
            CookPlanRecipeStep(text: "Roast for 12 to 15 minutes."),
            CookPlanRecipeStep(text: "Simmer for 20 minutes, stirring every 5 minutes."),
        ])
        #expect(dish.steps[0].durationSeconds == 15 * 60)
        #expect(dish.steps[0].kind == .passive)
        #expect(dish.steps[0].timer != nil)
        #expect(dish.steps[1].durationSeconds == 20 * 60)
    }

    @Test("stored step timers take priority over text")
    func storedTimer() {
        let stored = TimerSpec(label: "x", seconds: 7 * 60)
        let dish = builder.dish(title: "T", steps: [CookPlanRecipeStep(text: "Sear for 3 minutes.", timers: [stored])])
        #expect(dish.steps[0].durationSeconds == 7 * 60)
        #expect(dish.steps[0].timer == stored)
    }

    @Test("preheat is passive, 10 minutes")
    func preheat() {
        let dish = builder.dish(title: "T", steps: [CookPlanRecipeStep(text: "Heat the oven to 425°F.")])
        #expect(dish.steps[0].kind == .passive)
        #expect(dish.steps[0].durationSeconds == 600)
    }

    @Test("untimed active steps get 2-5 minute defaults")
    func activeDefaults() {
        let dish = builder.dish(title: "T", steps: [
            CookPlanRecipeStep(text: "Whisk the glaze."),
            CookPlanRecipeStep(text: "Halve the potatoes and toss with olive oil, garlic, rosemary, salt and plenty of pepper until coated."),
        ])
        #expect(dish.steps[0].kind == .active)
        #expect(dish.steps[0].durationSeconds == 120)
        #expect(dish.steps[1].durationSeconds == 180)
    }

    @Test("untimed passive step uses leftover cook time")
    func cookTimeFallback() {
        let dish = builder.dish(title: "T", cookMinutes: 40, steps: [
            CookPlanRecipeStep(text: "Sear the chicken for 5 minutes."),
            CookPlanRecipeStep(text: "Bake until golden."),
        ])
        #expect(dish.steps[1].kind == .passive)
        #expect(dish.steps[1].durationSeconds > 5 * 60)
    }

    @Test("every step has a positive duration and the dish total is their sum")
    func positive() {
        let dish = builder.dish(title: "T", prepMinutes: 10, cookMinutes: 20, steps: [
            CookPlanRecipeStep(text: "Chop."), CookPlanRecipeStep(text: "Simmer."), CookPlanRecipeStep(text: "Serve."),
        ])
        #expect(dish.steps.allSatisfy { $0.durationSeconds > 0 })
        #expect(dish.totalSeconds == dish.steps.map(\.durationSeconds).reduce(0, +))
    }

    @Test("blank steps are skipped, not scheduled as empty rows")
    func blankStepsSkipped() {
        let dish = builder.dish(title: "T", steps: [
            CookPlanRecipeStep(text: "Chop the onion."),
            CookPlanRecipeStep(text: "   \n "),
            CookPlanRecipeStep(text: ""),
            CookPlanRecipeStep(text: "Simmer for 10 minutes."),
        ])
        #expect(dish.steps.count == 2)
        #expect(dish.steps.allSatisfy { !$0.text.isEmpty })
    }

    @Test("a recipe with no usable steps still becomes one placeholder step")
    func noStepsPlaceholder() {
        let none = builder.dish(title: "Soup", steps: [])
        #expect(none.steps.count == 1)
        #expect(none.steps[0].text == "Make Soup")
        #expect(none.steps[0].durationSeconds == CookPlanDishBuilder.placeholderStepSeconds)

        let blank = builder.dish(title: "Soup", prepMinutes: 10, cookMinutes: 20, steps: [CookPlanRecipeStep(text: " ")])
        #expect(blank.steps.count == 1)
        #expect(blank.steps[0].durationSeconds == 30 * 60)

        let plan = CookPlanner().plan(dishes: [none, builder.dish(title: "Rice", steps: [CookPlanRecipeStep(text: "Boil rice for 12 minutes.")])], serveTime: Date(timeIntervalSinceReferenceDate: 800_000_000))
        #expect(plan.dishes.count == 2)
    }

    @Test("blank title gets a readable name")
    func blankTitle() {
        let dish = builder.dish(title: "  ", steps: [CookPlanRecipeStep(text: "Stir.")])
        #expect(dish.name == CookPlanDishBuilder.untitledDishName)
    }
}
