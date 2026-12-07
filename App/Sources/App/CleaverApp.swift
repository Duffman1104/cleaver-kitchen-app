import Core
import SwiftData
import SwiftUI

@main
struct CleaverApp: App {
    // `SharedModelContainer` (Core) lives in the App Group container so
    // `CleaverTimerWidgetExtension`'s Home Screen widget can read it too —
    // see its own doc comment for the one-time migration off SwiftData's
    // old (non-shared) default store location.
    //
    // Spec §7: sync via CloudKit — on since 2.2.0 (paid team 6GB2G5FZBK).
    // `SharedModelContainer` mirrors the App Group store to the user's
    // private iCloud database; see its doc comment for the extension choice.
    let container: ModelContainer
    // 3.12: catches accepted iCloud share invitations for the shared list.
    @UIApplicationDelegateAdaptor(CleaverAppDelegate.self) private var appDelegate

    init() {
        container = SharedModelContainer.shared
        // 2.2.0: iCloud sync status + post-sync dedupe (sample dinner,
        // duplicate day plans). No-op when the store is local-only.
        CloudSyncMonitor.shared.start(container: container)
        // 3.12: shared shopping list. Does nothing until the user shares or joins one.
        SharedListSync.shared.start(container: container)
        // CK-01: correct timers saved by the old extractor ("1.5 hours" → 5 hr). Once per extractor version.
        StepTimerMigration.runIfNeeded(container: container)
        // 2.5.0: known-item Siri phrases. The Siri permission prompt is asked
        // in context (Shopping list / Settings), not at launch.
        if !ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("-UITest") }) {
            Task { @MainActor in SiriSetup.refreshPhrases() }
        }
#if DEBUG
        let args = ProcessInfo.processInfo.arguments
        // Review prompt / sample nudge counters (2.3.1 UI tests).
        if args.contains("-UITestResetEngagement") {
            ReviewPromptPolicy().reset()
            SampleNudgePolicy().reset()
            UserDefaults.standard.removeObject(forKey: "UITestReviewRequestCount")
            let seedLaunches = UserDefaults.standard.integer(forKey: "UITestEngagementLaunches")
            for _ in 0..<seedLaunches { ReviewPromptPolicy().recordLaunch() }
            let seedSessions = UserDefaults.standard.integer(forKey: "UITestEngagementSessions")
            for _ in 0..<seedSessions { ReviewPromptPolicy().recordFinishedSession(dishCount: 2) }
            let priorDays = UserDefaults.standard.integer(forKey: "UITestEngagementPriorDays")
            if priorDays > 0 {
                let calendar = Calendar.current
                for offset in 1...priorDays {
                    if let day = calendar.date(byAdding: .day, value: -offset, to: Date()) {
                        ReviewPromptPolicy().recordUsageDay(at: day, calendar: calendar)
                    }
                }
            }
            if args.contains("-UITestSampleNudgesShown") {
                SampleDinner.Menu.allCases.forEach { SampleNudgePolicy().markShown($0) }
            }
        }
#endif
        // Launches and usage days so the review prompt never shows on the first session.
        ReviewPromptPolicy().recordLaunch()
#if DEBUG
        if args.contains("-UITestScreenshots")
            || args.contains(where: { $0.hasPrefix("-UITestHeroShot=") }) {
            ScreenshotSeedData.seedIfNeeded(in: container)
        }
        if args.contains("-UITestEmptyLibrary") {
            ScreenshotSeedData.seedEmptyLibrary(in: container)
        }
        if args.contains("-UITestRecipeShopping") {
            ScreenshotSeedData.seedRecipeShopping(in: container)
        }
        if args.contains("-UITestFullFreeLibrary") {
            ScreenshotSeedData.seedFullFreeLibrary(in: container)
        }
        if args.contains("-UITestLibraryDemo") {
            ScreenshotSeedData.seedLibraryDemo(in: container)
        }
        if HeroShotID.fromLaunchArguments() == .h3 {
            DevicePoseLayoutEngine.debugOverride = .laptopFolded
        } else if HeroShotID.fromLaunchArguments() == .h6 {
            // Outer-display cook uses closed pose when we fall through to
            // live Cooking Mode; H6 marketing shot is the StandBy scaffold.
            DevicePoseLayoutEngine.debugOverride = .closedOuterDisplay
        }
#endif
    }

    var body: some Scene {
        WindowGroup {
#if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-UITestShowPaywall") {
                PaywallView()
                    .environmentObject(SubscriptionManager())
            } else if let shot = HeroShotID.fromLaunchArguments() {
                heroRoot(for: shot)
            } else {
                RootView()
            }
#else
            RootView()
#endif
        }
        .modelContainer(container)
    }

#if DEBUG
    @ViewBuilder
    private func heroRoot(for shot: HeroShotID) -> some View {
        let context = ModelContext(container)
        let recipes = (try? context.fetch(FetchDescriptor<Recipe>())) ?? []
        let pasta = recipes.first(where: { $0.title.localizedCaseInsensitiveContains("Tuscan") }) ?? recipes.first
        HeroDemoHost(shot: shot, recipe: pasta)
            .environmentObject(TimerStore())
    }
#endif
}
