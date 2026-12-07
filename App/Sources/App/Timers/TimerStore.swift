import ActivityKit
import AudioToolbox
import AVFoundation
import Core
import Foundation
import UserNotifications
import WidgetKit

/// Where a running timer was started from — drives whether cancelling it
/// warns the user first (only timers started from a recipe step do; a
/// manually-added timer cancels immediately).
enum TimerSource: String, Equatable {
    case cookingMode
    case manual
}

/// Spec §5.5: "Multiple concurrent timers, each labeled with the step they
/// came from." Counts down against a fixed `endDate` rather than
/// decrementing once per tick — a plain decrement stalls while the app is
/// backgrounded/the screen is locked (the repeating `Timer` doesn't fire
/// under suspension), so it would under-report elapsed time once the app
/// comes back. Anchoring to a wall-clock end date means `remainingSeconds`
/// is always correct the moment it's next recomputed, regardless of how
/// long the app was suspended. A local notification (scheduled in `init`)
/// covers the case where the app never comes back to the foreground before
/// the timer ends at all — that's still delivered by the OS.
///
/// One instance lives at the app root (`RootView`) and is shared via
/// `.environmentObject` so a timer started from a `TimerChip` in Cooking
/// Mode shows up on the Timers tab, not just in whichever view started it.
@MainActor
final class RunningTimer: ObservableObject, Identifiable {
    let id: UUID
    let label: String
    let totalSeconds: Int
    let source: TimerSource
    private(set) var endDate: Date
    /// 2.4.0 (3.15): non-nil while paused — the frozen remaining time.
    @Published private(set) var pausedRemaining: Int?
    var isPaused: Bool { pausedRemaining != nil }
    /// What to show as the Live Activity's fixed "attributes.recipeTitle"
    /// if this is the timer TimerStore picks to display in the Dynamic
    /// Island — see `TimerStore.updateLiveActivity()`.
    let recipeTitle: String
    /// 2.6.0 (36): what the timer is for — the start of the step text —
    /// shown on the done card, the notification and the Live Activity.
    let detail: String?
    @Published var remainingSeconds: Int

    private var ticker: Timer?
    private var hasPlayedFinishSound = false
    /// Set by `cancel()` so a already-queued tick / alarm beat cannot finish
    /// the timer (or restart Island / notification nag) after the user stops it.
    private(set) var isCancelled = false
    /// Called exactly once, the moment `remainingSeconds` reaches 0 — lets
    /// `TimerStore` show the done card, ring, and switch the Dynamic Island
    /// to "Done" right when this one finishes. The flag says whether the
    /// finish was seen live (ring out loud) or only on returning to the app
    /// (the notification already rang; show the card quietly). Cleared on
    /// cancel.
    var onFinish: ((_ audible: Bool) -> Void)?

    init(label: String, totalSeconds: Int, source: TimerSource, recipeTitle: String, detail: String? = nil) {
        self.id = UUID()
        self.label = label
        self.totalSeconds = totalSeconds
        self.source = source
        self.recipeTitle = recipeTitle
        self.detail = TimerDetail.excerpt(detail)
        self.endDate = Date().addingTimeInterval(TimeInterval(totalSeconds))
        self.remainingSeconds = totalSeconds
        scheduleNotification(after: totalSeconds)
        startTicking()
    }

    /// CK-02: rebuilds a timer saved before iOS ended the app, with the same
    /// id so `cancel()` still removes the alerts already scheduled for it.
    init(restoring saved: PersistedTimer, now: Date = Date()) {
        self.id = saved.id
        self.label = saved.label
        self.totalSeconds = saved.totalSeconds
        self.source = TimerSource(rawValue: saved.source) ?? .cookingMode
        self.recipeTitle = saved.recipeTitle
        self.detail = saved.detail
        self.endDate = saved.endDate
        self.pausedRemaining = saved.pausedRemaining
        self.remainingSeconds = saved.remainingSeconds(at: now)
        if saved.pausedRemaining != nil { return }
        if remainingSeconds == 0 {
            // It finished while Cleaver was gone; the OS alert already rang.
            hasPlayedFinishSound = true
            return
        }
        // Re-adding with the same identifiers replaces anything still
        // pending (and covers alerts iOS rejected before permission, CK-03).
        scheduleNotification(after: remainingSeconds)
        startTicking()
    }

