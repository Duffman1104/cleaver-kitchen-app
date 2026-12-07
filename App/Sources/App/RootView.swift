import Core
import StoreKit
import SwiftData
import SwiftUI

struct RootView: View {
    @StateObject private var timerStore = TimerStore()
    @StateObject private var subscriptionManager = SubscriptionManager()
    @StateObject private var cookPlanSession = CookPlanSession()
    @ObservedObject private var intentBridge = AppIntentBridge.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.modelContext) private var modelContext
    @State private var cookingRecipeFromIntent: Recipe?
    /// 2.6.0 (36): lets the floating timer pill jump to the Timers tab.
    @State private var selectedTab = RootTab.library
    @State private var pendingShareImport: SharedImportRequest?
    /// A share-extension hand-off that hit the free cap: held here while the
    /// paywall is up, so it isn't lost if the user upgrades right then.
    @State private var capBlockedShareImport: SharedImportRequest?
    @State private var isShowingSharePaywall = false
    @State private var isShowingShareCapNotice = false
    /// A sample menu that's been added and is open in Cook Together.
    @State private var sampleCookTogether: SampleCookTogether?
    @State private var sampleMenuError: String?
    /// 2.3.1: "Ready for the real one?" after a sample menu plan is finished.
    @State private var sampleNudgeMenu: SampleDinner.Menu?
    @State private var nudgeWantsImport = false
    /// "Plan your own Thanksgiving" → Pro Yearly trial paywall.
    @State private var nudgeWantsTrialPaywall = false
    @State private var isShowingThanksgivingPaywall = false
    @State private var isShowingNudgeImport = false
    @Environment(\.requestReview) private var requestReview
#if DEBUG
    @AppStorage("UITestReviewRequestCount") private var uiTestReviewRequestCount = 0
