import ActivityKit
import Foundation

/// Live Activity payload for a running cooking timer (spec §5.5). Lives in
/// `Shared/` and is compiled into both the app target (which starts/updates
/// the Activity) and the widget extension (which renders it on the lock
/// screen and in the Dynamic Island), since ActivityKit requires both sides
/// to see the identical type.
public struct TimerActivityAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
        public var label: String
        public var endDate: Date
        /// 2.4.0 (Fix & Polish 2.1): how many *other* timers are running,
        /// shown as "+N more". Decodes as 0 when absent.
        public var othersCount: Int
        /// 2.4.0 (3.15): set while the shown timer is paused — the frozen
        /// remaining time; `endDate` is meaningless then.
        public var pausedRemainingSeconds: Int?
        /// 2.6.0 (36): when the countdown started, for the progress bar and a
        /// countdown that stops at 0:00 instead of counting back up.
        public var startDate: Date?
        /// 2.6.0 (36): the timer has finished and is waiting to be stopped.
        /// (In the background the app can't push this; the widget also treats
        /// a running timer past its stale date — its end — as done.)
        public var isDone: Bool
        /// 2.6.0 (36): what the timer is for (start of the step text).
        public var detail: String?

        public init(label: String, endDate: Date, othersCount: Int = 0, pausedRemainingSeconds: Int? = nil,
                    startDate: Date? = nil, isDone: Bool = false, detail: String? = nil) {
            self.label = label
            self.endDate = endDate
            self.othersCount = othersCount
            self.pausedRemainingSeconds = pausedRemainingSeconds
            self.startDate = startDate
            self.isDone = isDone
            self.detail = detail
        }

        enum CodingKeys: String, CodingKey { case label, endDate, othersCount, pausedRemainingSeconds, startDate, isDone, detail }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            label = try c.decode(String.self, forKey: .label)
            endDate = try c.decode(Date.self, forKey: .endDate)
            othersCount = try c.decodeIfPresent(Int.self, forKey: .othersCount) ?? 0
            pausedRemainingSeconds = try c.decodeIfPresent(Int.self, forKey: .pausedRemainingSeconds)
            startDate = try c.decodeIfPresent(Date.self, forKey: .startDate)
            isDone = try c.decodeIfPresent(Bool.self, forKey: .isDone) ?? false
            detail = try c.decodeIfPresent(String.self, forKey: .detail)
        }
    }

    /// Which recipe/step this timer belongs to, so tapping the Live
    /// Activity can deep-link back into Cooking Mode.
    public var recipeTitle: String

    public init(recipeTitle: String) {
        self.recipeTitle = recipeTitle
    }
}

public extension TimerActivityAttributes.ContentState {
    var othersText: String? { othersCount > 0 ? String(localized: "+\(othersCount) more") : nil }

    /// A safe countdown range: never inverted (a `ClosedRange` with
    /// lower > upper traps), at least one second long.
    var countdownRange: ClosedRange<Date> {
        let start = min(startDate ?? endDate.addingTimeInterval(-1), endDate.addingTimeInterval(-1))
        return start...endDate
    }

    static func clock(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }
}
