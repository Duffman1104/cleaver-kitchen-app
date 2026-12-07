import Core
import SwiftData
import SwiftUI

/// Everything the Cook Together flow needs to know about where it was opened.
struct CookTogetherContext {
    var title = String(localized: "Cook Together", comment: "Feature name: plan several dishes on one timeline")
    /// Recipes the user can choose between.
    var recipes: [Recipe]
    /// Recipes ticked when the screen opens.
    var preselectedIDs: Set<UUID> = []
    /// For a Meal Plan day: the calendar day being cooked for. A day other
    /// than today defaults the serve time to 6:00 PM on that day.
    var day: Date?
    /// Skip straight to the combined timeline once the screen opens (the
    /// sample dinner); going back leaves the picker with the dishes ticked.
    var opensTimelineImmediately = false
    /// Suggest serving this long from now (never earlier than the dishes
    /// physically allow). The sample dinner uses one hour.
    var presetServeAfter: TimeInterval?
    /// Built-in sample menus are a free preview: while every ticked dish is a
    /// sample recipe, the free dish limit doesn't apply (the Thanksgiving
    /// practice run has 5 dishes).
    var samplePreview = false
}

/// Wraps the picker in its own navigation stack for presentation as a sheet.
struct CookTogetherSheet: View {
    let context: CookTogetherContext
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            CookTogetherPickerView(context: context)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                }
        }
        .onReceive(NotificationCenter.default.publisher(for: .cookTogetherDidStart)) { _ in dismiss() }
    }
}

/// Step (a): choose 2+ recipes and a serve time.
///
/// Free users can cook up to `CookPlanLimits.freeDishLimit` dishes at once
/// (unlimited plans); 3+ dishes needs Cleaver Pro. Same paywall pattern as
/// the library's 15-recipe import cap (`LibraryView.startImport`).
struct CookTogetherPickerView: View {
    let context: CookTogetherContext

    @EnvironmentObject private var subscriptions: SubscriptionManager
    @State private var isShowingPaywall = false
    @State private var isShowingLimitAlert = false
    /// True when a free user's preselection was cut down to the free limit.
    @State private var preselectionWasTrimmed = false
    @State private var didAutoOpenTimeline = false

    @State private var selectedIDs: Set<UUID>
    @State private var serveTime: Date
    @State private var serveTimeEdited = false
    @State private var searchText = ""
    @State private var isShowingTimeline = false
    private let planner = CookPlanner()

    init(context: CookTogetherContext) {
        self.context = context
        _selectedIDs = State(initialValue: context.preselectedIDs)
        _serveTime = State(initialValue: Date())
    }

    private var isPro: Bool { subscriptions.hasProAccess }

    /// Pro, or a sample-menu preview made only of sample recipes.
    private func unlimited(with ids: Set<UUID>) -> Bool {
        if isPro { return true }
        guard context.samplePreview else { return false }
        let chosen = context.recipes.filter { ids.contains($0.id) }
        return CookPlanLimits.allows(dishCount: chosen.count, isPro: false, onlySampleRecipes: chosen.allSatisfy(\.isSampleRecipe))
    }

    private var visibleRecipes: [Recipe] {
        guard !searchText.isEmpty else { return context.recipes }
        return context.recipes.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
    }

    private var selectedRecipes: [Recipe] {
        context.recipes.filter { selectedIDs.contains($0.id) }
    }

    private var dishes: [CookPlanDishInput] {
        selectedRecipes.map { $0.localizedCookPlanDish() }
    }

