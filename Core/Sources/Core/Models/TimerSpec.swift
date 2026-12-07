import Foundation

/// A timer attached to a single recipe step, e.g. "Bake for 20 minutes" or
/// "Simmer for 8 to 10 minutes" (the latter becomes a range with two presets).
public struct TimerSpec: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var label: String
    public var seconds: Int
    public var rangeMaxSeconds: Int?

    public init(id: UUID = UUID(), label: String, seconds: Int, rangeMaxSeconds: Int? = nil) {
        self.id = id
        self.label = label
        self.seconds = seconds
        self.rangeMaxSeconds = rangeMaxSeconds
    }

    public var isRange: Bool { rangeMaxSeconds != nil }

    /// Short chip/preview label for this timer: "30 sec", "5 min", "5-7 min",
    /// "1 min 30 sec". Never "0 min" for a sub-minute timer.
    public var durationLabel: String {
        guard let rangeMax = rangeMaxSeconds else { return Self.durationLabel(seconds: seconds) }
        if seconds < 60, rangeMax < 60 { return "\(seconds)-\(rangeMax) sec" }
        if seconds % 60 == 0, rangeMax % 60 == 0 { return "\(seconds / 60)-\(rangeMax / 60) min" }
        return "\(Self.durationLabel(seconds: seconds))-\(Self.durationLabel(seconds: rangeMax))"
    }

    /// "45 sec" below a minute, "N min" for whole minutes, else "M min S sec".
    public static func durationLabel(seconds: Int) -> String {
        let seconds = max(0, seconds)
        if seconds < 60 { return "\(seconds) sec" }
        let minutes = seconds / 60, remainder = seconds % 60
        return remainder == 0 ? "\(minutes) min" : "\(minutes) min \(remainder) sec"
    }
}
