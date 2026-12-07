import Core
import SwiftData
import SwiftUI

/// The actual meal-plan builder for one calendar day, pushed from
/// `MealPlanView` when a day is tapped. A section per course (Appetizer/
/// Soup/Main/Side/Dessert/Other), each taking any number of recipes.
/// Adding is always manual (tap "Add", pick from every recipe in the
/// library — not just ones tagged for that course, since requiring a
/// course tag before a recipe could be added at all made this tab look
/// broken for anyone who hadn't gone and tagged recipes yet). "Suggest" is
/// the optional assist on top: it only draws from recipes tagged with that
/// course, favors starred ones, and — for anything but the main — favors
/// whichever shares a tag with the day's main. `MealPlanSuggester` (Core)
/// does that picking; this view is the SwiftData glue, persisting into one
/// `MealPlanDay` per calendar day (found-or-created by normalized date)
/// rather than the session-only `@State` the single-plan version used.
struct MealPlanDayView: View {
    let date: Date

    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var cookPlanSession: CookPlanSession
    @Query(sort: \Recipe.title) private var recipes: [Recipe]
    @Query private var allDays: [MealPlanDay]
    @State private var pickerCourse: RecipeCourse?
    @State private var shoppingListFeedback: String?
    @State private var isShowingCopySheet = false
    @State private var copyFeedback: String?
    @State private var isShowingCookTogether = false
    @State private var isAddingCustom = false
    @State private var addCustomCourse: RecipeCourse = .main
    @State private var itemBeingEdited: MealPlanItem?
    @State private var itemPendingRemoval: MealPlanItem?
    @State private var itemPendingMove: MealPlanItem?
    @State private var itemPendingLink: MealPlanItem?

    private let suggester = MealPlanSuggester()

    private var normalizedDate: Date { Calendar.current.startOfDay(for: date) }

    private var unarchivedRecipes: [Recipe] {
        recipes.filter { !$0.isArchived }
    }

    private var day: MealPlanDay? {
        allDays.first { Calendar.current.isDate($0.date, inSameDayAs: normalizedDate) }
    }