    /// CK-02: the saved form written to the App Group on every change.
    var persisted: PersistedTimer {
        PersistedTimer(id: id, label: label, recipeTitle: recipeTitle, totalSeconds: totalSeconds,
                       endDate: endDate, pausedRemaining: pausedRemaining, source: source.rawValue, detail: detail)
    }

    private func startTicking() {
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    /// Recomputes `remainingSeconds` from `endDate` against the current
    /// time. Called every tick while foregrounded, and once more when the
    /// app returns to the foreground (see `TimerStore.refreshAll`) so the
    /// display snaps to the correct value immediately instead of waiting
    /// for the next tick.
    func refresh() {
        guard !isCancelled, !isPaused else { return }
        remainingSeconds = max(0, Int(endDate.timeIntervalSinceNow.rounded(.up)))
        if remainingSeconds == 0 {
            ticker?.invalidate()
            ticker = nil
            if !hasPlayedFinishSound {
                hasPlayedFinishSound = true
                onFinish?(TimerSurfacePolicy.shouldRingAudibly(endDate: endDate, now: Date()))
            }
        }
    }

    func cancel() {
        isCancelled = true
        onFinish = nil
        ticker?.invalidate()
        ticker = nil
        let ids = Self.notificationIdentifiers(for: id)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    var isFinished: Bool { remainingSeconds <= 0 }

    /// The recipe to show under the label, unless the label already names it
    /// or it's the placeholder manual timers get.
    var contextTitle: String? {
        let title = recipeTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != Self.defaultRecipeTitle, !label.hasPrefix(title) else { return nil }
        return title
    }

    nonisolated static let defaultRecipeTitle = "Cleaver Kitchen"

    var snapshot: TimerSnapshot {
        TimerSnapshot(id: id, endDate: endDate, pausedRemaining: pausedRemaining, isFinished: isFinished)
    }

    /// When the current countdown started (for progress), never after `endDate`.
    var startDate: Date { TimerSurfacePolicy.startDate(endDate: endDate, totalSeconds: max(totalSeconds, remainingSeconds)) }

    // MARK: Pause / resume / +1 min (Fix & Polish 3.15)

    func pause() {
        guard !isCancelled, !isPaused, !isFinished else { return }
        refresh()
        pausedRemaining = remainingSeconds
        ticker?.invalidate()
        ticker = nil
        removeNotifications()
    }

    func resume() {
        guard !isCancelled, let remaining = pausedRemaining else { return }
        pausedRemaining = nil
        endDate = Date().addingTimeInterval(TimeInterval(remaining))
        remainingSeconds = remaining
        scheduleNotification(after: remaining)
        startTicking()
    }

    /// Adds a minute — to a running, paused, or just-finished timer (a
    /// finished one starts counting again from one minute).
    func addMinute() {
        guard !isCancelled else { return }
        if let remaining = pausedRemaining {
            pausedRemaining = remaining + 60
            remainingSeconds = remaining + 60
            return
        }
        let wasFinished = isFinished
        endDate = (wasFinished ? Date() : endDate).addingTimeInterval(60)
        hasPlayedFinishSound = false
        removeNotifications()
        refresh()
        scheduleNotification(after: remainingSeconds)
        if wasFinished || ticker == nil { startTicking() }
    }

    /// CK-03: schedule this timer's alerts again for the time it has left
    /// (after notification permission arrives). Same identifiers, so any
    /// alert iOS did accept is replaced rather than doubled.
    func rescheduleNotification() {
        guard !isCancelled, !isPaused else { return }
        refresh()
        guard !isFinished else { return }
        scheduleNotification(after: remainingSeconds)
    }

    private func removeNotifications() {
        let ids = Self.notificationIdentifiers(for: id)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    /// True local alarms — the kind that keep ringing until dismissed and
    /// override silent mode — need Apple's "Critical Alerts" entitlement,
    /// which has to be requested from and approved by Apple; it isn't
    /// something a project can just turn on in Xcode. What gets us close
    /// without it:
    ///
    /// 1. Three notifications spaced ~12s apart instead of one, so the alert
    ///    re-pings like a real alarm nagging you rather than a single,
    ///    easy-to-miss ding — still delivered by the OS even if Cleaver is
    ///    suspended or the phone is locked. Time Sensitive, so they break
    ///    through Focus, and (2.6.0) a ~6 s beeping alarm sound instead of
    ///    the short default tone (`TimerNotificationRouter.installAlarmSound`).
    /// 2. While Cleaver is open, `TimerAlarmPlayer` loops an alarm through the
    ///    playback audio session (heard even with the Ring/Silent switch on
    ///    silent) and the full-screen done card shows what finished.
    nonisolated static func notificationIdentifiers(for id: UUID) -> [String] {
        (0..<3).map { "\(id.uuidString)-\($0)" }
    }

    /// The timer id a "Timer Done" notification belongs to.
    nonisolated static func timerID(fromNotificationIdentifier identifier: String) -> UUID? {
        UUID(uuidString: String(identifier.prefix(36)))
    }

    private func scheduleNotification(after seconds: Int) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Timer Done: \(label)", comment: "Notification title when a cooking timer ends; the timer's name")
        let durationText = CookPlanStyle.duration(totalSeconds)
        content.body = detail ?? String(localized: "Your \(durationText) timer is up.", comment: "Notification body when a timer with no step text ends; the timer length")
        if let contextTitle {
            content.subtitle = contextTitle
        }
        content.sound = TimerNotificationRouter.alarmSound
        content.categoryIdentifier = TimerNotificationRouter.categoryIdentifier
        content.threadIdentifier = TimerNotificationRouter.threadIdentifier
        content.userInfo = ["timerID": id.uuidString]
        // 2.4.0 (Fix & Polish 2.1): breaks through Focus / scheduled summary
        // (needs the Time Sensitive Notifications capability).
        content.interruptionLevel = .timeSensitive

        for (offset, identifier) in Self.notificationIdentifiers(for: id).enumerated() {
            let interval = TimeInterval(max(1, seconds) + offset * 12)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
            UNUserNotificationCenter.current().add(request)
        }
    }
}

extension CookingStateStore {
    /// CK-02: the App Group suite (shared with the widget).
    static var appGroup: CookingStateStore {
        CookingStateStore(defaults: UserDefaults(suiteName: AppGroup.identifier))
    }
}

extension Notification.Name {
    /// CK-03: posted on the main queue when the user grants notification
    /// permission, so already-started timers and plans can reschedule.
    static let cleaverNotificationsAuthorized = Notification.Name("cleaverNotificationsAuthorized")
}

/// 2.6.0 (36): the app's `UNUserNotificationCenter` delegate, installed in
/// `CleaverAppDelegate.didFinishLaunching` (Apple: before launch finishes, or
/// taps/actions that launch the app can be missed).
///
/// - Foreground: shows the banner, plays the sound and keeps it in the list —
///   iOS suppresses all three by default while the app is active, so a
///   timer finishing while you look at Cleaver used to be silent.
/// - "+1 min" / "Stop" actions on the Timer Done notification, routed to
///   `TimerStore` (or, if iOS woke Cleaver in the background without its UI,
///   applied straight to the saved timers so nothing keeps nagging).
final class TimerNotificationRouter: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = TimerNotificationRouter()

    static let categoryIdentifier = "cleaver.timer.done"
    static let threadIdentifier = "cleaver.timers"
    static let addMinuteAction = "cleaver.timer.addMinute"
    static let stopAction = "cleaver.timer.stop"

    @MainActor private weak var store: TimerStore?
    @MainActor private var pendingAddMinute: [UUID] = []

    /// Called once at launch.
    @MainActor
    func install() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let addMinute = UNNotificationAction(identifier: Self.addMinuteAction,
                                             title: String(localized: "+1 min"),
                                             options: [.foreground])
        let stop = UNNotificationAction(identifier: Self.stopAction,
                                        title: String(localized: "Stop"),
                                        options: [.destructive])
        let category = UNNotificationCategory(identifier: Self.categoryIdentifier,
                                              actions: [addMinute, stop],
                                              intentIdentifiers: [], options: [])
        center.setNotificationCategories([category])
        Self.installAlarmSound()
    }

