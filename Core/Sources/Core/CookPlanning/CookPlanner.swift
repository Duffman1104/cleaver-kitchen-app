import Foundation

/// Builds one combined timeline for several dishes by working *backward* from
/// the serve time.
///
/// Rules:
/// - Each dish's steps run in order; a step never starts before the previous
///   step of the same dish has ended.
/// - Every dish's last step is anchored to end at the serve time.
/// - There is one cook: two **active** steps are never scheduled at the same
///   time. The later-scheduled one is pushed earlier. This is a greedy list
///   schedule, not an optimal one.
/// - **Passive** steps (oven, simmer, rest) overlap anything.
///
/// Consequence: if two dishes both *end* with a hands-on step, they cannot
/// both end exactly at serve time; the one that loses the slot ends earlier
/// (see `CookPlan.finishSpread`).
public struct CookPlanner: Sendable {
    public init() {}

    public func plan(dishes: [CookPlanDishInput], serveTime: Date) -> CookPlan {
        // Work in integer seconds *before* serve time (positive = earlier).
        struct Placed { var dish: Int; var step: Int; var startBefore: Int; var endBefore: Int }

        var nextStep = dishes.map { $0.steps.count - 1 }          // last unscheduled step per dish
        var latestEndBefore = dishes.map { _ in 0 }               // dish-local: must end at/before this
        var remainingWork = dishes.map(\.totalSeconds)
        var busy: [(startBefore: Int, endBefore: Int)] = []       // active intervals, as "seconds before serve"
        var placed: [Placed] = []

        /// Smallest "seconds before serve" >= `endBefore` where an active
        /// step of `duration` fits without touching a busy interval.
        func earliestFreeEnd(from endBefore: Int, duration: Int) -> Int {
            guard duration > 0 else { return endBefore }
            var candidate = endBefore
            var moved = true
            while moved {
                moved = false
                let candStart = candidate + duration
                for interval in busy where interval.startBefore > candidate && interval.endBefore < candStart {
                    // Overlap: interval spans (endBefore, startBefore); ours spans (candidate, candStart).
                    candidate = interval.startBefore
                    moved = true
                    break
                }
            }
            return candidate
        }

        while true {
            // Pick, among all dishes with steps left, the step that can finish latest.
            var best: (dish: Int, endBefore: Int)?
            for dish in dishes.indices where nextStep[dish] >= 0 {
                let step = dishes[dish].steps[nextStep[dish]]
                let endBefore = step.kind == .active
                    ? earliestFreeEnd(from: latestEndBefore[dish], duration: step.durationSeconds)
                    : latestEndBefore[dish]
                if let current = best {
                    let better = endBefore < current.endBefore
                        || (endBefore == current.endBefore && remainingWork[dish] > remainingWork[current.dish])
                    if better { best = (dish, endBefore) }
                } else {
                    best = (dish, endBefore)
                }
            }
            guard let choice = best else { break }

            let dish = choice.dish
            let stepIndex = nextStep[dish]
            let step = dishes[dish].steps[stepIndex]
            let startBefore = choice.endBefore + step.durationSeconds
            placed.append(Placed(dish: dish, step: stepIndex, startBefore: startBefore, endBefore: choice.endBefore))
            if step.kind == .active, step.durationSeconds > 0 {
                busy.append((startBefore, choice.endBefore))
            }
            latestEndBefore[dish] = startBefore
            remainingWork[dish] -= step.durationSeconds
            nextStep[dish] -= 1
        }

        let items: [CookPlanItem] = placed.map { p in
            let dish = dishes[p.dish]
            let step = dish.steps[p.step]
            return CookPlanItem(
                dishID: dish.id,
                dishName: dish.name,
                dishIndex: p.dish,
                stepIndex: p.step,
                stepCount: dish.steps.count,
                stepText: step.text,
                start: serveTime.addingTimeInterval(-TimeInterval(p.startBefore)),
                end: serveTime.addingTimeInterval(-TimeInterval(p.endBefore)),
                kind: step.kind,
                timer: step.timer,
                isMakeAhead: step.isMakeAhead
            )
        }
        .sorted {
            if $0.start != $1.start { return $0.start < $1.start }
            if $0.dishIndex != $1.dishIndex { return $0.dishIndex < $1.dishIndex }
            return $0.stepIndex < $1.stepIndex
        }

        let summaries: [CookPlanDishSummary] = dishes.enumerated().compactMap { index, dish in
            let mine = items.filter { $0.dishID == dish.id && $0.dishIndex == index }
            guard let start = mine.map(\.start).min(), let finish = mine.map(\.end).max() else { return nil }
            return CookPlanDishSummary(id: dish.id, name: dish.name, dishIndex: index, start: start, finish: finish)
        }

        return CookPlan(
            serveTime: serveTime,
            startTime: items.map(\.start).min() ?? serveTime,
            items: items,
            dishes: summaries
        )
    }

    /// How long the cook needs from first step to serving for these dishes.
    public func totalDuration(dishes: [CookPlanDishInput]) -> TimeInterval {
        plan(dishes: dishes, serveTime: Date(timeIntervalSinceReferenceDate: 0)).totalDuration
    }

    /// Day-of cooking time, make-ahead steps (and their prep) excluded.
    public func cookingDuration(dishes: [CookPlanDishInput]) -> TimeInterval {
        plan(dishes: dishes, serveTime: Date(timeIntervalSinceReferenceDate: 0)).cookingDuration
    }

    /// Earliest possible serve time if the cook starts at `now`. Make-ahead
    /// steps are assumed done already (that's what make-ahead means), so a
    /// breakfast casserole chilled overnight doesn't push serving to tomorrow.
    public func earliestServeTime(now: Date, dishes: [CookPlanDishInput]) -> Date {
        now.addingTimeInterval(cookingDuration(dishes: dishes))
    }

    /// Default serve time: now + total duration, rounded *up* to the next
    /// multiple of `roundingMinutes` (wall-clock minutes, so 4:53 -> 4:55).
    public func defaultServeTime(now: Date, dishes: [CookPlanDishInput], roundingMinutes: Int = 5) -> Date {
        let earliest = earliestServeTime(now: now, dishes: dishes)
        let step = TimeInterval(max(1, roundingMinutes) * 60)
        let seconds = earliest.timeIntervalSinceReferenceDate
        let rounded = (seconds / step).rounded(.up) * step
        return Date(timeIntervalSinceReferenceDate: rounded)
    }
}
