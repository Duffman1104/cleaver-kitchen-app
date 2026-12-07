import Core
import SwiftData
import SwiftUI

/// Add or edit a free-text meal-plan entry (Pizza, Taco Tuesday, eat out)
/// with an optional note, meal slot, and later a linked recipe.
struct CustomMealPlanSheet: View {
    enum Mode {
        case add(course: RecipeCourse)
        case edit(MealPlanItem)
    }

    let mode: Mode
    var recipes: [Recipe] = []
    var onSave: (MealPlanItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var note: String
    @State private var course: RecipeCourse
    @State private var linkedRecipeID: UUID?
    @State private var isPickingRecipe = false

    init(mode: Mode, recipes: [Recipe] = [], onSave: @escaping (MealPlanItem) -> Void) {
        self.mode = mode
        self.recipes = recipes
        self.onSave = onSave
        switch mode {
        case .add(let course):
            _title = State(initialValue: "")
            _note = State(initialValue: "")
            _course = State(initialValue: course)
            _linkedRecipeID = State(initialValue: nil)
        case .edit(let item):
            _title = State(initialValue: item.customTitle ?? "")
            _note = State(initialValue: item.note ?? "")
            _course = State(initialValue: item.course)
            _linkedRecipeID = State(initialValue: item.recipeID)
        }
    }

    private var canSave: Bool { CustomMealPlan.isValidTitle(title) }

    private var saveLabel: LocalizedStringKey {
        switch mode {
        case .add: "Add"
        case .edit: "Save"
        }
    }

    private var navigationTitle: LocalizedStringKey {
        switch mode {
        case .add: "Add your own"
        case .edit: "Edit Meal"
        }
    }

    private var linkedRecipe: Recipe? {
        linkedRecipeID.flatMap { id in recipes.first { $0.id == id } }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $title)
                        .textInputAutocapitalization(.sentences)
                        .accessibilityIdentifier("custom-meal-title")
                    TextField("Note (optional)", text: $note, axis: .vertical)
                        .lineLimit(2...4)
                        .accessibilityIdentifier("custom-meal-note")
                    Picker("Meal slot", selection: $course) {
                        ForEach(RecipeCourse.allCases) { Text($0.localizedLabel).tag($0) }
                    }
                    .accessibilityIdentifier("custom-meal-course")
                } footer: {
                    Text("Add something you're eating that doesn't need a recipe — pizza night, leftovers, eating out.")
                }

                Section("Suggestions") {
                    FlowSuggestionRow(titles: CustomMealPlan.suggestionTitles, selected: title) { suggestion in
                        title = localizedCustomSuggestion(suggestion)
                    }
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))

                if !recipes.isEmpty {
                    Section {
                        if let linkedRecipe {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(linkedRecipe.title)
                                    Text("Linked recipe")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Unlink") { linkedRecipeID = nil }
                                    .font(.subheadline)
                                }
                        } else {
                            Button {
                                isPickingRecipe = true
                            } label: {
                                Label("Link a recipe", systemImage: "link")
                            }
                            .accessibilityIdentifier("custom-meal-link")
                        }
                    } footer: {
                        Text("Optional. Linking a recipe lets you open it and add its ingredients to the shopping list later.")
                    }
                }
            }
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saveLabel, action: save)
                        .disabled(!canSave)
                        .accessibilityIdentifier("custom-meal-save")
                }
            }
            .sheet(isPresented: $isPickingRecipe) {
                RecipeLinkPickerSheet(recipes: recipes, selectedID: linkedRecipeID) { recipe in
                    linkedRecipeID = recipe.id
                    if CustomMealPlan.normalizedTitle(title).isEmpty {
                        title = recipe.title
                    }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func save() {
        let itemID: UUID = switch mode {
        case .add: UUID()
        case .edit(let item): item.id
        }
        let trimmedTitle = CustomMealPlan.normalizedTitle(title)
        guard !trimmedTitle.isEmpty else { return }
        let item = MealPlanItem(
            id: itemID,
            recipeID: linkedRecipeID,
            course: course,
            customTitle: trimmedTitle,
            note: CustomMealPlan.normalizedNote(note)
        )
        onSave(item)
        dismiss()
    }
}

/// Localized labels for the built-in suggestion chips. The saved title is
/// whatever the user sees (and can edit), including the Spanish chip text.
func localizedCustomSuggestion(_ title: String) -> String {
    switch title {
    case "Pizza": String(localized: "Pizza", comment: "Quick custom meal-plan suggestion")
    case "Taco Tuesday": String(localized: "Taco Tuesday", comment: "Quick custom meal-plan suggestion")
    case "Eat out": String(localized: "Eat out", comment: "Quick custom meal-plan suggestion")
    case "Leftovers": String(localized: "Leftovers", comment: "Quick custom meal-plan suggestion")
    case "Takeout": String(localized: "Takeout", comment: "Quick custom meal-plan suggestion")
    default: title
    }
}

private struct FlowSuggestionRow: View {
    let titles: [String]
    let selected: String
    let onPick: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(titles, id: \.self) { title in
                    let label = localizedCustomSuggestion(title)
                    Button {
                        onPick(title)
                    } label: {
                        Text(label)
                            .font(.subheadline)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.bordered)
                    .tint(CustomMealPlan.normalizedTitle(selected).localizedCaseInsensitiveCompare(label) == .orderedSame || CustomMealPlan.normalizedTitle(selected).localizedCaseInsensitiveCompare(title) == .orderedSame ? Color.accentColor : Color.secondary)
                    .accessibilityIdentifier("custom-meal-suggestion-\(title)")
                }
            }
        }
    }
}

/// Pick a recipe to attach to a custom meal later.
struct RecipeLinkPickerSheet: View {
    let recipes: [Recipe]
    var selectedID: UUID?
    var onPick: (Recipe) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    private var filtered: [Recipe] {
        guard !searchText.isEmpty else { return recipes }
        return recipes.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { recipe in
                Button {
                    onPick(recipe)
                    dismiss()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(recipe.title).foregroundStyle(.primary)
                            Text(recipe.effectiveCourse.localizedLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if selectedID == recipe.id {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search recipes")
            .navigationTitle("Link a recipe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

/// Move one planned item (recipe or custom) to another calendar day.
struct MoveMealPlanItemSheet: View {
    let itemTitle: String
    let sourceDate: Date
    let onMove: (Date) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var targetDate: Date

    init(itemTitle: String, sourceDate: Date, onMove: @escaping (Date) -> Void) {
        self.itemTitle = itemTitle
        self.sourceDate = sourceDate
        self.onMove = onMove
        _targetDate = State(initialValue: Calendar.current.date(byAdding: .day, value: 7, to: sourceDate) ?? sourceDate)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text(itemTitle)
                    .font(.headline)
                    .padding(.horizontal)
                    .padding(.top, 8)
                DatePicker("Move to", selection: $targetDate, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .padding(.horizontal)
                Spacer()
            }
            .navigationTitle("Move to Another Day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Move") {
                        onMove(targetDate)
                        dismiss()
                    }
                    .disabled(Calendar.current.isDate(targetDate, inSameDayAs: sourceDate))
                    .accessibilityIdentifier("move-meal-save")
                }
            }
        }
    }
}
