import Foundation

/// 2.6.0 (36): the pure decisions behind how a cooking timer is surfaced —
/// which timer the Dynamic Island / Live Activity and the floating in-app pill
/// show, whether a finish should ring out loud, and the short "what it's for"
/// line shown with it. Kept here (Foundation only) so they're unit tested.

/// What the policy needs to know about one timer.
public struct TimerSnapshot: Equatable, Sendable {
    public var id: UUID
    public var endDate: Date
    /// Non-nil while paused: the frozen remaining seconds.
    public var pausedRemaining: Int?
    public var isFinished: Bool

    public init(id: UUID, endDate: Date, pausedRemaining: Int? = nil, isFinished: Bool) {
        self.id = id
        self.endDate = endDate
        self.pausedRemaining = pausedRemaining
        self.isFinished = isFinished
    }
}

/// The one timer a single-slot surface (Live Activity, floating pill) shows.
public struct TimerSurfaceChoice: Equatable, Sendable {
    public var id: UUID
    /// True when the chosen timer has finished and is waiting to be stopped.
    public var isDone: Bool
    /// How many *other* timers there are (finished, running or paused).
    public var othersCount: Int

    public init(id: UUID, isDone: Bool, othersCount: Int) {
        self.id = id
        self.isDone = isDone
        self.othersCount = othersCount
    }
}

public enum TimerSurfacePolicy {
    /// A finish noticed within this many seconds of its end time happened
    /// while Cleaver was open, so it rings in the app. Anything later was
    /// noticed on returning to the app; the system notification already
    /// rang, so the "done" card shows quietly instead of blaring at you.
    public static let audibleGrace: TimeInterval = 10

    /// Hard stop for the in-app alarm loop if nobody taps Stop / +1 min.
    public static let maxRingSeconds: TimeInterval = 90

    /// Finished-and-not-stopped timers win (the most recent finish first) so
    /// the "Done" state is what you see; then the running timer ending
    /// soonest; then, if everything is paused, the one with least time left.
    public static func choose(_ timers: [TimerSnapshot]) -> TimerSurfaceChoice? {
        guard !timers.isEmpty else { return nil }
        let others = timers.count - 1
        if let done = timers.filter(\.isFinished).max(by: { $0.endDate < $1.endDate }) {
            return TimerSurfaceChoice(id: done.id, isDone: true, othersCount: others)
        }
        if let soonest = timers.filter({ $0.pausedRemaining == nil }).min(by: { $0.endDate < $1.endDate }) {
            return TimerSurfaceChoice(id: soonest.id, isDone: false, othersCount: others)
        }
        if let paused = timers.min(by: { ($0.pausedRemaining ?? 0) < ($1.pausedRemaining ?? 0) }) {
            return TimerSurfaceChoice(id: paused.id, isDone: false, othersCount: others)
        }
        return nil
    }

    /// Whether a timer that has just been seen at zero should ring in-app.
    public static func shouldRingAudibly(endDate: Date, now: Date) -> Bool {
        now.timeIntervalSince(endDate) <= audibleGrace
    }

    /// The start of a countdown that ends at `endDate` after `totalSeconds`,
    /// never after `endDate` (a `ClosedRange` with lower > upper traps).
    public static func startDate(endDate: Date, totalSeconds: Int) -> Date {
        endDate.addingTimeInterval(-TimeInterval(max(1, totalSeconds)))
    }

    /// 0…1 progress of a running countdown at `now` (1 = finished).
    public static func progress(endDate: Date, totalSeconds: Int, now: Date) -> Double {
        let total = TimeInterval(max(1, totalSeconds))
        let left = min(total, max(0, endDate.timeIntervalSince(now)))
        return 1 - left / total
    }
}

/// The short "what this timer is for" line: the start of the step's text.
public enum TimerDetail {
    public static let maxLength = 90

    /// Collapses whitespace and trims to `maxLength` characters at a word
    /// boundary, adding "…". Nil for empty text.
    public static func excerpt(_ text: String?, maxLength: Int = TimerDetail.maxLength) -> String? {
        guard let text else { return nil }
        let collapsed = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        guard collapsed.count > maxLength else { return collapsed }
        let hardCut = String(collapsed.prefix(maxLength))
        var cut = hardCut
        let nextIndex = collapsed.index(collapsed.startIndex, offsetBy: maxLength)
        if collapsed[nextIndex] == " " {
            // The cut already falls on a word boundary.
        } else if let lastSpace = hardCut.lastIndex(of: " "), hardCut.distance(from: hardCut.startIndex, to: lastSpace) >= maxLength / 2 {
            cut = String(hardCut[..<lastSpace])
        }
        while let last = cut.last, ",;:.-—".contains(last) { cut.removeLast() }
        return cut + "…"
    }
}

/// A kitchen-timer alarm tone made in code (no bundled audio asset): three
/// quick beeps, then a pause, as a 16-bit mono PCM WAV. The app loops one
/// cycle in-app, and writes a longer copy to Library/Sounds for the
/// "Timer Done" notification (iOS allows up to 30 seconds there).
public enum AlarmTone {
    public static let sampleRate = 22_050
    public static let frequency = 1_760.0
    public static let beepSeconds = 0.12
    public static let gapSeconds = 0.08
    public static let beepsPerCycle = 3
    public static let restSeconds = 0.55

    public static var cycleSeconds: Double {
        Double(beepsPerCycle) * (beepSeconds + gapSeconds) + restSeconds
    }

    /// Cycles in the notification copy (~6.5 s).
    public static let notificationCycles = 7
    public static let notificationSoundFileName = "cleaver-timer-alarm.wav"

    public static func wavData(cycles: Int = 1) -> Data {
        let cycleSamples = Int((cycleSeconds * Double(sampleRate)).rounded())
        let totalSamples = cycleSamples * max(1, cycles)
        let beepSamples = Int(beepSeconds * Double(sampleRate))
        let slotSamples = Int((beepSeconds + gapSeconds) * Double(sampleRate))
        let fade = max(1, Int(0.006 * Double(sampleRate))) // avoid clicks
        var pcm = [Int16](repeating: 0, count: totalSamples)
        for beepIndex in 0..<(beepsPerCycle * max(1, cycles)) {
            let cycle = beepIndex / beepsPerCycle
            let beep = beepIndex % beepsPerCycle
            let start = cycle * cycleSamples + beep * slotSamples
            for i in 0..<beepSamples where start + i < totalSamples {
                let t = Double(i) / Double(sampleRate)
                let envelope = min(1, Double(i) / Double(fade), Double(beepSamples - i) / Double(fade))
                let value = sin(2 * .pi * frequency * t) * 0.85 * envelope
                pcm[start + i] = Int16(value * Double(Int16.max))
            }
        }

        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let byteCount = UInt32(pcm.count * 2)
        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36) + byteCount)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        append(UInt32(16))            // PCM chunk size
        append(UInt16(1))             // PCM
        append(UInt16(1))             // mono
        append(UInt32(sampleRate))
        append(UInt32(sampleRate * 2)) // byte rate
        append(UInt16(2))             // block align
        append(UInt16(16))            // bits per sample
        data.append(contentsOf: Array("data".utf8))
        append(byteCount)
        for sample in pcm { append(sample) }
        return data
    }
}
