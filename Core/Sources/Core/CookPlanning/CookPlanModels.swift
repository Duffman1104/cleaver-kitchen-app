import Foundation

/// Whether a step needs the cook's hands. Passive steps (oven, simmering,
/// resting, chilling) leave the cook free to work on another dish, so the
/// planner lets them overlap anything. Active steps compete for the one cook.
public enum CookStepKind: String, Codable, Hashable, Sendable {
    case active
    case passive

    public var label: String {
        switch self {
        case .active: "Active"
        case .passive: "Passive"
        }
    }
}

/// One step of one dish, as the planner consumes it (already classified and
/// with a duration). Build these from a recipe with `CookPlanDishBuilder`.
public struct CookPlanStepInput: Hashable, Sendable {
    public var text: String
    public var durationSeconds: Int
    public var kind: CookStepKind
    public var timer: TimerSpec?
    /// 2.4.0: a long hands-off step meant to be done ahead (refrigerate
    /// overnight, marinate, long rise). Still scheduled in order, but not
    /// counted in "Cooking takes about".
    public var isMakeAhead: Bool

    public init(text: String, durationSeconds: Int, kind: CookStepKind, timer: TimerSpec? = nil, isMakeAhead: Bool = false) {
        self.text = text
        self.durationSeconds = max(0, durationSeconds)
        self.kind = kind
        self.timer = timer
        self.isMakeAhead = isMakeAhead
    }
}

/// One dish to cook: an ordered list of steps that must run in sequence.
public struct CookPlanDishInput: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var steps: [CookPlanStepInput]

    public init(id: UUID = UUID(), name: String, steps: [CookPlanStepInput]) {
        self.id = id
        self.name = name
        self.steps = steps
    }

    public var totalSeconds: Int { steps.reduce(0) { $0 + $1.durationSeconds } }

    /// Seconds of the make-ahead phase: every step up to and including the
    /// last make-ahead step (the prep before an overnight chill belongs to
    /// the night before too).
    public var makeAheadSeconds: Int {
        guard let last = steps.lastIndex(where: \.isMakeAhead) else { return 0 }
        return steps[...last].reduce(0) { $0 + $1.durationSeconds }
    }

    /// Hands-on day-of time: total minus the make-ahead phase.
    public var cookingSeconds: Int { totalSeconds - makeAheadSeconds }

    public var makeAheadSteps: [CookPlanStepInput] { steps.filter(\.isMakeAhead) }
}

/// One row of the combined timeline.
public struct CookPlanItem: Hashable, Sendable, Identifiable, Codable {
    public var id: String { "\(dishID.uuidString)-\(stepIndex)" }
    public var dishID: UUID
    public var dishName: String
    /// Position of the dish in the planner's input; drives per-dish color.
    public var dishIndex: Int
    /// Zero-based index of the step within its dish.
    public var stepIndex: Int
    public var stepCount: Int
    public var stepText: String
    public var start: Date
    public var end: Date
    public var kind: CookStepKind
    public var timer: TimerSpec?
    public var isMakeAhead: Bool = false

    public var durationSeconds: Int { Int(end.timeIntervalSince(start).rounded()) }
    public var isLastStepOfDish: Bool { stepIndex == stepCount - 1 }

    public func isInProgress(at date: Date) -> Bool { start <= date && date < end }
}

/// Per-dish summary of a plan.
public struct CookPlanDishSummary: Hashable, Sendable, Identifiable, Codable {
    public var id: UUID
    public var name: String
    public var dishIndex: Int
    public var start: Date
    public var finish: Date
}

/// The planner's output: a combined, time-sorted timeline plus the computed
/// "start cooking at" time.
public struct CookPlan: Hashable, Sendable, Codable {
    public var serveTime: Date
    /// When the cook has to begin (the earliest item start). Equals
    /// `serveTime` for an empty plan.
    public var startTime: Date
    /// Sorted by start time, then dish order, then step order.
    public var items: [CookPlanItem]
    public var dishes: [CookPlanDishSummary]

    public var isEmpty: Bool { items.isEmpty }
    public var totalDuration: TimeInterval { serveTime.timeIntervalSince(startTime) }

    public var hasMakeAhead: Bool { items.contains(where: \.isMakeAhead) }

    /// When day-of cooking begins: for each dish, the end of its last
    /// make-ahead step (or its first step if it has none); the earliest of
    /// those. Equals `startTime` without make-ahead steps.
    public var cookingStartTime: Date {
        let byDish = Dictionary(grouping: items, by: \.dishID)
        let starts = byDish.values.compactMap { dishItems -> Date? in
            if let lastAhead = dishItems.filter(\.isMakeAhead).max(by: { $0.stepIndex < $1.stepIndex }) {
                return dishItems.filter { $0.stepIndex > lastAhead.stepIndex }.map(\.start).min() ?? lastAhead.end
            }
            return dishItems.map(\.start).min()
        }
        return starts.min() ?? startTime
    }

