import Testing
@testable import Core

@Suite("StepTimerRefresh (CK-01 migration)")
struct StepTimerRefreshTests {
    @Test("a step saved with the old wrong timer is corrected")
    func correctsOldTimer() {
        let old = [TimerSpec(label: "5 hours", seconds: 5 * 3600)]
        let refreshed = StepTimerRefresh.refreshed(existing: old, text: "Simmer for 1.5 hours")
        #expect(refreshed?.count == 1)
        #expect(refreshed?.first?.seconds == 5400)
    }

    @Test("an unchanged step returns nil so it isn't rewritten")
    func unchangedIsNil() {
        let text = "Bake for 20 minutes."
        let current = TimerExtractor().extractTimers(from: text)
        #expect(StepTimerRefresh.refreshed(existing: current, text: text) == nil)
    }

    @Test("two old timers for '1 hour and 30 minutes' collapse into one")
    func collapsesCompound() {
        let old = [TimerSpec(label: "1 hour", seconds: 3600), TimerSpec(label: "30 minutes", seconds: 1800)]
        let refreshed = StepTimerRefresh.refreshed(existing: old, text: "Cook 1 hour and 30 minutes")
        #expect(refreshed?.map(\.seconds) == [5400])
    }

    @Test("unchanged timers keep their ids when a neighbour changes")
    func keepsIDs() {
        let text = "Rest 5 minutes, then roast 1½ hours."
        let keep = TimerSpec(label: "5 minutes", seconds: 300)
        let refreshed = StepTimerRefresh.refreshed(existing: [keep], text: text)
        #expect(refreshed?.count == 2)
        #expect(refreshed?.first?.id == keep.id)
        #expect(refreshed?.last?.seconds == 5400)
    }
}