    private var defaultServe: Date {
        let now = Date()
        if let day = context.day, !Calendar.current.isDateInToday(day), day > now,
           let evening = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: day) {
            return evening
        }
#if DEBUG
        // Screenshot automation: serve at the earliest possible moment so the
        // live screen shows a step already in progress (plan starts "now").
        if ProcessInfo.processInfo.arguments.contains("-CookPlanDemoNow") {
            return planner.earliestServeTime(now: now, dishes: dishes)
        }
#endif
        let standard = planner.defaultServeTime(now: now, dishes: dishes)
        if let after = context.presetServeAfter {
            let step: TimeInterval = 5 * 60
            let target = (now.addingTimeInterval(after).timeIntervalSinceReferenceDate / step).rounded(.up) * step
            return max(standard, Date(timeIntervalSinceReferenceDate: target))
        }
        return standard
    }

    var body: some View {
        List {
            if preselectionWasTrimmed, !isPro {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Free plans cook up to \(CookPlanLimits.freeDishLimit) dishes at once. We selected the first \(CookPlanLimits.freeDishLimit) of your recipes.", systemImage: "flame")
                            .font(.footnote)
                        Button("Cook 3 or more with Cleaver Kitchen Pro") { isShowingPaywall = true }
                            .font(.footnote.weight(.semibold))
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("cook-together-pro-note-button")
                    }
                }
            }
            Section {
                if context.recipes.isEmpty {
                    Text("No recipes to choose from yet.")
                        .foregroundStyle(.secondary)
                }
                ForEach(visibleRecipes) { recipe in
                    Button {
                        toggle(recipe)
                    } label: {
                        RecipeSelectRow(recipe: recipe, isSelected: selectedIDs.contains(recipe.id))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("cook-together-recipe-row")
                }
            } header: {
                Text(isPro || context.samplePreview ? "Pick 2 or more recipes" : "Pick 2 recipes")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Cleaver Kitchen works backward from your serve time and tells you when to start each step.")
                    if context.samplePreview, !isPro {
                        Text("Sample dishes are free to cook together, however many you pick.")
                    } else if !isPro {
                        Text("Free plans include up to \(CookPlanLimits.freeDishLimit) dishes. Cook 3 or more with Cleaver Kitchen Pro.")
                            .accessibilityIdentifier("cook-together-free-footer")
                    }
                }
            }

            Section("Serve time") {
                DatePicker(
                    "Serve at",
                    selection: Binding(get: { serveTime }, set: { serveTime = $0; serveTimeEdited = true }),
                    displayedComponents: [.date, .hourAndMinute]
                )
                .accessibilityIdentifier("cook-together-serve-time")
                if !dishes.isEmpty {
                    let need = planner.cookingDuration(dishes: dishes)
                    LabeledContent("Cooking takes about", value: CookPlanStyle.duration(Int(need)))
                        .accessibilityIdentifier("cook-together-cooking-takes")
                    if let summary = CookPlanMakeAhead.summary(steps: dishes.flatMap(\.makeAheadSteps)) {
                        Text(CookPlanStyle.makeAheadNote(summary))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("cook-together-make-ahead-note")
                    }
                    if !serveTimeEdited {
                        Text("Suggested serve time: \(CookPlanStyle.clock(serveTime))")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(context.title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "Search recipes")
        .safeAreaInset(edge: .bottom) {
            Button {
                buildTimeline()
            } label: {
                Text(selectedIDs.count < 2 ? "Select at least 2 recipes" : "Build Timeline (\(selectedIDs.count) dishes)")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityIdentifier("cook-together-build")
            .disabled(selectedIDs.count < 2)
            // A pinned bar: at accessibility text sizes it otherwise takes
            // half the screen away from the recipe list.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding()
            .background(.bar)
        }
        .navigationDestination(isPresented: $isShowingTimeline) {
            CookPlanTimelineView(dishes: dishes, serveTime: $serveTime)
        }
        .alert("Cook 3 or more dishes at once with Cleaver Kitchen Pro", isPresented: $isShowingLimitAlert) {
            Button("See Cleaver Kitchen Pro") { isShowingPaywall = true }
            Button("Not Now", role: .cancel) {}
        } message: {
            Text("Free plans include up to \(CookPlanLimits.freeDishLimit) dishes. Upgrade to plan as many as you like.")
        }
        .sheet(isPresented: $isShowingPaywall) {
            PaywallView()
        }
        .onAppear {
            enforceFreeLimitOnPreselection()
            if !serveTimeEdited { serveTime = defaultServe }
            if context.opensTimelineImmediately, !didAutoOpenTimeline, selectedIDs.count >= 2 {
                didAutoOpenTimeline = true
                buildTimeline()
            }
        }
        .onChange(of: selectedIDs) { _, _ in
            if !serveTimeEdited { serveTime = defaultServe }
        }
    }

    private func toggle(_ recipe: Recipe) {
        if selectedIDs.contains(recipe.id) {
            selectedIDs.remove(recipe.id)
        } else if unlimited(with: selectedIDs.union([recipe.id])) || CookPlanLimits.canAddDish(currentCount: selectedIDs.count, isPro: isPro) {
            selectedIDs.insert(recipe.id)
        } else {
            // Free user tapping a 3rd dish: don't select it, offer Pro.
            isShowingLimitAlert = true
        }
    }

    /// Build-time guard (defense in depth): never hand 3+ dishes to the
    /// timeline for a non-Pro user, whatever got them selected.
    private func buildTimeline() {
        guard unlimited(with: selectedIDs) || CookPlanLimits.allows(dishCount: selectedIDs.count, isPro: isPro) else {
            isShowingLimitAlert = true
            return
        }
        isShowingTimeline = true
    }

    /// A Meal Plan day can preselect many recipes. For a free user keep only
    /// the first `freeDishLimit` (in list order) and show the Pro note.
    private func enforceFreeLimitOnPreselection() {
        guard !unlimited(with: selectedIDs), selectedIDs.count > CookPlanLimits.freeDishLimit else { return }
        let keep = context.recipes
            .filter { selectedIDs.contains($0.id) }
            .prefix(CookPlanLimits.freeDishLimit)
            .map(\.id)
        selectedIDs = Set(keep)
        preselectionWasTrimmed = true
    }
}

private struct RecipeSelectRow: View {
    let recipe: Recipe
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                ExpandableTitleText(title: recipe.title, lineLimit: 2, font: .body)
                HStack(spacing: 8) {
                    Text(recipe.effectiveCourse.localizedLabel)
                    let dish = recipe.localizedCookPlanDish()
                    let cookingTime = CookPlanStyle.duration(dish.cookingSeconds)
                    Text(dish.makeAheadSeconds > 0 ? "~\(cookingTime) + make ahead" : "~\(cookingTime)")
                    let stepCount = (recipe.steps ?? []).count
                    Text("\(stepCount) steps")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}