#endif
    // Backed by a raw String rather than `@AppStorage(_:) var x = AppearanceMode.system`
    // directly: that form of @AppStorage for a custom RawRepresentable enum
    // was observed reading back .dark (the last case) instead of the given
    // default on a fresh install with nothing in UserDefaults yet, even
    // though a plain @State with the same default read .system correctly.
    // Storing the String and decoding it ourselves sidesteps that.
    @AppStorage("appearanceMode") private var appearanceModeRawValue = AppearanceMode.system.rawValue

    private var appearanceMode: AppearanceMode {
        AppearanceMode(rawValue: appearanceModeRawValue) ?? .system
    }

    private var isCookPlanPillVisible: Bool {
        cookPlanSession.isRunning && !cookPlanSession.isShowingLive && cookPlanSession.plan != nil
    }

    /// The Timers tab already lists every timer in full.
    private var showsFloatingTimerPill: Bool {
        selectedTab != .timers && timerStore.featuredTimer != nil
    }

    private var bottomPillRoom: CGFloat {
        12 + (isCookPlanPillVisible ? 52 : 0) + (showsFloatingTimerPill ? 56 : 0)
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Group {
                if PadLayout.isWide(horizontalSizeClass) {
                    LibrarySplitView()
                } else {
                    NavigationStack {
                        LibraryView().avoidingReservedRegions()
                    }
                }
            }
            .tabItem { Label("Library", systemImage: "book") }
            .tag(RootTab.library)

            NavigationStack {
                MealPlanView().avoidingReservedRegions()
            }
            .tabItem { Label("Meal Plan", systemImage: "calendar") }
            .tag(RootTab.mealPlan)

            NavigationStack {
                ShoppingListView().avoidingReservedRegions()
            }
            .tabItem { Label("Shopping", systemImage: "cart") }
            .tag(RootTab.shopping)

            NavigationStack {
                TimersView().avoidingReservedRegions()
            }
            .tabItem { Label("Timers", systemImage: "timer") }
            .badge(timerStore.timers.count)
            .tag(RootTab.timers)

            NavigationStack {
                SettingsView().avoidingReservedRegions()
            }
            .tabItem { Label("Settings", systemImage: "gearshape") }
            .tag(RootTab.settings)
        }
        .environmentObject(timerStore)
        .environmentObject(subscriptionManager)
        .environmentObject(cookPlanSession)
        .environmentObject(CloudSyncMonitor.shared)
        // Fix & Polish 1.6: a little air under the last row above the tab
        // bar, and room for the running Cook Together pill when it shows.
        // 2.6.0 (36): plus the floating timer pill.
        .contentMargins(.bottom, bottomPillRoom, for: .scrollContent)
        .overlay(alignment: .bottom) {
            VStack(spacing: 8) {
                if showsFloatingTimerPill {
                    FloatingTimerPill(store: timerStore) { selectedTab = .timers }
                        .padding(.bottom, isCookPlanPillVisible ? 0 : 58)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                CookPlanRunningPill().environmentObject(cookPlanSession)
            }
            .animation(.easeInOut(duration: 0.2), value: showsFloatingTimerPill)
        }
        // 2.6.0 (36): "Timer Done" card on top of every tab.
        .timerDoneOverlay(timerStore)
        .fullScreenCover(isPresented: $cookPlanSession.isShowingLive, onDismiss: handleFinishedPlan) {
            CookPlanLiveView()
                .environmentObject(cookPlanSession)
                .environmentObject(timerStore)
                .timerDoneOverlay(timerStore)
        }
        .sheet(item: $sampleNudgeMenu, onDismiss: {
            if nudgeWantsTrialPaywall {
                nudgeWantsTrialPaywall = false
                isShowingThanksgivingPaywall = true
                return
            }
            guard nudgeWantsImport else { return }
            nudgeWantsImport = false
            openImportFromNudge()
        }) { menu in
            SampleNudgeSheet(
                menu: menu,
                isPro: subscriptionManager.hasProAccess,
                onAddRecipes: { nudgeWantsImport = true },
                onPlanWithPro: { nudgeWantsTrialPaywall = true }
            )
        }
        // After the Thanksgiving sample: paywall led by Pro Yearly's free
        // trial. Upgrading goes straight on to importing their own recipes.
        .sheet(isPresented: $isShowingThanksgivingPaywall, onDismiss: {
            if subscriptionManager.hasProAccess { isShowingNudgeImport = true }
        }) {
            PaywallView(focus: .thanksgivingYearlyTrial)
                .environmentObject(subscriptionManager)
                .padFormSheet()
        }
        .sheet(isPresented: $isShowingNudgeImport) {
            ImportURLSheet()
                .padPageSheet()
        }
#if DEBUG
        .overlay(alignment: .topLeading) {
            // UI tests: how many times the review prompt was asked for.
            if ProcessInfo.processInfo.arguments.contains("-UITestStubReviewPrompt") {
                Text(verbatim: "review-requests-\(uiTestReviewRequestCount)")
                    .font(.system(size: 6))
                    .opacity(0.02)
                    .accessibilityIdentifier("uitest-review-requests")
                    .allowsHitTesting(false)
            }
        }
#endif
        .preferredColorScheme(appearanceMode.colorScheme)
        .onAppear {
            // CK-02: resume a Cook Together plan saved before iOS ended the app.
            cookPlanSession.restoreIfNeeded(timerStore: timerStore)
#if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-UITestScreenshots"), timerStore.timers.isEmpty {
                timerStore.start(
                    label: "Tuscan Chicken Pasta — Step 1",
                    seconds: 12 * 60,
                    source: .cookingMode,
                    recipeTitle: "Tuscan Chicken Pasta"
                )
                timerStore.start(
                    label: "Crispy Herb Potatoes",
                    seconds: 30 * 60,
                    source: .cookingMode,
                    recipeTitle: "Crispy Herb Potatoes"
                )
            }
            // Stands in for the share extension's App Group handoff (which
            // can't be driven from a UI test): `-UITestSharedText <text or link>`.
            // Launch arguments are cut at the first real newline, so UI tests
            // write line breaks as a literal backslash-n.
            if let shared = UserDefaults.standard.string(forKey: "UITestSharedText")?.replacingOccurrences(of: "\\n", with: "\n"),
               let request = SharedImportRequest(sharedString: shared) {
                routeSharedImport(request)
            }
#endif
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                timerStore.appDidLeaveForeground()
            }
            if newPhase == .active {
                consumePendingShareImport()
                CloudSyncMonitor.shared.dedupe()
                Task { await SharedListSync.shared.refresh() }
                timerStore.refreshAll()
                cookPlanSession.tick()
            }
        }
        .onChange(of: intentBridge.pendingCookRecipeID) { _, recipeID in
            guard let recipeID else { return }
            intentBridge.pendingCookRecipeID = nil
            let descriptor = FetchDescriptor<Recipe>(predicate: #Predicate { $0.id == recipeID })
            cookingRecipeFromIntent = try? modelContext.fetch(descriptor).first
        }
        .onChange(of: intentBridge.pendingSampleMenu) { _, menu in
            guard let menu else { return }
            intentBridge.pendingSampleMenu = nil
            Task { await openSampleMenu(menu) }
        }
        .onReceive(NotificationCenter.default.publisher(for: ReviewPromptSignal.finishedCooking)) { notification in
            ReviewPromptPolicy().recordFinishedCooking()
            let info = notification.userInfo
            considerReview(
                .finishedCooking,
                sessionStartedAt: info?[ReviewPromptSignal.sessionStartedAtKey] as? Date,
                sessionHadError: (info?[ReviewPromptSignal.sessionHadErrorKey] as? Bool) ?? false
            )
        }
        .onReceive(NotificationCenter.default.publisher(for: ReviewPromptSignal.successfulImport)) { _ in
            considerReview(.successfulImport)
        }
        .sheet(item: $sampleCookTogether, onDismiss: { cookPlanSession.presentPendingLive() }) { sample in
            // Explicit: this sheet sits outside the `.environmentObject` modifiers above.
            CookTogetherSheet(context: sample.context)
                .environmentObject(timerStore)
                .environmentObject(subscriptionManager)
                .environmentObject(cookPlanSession)
                .environmentObject(CloudSyncMonitor.shared)
                .padPageSheet()
        }
        .alert("Couldn't add the sample dishes", isPresented: Binding(get: { sampleMenuError != nil }, set: { if !$0 { sampleMenuError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(sampleMenuError ?? "")
        }
        .fullScreenCover(item: $cookingRecipeFromIntent) { recipe in
            CookingModeView(recipe: recipe)
                .environmentObject(timerStore)
        }
        .onOpenURL { url in
            // `CleaverShareExtension` can't hand the shared URL to this
            // process directly (separate extension process, no shared
            // memory) — it drops it in the App Group's UserDefaults and
            // wakes the app with this bare `cleaver://import` URL instead;
            // `SharedImportRequestStorage.consume()` is where the actual
            // payload comes from. See `ShareView.openMainApp(with:)`.
            // `cleaver://sample/thanksgiving` (App Store In-App Event) and
            // `cleaver://sample/dinner`: add the sample menu if it's missing
            // and open its Cook Together plan.
            if let menu = SampleDinner.Menu(url: url) {
                // Arriving from a link is not a brand-new user who needs the intro.
                UserDefaults.standard.set(true, forKey: "hasSeenIntro")
                intentBridge.pendingSampleMenu = menu
                return
            }
            guard url.scheme == "cleaver", url.host == "import" else { return }
            guard let request = SharedImportRequestStorage.consume() else { return }
            routeSharedImport(request)
        }
        .sheet(isPresented: Binding(
            get: { pendingShareImport != nil },
            set: { isPresented in if !isPresented { pendingShareImport = nil } }
        )) {
            if let pendingShareImport {
                SharedImportSheet(request: pendingShareImport)
            }
        }
        // Free-cap upsell for a shared import (same cap as
        // `LibraryView.startImport`). If they upgrade, the held request is
        // imported; otherwise they're told it wasn't.
        .sheet(isPresented: $isShowingSharePaywall, onDismiss: finishCapBlockedShareImport) {
            // Explicit: this sheet sits outside the `.environmentObject` modifiers above.
            PaywallView()
                .environmentObject(subscriptionManager)
                .padFormSheet()
        }
        .alert("Recipe Not Imported", isPresented: $isShowingShareCapNotice) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your free library is full (\(FreeTier.recipeLimit) recipes, archived ones count). The recipe you shared wasn't imported \u{2014} upgrade to Cleaver Kitchen Pro or remove a recipe, then share it again.")
        }
    }

    /// Entry point for a share-extension hand-off. Over the free cap and not
    /// Pro → paywall instead of the import sheet. Entitlements are re-checked
    /// first because a cold launch from the share sheet can get here before
    /// StoreKit has reported a Pro user's purchase.
    /// Adds a sample menu's missing dishes (never duplicates, never counts
    /// toward the free cap) and opens them together in Cook Together.
    private func openSampleMenu(_ menu: SampleDinner.Menu) async {
        guard let recipes = await SampleDinnerSeeder.addSampleMenu(menu, in: modelContext) else {
            sampleMenuError = String(localized: "Something went wrong saving the sample recipes. Nothing was changed.")
            ReviewPromptPolicy().recordError()
            return
        }
        var context = CookTogetherContext(recipes: recipes, preselectedIDs: Set(recipes.map(\.id)))
        context.title = menu.localizedTitle
        context.opensTimelineImmediately = true
        context.samplePreview = true
        if menu == .dinner { context.presetServeAfter = 60 * 60 }
        // Re-presenting replaces an open sample plan.
        sampleCookTogether = nil
        sampleCookTogether = SampleCookTogether(menu: menu, context: context)
    }

    /// Runs when the live Cook Together screen closes. A plan the cook
    /// *finished* (not stopped early) counts as a completed session; then
    /// either the once-per-sample-menu nudge or, if the gate allows, the App
    /// Store review prompt — never both at once.
    private func handleFinishedPlan() {
        guard let finished = cookPlanSession.pendingFinish else { return }
        cookPlanSession.pendingFinish = nil
        ReviewPromptPolicy().recordFinishedSession(dishCount: finished.dishCount)

        let nudges = SampleNudgePolicy()
        if let menu = nudges.menuToNudge(afterFinishing: finished.dishIDs) {
            nudges.markShown(menu)
            sampleNudgeMenu = menu
            return
        }

        considerReview(
            .finishedCooking,
            sessionStartedAt: finished.startedAt,
            sessionHadError: finished.hadError
        )
    }

    private func considerReview(
        _ event: ReviewPromptPolicy.Event,
        sessionStartedAt: Date? = nil,
        sessionHadError: Bool = false
    ) {
        ReviewPromptPresenter.consider(
            event,
            timerStore: timerStore,
            requestReview: requestReview,
            sessionStartedAt: sessionStartedAt,
            sessionHadError: sessionHadError,
            stub: {
#if DEBUG
                uiTestReviewRequestCount += 1
#endif
            }
        )
    }

    /// "Add your recipes" from the nudge: the regular import sheet, behind
    /// the same free-library cap as the Library's Import menu.
    private func openImportFromNudge() {
        let existing = FreeTier.countedRecipeCount((try? modelContext.fetch(FetchDescriptor<Recipe>())) ?? [])
        if FreeTier.canAddRecipe(existingCount: existing, isPro: subscriptionManager.hasProAccess) {
            isShowingNudgeImport = true
        } else {
            isShowingSharePaywall = true
        }
    }

    private func routeSharedImport(_ request: SharedImportRequest) {
        // Built-in sample recipes don't count toward the free cap.
        let existing = FreeTier.countedRecipeCount((try? modelContext.fetch(FetchDescriptor<Recipe>())) ?? [])
        if FreeTier.canAddRecipe(existingCount: existing, isPro: subscriptionManager.hasProAccess) {
            pendingShareImport = request
            return
        }
        Task {
            await subscriptionManager.refreshEntitlements()
            if subscriptionManager.hasProAccess {
                pendingShareImport = request
            } else {
                capBlockedShareImport = request
                isShowingSharePaywall = true
            }
        }
    }

    /// The share extension saves its request in the App Group and *asks* the
    /// system to open `cleaver://import`, but iOS doesn't honour
    /// `extensionContext.open` from share extensions (confirmed on the
    /// iPad simulator in 2.2.0 QA), so the app often isn't woken. Picking
    /// the request up whenever the app becomes active means the import
    /// sheet is waiting the next time the user opens Cleaver Kitchen.
    private func consumePendingShareImport() {
        guard pendingShareImport == nil, capBlockedShareImport == nil,
              let request = SharedImportRequestStorage.consume() else { return }
        routeSharedImport(request)
    }

    private func finishCapBlockedShareImport() {
        guard let request = capBlockedShareImport else { return }
        capBlockedShareImport = nil
        if subscriptionManager.hasProAccess {
            pendingShareImport = request
        } else {
            isShowingShareCapNotice = true
        }
    }
}

#Preview {
    RootView()
}

/// 2.6.0 (36): `RootView`'s tabs, so the floating timer pill can open Timers.
enum RootTab: Hashable {
    case library, mealPlan, shopping, timers, settings
}

/// Payload for `RootView`'s sample-menu Cook Together sheet.
struct SampleCookTogether: Identifiable {
    let id = UUID()
    let menu: SampleDinner.Menu
    let context: CookTogetherContext
}
