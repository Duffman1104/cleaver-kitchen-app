import Foundation
import Testing
@testable import Core

private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

@Suite("WeekPlanGenerator")
struct WeekPlanGeneratorTests {
    private func c(_ title: String, _ course: RecipeCourse, tags: [String] = [], fav: Bool = false) -> MealPlanCandidate {
        MealPlanCandidate(id: UUID(), title: title, tags: tags, course: course, isFavorite: fav)
    }
    private func openWeek(_ n: Int = 7) -> [WeekPlanDay] { Array(repeating: WeekPlanDay(existing: [], isPlannable: true), count: n) }
    private func mains(_ plan: [[MealPlanItem]]) -> [UUID] { plan.compactMap { $0.first { $0.course == .main }?.recipeID } }

    @Test("no main repeats when there are at least 7 mains")
    func noRepeat() {
        let pool = (1...9).map { c("Main \($0)", .main) }
        for seed in 1...50 {
            var rng = Seeded(state: UInt64(seed))
            let picks = mains(WeekPlanGenerator().plan(days: openWeek(), candidates: pool, using: &rng))
            #expect(picks.count == 7)
            #expect(Set(picks).count == 7)
        }
    }

    @Test("favorites still preferred, but never at the cost of a repeat")
    func favoritesNoRepeat() {
        let pool = [c("Fav", .main, fav: true)] + (1...7).map { c("M\($0)", .main) }
        var rng = Seeded(state: 3)
        let picks = mains(WeekPlanGenerator().plan(days: openWeek(), candidates: pool, using: &rng))
        #expect(Set(picks).count == 7)
        #expect(picks.contains(pool[0].id))
    }

    @Test("thin library repeats spread as far apart as possible and are marked")
    func spreadRepeats() {
        let pool = (1...3).map { c("M\($0)", .main) }
        var rng = Seeded(state: 7)
        let plan = WeekPlanGenerator(includeSides: false).plan(days: openWeek(), candidates: pool, using: &rng)
        let picks = mains(plan)
        #expect(picks.count == 7)
        for i in picks.indices.dropFirst() { #expect(picks[i] != picks[i - 1]) }
        for i in picks.indices.dropFirst(2) { #expect(picks[i] != picks[i - 2]) }
        #expect(WeekPlanGenerator.repeatedItemIDs(in: plan).count == 4)
    }

    @Test("each day gets a main plus a side, sides don't repeat while enough exist")
    func balanced() {
        let pool = (1...7).map { c("Main \($0)", .main) } + (1...7).map { c("Side \($0)", .side) }
            + [c("Pie", .dessert)]
        var rng = Seeded(state: 11)
        let plan = WeekPlanGenerator().plan(days: openWeek(), candidates: pool, using: &rng)
        for day in plan {
            #expect(day.filter { $0.course == .main }.count == 1)
            #expect(day.filter { $0.course == .side }.count == 1)
            #expect(!day.contains { $0.course == .dessert })
        }
        #expect(Set(plan.flatMap { $0 }.filter { $0.course == .side }.map(\.recipeID)).count == 7)
    }

    @Test("dessert added only when asked")
    func dessertOptional() {
        let pool = [c("Main", .main), c("Cake", .dessert)]
        var rng = Seeded(state: 1)
        let plan = WeekPlanGenerator(includeDessert: true).plan(days: openWeek(1), candidates: pool, using: &rng)
        #expect(plan[0].map(\.course) == [.main, .dessert])
    }

    @Test("no sides in the library: mains only, as before")
    func noSides() {
        let pool = (1...7).map { c("Main \($0)", .main) }
        var rng = Seeded(state: 2)
        let plan = WeekPlanGenerator().plan(days: openWeek(), candidates: pool, using: &rng)
        #expect(plan.allSatisfy { $0.count == 1 })
    }

    @Test("days with a main and past days are untouched; their mains count as used")
    func existingDays() {
        let pool = (1...7).map { c("Main \($0)", .main) }
        var days = openWeek()
        days[0] = WeekPlanDay(existing: [], isPlannable: false)
        days[2] = WeekPlanDay(existing: [MealPlanItem(recipeID: pool[0].id, course: .main)], isPlannable: true)
        var rng = Seeded(state: 5)
        let plan = WeekPlanGenerator().plan(days: days, candidates: pool, using: &rng)
        #expect(plan[0].isEmpty)
        #expect(plan[2].isEmpty)
        #expect(!mains(plan).contains(pool[0].id))
        #expect(Set(mains(plan)).count == 5)
    }

    @Test("avoids the same protein two days running when it can")
    func proteinVariety() {
        let pool = [c("Lemon Chicken", .main), c("Chicken Tikka", .main), c("Beef Tacos", .main), c("Salmon Bowl", .main)]
        for seed in 1...30 {
            var rng = Seeded(state: UInt64(seed))
            let picks = mains(WeekPlanGenerator().plan(days: openWeek(4), candidates: pool, using: &rng))
            let titles = picks.map { id in pool.first { $0.id == id }!.title }
            for i in titles.indices.dropFirst() {
                #expect(!(titles[i].contains("Chicken") && titles[i - 1].contains("Chicken")), "\(titles)")
            }
        }
    }

    @Test("course inference for unset courses")
    func inference() {
        #expect(PlanningCourse.course(explicit: nil, title: "Garlic Mashed Potatoes", tags: []) == .side)
        #expect(PlanningCourse.course(explicit: nil, title: "Lemon Chicken with Potatoes", tags: []) == .main)
        #expect(PlanningCourse.course(explicit: nil, title: "Apple Pie", tags: []) == .dessert)
        #expect(PlanningCourse.course(explicit: nil, title: "Weeknight Thing", tags: ["Side Dish"]) == .side)
        #expect(PlanningCourse.course(explicit: .other, title: "Roast Chicken", tags: []) == .other)
        #expect(PlanningCourse.course(explicit: nil, title: "Grandma's Special", tags: []) == .main)
    }

    @Test("a custom main (no recipe) still blocks Plan This Week for that day")
    func customMainLeavesDayAlone() {
        let pool = (1...7).map { c("Main \($0)", .main) } + (1...3).map { c("Side \($0)", .side) }
        var days = openWeek()
        days[1] = WeekPlanDay(existing: [CustomMealPlan.makeItem(title: "Taco Tuesday", course: .main)!], isPlannable: true)
        days[3] = WeekPlanDay(existing: [CustomMealPlan.makeItem(title: "Eat out", course: .other)!], isPlannable: true)
        var rng = Seeded(state: 9)
        let plan = WeekPlanGenerator().plan(days: days, candidates: pool, using: &rng)
        #expect(plan[1].isEmpty)
        #expect(plan[3].contains { $0.course == .main && $0.recipeID != nil })
        #expect(WeekPlanGenerator.repeatedItemIDs(in: [days[1].existing, days[3].existing]).isEmpty)
    }

    @Test("thin-library note")
    func advice() {
        #expect(LibraryVarietyAdvice.message(mains: 0, sides: 0) == nil)
        #expect(LibraryVarietyAdvice.message(mains: 7, sides: 3) == nil)
        #expect(LibraryVarietyAdvice.message(mains: 4, sides: 0) == "Add 3 more main dishes and a few sides for more variety.")
        #expect(LibraryVarietyAdvice.message(mains: 6, sides: 5) == "Add 1 more main dish so your week doesn't repeat.")
        #expect(LibraryVarietyAdvice.message(mains: 9, sides: 1) == "Add a few side dishes so each day gets a side.")
    }
}
