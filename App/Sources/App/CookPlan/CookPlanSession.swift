import Core
import Foundation
import SwiftUI
import UserNotifications

/// Runs a `CookPlan` live: ticks once a second, starts each timed step's timer
/// in `TimerStore` at the moment that step is due, and schedules local
/// "Time to start …" notifications so the plan still nudges you if the app is
/// in the background.
///
/// Timer lifecycle deliberately goes through `TimerStore` only
/// (`start` / `remove`) so the existing `RunningTimer.isCancelled` gate and the
/// Live Activity orphan cleanup keep working unchanged. There is one session
/// for the whole app (owned by `RootView`).
@MainActor
final class CookPlanSession: ObservableObject {
    @Published private(set) var plan: CookPlan?
    @Published private(set) var now = Date()
    @Published private(set) var completedItemIDs: Set<String> = []
    @Published private(set) var isRunning = false
    /// True when the plan had to be pushed later at start because the chosen
    /// serve time was sooner than the dishes allow.
    @Published private(set) var wasShiftedAtStart = false
    /// Drives the full-screen live view hosted by `RootView`.
    @Published var isShowingLive = false
    /// Set when a plan starts from a sheet; the sheet's `onDismiss` then calls
    /// `presentPendingLive()`, so the full-screen cover never races the
    /// sheet's dismissal animation.
    private(set) var hasPendingLivePresentation = false
    /// 2.3.1: set by `finish()` when the cook reaches the end of the plan;
    /// `RootView` reads it once the live screen has closed (sample-menu
    /// nudge, review prompt) and clears it.
    @Published var pendingFinish: CookPlanFinish?
    /// When the running plan was started, and whether anything failed while
    /// it ran (e.g. a step notification couldn't be scheduled). Either keeps
    /// the review prompt away (`ReviewPromptPolicy`).
    private(set) var startedAt = Date()
    private(set) var hadError = false

    func requestLivePresentation() { hasPendingLivePresentation = true }

    func presentPendingLive() {
        guard hasPendingLivePresentation else { return }
        hasPendingLivePresentation = false
        if isRunning { isShowingLive = true }
    }

    private var ticker: Timer?
    private var timerStore: TimerStore?
    private var startedTimers: [String: RunningTimer] = [:]
    private var notificationIDs: [String] = []
    private var runID = UUID().uuidString
    private var authorizationObserver: NSObjectProtocol?