    private var hasAnySelection: Bool {
        !(day?.items.isEmpty ?? true)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if unarchivedRecipes.isEmpty && !hasAnySelection {
                    ContentUnavailableView(
                        "No Recipes Yet",
                        systemImage: "fork.knife",
                        description: Text("You can still add your own meal, like Pizza or Taco Tuesday, without picking a recipe. Import a recipe from the Library tab when you want one.")
                    )
                    .padding(.top, 24)
                }

                Button {
                    addCustomCourse = .main
                    isAddingCustom = true
                } label: {
                    Label("Add your own", systemImage: "pencil")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityIdentifier("add-custom-meal")

                if !unarchivedRecipes.isEmpty {
                    Button {
                        suggestFullPlan()
                    } label: {
                        Label("Suggest a Meal Plan", systemImage: "shuffle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }

                if let copyFeedback {
                    Label(copyFeedback, systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                        .transition(.opacity)
                }

                ForEach(RecipeCourse.allCases) { course in
                    sectionView(for: course)
                }

                if hasAnySelection {
                        Button {
                            isShowingCookTogether = true
                        } label: {
                            Label("Cook Together", systemImage: "flame")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .controlSize(.large)
                        .disabled(plannedRecipes.count < 2)
                        .accessibilityIdentifier("cook-together-day-button")
                        if plannedRecipes.count < 2 {
                            Text("Add at least two recipes to cook them together.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }

                        Button {
                            addAllToShoppingList()
                        } label: {
                            Label("Add All to Shopping List", systemImage: "cart.badge.plus")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)

                        if let shoppingListFeedback {
                            Label(shoppingListFeedback, systemImage: "checkmark.circle.fill")
                                .font(.footnote)
                                .foregroundStyle(.green)
                                .transition(.opacity)
                        }

                        Button(role: .destructive) {
                            clearPlan()
                        } label: {
                            Text("Clear Plan")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    }
            }
            .padding()
        }
        .navigationTitle(date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if hasAnySelection {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        isShowingCopySheet = true
                    } label: {
                        Label("Copy to Another Day", systemImage: "doc.on.doc")
                    }
                }
            }
        }
        .navigationDestination(for: Recipe.self) { recipe in
            RecipeDetailView(recipe: recipe)
        }
        .sheet(item: $pickerCourse) { course in
            RecipePickerSheet(
                course: course,
                recipes: unarchivedRecipes,
                selectedIDs: Set(items(for: course).compactMap(\.recipeID)),
                onAddCustom: {
                    pickerCourse = nil
                    addCustomCourse = course
                    isAddingCustom = true
                }
            ) { recipe in
                toggle(recipe, in: course)
            }
        }
        .sheet(isPresented: $isAddingCustom) {
            CustomMealPlanSheet(mode: .add(course: addCustomCourse), recipes: unarchivedRecipes) { item in
                _ = MealPlanWriter.add(item, on: normalizedDate, in: modelContext)
            }
        }
        .sheet(item: $itemBeingEdited) { item in
            CustomMealPlanSheet(mode: .edit(item), recipes: unarchivedRecipes) { updated in
                _ = MealPlanWriter.update(updated, on: normalizedDate, in: modelContext)
            }
        }
        .sheet(item: $itemPendingMove) { item in
            MoveMealPlanItemSheet(itemTitle: title(for: item), sourceDate: normalizedDate) { target in
                _ = MealPlanWriter.move(item, from: normalizedDate, to: target, in: modelContext)
            }
        }
        .sheet(item: $itemPendingLink) { item in
            RecipeLinkPickerSheet(recipes: unarchivedRecipes, selectedID: item.recipeID) { recipe in
                _ = MealPlanWriter.update(CustomMealPlan.linking(item, to: recipe.id), on: normalizedDate, in: modelContext)
            }
        }
        .alert("Remove from this day?", isPresented: Binding(
            get: { itemPendingRemoval != nil },
            set: { if !$0 { itemPendingRemoval = nil } }
        )) {
            Button("Remove", role: .destructive) {
                if let item = itemPendingRemoval { remove(item) }
                itemPendingRemoval = nil
            }
            Button("Cancel", role: .cancel) { itemPendingRemoval = nil }
        } message: {
            if let item = itemPendingRemoval {
                Text("Remove “\(title(for: item))” from this day's plan?", comment: "Confirm removing a meal-plan entry; title is the dish name")
            }
        }
        .sheet(isPresented: $isShowingCookTogether, onDismiss: { cookPlanSession.presentPendingLive() }) {
            CookTogetherSheet(context: CookTogetherContext(
                title: String(localized: "Cook Together", comment: "Feature name: plan several dishes on one timeline"),
                recipes: plannedRecipes,
                preselectedIDs: Set(plannedRecipes.map(\.id)),
                day: normalizedDate
            ))
        }
        .sheet(isPresented: $isShowingCopySheet) {
            CopyDayPlanSheet(sourceDate: normalizedDate) { targetDate in
                copyPlan(to: targetDate)
            }
        }
    }

    // MARK: - Section

    @ViewBuilder
    private func sectionView(for course: RecipeCourse) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(course.localizedLabel)
                    .font(.title3.bold())
                Spacer()
                Button {
                    suggestOne(for: course)
                } label: {
                    Label("Suggest a \(course.localizedLabel)", systemImage: "sparkles")
                        .labelStyle(.iconOnly)
                }
                .disabled(!hasSuggestableCandidate(for: course))
                Button {
                    if unarchivedRecipes.isEmpty {
                        addCustomCourse = course
                        isAddingCustom = true
                    } else {
                        pickerCourse = course
                    }
                } label: {
                    Label("Add to \(course.localizedLabel)", systemImage: "plus.circle.fill")
                        .labelStyle(.iconOnly)
                }
                .font(.title3)
            }

            let courseItems = items(for: course)
            if courseItems.isEmpty {
                Text("No \(course.localizedLabel.lowercased()) added yet")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(courseItems) { item in
                    PlannedDayItemRow(
                        item: item,
                        recipe: recipe(for: item),
                        onEdit: { itemBeingEdited = item },
                        onMove: { itemPendingMove = item },
                        onLink: unarchivedRecipes.isEmpty ? nil : { itemPendingLink = item },
                        onRemove: { itemPendingRemoval = item }
                    )
                }
            }
        }
    }

    // MARK: - Data

    private func items(for course: RecipeCourse) -> [MealPlanItem] {
        (day?.items ?? []).filter { $0.course == course }
    }

    /// Distinct, non-archived recipes planned for this day, in course order.
    private var plannedRecipes: [Recipe] {
        var seen = Set<UUID>()
        var result: [Recipe] = []
        for course in RecipeCourse.allCases {
            for recipe in selectedRecipes(for: course) where !recipe.isArchived && seen.insert(recipe.id).inserted {
                result.append(recipe)
            }
        }
        return result
    }

    private func recipe(for item: MealPlanItem) -> Recipe? {
        guard let id = item.recipeID else { return nil }
        return recipes.first { $0.id == id }
    }

    private func title(for item: MealPlanItem) -> String {
        CustomMealPlan.displayTitle(for: item, recipeTitle: recipe(for: item)?.title)
            ?? String(localized: "Removed recipe")
    }

    private func selectedRecipes(for course: RecipeCourse) -> [Recipe] {
        items(for: course).compactMap(recipe(for:))
    }

    private func candidates() -> [MealPlanCandidate] {
        unarchivedRecipes.map {
            MealPlanCandidate(id: $0.id, title: $0.title, tags: $0.tags, course: $0.effectiveCourse, isFavorite: $0.isFavorite)
        }
    }

    private func hasSuggestableCandidate(for course: RecipeCourse) -> Bool {
        let excluded = Set(items(for: course).compactMap(\.recipeID))
        return unarchivedRecipes.contains { $0.effectiveCourse == course && !excluded.contains($0.id) }
    }

    /// Finds today's `MealPlanDay` or creates (and inserts, but doesn't
    /// yet save) one. Callers still need `try? modelContext.save()` after
    /// mutating `.items`.
    private func dayOrCreate() -> MealPlanDay {
        if let existing = day { return existing }
        let newDay = MealPlanDay(date: normalizedDate)
        modelContext.insert(newDay)
        return newDay
    }

    private func toggle(_ recipe: Recipe, in course: RecipeCourse) {
        let target = dayOrCreate()
        withAnimation {
            if let index = target.items.firstIndex(where: { $0.recipeID == recipe.id && $0.course == course }) {
                target.items.remove(at: index)
            } else {
                target.items.append(MealPlanItem(recipeID: recipe.id, course: course))
            }
        }
        try? modelContext.save()
    }

    private func remove(_ item: MealPlanItem) {
        guard let target = day else { return }
        withAnimation {
            target.items.removeAll { $0.id == item.id }
        }
        try? modelContext.save()
    }

    private func clearPlan() {
        guard let existing = day else { return }
        withAnimation {
            modelContext.delete(existing)
        }
        try? modelContext.save()
    }

    // MARK: - Suggest

    private func suggestOne(for course: RecipeCourse) {
        var rng = SystemRandomNumberGenerator()
        let mainTags = course == .main ? [] : (selectedRecipes(for: .main).first?.tags ?? [])
        let excluded = Set(items(for: course).compactMap(\.recipeID))
        guard let picked = suggester.suggest(course: course, from: candidates(), pairingWithTags: mainTags, excluding: excluded, using: &rng) else { return }
        let target = dayOrCreate()
        withAnimation {
            target.items.append(MealPlanItem(recipeID: picked.id, course: course))
        }
        try? modelContext.save()
    }

    /// Fills every still-empty section at once. Never overwrites a section
    /// that already has something in it. Reads/writes `target.items`
    /// directly rather than through `items(for:)` (which round-trips
    /// through `@Query`'s `allDays`) — that query doesn't necessarily
    /// reflect an insert/append from earlier in this same synchronous call.
    private func suggestFullPlan() {
        var rng = SystemRandomNumberGenerator()
        let pool = candidates()
        let target = dayOrCreate()

        func isEmpty(_ course: RecipeCourse) -> Bool {
            !target.items.contains { $0.course == course }
        }

        if isEmpty(.main), let main = suggester.suggest(course: .main, from: pool, using: &rng) {
            target.items.append(MealPlanItem(recipeID: main.id, course: .main))
        }

        let mainTags = target.items.first { $0.course == .main }.flatMap { recipe(for: $0)?.tags } ?? []
        for course in RecipeCourse.allCases where course != .main && isEmpty(course) {
            if let picked = suggester.suggest(course: course, from: pool, pairingWithTags: mainTags, using: &rng) {
                target.items.append(MealPlanItem(recipeID: picked.id, course: course))
            }
        }
        try? modelContext.save()
    }

    // MARK: - Copy to another day

    /// Copies every item on this day onto `targetDate`'s plan — handy for
    /// a repeating weeknight rotation ("Taco Tuesday" onto next Tuesday)
    /// without rebuilding it from scratch. Additive like everything else
    /// here: an existing plan on the target day is kept, not replaced, and
    /// a recipe already in the same course there isn't duplicated.
    private func copyPlan(to targetDate: Date) {
        guard let source = day, !source.items.isEmpty else { return }
        let normalizedTarget = Calendar.current.startOfDay(for: targetDate)
        let targetDay: MealPlanDay
        if let existing = allDays.first(where: { Calendar.current.isDate($0.date, inSameDayAs: normalizedTarget) }) {
            targetDay = existing
        } else {
            targetDay = MealPlanDay(date: normalizedTarget)
            modelContext.insert(targetDay)
        }

        for item in source.items where !CustomMealPlan.isDuplicate(item, of: targetDay.items) {
            targetDay.items.append(item.copying())
        }
        try? modelContext.save()

        withAnimation {
            let day = targetDate.formatted(.dateTime.month(.abbreviated).day())
            copyFeedback = String(localized: "Copied to \(day)")
        }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation { copyFeedback = nil }
        }
    }

    // MARK: - Shopping list

    private func addAllToShoppingList() {
        let items = day?.items ?? []
        let known = Set(unarchivedRecipes.map(\.id))
        let recipeIDs = CustomMealPlan.shoppableRecipeIDs(in: items, knownIDs: known)
        let manager = ShoppingListManager(modelContext: modelContext)
        for recipe in recipeIDs.compactMap({ id in unarchivedRecipes.first { $0.id == id } }) {
            try? manager.addIngredients(from: recipe)
        }
        withAnimation {
            if recipeIDs.isEmpty {
                shoppingListFeedback = String(localized: "Custom meals aren't added to the shopping list")
            } else {
                shoppingListFeedback = String(localized: "Added to Shopping List")
            }
        }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation { shoppingListFeedback = nil }
        }
    }
}

