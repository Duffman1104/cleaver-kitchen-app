import Core
import SwiftData
import SwiftUI
import UIKit

/// Meal-plan writes shared by Add to Meal Plan, Plan This Week, and
/// free-text custom entries. `MealPlanDay.items` is still a Codable
/// array — custom fields are optional on `MealPlanItem`, so existing
/// plans keep their recipes.
@MainActor
enum MealPlanWriter {
    static func day(for date: Date, in context: ModelContext) -> MealPlanDay {
        let normalized = Calendar.current.startOfDay(for: date)
        let descriptor = FetchDescriptor<MealPlanDay>(predicate: #Predicate { $0.date == normalized })
        if let existing = try? context.fetch(descriptor).first { return existing }
        let created = MealPlanDay(date: normalized)
        context.insert(created)
        return created
    }

    /// Adds `recipe` as `course` on `date`. Returns false when it was
    /// already there (nothing changed).
    @discardableResult
    static func add(_ recipe: Recipe, course: RecipeCourse, on date: Date, in context: ModelContext) -> Bool {
        let target = day(for: date, in: context)
        guard !target.items.contains(where: { $0.recipeID == recipe.id && $0.course == course }) else { return false }
        target.items.append(MealPlanItem(recipeID: recipe.id, course: course))
        try? context.save()
        return true
    }

    /// Adds a free-text entry ("Pizza", "Taco Tuesday") on `date`.
    /// Returns false when the title is blank or that title is already
    /// planned for the same course that day.
    @discardableResult
    static func addCustom(title: String, note: String?, course: RecipeCourse, on date: Date, in context: ModelContext) -> Bool {
        guard let item = CustomMealPlan.makeItem(title: title, note: note, course: course) else { return false }
        return add(item, on: date, in: context)
    }

    /// Appends `item` to `date` unless an equivalent entry is already there.
    @discardableResult
    static func add(_ item: MealPlanItem, on date: Date, in context: ModelContext) -> Bool {
        let target = day(for: date, in: context)
        guard !CustomMealPlan.isDuplicate(item, of: target.items) else { return false }
        target.items.append(item)
        try? context.save()
        return true
    }

    /// Replaces the entry with the same id on `date`. Returns false if it
    /// wasn't found, or if the new title/recipe would duplicate another item.
    @discardableResult
    static func update(_ item: MealPlanItem, on date: Date, in context: ModelContext) -> Bool {
        let target = day(for: date, in: context)
        guard let index = target.items.firstIndex(where: { $0.id == item.id }) else { return false }
        let others = target.items.indices.filter { $0 != index }.map { target.items[$0] }
        guard !CustomMealPlan.isDuplicate(item, of: others) else { return false }
        target.items[index] = item
        try? context.save()
        return true
    }

    /// Moves `item` from `sourceDate` to `targetDate`. If the destination
    /// already has an equivalent entry, the source copy is still removed
    /// (the meal is already on the target day). Empty source days are deleted.
    @discardableResult
    static func move(_ item: MealPlanItem, from sourceDate: Date, to targetDate: Date, in context: ModelContext) -> Bool {
        let calendar = Calendar.current
        let source = day(for: sourceDate, in: context)
        guard source.items.contains(where: { $0.id == item.id }) else { return false }
        if calendar.isDate(source.date, inSameDayAs: calendar.startOfDay(for: targetDate)) { return false }
        source.items.removeAll { $0.id == item.id }
        let dest = day(for: targetDate, in: context)
        if !CustomMealPlan.isDuplicate(item, of: dest.items) {
            dest.items.append(item.copying(id: item.id))
        }
        if source.items.isEmpty { context.delete(source) }
        try? context.save()
        return true
    }

    /// Plan This Week (2.4.0): for every day from `from` (never the past)
    /// to the end of that week with no main yet, a main plus a side when the
    /// library has sides. Never touches a day that already has a main. No
    /// recipe repeats in the week unless the library is too small; then
    /// repeats are spread out (see `WeekPlanGenerator`). Returns days planned.
    static func planWeek(containing anchor: Date, from earliest: Date, recipes: [Recipe], existingDays: [MealPlanDay], in context: ModelContext) -> Int {
        let calendar = Calendar.current
        guard let week = calendar.dateInterval(of: .weekOfYear, for: anchor) else { return 0 }
        let first = calendar.startOfDay(for: earliest)
        let pool = planningCandidates(recipes)
        let dates = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: week.start) }
        let weekDays = existingDays.filter { week.contains($0.date) }
        let existingByDate = dates.map { date in weekDays.first { calendar.isDate($0.date, inSameDayAs: date) } }
        let input = zip(dates, existingByDate).map { date, day in
            WeekPlanDay(existing: day?.items ?? [], isPlannable: date >= first)
        }
        var rng = SystemRandomNumberGenerator()
        let additions = WeekPlanGenerator().plan(days: input, candidates: pool, using: &rng)
        var added = 0
        for (index, items) in additions.enumerated() where !items.isEmpty {
            let target = existingByDate[index] ?? day(for: dates[index], in: context)
            target.items.append(contentsOf: items)
            added += 1
        }
        if added > 0 { try? context.save() }
        return added
    }

    /// Active, non-sample recipes with their planning course (explicit
    /// course, or inferred from title/tags when unset).
    static func planningCandidates(_ recipes: [Recipe]) -> [MealPlanCandidate] {
        recipes.filter { !$0.isArchived && !$0.isSampleRecipe }.map {
            MealPlanCandidate(id: $0.id, title: $0.title, tags: $0.tags,
                              course: PlanningCourse.course(explicit: $0.course, title: $0.title, tags: $0.tags),
                              isFavorite: $0.isFavorite)
        }
    }
}

