import Core
import SwiftData
import SwiftUI

/// Landing screen for the Meal Plan tab: a month calendar (spec: "add a
/// calendar so the user sees the month and can click on a day and add a
/// main dish, sides, desserts, soups, appetizers"). Days that already have
/// something planned get a dot. Tapping a day always selects it — its plan
/// (or lack of one) then shows in the card below, no navigation needed
/// just to glance at it — and additionally pushes into `MealPlanDayView`
/// (the add/suggest builder) *only* when that day has nothing planned yet,
/// since there's nothing useful to show inline for an empty day. A day
/// that already has a plan stays put and shows it below instead.
private enum CalendarViewMode: String, CaseIterable {
    case month = "Month"
    case week = "Week"
    /// The raw values are stored in UserDefaults; this is the shown name.
    var label: LocalizedStringKey {
        switch self {
        case .month: "Month"
        case .week: "Week"
        }
    }
    static let storageKey = "mealPlanCalendarMode"
}

struct MealPlanView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var mealPlanDays: [MealPlanDay]
    @Query(sort: \Recipe.title) private var recipes: [Recipe]
    @State private var displayedMonth = Date()
    @State private var selectedDate = Calendar.current.startOfDay(for: Date())
    @State private var pushedDay: PlannedDay?
    @State private var cookingRecipe: Recipe?
    /// 2.4.0 (3.5): Week (with a row per day) is the default; the choice is remembered.
    @AppStorage(CalendarViewMode.storageKey) private var calendarMode: CalendarViewMode = .week
    @State private var weekShoppingFeedback: String?
    @State private var isConfirmingPlanWeek = false
    @EnvironmentObject private var subscriptionManager: SubscriptionManager
    /// 2.4.0: when the "add more recipes" note was last dismissed; it stays
    /// hidden for two weeks so it doesn't nag.
    @AppStorage("mealPlanVarietyNoteDismissedAt") private var varietyNoteDismissedAt: Double = 0
    @State private var isShowingImport = false
    @State private var isShowingPaywall = false

    private func items(on date: Date) -> [MealPlanItem] {
        mealPlanDays.filter { Calendar.current.isDate($0.date, inSameDayAs: date) }.flatMap(\.items)
    }

    private var selectedWeekDates: [Date] {
        let calendar = Calendar.current
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: selectedDate) else { return [] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
    }

    /// Days left in the selected week (today onward) without a main dish.
    private var emptyDaysThisWeek: Int {
        selectedWeekDates.filter { $0 >= today && !items(on: $0).contains { $0.course == .main } }.count
    }

    /// 3.7: the next seven days (today included) that have something planned.
    private var upcomingDates: [Date] {
        (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: today) }
            .filter { !items(on: $0).isEmpty }
    }

    private var today: Date { Calendar.current.startOfDay(for: Date()) }

    private var repeatedItemIDs: Set<UUID> {
        WeekPlanGenerator.repeatedItemIDs(in: selectedWeekDates.map { items(on: $0) })
    }

    private var varietyMessage: String? {
        guard Date().timeIntervalSince1970 - varietyNoteDismissedAt > 14 * 24 * 3600 else { return nil }
        let pool = MealPlanWriter.planningCandidates(recipes)
        return LibraryVarietyAdvice.localizedMessage(
            mains: pool.filter { $0.course == .main }.count,
            sides: pool.filter { $0.course == .side || $0.course == .salad }.count
        )
    }

    @ViewBuilder
    private var varietyNote: some View {
        if let message = varietyMessage {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "lightbulb").foregroundStyle(.orange).font(.title3)
                VStack(alignment: .leading, spacing: 8) {
                    Text(message).font(.subheadline)
                    Button("Add Recipes") { openImport() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("meal-plan-variety-add")
                }
                Spacer(minLength: 0)
                Button {
                    withAnimation { varietyNoteDismissedAt = Date().timeIntervalSince1970 }
                } label: {
                    Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                }
                .accessibilityLabel("Dismiss")
                .accessibilityIdentifier("meal-plan-variety-dismiss")
            }
            .padding(12)
            .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("meal-plan-variety-note")
        }
    }

    private func openImport() {
        let existing = FreeTier.countedRecipeCount(recipes)
        if FreeTier.canAddRecipe(existingCount: existing, isPro: subscriptionManager.hasProAccess) {
            isShowingImport = true
        } else {
            isShowingPaywall = true
        }
    }

    private var mealCounts: [Date: Int] {
        Dictionary(mealPlanDays.map { ($0.date, $0.items.count) }, uniquingKeysWith: +)
    }

    private var markedDates: Set<Date> {
        Set(mealPlanDays.filter { !$0.items.isEmpty }.map(\.date))
    }

    private var selectedDayItems: [MealPlanItem] {
        let plan = mealPlanDays.first { Calendar.current.isDate($0.date, inSameDayAs: selectedDate) }
        return plan?.items ?? []
    }

    private var selectedDayTitle: String {
        Calendar.current.isDateInToday(selectedDate)
            ? String(localized: "Today's Plan")
            : selectedDate.formatted(.dateTime.weekday(.wide).month(.wide).day())
    }

    private func recipe(for item: MealPlanItem) -> Recipe? {
        guard let id = item.recipeID else { return nil }
        return recipes.first { $0.id == id }
    }

    private func title(for item: MealPlanItem) -> String {
        CustomMealPlan.displayTitle(for: item, recipeTitle: recipe(for: item)?.title)
            ?? String(localized: "Removed recipe")
    }

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var calendarSection: some View {
        VStack(spacing: 16) {
            Picker("Calendar View", selection: $calendarMode) {
                ForEach(CalendarViewMode.allCases, id: \.self) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            switch calendarMode {
            case .month:
                MonthCalendarView(displayedMonth: $displayedMonth, markedDates: markedDates, mealCounts: mealCounts) { date in
                    selectDay(date)
                }
            case .week:
                WeekCalendarView(anchorDate: $selectedDate, markedDates: markedDates, mealCounts: mealCounts) { date in
                    selectDay(date)
                }
            }
        }
    }

    var body: some View {
        Group {
            if PadLayout.isWide(horizontalSizeClass) {
                // iPad: calendar on the left, the selected day's plan on the right.
                HStack(alignment: .top, spacing: 0) {
                    ScrollView {
                        calendarSection.padding(24)
                    }
                    .frame(maxWidth: 560)
                    Divider()
                    ScrollView {
                        VStack(spacing: 24) {
                            if calendarMode == .week {
                                weekAgenda
                            } else {
                                selectedDayPlanCard
                            }
                            varietyNote
                            weekActions
                            if calendarMode == .month {
                                upcomingSection
                            }
                        }
                        .padding(24)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("meal-plan-day-column")
                }
            } else {
                ScrollView {
                    VStack(spacing: 24) {
                        calendarSection
                        if calendarMode == .week {
                            weekAgenda
                        }
                        varietyNote
                        weekActions
                        if calendarMode == .month {
                            selectedDayPlanCard
                            upcomingSection
                        }
                    }
                    .padding()
                }
            }
        }
        .navigationTitle("Meal Plan")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Today") {
                    withAnimation {
                        displayedMonth = Date()
                        selectedDate = today
                    }
                }
            }
        }
        .onChange(of: selectedDate) { _, newValue in
            // Keeps the month grid in sync when a week-view navigation
            // (or a calendar tap) moves `selectedDate` into a different
            // month, so switching back to Month always shows the right one.
            displayedMonth = newValue
        }
        .navigationDestination(item: $pushedDay) { day in
            MealPlanDayView(date: day.date)
        }
        .navigationDestination(for: Recipe.self) { recipe in
            RecipeDetailView(recipe: recipe)
        }
        .fullScreenCover(item: $cookingRecipe) { recipe in
            CookingModeView(recipe: recipe)
        }
        .sheet(isPresented: $isShowingImport) {
            ImportURLSheet()
                .padPageSheet()
        }
        .sheet(isPresented: $isShowingPaywall) {
            PaywallView()
                .environmentObject(subscriptionManager)
                .padFormSheet()
        }
    }

    /// 3.5: the selected week as rows — each day's dishes with photos.
    private var weekAgenda: some View {
        VStack(spacing: 8) {
            ForEach(selectedWeekDates, id: \.self) { date in
                Button {
                    selectedDate = date
                    pushedDay = PlannedDay(date: date)
                } label: {
                    MealPlanDayRow(date: date, items: items(on: date), recipe: recipe(for:),
                                   isSelected: Calendar.current.isDate(date, inSameDayAs: selectedDate),
                                   repeatedItemIDs: repeatedItemIDs)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("week-day-row")
            }
        }
    }

    /// 3.7: Upcoming — the next seven days that have a plan.
    private var upcomingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Upcoming")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            if upcomingDates.isEmpty {
                Text("Nothing planned for the next 7 days. Tap a day, or use Plan This Week.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(upcomingDates, id: \.self) { date in
                    Button {
                        selectedDate = date
                        pushedDay = PlannedDay(date: date)
                    } label: {
                        MealPlanDayRow(date: date, items: items(on: date), recipe: recipe(for:))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("meal-plan-upcoming")
    }

    private var weekActions: some View {
        VStack(spacing: 8) {
            // 3.7: fill the rest of the week's empty days with a suggested main.
            if emptyDaysThisWeek > 0 && MealPlanWriter.planningCandidates(recipes).contains(where: { $0.course == .main }) {
                Button {
                    isConfirmingPlanWeek = true
                } label: {
                    Label("Plan This Week", systemImage: "wand.and.stars")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityIdentifier("plan-this-week")
            }
            weekShoppingListButton
        }
        .alert("Plan This Week?", isPresented: $isConfirmingPlanWeek) {
            Button("Cancel", role: .cancel) {}
            Button { planThisWeek() } label: {
                Text("Plan \(emptyDaysThisWeek) Days", comment: "Plan This Week confirmation button; plural on the count")
            }
        } message: {
            Text("Suggests a main dish, plus a side when you have sides, for each day left this week that doesn't have a main. Recipes aren't repeated unless you're short on recipes. Days you've already planned aren't changed, and you can swap or remove anything afterward.")
        }
    }

    private func planThisWeek() {
        let added = MealPlanWriter.planWeek(containing: selectedDate, from: today, recipes: recipes, existingDays: mealPlanDays, in: modelContext)
        withAnimation {
            weekShoppingFeedback = added == 0 ? String(localized: "No main dishes to suggest") : String(localized: "Planned \(added) days", comment: "Meal plan toast; plural on the count")
        }
        scheduleWeekFeedbackClear()
    }

    @ViewBuilder
    private var weekShoppingListButton: some View {
        VStack(spacing: 4) {
            Button {
                addWeekToShoppingList()
            } label: {
                Label("Add This Week to Shopping List", systemImage: "cart.badge.plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)

            if let weekShoppingFeedback {
                Text(weekShoppingFeedback)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .transition(.opacity)
            }
        }
    }

    /// The week containing `selectedDate` — every recipe planned on any
    /// day in that week gets added at once, rather than tapping through
    /// each day's own "Add All to Shopping List". `ShoppingListManager`
    /// already no-ops a recipe it's seen before (via `sourceRecipeIDs`),
    /// so a recipe planned twice in the same week — the "Copy to Another
    /// Day" rotation case — doesn't duplicate its ingredients.
    private func addWeekToShoppingList() {
        guard let weekInterval = Calendar.current.dateInterval(of: .weekOfYear, for: selectedDate) else { return }
        let itemsThisWeek = mealPlanDays.filter { weekInterval.contains($0.date) }.flatMap(\.items)

        guard !itemsThisWeek.isEmpty else {
            withAnimation { weekShoppingFeedback = String(localized: "Nothing planned this week yet") }
            scheduleWeekFeedbackClear()
            return
        }

        let known = Set(recipes.map(\.id))
        let recipeIDs = CustomMealPlan.shoppableRecipeIDs(in: itemsThisWeek, knownIDs: known)
        if recipeIDs.isEmpty {
            withAnimation { weekShoppingFeedback = String(localized: "Custom meals aren't added to the shopping list") }
            scheduleWeekFeedbackClear()
            return
        }
        let manager = ShoppingListManager(modelContext: modelContext)
        for recipe in recipeIDs.compactMap({ id in recipes.first { $0.id == id } }) {
            try? manager.addIngredients(from: recipe)
        }
        withAnimation { weekShoppingFeedback = String(localized: "Added this week's meals to Shopping List") }
        scheduleWeekFeedbackClear()
    }

    private func scheduleWeekFeedbackClear() {
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation { weekShoppingFeedback = nil }
        }
    }

    /// Always selects the tapped day so the card below reflects it; only
    /// *also* pushes into the builder when that day has nothing planned
    /// yet — an already-planned day is meant to review inline, not
    /// re-navigate to every time it's tapped.
    private func selectDay(_ date: Date) {
        let normalized = Calendar.current.startOfDay(for: date)
        withAnimation { selectedDate = normalized }
        if !markedDates.contains(normalized) {
            pushedDay = PlannedDay(date: normalized)
        }
    }

    @ViewBuilder
    private var selectedDayPlanCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(selectedDayTitle)
                    .font(.title3.bold())
                Spacer()
                Button("View Day") {
                    pushedDay = PlannedDay(date: selectedDate)
                }
                .font(.subheadline)
            }

            if selectedDayItems.isEmpty {
                Button {
                    pushedDay = PlannedDay(date: selectedDate)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Nothing planned")
                                .foregroundStyle(.primary)
                            Text("Tap to add a recipe, or your own meal like Pizza or Taco Tuesday")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            } else {
                VStack(spacing: 8) {
                    ForEach(RecipeCourse.allCases) { course in
                        ForEach(selectedDayItems.filter { $0.course == course }) { item in
                            if let recipe = recipe(for: item) {
                                PlannedRecipeRow(course: course, recipe: recipe) {
                                    cookingRecipe = recipe
                                }
                            } else {
                                PlannedCustomRow(course: course, title: title(for: item), note: item.note, isCustom: item.isCustom) {
                                    pushedDay = PlannedDay(date: selectedDate)
                                }
                            }
                        }
                    }
                    Button {
                        pushedDay = PlannedDay(date: selectedDate)
                    } label: {
                        Label("Add your own", systemImage: "pencil")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("selected-day-add-custom")
                }
            }
        }
    }
}

/// Two independent tap targets side by side, not nested (nesting a
/// `Button` inside a `NavigationLink`'s label is the kind of thing that
/// produces conflicting/eaten taps) — tapping the title reviews the recipe
/// (pushes `RecipeDetailView` via the `Recipe.self` destination declared
/// on `MealPlanView`), tapping the play button jumps straight into cooking
/// it, per the user's "start cooking right from the meal plan" request.
private struct PlannedRecipeRow: View {
    let course: RecipeCourse
    let recipe: Recipe
    let onStartCooking: () -> Void

    var body: some View {
        HStack {
            NavigationLink(value: recipe) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(course.localizedLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        ExpandableTitleText(title: recipe.title, lineLimit: 2, font: .body)
                            .foregroundStyle(.primary)
                        if recipe.isFavorite {
                            Image(systemName: "star.fill")
                                .font(.caption)
                                .foregroundStyle(.yellow)
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            Spacer()
            Button(action: onStartCooking) {
                Label("Start Cooking", systemImage: "play.circle.fill")
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// A custom (or removed-recipe) entry on the selected-day card. Tapping
/// opens the day builder rather than a recipe.
private struct PlannedCustomRow: View {
    let course: RecipeCourse
    let title: String
    let note: String?
    var isCustom = true
    let onOpenDay: () -> Void

    var body: some View {
        Button(action: onOpenDay) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(course.localizedLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        ExpandableTitleText(title: title, lineLimit: 2, font: .body)
                            .foregroundStyle(.primary)
                        if isCustom {
                            Text("Custom")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.orange)
                        }
                    }
                    if let note = CustomMealPlan.normalizedNote(note) {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding()
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("planned-custom-row")
    }
}

/// Wraps a `Date` so it can drive `navigationDestination(item:)`, which
/// needs `Identifiable` — `Date` itself isn't.
private struct PlannedDay: Identifiable, Hashable {
    let date: Date
    var id: Date { date }
}

#Preview {
    NavigationStack {
        MealPlanView()
            .environmentObject(SubscriptionManager())
    }
    .modelContainer(for: [Recipe.self, Ingredient.self, Step.self, ShoppingItem.self, Pantry.self, MealPlanDay.self], inMemory: true)
}