/// Sheet opened by a section's "Add" button — every unarchived recipe in
/// the library, searchable, tap to toggle in/out of that section. Not
/// filtered by the recipe's own course tag: the whole point is letting the
/// user override or work around tagging, not enforce it.
private struct RecipePickerSheet: View {
    let course: RecipeCourse
    let recipes: [Recipe]
    let selectedIDs: Set<UUID>
    var onAddCustom: () -> Void = {}
    let onToggle: (Recipe) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    private var filteredRecipes: [Recipe] {
        guard !searchText.isEmpty else { return recipes }
        return recipes.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button(action: onAddCustom) {
                        Label("Add your own", systemImage: "pencil")
                    }
                    .accessibilityIdentifier("picker-add-custom")
                } footer: {
                    Text("Pizza, Taco Tuesday, eat out, leftovers — no recipe needed.")
                }
                Section {
                    ForEach(filteredRecipes) { recipe in
                        RecipePickerRow(recipe: recipe, isSelected: selectedIDs.contains(recipe.id)) {
                            onToggle(recipe)
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search recipes")
            .navigationTitle("Add to \(course.localizedLabel)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

/// One planned row: a recipe (opens the recipe) or a custom meal (opens
/// edit). Both can be moved or removed with confirmation.
private struct PlannedDayItemRow: View {
    let item: MealPlanItem
    let recipe: Recipe?
    let onEdit: () -> Void
    let onMove: () -> Void
    var onLink: (() -> Void)?
    let onRemove: () -> Void

    private var title: String {
        CustomMealPlan.displayTitle(for: item, recipeTitle: recipe?.title)
            ?? String(localized: "Removed recipe")
    }

    private var canEdit: Bool {
        item.isCustom || item.customTitle != nil || item.note != nil
    }

    var body: some View {
        HStack {
            if let recipe {
                NavigationLink(value: recipe) {
                    rowLabel
                }
                .buttonStyle(.plain)
            } else {
                Button(action: onEdit) {
                    rowLabel
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Button(action: onRemove) {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(title) from this day")
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .contextMenu {
            if canEdit {
                Button("Edit", systemImage: "pencil", action: onEdit)
            }
            Button("Move to Another Day", systemImage: "calendar", action: onMove)
            if item.isCustom, let onLink {
                Button("Link a recipe", systemImage: "link", action: onLink)
            }
            Button("Remove", systemImage: "trash", role: .destructive, action: onRemove)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Remove", role: .destructive, action: onRemove)
            Button("Move", action: onMove)
        }
        .accessibilityIdentifier(item.isCustom ? "custom-meal-row" : "recipe-meal-row")
    }

    private var rowLabel: some View {
        HStack(spacing: 10) {
            RecipeThumbnail(recipe: recipe, isCustom: item.isCustom, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    ExpandableTitleText(title: title, lineLimit: 1, font: .body)
                        .foregroundStyle(.primary)
                    if recipe?.isFavorite == true {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                    }
                }
                HStack(spacing: 6) {
                    if item.isCustom {
                        Text("Custom")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                    }
                    if let note = CustomMealPlan.normalizedNote(item.note) {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Defaults the target date to a week out — copying a Tuesday's plan lands
/// on next Tuesday, matching the "repeating weeknight rotation" use case —
/// but the graphical picker lets it go to any date.
private struct CopyDayPlanSheet: View {
    let sourceDate: Date
    let onCopy: (Date) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var targetDate: Date

    init(sourceDate: Date, onCopy: @escaping (Date) -> Void) {
        self.sourceDate = sourceDate
        self.onCopy = onCopy
        _targetDate = State(initialValue: Calendar.current.date(byAdding: .day, value: 7, to: sourceDate) ?? sourceDate)
    }

    var body: some View {
        NavigationStack {
            VStack {
                DatePicker("Copy to", selection: $targetDate, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .padding()
                Spacer()
            }
            .navigationTitle("Copy to Another Day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Copy") {
                        onCopy(targetDate)
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct RecipePickerRow: View {
    let recipe: Recipe
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    ExpandableTitleText(title: recipe.title, lineLimit: 1, font: .body)
                        .foregroundStyle(.primary)
                    Text(recipe.effectiveCourse.localizedLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if recipe.isFavorite {
                    Image(systemName: "star.fill")
                        .foregroundStyle(.yellow)
                }
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        MealPlanDayView(date: Date())
    }
    .modelContainer(for: [Recipe.self, Ingredient.self, Step.self, ShoppingItem.self, Pantry.self, MealPlanDay.self], inMemory: true)
    .environmentObject(CookPlanSession())
    .environmentObject(TimerStore())
}