    @MainActor
    func attach(_ store: TimerStore) {
        self.store = store
        UNUserNotificationCenter.current().delegate = self
        let pending = pendingAddMinute
        pendingAddMinute = []
        for id in pending { store.addMinute(toTimerID: id) }
    }

    // MARK: Alarm sound

    /// Notification sounds may come from the app's Library/Sounds folder, so
    /// the generated alarm is written there once (no bundled audio asset).
    static var alarmSoundURL: URL? {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Sounds", isDirectory: true)
            .appendingPathComponent(AlarmTone.notificationSoundFileName)
    }

    static func installAlarmSound() {
        guard let url = alarmSoundURL else { return }
        let data = AlarmTone.wavData(cycles: AlarmTone.notificationCycles)
        if let existing = try? Data(contentsOf: url), existing == data { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    static var alarmSound: UNNotificationSound {
        if let url = alarmSoundURL, FileManager.default.fileExists(atPath: url.path) {
            return UNNotificationSound(named: UNNotificationSoundName(AlarmTone.notificationSoundFileName))
        }
        return .default
    }

    // MARK: UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let action = response.actionIdentifier
        let request = response.notification.request
        guard request.content.categoryIdentifier == Self.categoryIdentifier,
              let timerID = (request.content.userInfo["timerID"] as? String).flatMap(UUID.init(uuidString:))
                ?? RunningTimer.timerID(fromNotificationIdentifier: request.identifier) else { return }
        switch action {
        case Self.addMinuteAction:
            await MainActor.run {
                if let store = self.store {
                    store.addMinute(toTimerID: timerID)
                } else {
                    self.pendingAddMinute.append(timerID)
                }
            }
        case Self.stopAction:
            let handled = await MainActor.run { () -> Bool in
                guard let store = self.store else { return false }
                store.remove(timerID: timerID)
                return true
            }
            if !handled { await Self.stopWithoutUI(timerID: timerID) }
        default:
            // A plain tap opens Cleaver; the done card shows on return.
            break
        }
    }

    /// iOS ran the Stop action without bringing up Cleaver's UI: drop the
    /// timer from the saved list, clear its alerts and the Live Activity.
    /// Any other running timer comes back on the Island when Cleaver opens.
    private static func stopWithoutUI(timerID: UUID) async {
        let ids = RunningTimer.notificationIdentifiers(for: timerID)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
        let saved = CookingStateStore.appGroup
        saved.saveTimers(saved.loadTimers().filter { $0.id != timerID })
        for activity in Activity<TimerActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}

/// 2.6.0 (36): the in-app alarm while Cleaver is open. Loops a generated
/// beep through the `.playback` audio session — so it's heard even with the
/// Ring/Silent switch on silent, ducking music — with a vibration pulse,
/// until the timer is stopped / extended, the app leaves the foreground, or
/// `TimerSurfacePolicy.maxRingSeconds` passes.
@MainActor
final class TimerAlarmPlayer {
    private var player: AVAudioPlayer?
    private var beat: Timer?
    private var autoStop: Task<Void, Never>?
    private var activatedSession = false
    private(set) var isRinging = false
    private static let toneData = AlarmTone.wavData()

    func start() {
        guard !isRinging else { return }
        isRinging = true
        var useSystemSound = true
        let session = AVAudioSession.sharedInstance()
        // Voice control has the mic open (`.record`): changing the category
        // would cut it off, so ring with system sounds instead.
        if session.category != .record {
            if session.category != .playback, session.category != .playAndRecord {
                try? session.setCategory(.playback, mode: .default, options: [.duckOthers])
            }
            try? session.setActive(true)
            activatedSession = true
            if let player = try? AVAudioPlayer(data: Self.toneData, fileTypeHint: AVFileType.wav.rawValue) {
                player.numberOfLoops = -1
                player.volume = 1
                player.prepareToPlay()
                if player.play() {
                    self.player = player
                    useSystemSound = false
                }
            }
        }
        let alarmToneSoundID: SystemSoundID = 1005
        let ringWithSystemSound = useSystemSound
        let pulse: @Sendable () -> Void = {
            if ringWithSystemSound { AudioServicesPlaySystemSound(alarmToneSoundID) }
            AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        }
        pulse()
        let timer = Timer(timeInterval: 1.5, repeats: true) { _ in pulse() }
        RunLoop.main.add(timer, forMode: .common)
        beat = timer
        autoStop = Task { [weak self] in
            try? await Task.sleep(for: .seconds(TimerSurfacePolicy.maxRingSeconds))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    func stop() {
        guard isRinging else { return }
        isRinging = false
        player?.stop()
        player = nil
        beat?.invalidate()
        beat = nil
        autoStop?.cancel()
        autoStop = nil
        if activatedSession {
            activatedSession = false
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}

/// Owns the single Live Activity `TimerStore` shows, entirely outside
/// MainActor isolation. Apple's `Activity` type doesn't cooperate with
/// Swift 6's "sending" checker when driven from `@MainActor` code — every
/// way of calling `.update()`/`.end()` from `TimerStore` (a plain
/// `Task { }`, `Task.detached { }`, `nonisolated(unsafe)` storage) was
/// rejected as a data-race risk, even though ActivityKit's own docs
/// describe these APIs as safe to call from any thread. Keeping the
/// `Activity` reference and all interaction with it in a plain
/// (non-actor) type sidesteps the false positive entirely: nothing here
/// ever needs to cross from MainActor into a nonisolated call.
private final class LiveActivityController: @unchecked Sendable {
    private var activity: Activity<TimerActivityAttributes>?
    private(set) var currentTimerID: UUID?
    private var currentRecipeTitle: String?
    private var currentState: TimerActivityAttributes.ContentState?

    /// Takes plain values rather than a `RunningTimer` directly —
    /// `RunningTimer` is itself `@MainActor`-isolated, and reaching into
    /// it from this non-actor type would hit the exact same "sending"
    /// problem one level deeper. The call site (`TimerStore`, on the
    /// main actor) reads these out first.
    /// `alert` (2.6.0): title/body for an `AlertConfiguration`, used when a
    /// timer has just finished — lights up the Dynamic Island / wakes the
    /// lock screen with a sound if Cleaver isn't the app on screen.
    func show(id: UUID, state: TimerActivityAttributes.ContentState, recipeTitle: String,
              alert: (title: String, body: String)? = nil) {
        guard id != currentTimerID || state != currentState else { return }
        // A running countdown goes stale at its end, which the widget renders
        // as "Done" even if Cleaver is suspended and can't push an update.
        let staleDate: Date? = (state.pausedRemainingSeconds == nil && !state.isDone) ? state.endDate : nil
        let content = ActivityContent(state: state, staleDate: staleDate)
        let alertConfiguration = alert.map {
            AlertConfiguration(title: LocalizedStringResource(stringLiteral: $0.title),
                               body: LocalizedStringResource(stringLiteral: $0.body),
                               sound: .default)
        }

        if let activity, currentRecipeTitle == recipeTitle {
            // Same recipe as the Activity already showing — retarget/update
            // it instead of restarting, which avoids a Dynamic Island
            // pop-in/out.
            currentTimerID = id
            currentState = state
            Task { await activity.update(content, alertConfiguration: alertConfiguration) }
            return
        }

        end()
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = TimerActivityAttributes(recipeTitle: recipeTitle)
        do {
            let requested = try Activity.request(attributes: attributes, content: content)
            activity = requested
            currentTimerID = id
            currentState = state
            currentRecipeTitle = recipeTitle
            if let alertConfiguration {
                Task { await requested.update(content, alertConfiguration: alertConfiguration) }
            }
        } catch {
            activity = nil
            currentTimerID = nil
            currentRecipeTitle = nil
        }
    }

    func end() {
        let held = activity
        activity = nil
        currentTimerID = nil
        currentState = nil
        currentRecipeTitle = nil
        // End every Cleaver timer Live Activity, not just the one we still
        // hold a reference to. Orphans (app relaunch, failed prior end, or
        // a race that replaced `activity`) keep counting on the Island and
        // feel like a cancelled timer that "won't die."
        //
        // The list is read now, not inside the Task: `show()` calls `end()`
        // and then immediately requests a new Activity, and reading the list
        // later could include (and end) that brand-new one.
        let orphans = Activity<TimerActivityAttributes>.activities
        Task {
            if let held {
                await held.end(nil, dismissalPolicy: .immediate)
            }
            for orphan in orphans {
                await orphan.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}

@MainActor
final class TimerStore: ObservableObject {
    @Published var timers: [RunningTimer] = []
    // Exactly one Live Activity is shown at a time rather than one per
    // timer: a finished timer waiting to be stopped ("Done") first, else
    // whichever running timer will finish soonest (`TimerSurfacePolicy`).
    // When that timer is stopped or extended, the next one takes over the
    // Dynamic Island automatically; see `updateLiveActivity()`.
    private let liveActivityController = LiveActivityController()
    /// 2.6.0 (36): rings in-app while a finished timer waits to be stopped.
    private let alarm = TimerAlarmPlayer()

    private var authorizationObserver: NSObjectProtocol?

    init() {
        authorizationObserver = NotificationCenter.default.addObserver(
            forName: .cleaverNotificationsAuthorized, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.rescheduleAllNotifications() }
        }
        // Drop any leftover Dynamic Island timer from a previous launch so a
        // cancelled-but-orphaned Activity can't keep counting / re-alerting.
        liveActivityController.end()
        // CK-02: bring back timers saved before iOS ended the app (running,
        // paused, or finished within the last hour), then show the soonest
        // one on the Island again. A timer that finished while Cleaver was
        // gone comes back as "done" (its card shows, quietly).
        let restored = Self.shouldRestore ? CookingStateStore.appGroup.loadTimers().map { RunningTimer(restoring: $0) } : []
        if !restored.isEmpty {
            for timer in restored { wireFinish(timer) }
            timers = restored
            updateLiveActivity()
        }
        // Last, so a "+1 min" tapped on a notification before the UI was up
        // finds its (restored) timer.
        TimerNotificationRouter.shared.attach(self)
    }

    private static var shouldRestore: Bool {
#if DEBUG
        // UI tests and screenshot runs start from a clean slate.
        if ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("-UITest") }) { return false }
#endif
        return true
    }

    // MARK: Derived lists

    /// Not cancelled (running, paused or finished).
    var activeTimers: [RunningTimer] { timers.filter { !$0.isCancelled } }

    /// 2.6.0 (36): finished and waiting for Stop / +1 min, newest first —
    /// what the done card shows.
    var finishedTimers: [RunningTimer] {
        activeTimers.filter(\.isFinished).sorted { $0.endDate > $1.endDate }
    }

    /// The one timer the floating pill shows (same rule as the Island).
    var featuredTimer: (timer: RunningTimer, othersCount: Int)? {
        let active = activeTimers
        guard let choice = TimerSurfacePolicy.choose(active.map(\.snapshot)),
              let timer = active.first(where: { $0.id == choice.id }) else { return nil }
        return (timer, choice.othersCount)
    }

    /// CK-02: saved on every change (start, pause, +1 min, finish, remove).
    private func persist() {
        CookingStateStore.appGroup.saveTimers(timers.filter { !$0.isCancelled }.map(\.persisted))
    }

    /// 2.4.0 (Fix & Polish 2.1): ask for notification permission the first
    /// time a timer actually starts (with context), not at app launch. The
    /// system only shows the prompt once; later calls are no-ops.
    private var hasRequestedAuthorization = false

    func requestNotificationPermissionIfNeeded() {
        guard !hasRequestedAuthorization else { return }
        hasRequestedAuthorization = true
#if DEBUG
        // App Store screenshot automation must never capture the system permission sheet.
        // Compiled out of Release.
        guard !ProcessInfo.processInfo.arguments.contains("-UITestScreenshots"), !ProcessInfo.processInfo.arguments.contains("-UITestNoNotificationPrompt") else { return }
#endif
        // CK-03: the first timer's alerts are scheduled the same instant the
        // prompt appears — before the user answers — and iOS rejects them, so
        // that timer used to end silently in the background. Once permission
        // is granted, every running timer and the active Cook Together plan
        // reschedule (same identifiers, so nothing doubles up).
        // The completion runs on a TCC/XPC queue: hop with plain
        // `DispatchQueue.main.async` and don't touch Swift Concurrency or
        // `self` here (see the note in `VoiceControlManager`).
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .cleaverNotificationsAuthorized, object: nil)
            }
        }
    }

    /// CK-03: re-adds the "Timer Done" alerts for every running timer.
    func rescheduleAllNotifications() {
        for timer in timers { timer.rescheduleNotification() }
    }

    /// Returns the created timer so a caller that needs to cancel it later
    /// (e.g. `CookPlanSession`) can hand it back to `remove(_:)`, which is the
    /// one place that runs the `cancel()` + Live Activity cleanup.
    @discardableResult
    func start(label: String, seconds: Int, source: TimerSource, recipeTitle: String = RunningTimer.defaultRecipeTitle, detail: String? = nil) -> RunningTimer {
        requestNotificationPermissionIfNeeded()
        let timer = RunningTimer(label: label, totalSeconds: seconds, source: source, recipeTitle: recipeTitle, detail: detail)
        wireFinish(timer)
        timers.append(timer)
        updateLiveActivity()
        return timer
    }

    private func wireFinish(_ timer: RunningTimer) {
        timer.onFinish = { [weak self, weak timer] audible in
            guard let self, let timer, !timer.isCancelled else { return }
            self.timerDidFinish(timer, audible: audible)
        }
    }

    /// 2.6.0 (36): the moment a timer hits zero — show the done card
    /// (`finishedTimers` changes), ring if Cleaver is open, and switch the
    /// Island to "Done" with an alert.
    private func timerDidFinish(_ timer: RunningTimer, audible: Bool) {
        objectWillChange.send()
        if audible { alarm.start() }
        updateLiveActivity(alertFor: audible ? timer : nil)
    }

    func togglePause(_ timer: RunningTimer) {
        if timer.isPaused { timer.resume() } else { timer.pause() }
        objectWillChange.send()
        updateLiveActivity()
    }

    func addMinute(to timer: RunningTimer) {
        timer.addMinute()
        objectWillChange.send()
        updateLiveActivity()
    }

    func addMinute(toTimerID id: UUID) {
        guard let timer = timers.first(where: { $0.id == id }) else { return }
        addMinute(to: timer)
    }

    func remove(_ timer: RunningTimer) {
        timer.cancel()
        timers.removeAll { $0.id == timer.id }
        updateLiveActivity()
    }

    func remove(timerID id: UUID) {
        guard let timer = timers.first(where: { $0.id == id }) else { return }
        remove(timer)
    }

    /// Done card "Stop All": clears every finished timer at once.
    func removeFinished() {
        for timer in finishedTimers { remove(timer) }
    }

    /// Snaps every running timer's displayed time back in sync the moment
    /// the app returns to the foreground, rather than waiting up to a
    /// second for its next natural tick.
    func refreshAll() {
        for timer in timers {
            timer.refresh()
        }
        objectWillChange.send()
        updateLiveActivity()
    }

    /// The alarm can't keep playing once Cleaver leaves the foreground (no
    /// background audio); the scheduled notifications take over.
    func appDidLeaveForeground() {
        alarm.stop()
    }

    /// Picks the timer to feature (`TimerSurfacePolicy.choose`) and makes
    /// sure that one — and only that one — is the Live Activity currently
    /// showing, and also what the Home Screen widget shows (via
    /// `SharedTimerStorage`, since a widget extension process can't see
    /// `timers` directly — it isn't part of the SwiftData-backed shared
    /// store the rest of the widget's data comes from). Also silences the
    /// in-app alarm once no finished timer is left.
    private func updateLiveActivity(alertFor finished: RunningTimer? = nil) {
        persist()
        if finishedTimers.isEmpty { alarm.stop() }

        if let featured = featuredTimer {
            let shown = featured.timer
            let others = featured.othersCount
            let state = TimerActivityAttributes.ContentState(
                label: shown.label,
                endDate: shown.endDate,
                othersCount: others,
                pausedRemainingSeconds: shown.pausedRemaining,
                startDate: shown.startDate,
                isDone: shown.isFinished,
                detail: shown.detail
            )
            let alert = finished.map { timer in
                (title: String(localized: "Timer Done: \(timer.label)", comment: "Notification title when a cooking timer ends; the timer's name"),
                 body: timer.detail ?? timer.contextTitle ?? "")
            }
            liveActivityController.show(id: shown.id, state: state, recipeTitle: shown.recipeTitle, alert: alert)
            // The widget only knows how to count down: it shows the running
            // timer ending soonest (not a paused or finished one).
            let counting = activeTimers.filter { !$0.isPaused && !$0.isFinished }.min { $0.endDate < $1.endDate }
            SharedTimerStorage.write(counting.map { SharedActiveTimer(label: $0.label, recipeTitle: $0.recipeTitle, endDate: $0.endDate) })
        } else {
            liveActivityController.end()
            SharedTimerStorage.write(nil)
        }
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.mealPlan)
    }
}
