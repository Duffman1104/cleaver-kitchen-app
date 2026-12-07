import Foundation

/// The Home Screen widget's view of "the timer to show" — the same
/// soonest-finishing-timer info `TimerStore` already computes for the
/// Dynamic Island Live Activity, just also written to a shared UserDefaults
/// suite (App Group) so the widget extension process can read it.
/// `RunningTimer` itself can't cross that boundary — it's a `@MainActor`
/// `ObservableObject` with a live `Timer`, none of which is `Codable` or
/// meaningful outside the app process — so this is deliberately a tiny,
/// static snapshot instead.
public struct SharedActiveTimer: Codable, Sendable, Equatable {
    public var label: String
    public var recipeTitle: String
    public var endDate: Date

    public init(label: String, recipeTitle: String, endDate: Date) {
        self.label = label
        self.recipeTitle = recipeTitle
        self.endDate = endDate
    }
}

/// `Widget`'s `kind:` string in `TimerWidget/Sources/MealPlanWidget.swift` —
/// shared here so `TimerStore` can pass the same value to
/// `WidgetCenter.shared.reloadTimelines(ofKind:)` without hardcoding the
/// string twice.
public enum WidgetKind {
    public static let mealPlan = "MealPlanWidget"
}

public enum SharedTimerStorage {
    private static let key = "activeTimer"

    private static var defaults: UserDefaults? {
        UserDefaults(suiteName: AppGroup.identifier)
    }

    /// Called from `TimerStore` whenever the soonest-finishing timer
    /// changes (started, removed, or finished) — `nil` clears it, same
    /// moment the Live Activity would end.
    public static func write(_ timer: SharedActiveTimer?) {
        guard let defaults else { return }
        guard let timer else {
            defaults.removeObject(forKey: key)
            return
        }
        if let data = try? JSONEncoder().encode(timer) {
            defaults.set(data, forKey: key)
        }
    }

    /// Called from the widget extension's `TimelineProvider`. `nil` when
    /// there's nothing running, or the stored timer's `endDate` has
    /// already passed (the app may not have run to clear it out yet, e.g.
    /// while the phone was locked and only the OS-level notification fired).
    public static func read() -> SharedActiveTimer? {
        guard let defaults, let data = defaults.data(forKey: key),
              let timer = try? JSONDecoder().decode(SharedActiveTimer.self, from: data)
        else { return nil }
        return timer.endDate > Date() ? timer : nil
    }
}
