import Foundation

/// CK-02: running timers and the Cook Together plan used to live only in
/// memory, so if iOS ended Cleaver in the background during a long cook the
/// Timers tab came back empty, the plan was gone, and the alerts already
/// scheduled still fired with no way to cancel them. These are the saved
/// forms; the app writes them to the App Group defaults on every change and
/// rebuilds from them at launch with the same ids, so cancelling still
/// removes the right notifications.

/// One running (or paused, or just-finished) kitchen timer.
public struct PersistedTimer: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var label: String
    public var recipeTitle: String
    public var totalSeconds: Int
    public var endDate: Date
    /// Non-nil while paused: the frozen remaining time.
    public var pausedRemaining: Int?
    /// "cookingMode" or "manual" (`TimerSource`).
    public var source: String
    /// 2.6.0 (36): what the timer is for (start of the step text). Absent in
    /// timers saved by older builds, which decode it as nil.
    public var detail: String?

    public init(id: UUID, label: String, recipeTitle: String, totalSeconds: Int, endDate: Date, pausedRemaining: Int? = nil, source: String, detail: String? = nil) {
        self.id = id
        self.label = label
        self.recipeTitle = recipeTitle
        self.totalSeconds = totalSeconds
        self.endDate = endDate
        self.pausedRemaining = pausedRemaining
        self.source = source
        self.detail = detail
    }

    /// Seconds left at `now` (frozen value while paused, never negative).
    public func remainingSeconds(at now: Date) -> Int {
        if let pausedRemaining { return max(0, pausedRemaining) }
        return max(0, Int(endDate.timeIntervalSince(now).rounded(.up)))
    }
}

/// The active Cook Together run.
public struct PersistedCookPlanSession: Codable, Equatable, Sendable {
    public var plan: CookPlan
    public var completedItemIDs: [String]
    public var runID: String
    public var notificationIDs: [String]
    public var startedAt: Date
    public var hadError: Bool
    public var wasShiftedAtStart: Bool
    /// Plan item id → id of the `PersistedTimer` it started.
    public var startedTimerIDs: [String: UUID]

    public init(plan: CookPlan, completedItemIDs: [String], runID: String, notificationIDs: [String], startedAt: Date,
                hadError: Bool, wasShiftedAtStart: Bool, startedTimerIDs: [String: UUID]) {
        self.plan = plan
        self.completedItemIDs = completedItemIDs
        self.runID = runID
        self.notificationIDs = notificationIDs
        self.startedAt = startedAt
        self.hadError = hadError
        self.wasShiftedAtStart = wasShiftedAtStart
        self.startedTimerIDs = startedTimerIDs
    }
}

/// Reads and writes the saved cooking state. `UserDefaults` is injected so
/// tests can use a throwaway suite; the app passes the App Group suite.
public struct CookingStateStore: @unchecked Sendable {
    /// Anything that finished longer ago than this is dropped at launch.
    public static let staleAfter: TimeInterval = 60 * 60

    private static let timersKey = "cookingState.timers.v1"
    private static let sessionKey = "cookingState.cookPlanSession.v1"

    private let defaults: UserDefaults?

    public init(defaults: UserDefaults?) {
        self.defaults = defaults
    }

    // MARK: Timers

    public func saveTimers(_ timers: [PersistedTimer]) {
        guard let defaults else { return }
        if timers.isEmpty {
            defaults.removeObject(forKey: Self.timersKey)
        } else if let data = try? JSONEncoder().encode(timers) {
            defaults.set(data, forKey: Self.timersKey)
        }
    }

    /// Saved timers worth showing again at `now`: running, paused, or
    /// finished within the last hour.
    public func loadTimers(now: Date = Date()) -> [PersistedTimer] {
        guard let defaults, let data = defaults.data(forKey: Self.timersKey),
              let timers = try? JSONDecoder().decode([PersistedTimer].self, from: data) else { return [] }
        return Self.restorable(timers, now: now)
    }

    public static func restorable(_ timers: [PersistedTimer], now: Date) -> [PersistedTimer] {
        timers.filter { timer in
            guard timer.pausedRemaining == nil else { return true }
            return timer.endDate.addingTimeInterval(staleAfter) > now
        }
    }

    // MARK: Cook Together

    public func saveSession(_ session: PersistedCookPlanSession?) {
        guard let defaults else { return }
        guard let session else {
            defaults.removeObject(forKey: Self.sessionKey)
            return
        }
        if let data = try? JSONEncoder().encode(session) {
            defaults.set(data, forKey: Self.sessionKey)
        }
    }

    /// The saved plan, unless its serve time passed more than an hour ago.
    public func loadSession(now: Date = Date()) -> PersistedCookPlanSession? {
        guard let defaults, let data = defaults.data(forKey: Self.sessionKey),
              let session = try? JSONDecoder().decode(PersistedCookPlanSession.self, from: data) else { return nil }
        return Self.isRestorable(session, now: now) ? session : nil
    }

    public static func isRestorable(_ session: PersistedCookPlanSession, now: Date) -> Bool {
        !session.plan.isEmpty && session.plan.serveTime.addingTimeInterval(staleAfter) > now
    }
}
