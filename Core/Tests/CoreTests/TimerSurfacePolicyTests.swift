import Foundation
import Testing
@testable import Core

@Suite("TimerSurfacePolicy (2.6.0 timers)")
struct TimerSurfacePolicyTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("nothing to show without timers")
    func empty() {
        #expect(TimerSurfacePolicy.choose([]) == nil)
    }

    @Test("running: the one ending soonest, with the others counted")
    func soonestRunning() {
        let a = TimerSnapshot(id: UUID(), endDate: now.addingTimeInterval(600), isFinished: false)
        let b = TimerSnapshot(id: UUID(), endDate: now.addingTimeInterval(120), isFinished: false)
        let paused = TimerSnapshot(id: UUID(), endDate: now.addingTimeInterval(10), pausedRemaining: 30, isFinished: false)
        let choice = TimerSurfacePolicy.choose([a, b, paused])
        #expect(choice == TimerSurfaceChoice(id: b.id, isDone: false, othersCount: 2))
    }

    @Test("a finished timer wins over running ones and shows as done")
    func finishedWins() {
        let running = TimerSnapshot(id: UUID(), endDate: now.addingTimeInterval(30), isFinished: false)
        let older = TimerSnapshot(id: UUID(), endDate: now.addingTimeInterval(-300), isFinished: true)
        let newest = TimerSnapshot(id: UUID(), endDate: now.addingTimeInterval(-2), isFinished: true)
        let choice = TimerSurfacePolicy.choose([running, older, newest])
        #expect(choice == TimerSurfaceChoice(id: newest.id, isDone: true, othersCount: 2))
    }

    @Test("all paused: least time left")
    func allPaused() {
        let a = TimerSnapshot(id: UUID(), endDate: now, pausedRemaining: 400, isFinished: false)
        let b = TimerSnapshot(id: UUID(), endDate: now, pausedRemaining: 90, isFinished: false)
        #expect(TimerSurfacePolicy.choose([a, b])?.id == b.id)
        #expect(TimerSurfacePolicy.choose([a, b])?.isDone == false)
    }

    @Test("rings out loud only when the finish is noticed right away")
    func audibleGrace() {
        let end = now
        #expect(TimerSurfacePolicy.shouldRingAudibly(endDate: end, now: now))
        #expect(TimerSurfacePolicy.shouldRingAudibly(endDate: end, now: now.addingTimeInterval(9)))
        #expect(!TimerSurfacePolicy.shouldRingAudibly(endDate: end, now: now.addingTimeInterval(60)))
        // A slightly early tick (clock rounding) still rings.
        #expect(TimerSurfacePolicy.shouldRingAudibly(endDate: end, now: now.addingTimeInterval(-0.4)))
    }

    @Test("start date is never after the end date and progress is clamped")
    func startAndProgress() {
        let end = now.addingTimeInterval(300)
        #expect(TimerSurfacePolicy.startDate(endDate: end, totalSeconds: 600) == now.addingTimeInterval(-300))
        #expect(TimerSurfacePolicy.startDate(endDate: end, totalSeconds: 0) < end)
        #expect(TimerSurfacePolicy.progress(endDate: end, totalSeconds: 600, now: now) == 0.5)
        #expect(TimerSurfacePolicy.progress(endDate: end, totalSeconds: 600, now: now.addingTimeInterval(1000)) == 1)
        #expect(TimerSurfacePolicy.progress(endDate: end, totalSeconds: 60, now: now) == 0)
    }
}

@Suite("TimerDetail")
struct TimerDetailTests {
    @Test("short step text is kept, whitespace collapsed")
    func short() {
        #expect(TimerDetail.excerpt("  Simmer the\nsauce   10 minutes. ") == "Simmer the sauce 10 minutes.")
        #expect(TimerDetail.excerpt("   ") == nil)
        #expect(TimerDetail.excerpt(nil) == nil)
    }

    @Test("long step text is cut at a word with an ellipsis")
    func long() {
        let text = "Roast the turkey breast side up, basting every 30 minutes with the pan juices, until the thickest part of the thigh reads 165°F."
        let excerpt = TimerDetail.excerpt(text, maxLength: 40)
        #expect(excerpt == "Roast the turkey breast side up, basting…")
        #expect((excerpt?.count ?? 0) <= 41)
    }
}

@Suite("AlarmTone")
struct AlarmToneTests {
    @Test("is a valid 16-bit mono PCM WAV of one beep cycle")
    func wavHeader() {
        let data = AlarmTone.wavData()
        let bytes = [UInt8](data)
        #expect(String(decoding: bytes[0..<4], as: UTF8.self) == "RIFF")
        #expect(String(decoding: bytes[8..<12], as: UTF8.self) == "WAVE")
        #expect(String(decoding: bytes[36..<40], as: UTF8.self) == "data")
        func u32(_ at: Int) -> UInt32 { bytes[at..<at + 4].reversed().reduce(0) { $0 << 8 | UInt32($1) } }
        func u16(_ at: Int) -> UInt16 { UInt16(bytes[at]) | UInt16(bytes[at + 1]) << 8 }
        #expect(u16(20) == 1)      // PCM
        #expect(u16(22) == 1)      // mono
        #expect(u32(24) == UInt32(AlarmTone.sampleRate))
        #expect(u16(34) == 16)
        #expect(Int(u32(40)) == data.count - 44)
        #expect(Int(u32(4)) == data.count - 8)
        let seconds = Double(data.count - 44) / 2 / Double(AlarmTone.sampleRate)
        #expect(abs(seconds - AlarmTone.cycleSeconds) < 0.01)
        // Not silence.
        #expect(bytes[44...].contains { $0 != 0 })
    }

    @Test("the notification copy repeats the cycle and stays under iOS's 30 s limit")
    func notificationCopy() {
        let one = AlarmTone.wavData()
        let many = AlarmTone.wavData(cycles: AlarmTone.notificationCycles)
        #expect(many.count - 44 == (one.count - 44) * AlarmTone.notificationCycles)
        #expect(Double(AlarmTone.notificationCycles) * AlarmTone.cycleSeconds < 30)
        // Each cycle starts with the same beep.
        let cycleBytes = one.count - 44
        #expect(many[44..<(44 + 200)] == many[(44 + cycleBytes)..<(44 + cycleBytes + 200)])
    }
}
