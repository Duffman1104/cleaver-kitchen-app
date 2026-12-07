import Foundation

/// CK-01 follow-up: recipes saved before the timer-extractor fix keep the
/// wrong timers in `Step.timers` ("1.5 hours" stored as a 5-hour timer).
/// The app re-runs the extractor over every saved step once after updating;
/// this decides, per step, whether anything actually changes.
public enum StepTimerRefresh {
    /// Bump when `TimerExtractor` changes in a way saved steps should pick up.
    public static let currentVersion = 2

    /// The step's timers re-extracted from its text, or `nil` when they'd be
    /// the same (same durations, ranges and labels in the same order), so
    /// untouched steps aren't rewritten (and re-synced through CloudKit).
    /// Ids of timers that didn't change are kept.
    public static func refreshed(existing: [TimerSpec], text: String, extractor: TimerExtractor = TimerExtractor()) -> [TimerSpec]? {
        let fresh = extractor.extractTimers(from: text)
        if fresh.count == existing.count,
           zip(fresh, existing).allSatisfy({ same($0, $1) }) {
            return nil
        }
        return fresh.map { spec in
            guard let match = existing.first(where: { same($0, spec) }) else { return spec }
            var kept = spec
            kept.id = match.id
            return kept
        }
    }

    private static func same(_ a: TimerSpec, _ b: TimerSpec) -> Bool {
        a.seconds == b.seconds && a.rangeMaxSeconds == b.rangeMaxSeconds && a.label == b.label
    }
}