/// Small rounded photo (or placeholder) for meal-plan rows.
struct RecipeThumbnail: View {
    let recipe: Recipe?
    var isCustom = false
    var size: CGFloat = 40

    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(.quaternary)
            .frame(width: size, height: size)
            .overlay {
                if let data = recipe?.heroImage, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: isCustom ? "pencil" : "fork.knife").font(.caption).foregroundStyle(.secondary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .accessibilityHidden(true)
    }
}

/// One day as a row: date on the left, the planned dishes (thumbnail +
/// title) on the right, or "Plan…" when empty. Used by the Week list (3.5)
/// and Upcoming (3.7).
struct MealPlanDayRow: View {
    let date: Date
    let items: [MealPlanItem]
    let recipe: (MealPlanItem) -> Recipe?
    var isSelected = false
    /// Items that repeat a recipe from earlier in the week (2.4.0).
    var repeatedItemIDs: Set<UUID> = []

    private var sortedItems: [MealPlanItem] {
        items.sorted { (RecipeCourse.allCases.firstIndex(of: $0.course) ?? 0) < (RecipeCourse.allCases.firstIndex(of: $1.course) ?? 0) }
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isAX = dynamicTypeSize.isAccessibilitySize
        // Accessibility sizes: date above the dishes, on one line.
        let layout = isAX ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
            if isAX {
                Text(date.formatted(.dateTime.weekday(.abbreviated).day()))
                    .font(.headline)
                    .foregroundStyle(Calendar.current.isDateInToday(date) ? Color.accentColor : .primary)
            } else {
            VStack(spacing: 0) {
                Text(date.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Calendar.current.isDateInToday(date) ? Color.accentColor : .primary)
                Text(date.formatted(.dateTime.day()))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Calendar.current.isDateInToday(date) ? Color.accentColor : .primary)
            }
            .frame(width: 44)
            }

            if sortedItems.isEmpty {
                Text("Plan\u{2026}")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(sortedItems) { item in
                        HStack(spacing: 10) {
                            RecipeThumbnail(recipe: recipe(item), isCustom: item.isCustom)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(CustomMealPlan.displayTitle(for: item, recipeTitle: recipe(item)?.title) ?? String(localized: "Removed recipe"))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                HStack(spacing: 6) {
                                    Text(item.course.localizedLabel)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if item.isCustom {
                                        Text("Custom")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.orange)
                                    }
                                    if repeatedItemIDs.contains(item.id) {
                                        Label("Repeat", systemImage: "arrow.triangle.2.circlepath")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.orange)
                                            .accessibilityLabel("Repeat this week")
                                    }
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
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !isAX {
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 12)
            }
        }
        .padding(12)
        // Solid card (not material) so secondary text keeps its contrast;
        // the selected day gets an accent outline instead of a tint.
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor, lineWidth: 2)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// 3.8: pick a day and course for a recipe.
struct AddToMealPlanSheet: View {
    let recipe: Recipe
    var onAdded: (String) -> Void = { _ in }
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var date = Calendar.current.startOfDay(for: Date())
    @State private var course: RecipeCourse

    init(recipe: Recipe, onAdded: @escaping (String) -> Void = { _ in }) {
        self.recipe = recipe
        self.onAdded = onAdded
        _course = State(initialValue: recipe.effectiveCourse)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Day", selection: $date, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .accessibilityIdentifier("add-to-plan-date")
                }
                Section {
                    Picker("Course", selection: $course) {
                        ForEach(RecipeCourse.allCases) { Text($0.localizedLabel).tag($0) }
                    }
                    .accessibilityIdentifier("add-to-plan-course")
                }
            }
            .navigationTitle("Add to Meal Plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let added = MealPlanWriter.add(recipe, course: course, on: date, in: modelContext)
                        let isToday = Calendar.current.isDateInToday(date)
                        let day = date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
                        let message: String = switch (added, isToday) {
                        case (true, true): String(localized: "Added to today")
                        case (false, true): String(localized: "Already planned for today")
                        case (true, false): String(localized: "Added to \(day)", comment: "Meal plan toast; the day is like 'Monday, Nov 23'")
                        case (false, false): String(localized: "Already planned for \(day)", comment: "Meal plan toast; the day is like 'Monday, Nov 23'")
                        }
                        onAdded(message)
                        dismiss()
                    }
                    .accessibilityIdentifier("add-to-plan-save")
                }
            }
        }
        .presentationDetents([.large])
    }
}