    /// Day-of cooking time ("Cooking takes about"), make-ahead excluded.
    public var cookingDuration: TimeInterval { serveTime.timeIntervalSince(cookingStartTime) }

    /// Items in a dish's make-ahead phase (prep before and the make-ahead step itself).
    public func isInMakeAheadPhase(_ item: CookPlanItem) -> Bool {
        guard let last = items.filter({ $0.dishID == item.dishID && $0.isMakeAhead }).map(\.stepIndex).max() else { return false }
        return item.stepIndex <= last
    }

    /// Seconds between the earliest and latest dish finish. Zero when every
    /// dish finishes together; non-zero only if the final steps of two dishes
    /// are both hands-on and so could not be done at the same moment.
    public var finishSpread: TimeInterval {
        guard let first = dishes.map(\.finish).min(), let last = dishes.map(\.finish).max() else { return 0 }
        return last.timeIntervalSince(first)
    }

    /// Items whose window contains `date`.
    public func items(inProgressAt date: Date) -> [CookPlanItem] {
        items.filter { $0.isInProgress(at: date) }
    }

    /// The next item that has not started yet at `date`.
    public func nextItem(after date: Date) -> CookPlanItem? {
        items.first { $0.start > date }
    }

    /// The same plan moved later/earlier by `interval` seconds.
    public func shifted(by interval: TimeInterval) -> CookPlan {
        var copy = self
        copy.serveTime = serveTime.addingTimeInterval(interval)
        copy.startTime = startTime.addingTimeInterval(interval)
        copy.items = items.map {
            var item = $0
            item.start = item.start.addingTimeInterval(interval)
            item.end = item.end.addingTimeInterval(interval)
            return item
        }
        copy.dishes = dishes.map {
            var dish = $0
            dish.start = dish.start.addingTimeInterval(interval)
            dish.finish = dish.finish.addingTimeInterval(interval)
            return dish
        }
        return copy
    }
}

/// Wording for make-ahead time next to "Cooking takes about".
public enum CookPlanMakeAhead {
    /// What the make-ahead steps are, for a note like "plus overnight chill
    /// (make ahead)". The app words it in the user's language (L10N-ES);
    /// Spanish step text ("marina", "refrigera", "toda la noche") is read too.
    public struct Summary: Equatable, Sendable {
        public enum Activity: String, Sendable {
            case marinate, rise, freeze, soak, chill, rest
        }
        public var activity: Activity
        public var isOvernight: Bool
        /// The longest make-ahead step.
        public var seconds: Int
    }

    public static func summary(steps: [CookPlanStepInput]) -> Summary? {
        guard !steps.isEmpty else { return nil }
        let text = steps.map { $0.text.lowercased() }.joined(separator: " ")
        let longest = steps.map(\.durationSeconds).max() ?? 0
        let activity: Summary.Activity
        if text.contains("marinat") || text.contains("marinar") || text.contains("marina ") { activity = .marinate }
        else if text.contains("rise") || text.contains("proof") || text.contains("leud") { activity = .rise }
        else if text.contains("freeze") || text.contains("congel") { activity = .freeze }
        else if text.contains("soak") || text.contains("brine") || text.contains("remoj") || text.contains("salmuera") { activity = .soak }
        else if text.contains("refrigerat") || text.contains("chill") || text.contains("fridge")
            || text.contains("refriger") || text.contains("enfri") || text.contains("enfrí") { activity = .chill }
        else { activity = .rest }
        let overnight = text.contains("overnight") || text.contains("toda la noche") || longest >= 6 * 3600
        return Summary(activity: activity, isOvernight: overnight, seconds: longest)
    }

    /// e.g. "plus overnight chill (make ahead)", "plus 4 hr marinate (make ahead)".
    public static func note(steps: [CookPlanStepInput]) -> String? {
        guard let summary = summary(steps: steps) else { return nil }
        let verb = summary.activity.rawValue
        let when: String
        if summary.isOvernight {
            when = "overnight"
        } else {
            let h = summary.seconds / 3600, m = (summary.seconds % 3600) / 60
            when = h > 0 ? (m > 0 ? "\(h) hr \(m) min" : "\(h) hr") : "\(m) min"
        }
        return "plus \(when) \(verb) (make ahead)"
    }
}