    init() {
        // CK-03: the plan's alerts were scheduled before the permission prompt
        // was answered; schedule what's still ahead once it's granted.
        authorizationObserver = NotificationCenter.default.addObserver(
            forName: .cleaverNotificationsAuthorized, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.rescheduleNotifications() }
        }
    }

    /// CK-03: re-adds every notification of the running plan that is still
    /// in the future (identifiers are per run, so this replaces, not doubles).
    func rescheduleNotifications() {
        guard isRunning, let plan else { return }
        scheduleNotifications(for: plan, from: Date())
    }

    // MARK: - Derived state

    var currentItems: [CookPlanItem] {
        guard let plan else { return [] }
        return plan.items.filter { $0.isInProgress(at: now) && !completedItemIDs.contains($0.id) }
    }

    var nextItem: CookPlanItem? {
        plan?.items.first { $0.start > now && !completedItemIDs.contains($0.id) }
    }

    var hasStartedCooking: Bool {
        guard let plan else { return false }
        return now >= plan.cookingStartTime
    }

    var isPastServeTime: Bool {
        guard let plan else { return false }
        return now >= plan.serveTime
    }

    /// The end of the plan: serve time has come, or every step is ticked off.
    var isComplete: Bool {
        guard let plan, !plan.isEmpty else { return false }
        return isPastServeTime || plan.items.allSatisfy { completedItemIDs.contains($0.id) }
    }

    /// Something went wrong during this run (keeps the review prompt away).
    func noteError() {
        hadError = true
        persist()
    }

    /// The cook reached the end of the plan and tapped Finish. Records the
    /// finished session for the UI to act on after the live screen closes,
    /// then stops the run like `stop()`.
    func finish() {
        guard let plan else { return }
        let dishIDs = plan.dishes.sorted { $0.dishIndex < $1.dishIndex }.map(\.id)
        let finished = CookPlanFinish(dishIDs: dishIDs, startedAt: startedAt, hadError: hadError)
        stop()
        pendingFinish = finished
    }

    func state(of item: CookPlanItem) -> CookPlanRowState {
        if completedItemIDs.contains(item.id) { return .done }
        if item.isInProgress(at: now) { return .current }
        if item.end <= now { return .overdue }
        if item.id == nextItem?.id { return .next }
        return .upcoming
    }

    // MARK: - Lifecycle

    /// Starts running `plan`. Replaces any plan already running.
    func start(plan proposed: CookPlan, timerStore: TimerStore) {
        stop()
        let current = Date()
        var plan = proposed
        // A serve time sooner than the dishes need: slide the whole plan
        // later so the first step starts now instead of in the past.
        // Make-ahead steps (an overnight chill) are expected to be in the
        // past already; only day-of cooking has to fit.
        if plan.cookingStartTime < current {
            plan = plan.shifted(by: current.timeIntervalSince(plan.cookingStartTime))
            wasShiftedAtStart = true
        } else {
            wasShiftedAtStart = false
        }
        self.plan = plan
        self.timerStore = timerStore
        self.now = current
        self.completedItemIDs = Set(plan.items.filter { plan.isInMakeAheadPhase($0) && $0.end <= current }.map(\.id))
        self.runID = UUID().uuidString
        self.startedAt = current
        self.hadError = false
        self.isRunning = true
        // 2.4.0: permission is asked on first use now, not at launch.
        timerStore.requestNotificationPermissionIfNeeded()
        scheduleNotifications(for: plan, from: current)
        startTicking()
        tick()
        persist()
    }

    // MARK: - Saving and restoring (CK-02)

    /// Saves the running plan to the App Group so it survives iOS ending the
    /// app in the background. Called on every change.
    private func persist() {
        guard isRunning, let plan else {
            CookingStateStore.appGroup.saveSession(nil)
            return
        }
        CookingStateStore.appGroup.saveSession(PersistedCookPlanSession(
            plan: plan,
            completedItemIDs: Array(completedItemIDs),
            runID: runID,
            notificationIDs: notificationIDs,
            startedAt: startedAt,
            hadError: hadError,
            wasShiftedAtStart: wasShiftedAtStart,
            startedTimerIDs: startedTimers.mapValues(\.id)
        ))
    }

    /// CK-02: at launch, resumes a plan saved before iOS ended the app
    /// (dropped once its serve time is more than an hour past). Timers it had
    /// started are re-linked by id from `TimerStore`, which restores them
    /// first, so Stop still cancels them and their alerts. The plan's own
    /// pending notifications are still scheduled with the OS under the same
    /// ids, so `stop()` removes them too.
    func restoreIfNeeded(timerStore: TimerStore) {
        guard !isRunning else { return }
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("-UITest") }) { return }
#endif
        guard let saved = CookingStateStore.appGroup.loadSession() else {
            CookingStateStore.appGroup.saveSession(nil)
            return
        }
        let byID = Dictionary(timerStore.timers.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        plan = saved.plan
        self.timerStore = timerStore
        now = Date()
        completedItemIDs = Set(saved.completedItemIDs)
        runID = saved.runID
        notificationIDs = saved.notificationIDs
        startedAt = saved.startedAt
        hadError = saved.hadError
        wasShiftedAtStart = saved.wasShiftedAtStart
        startedTimers = saved.startedTimerIDs.compactMapValues { byID[$0] }
        // A step whose timer was saved but is gone now (it finished over an
        // hour ago) must not be started again by `tick()`.
        for itemID in saved.startedTimerIDs.keys where startedTimers[itemID] == nil {
            completedItemIDs.insert(itemID)
        }
        isRunning = true
        startTicking()
        tick()
        persist()
    }

    /// Ends the run: stops ticking, drops pending notifications, and cancels
    /// any still-running timers this session started (through
    /// `TimerStore.remove`, which does the `cancel()` + Live Activity update).
    func stop() {
        ticker?.invalidate()
        ticker = nil
        if !notificationIDs.isEmpty {
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: notificationIDs)
            center.removeDeliveredNotifications(withIdentifiers: notificationIDs)
            notificationIDs = []
        }
        if let timerStore {
            for timer in startedTimers.values where !timer.isCancelled && !timer.isFinished {
                timerStore.remove(timer)
            }
        }
        startedTimers = [:]
        isRunning = false
        hasPendingLivePresentation = false
        isShowingLive = false
        plan = nil
        completedItemIDs = []
        wasShiftedAtStart = false
        persist()
    }

    func toggleDone(_ item: CookPlanItem) {
        if completedItemIDs.contains(item.id) {
            completedItemIDs.remove(item.id)
        } else {
            completedItemIDs.insert(item.id)
        }
        persist()
    }

    // MARK: - Ticking

    private func startTicking() {
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    /// Also called when the app returns to the foreground so any step that
    /// came due while suspended gets its timer started right away (with the
    /// time that is genuinely left on it).
    func tick() {
        guard isRunning, let plan, let timerStore else { return }
        now = Date()
        var startedAny = false
        for item in plan.items {
            guard item.timer != nil,
                  startedTimers[item.id] == nil,
                  !completedItemIDs.contains(item.id),
                  item.start <= now, now < item.end else { continue }
            let remaining = Int(item.end.timeIntervalSince(now).rounded(.up))
            guard remaining > 0 else { continue }
            let stepNumber = item.stepIndex + 1
            let running = timerStore.start(
                label: String(localized: "\(item.dishName) — Step \(stepNumber)", comment: "Timer label: recipe name and step number"),
                seconds: remaining,
                source: .cookingMode,
                recipeTitle: item.dishName,
                detail: item.stepText
            )
            startedTimers[item.id] = running
            startedAny = true
            // The live timer posts its own "Timer Done" alerts; drop the
            // backup one this session scheduled for the same moment.
            let backupID = Self.endNotificationID(run: runID, item: item)
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [backupID])
            notificationIDs.removeAll { $0 == backupID }
        }
        if now >= plan.serveTime {
            ticker?.invalidate()
            ticker = nil
        }
        if startedAny { persist() }
    }

    // MARK: - Notifications

    private static func startNotificationID(run: String, item: CookPlanItem) -> String { "cookplan-\(run)-start-\(item.id)" }
    private static func endNotificationID(run: String, item: CookPlanItem) -> String { "cookplan-\(run)-end-\(item.id)" }

    private func scheduleNotifications(for plan: CookPlan, from current: Date) {
        let center = UNUserNotificationCenter.current()
        func add(id: String, title: String, body: String, at date: Date) {
            let interval = date.timeIntervalSince(current)
            guard interval >= 1 else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            content.interruptionLevel = .timeSensitive
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger)) { [weak self] error in
                guard let error else { return }
                // Denied notification permission is a choice, not an error.
                if (error as NSError).domain == UNErrorDomain, (error as NSError).code == UNError.notificationsNotAllowed.rawValue { return }
                Task { @MainActor in self?.noteError() }
            }
            if !notificationIDs.contains(id) { notificationIDs.append(id) }
        }

        for item in plan.items {
            let dishName = item.dishName
            let stepNumber = item.stepIndex + 1
            let stepCount = item.stepCount
            let stepText = item.stepText
            let title = item.stepIndex == 0
                ? String(localized: "Time to start \(dishName)", comment: "Cook Together notification")
                : String(localized: "Next up: \(dishName)", comment: "Cook Together notification")
            add(
                id: Self.startNotificationID(run: runID, item: item),
                title: title,
                body: String(localized: "Step \(stepNumber) of \(stepCount): \(stepText)", comment: "Cook Together notification body"),
                at: item.start
            )
            // Backup for a timed step if Cleaver is not open when it starts;
            // removed in `tick()` if the live timer takes over.
            if item.timer != nil, startedTimers[item.id] == nil, !completedItemIDs.contains(item.id) {
                add(
                    id: Self.endNotificationID(run: runID, item: item),
                    title: String(localized: "\(dishName) — step \(stepNumber) done", comment: "Cook Together notification when a timed step ends"),
                    body: item.stepText,
                    at: item.end
                )
            }
        }
        add(id: "cookplan-\(runID)-serve", title: String(localized: "Time to serve", comment: "Cook Together notification at serve time"), body: String(localized: "You planned to serve now."), at: plan.serveTime)
    }
}

/// A Cook Together plan the cook finished (2.3.1).
struct CookPlanFinish: Equatable, Sendable {
    var dishIDs: [UUID]
    var startedAt: Date
    var hadError: Bool
    var dishCount: Int { dishIDs.count }
}

enum CookPlanRowState {
    case upcoming, next, current, overdue, done
}
