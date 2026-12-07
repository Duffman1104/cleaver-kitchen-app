import Foundation
import Testing
@testable import Core

@Suite("CookingStatePersistence (CK-02)")
struct CookingStatePersistenceTests {
    private func makeStore() -> (CookingStateStore, UserDefaults) {
        let suite = "CookingStateTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (CookingStateStore(defaults: defaults), defaults)
    }

    private func samplePlan(serve: Date) -> CookPlan {
        let dish = CookPlanDishInput(name: "Turkey", steps: [
            CookPlanStepInput(text: "Roast 1½ hours", durationSeconds: 5400, kind: .passive,
                              timer: TimerSpec(label: "1½ hours", seconds: 5400)),
            CookPlanStepInput(text: "Rest 20 minutes", durationSeconds: 1200, kind: .passive),
        ])
        return CookPlanner().plan(dishes: [dish], serveTime: serve)
    }

    @Test("timers round-trip with the same ids, end dates and paused time")
    func timersRoundTrip() {
        let (store, _) = makeStore()
        let now = Date()
        let running = PersistedTimer(id: UUID(), label: "Turkey — Step 1", recipeTitle: "Turkey", totalSeconds: 5400,
                                     endDate: now.addingTimeInterval(4000), source: "cookingMode")
        let paused = PersistedTimer(id: UUID(), label: "Eggs", recipeTitle: "Cleaver Kitchen", totalSeconds: 600,
                                    endDate: now.addingTimeInterval(-100_000), pausedRemaining: 240, source: "manual")
        store.saveTimers([running, paused])
        let loaded = store.loadTimers(now: now)
        #expect(loaded == [running, paused])
        #expect(loaded[0].remainingSeconds(at: now) == 4000)
        #expect(loaded[1].remainingSeconds(at: now) == 240)
    }

    @Test("timers that finished more than an hour ago are dropped; recent ones kept")
    func dropsStale() {
        let now = Date()
        let old = PersistedTimer(id: UUID(), label: "old", recipeTitle: "", totalSeconds: 60,
                                 endDate: now.addingTimeInterval(-3601), source: "manual")
        let recent = PersistedTimer(id: UUID(), label: "recent", recipeTitle: "", totalSeconds: 60,
                                    endDate: now.addingTimeInterval(-60), source: "manual")
        #expect(CookingStateStore.restorable([old, recent], now: now).map(\.label) == ["recent"])
    }

    @Test("timer detail round-trips; timers saved before 2.6.0 (36) decode with no detail")
    func detailRoundTripAndLegacy() throws {
        let timer = PersistedTimer(id: UUID(), label: "Turkey — Step 2", recipeTitle: "Turkey", totalSeconds: 1200,
                                   endDate: Date(timeIntervalSince1970: 1_800_000_000), source: "cookingMode",
                                   detail: "Rest the turkey under foil")
        let data = try JSONEncoder().encode(timer)
        #expect(try JSONDecoder().decode(PersistedTimer.self, from: data) == timer)

        var legacy = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "detail")
        let legacyData = try JSONSerialization.data(withJSONObject: legacy)
        let decoded = try JSONDecoder().decode(PersistedTimer.self, from: legacyData)
        #expect(decoded.detail == nil)
        #expect(decoded.label == timer.label)
    }

    @Test("saving an empty list clears the key")
    func emptyClears() {
        let (store, _) = makeStore()
        store.saveTimers([PersistedTimer(id: UUID(), label: "x", recipeTitle: "", totalSeconds: 60,
                                         endDate: Date().addingTimeInterval(60), source: "manual")])
        store.saveTimers([])
        #expect(store.loadTimers().isEmpty)
    }

    @Test("Cook Together session round-trips; a plan served over an hour ago is dropped")
    func sessionRoundTrip() throws {
        let (store, _) = makeStore()
        let now = Date()
        let plan = samplePlan(serve: now.addingTimeInterval(3 * 3600))
        let firstItem = try #require(plan.items.first)
        let session = PersistedCookPlanSession(plan: plan, completedItemIDs: [firstItem.id], runID: "run-1",
                                               notificationIDs: ["cookplan-run-1-serve"], startedAt: now,
                                               hadError: false, wasShiftedAtStart: true,
                                               startedTimerIDs: [firstItem.id: UUID()])
        store.saveSession(session)
        #expect(store.loadSession(now: now) == session)
        #expect(store.loadSession(now: plan.serveTime.addingTimeInterval(3601)) == nil)
        store.saveSession(nil)
        #expect(store.loadSession(now: now) == nil)
    }
}
