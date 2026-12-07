import Core
import SwiftData
import SwiftUI
import UIKit

private enum RecipeDetailTab: String, CaseIterable {
    case ingredients = "Ingredients"
    case steps = "Steps"

    var label: LocalizedStringKey {
        switch self {
        case .ingredients: "Ingredients"
        case .steps: "Steps"
        }
    }
}

struct RecipeDetailView: View {
    @Bindable var recipe: Recipe
    @Environment(\.modelContext) private var modelContext
    @AppStorage("useMetricUnits") private var useMetricUnits = false
    @State private var isCooking = false
    @State private var isAddingToMealPlan = false
    @State private var shoppingListFeedback: String?
    @State private var isRemovingFromShoppingList = false
    @Query private var shoppingItems: [ShoppingItem]
    @State private var selectedTab: RecipeDetailTab = .ingredients
    @State private var desiredServings: Int
    @State private var isAddingTag = false
    @AppStorage(TagSettings.showAutoTagsKey) private var showAutoTags = true
    @State private var isRenaming = false
    @State private var renameText = ""
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var isWide: Bool { PadLayout.isWide(horizontalSizeClass) }

    private var ingredientsList: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach((recipe.ingredients ?? []).sorted(by: { $0.order < $1.order })) { ingredient in
                Text(ingredientLine(ingredient))
            }
        }
    }

    private var stepsList: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach((recipe.steps ?? []).sorted(by: { $0.order < $1.order })) { step in
                Text("\(step.order + 1). \(step.text)")
            }
        }
    }

    /// Scales ingredient quantities (both on-screen and what "Add to
    /// Shopping List" sends to `ShoppingListManager`) without touching the
    /// recipe's own stored `servings` — seeded from it, not bound to it.
    private var servingsMultiplier: Double {
        recipe.servings > 0 ? Double(desiredServings) / Double(recipe.servings) : 1
    }

    init(recipe: Recipe) {
        self.recipe = recipe
        _desiredServings = State(initialValue: recipe.servings)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let imageData = recipe.heroImage, let uiImage = UIImage(data: imageData) {
                    ZStack(alignment: .bottomTrailing) {
                        // Stored photos are already 4:3, so this shows them whole
                        // (older or hand-picked ones are filled and cropped, never stretched).
                        Color.clear
                            .aspectRatio(4 / 3, contentMode: .fit)
                            .frame(maxWidth: .infinity)
                            .frame(maxHeight: 420)
                            .overlay {
                                Image(uiImage: uiImage)
                                    .resizable()
                                    .scaledToFill()
                            }
                            .clipped()
                            .accessibilityElement()
                            .accessibilityLabel("Recipe photo")
                            .accessibilityAddTraits(.isImage)
                            .accessibilityIdentifier("recipe-hero-photo")

                        HStack(spacing: 8) {
                            Button {
                                recipe.heroImage = nil
                                try? modelContext.save()
                            } label: {
                                Image(systemName: "trash")
                            }
                            .accessibilityLabel("Remove Photo")

                            PhotoSourceMenu(label: String(localized: "Replace Photo"), systemImage: "pencil") { image in
                                setHeroImage(image)
                            }
                            .labelStyle(.iconOnly)
                        }
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(10)
                        .background(.black.opacity(0.5), in: Capsule())
                        .padding(12)
                    }
                } else {
                    ZStack {
                        Rectangle()
                            .fill(.quaternary)
                            .frame(height: 160)
                            .frame(maxWidth: .infinity)

                        VStack(spacing: 8) {
                            Image(systemName: "photo.badge.plus")
                                .font(.largeTitle)
                                .foregroundStyle(.secondary)
                            PhotoSourceMenu(label: String(localized: "Add Photo"), systemImage: "photo.badge.plus") { image in
                                setHeroImage(image)
                            }
                            .labelStyle(.titleOnly)
                            .font(.subheadline)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 16) {
                    if recipe.isSampleRecipe {
                        Label("Sample recipe \u{2014} it doesn't count toward your \(FreeTier.recipeLimit) free recipes, and you can delete it any time.", systemImage: "sparkles")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("sample-recipe-note")
                    }
                    if let summary = recipe.summary {
                        Text(summary)
                            .foregroundStyle(.secondary)
                    }

                    Stepper(value: $desiredServings, in: 1...50) {
                        Label("\(desiredServings) servings", systemImage: "person.2")
                            .font(.subheadline)
                            .foregroundStyle(desiredServings == recipe.servings ? .secondary : .primary)
                    }

                    HStack(spacing: 16) {
                        if let prep = recipe.prepMinutes {
                            Label("\(prep) min prep", systemImage: "clock")
                        }
                        if let cook = recipe.cookMinutes {
                            Label("\(cook) min cook", systemImage: "flame")
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                    tagsSection

                    // Feeds MealPlanSuggester (App/MealPlan/MealPlanDayView.swift):
                    // it only draws from recipes tagged here with a course.
                    // A menu, not a segmented control — six courses don't
                    // fit legibly as segments.
                    Picker("Course", selection: Binding(
                        get: { recipe.effectiveCourse },
                        set: { recipe.course = $0 }
                    )) {
                        ForEach(RecipeCourse.allCases, id: \.self) { course in
                            Text(course.localizedLabel).tag(course)
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: recipe.course) { _, _ in
                        recipe.refreshAutoTags()
                        try? modelContext.save()
                    }

                    // Library A–Z section (auto from the title, or the user's pick).
                    FilingLetterRow(
                        title: recipe.title,
                        filingLetter: Binding(
                            get: { recipe.filingLetter },
                            set: { recipe.setFilingLetter($0); try? modelContext.save() }
                        ),
                        showsResetButton: true
                    )

                    notesSection

                    Button {
                        isCooking = true
                    } label: {
                        Label("Start Cooking", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button {
                        addToShoppingList()
                    } label: {
                        Label("Add to Shopping List", systemImage: "cart.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)

                    // Fix & Polish 3.8.
                    Button {
                        isAddingToMealPlan = true
                    } label: {
                        Label("Add to Meal Plan", systemImage: "calendar.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .accessibilityIdentifier("add-to-meal-plan")

                    if shoppingItems.contains(where: { $0.sourceRecipeIDs.contains(recipe.id) }) {
                        Button(role: .destructive) {
                            isRemovingFromShoppingList = true
                        } label: {
                            Label("Remove from Shopping List", systemImage: "cart.badge.minus")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .accessibilityIdentifier("remove-recipe-from-shopping")
                        .recipeItemRemovalDialog(isPresented: $isRemovingFromShoppingList,
                                                 target: .recipes([recipe.id]),
                                                 items: shoppingItems) { result in
                            showShoppingFeedback(result.kept > 0
                                ? String(localized: "Removed \(result.removed), kept \(result.kept) of your items")
                                : String(localized: "Removed from Shopping List"))
                        }
                    }

                    if let shoppingListFeedback {
                        Label(shoppingListFeedback, systemImage: "checkmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(.green)
                            .transition(.opacity)
                    }

                    // Paprika-style: ingredients and steps are long enough
                    // lists on most recipes that stacking both in one
                    // scroll buried the steps below a wall of ingredients.
                    // Separate tabs keep each list scannable on its own.
                    if isWide {
                        // iPad: ingredients and steps side by side, no tabs.
                        HStack(alignment: .top, spacing: 32) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Ingredients").font(.title3.bold())
                                ingredientsList
                            }
                            .frame(minWidth: 240, maxWidth: 380, alignment: .leading)
                            .accessibilityIdentifier("recipe-detail-ingredients-column")
                            Divider()
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Steps").font(.title3.bold())
                                stepsList
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("recipe-detail-steps-column")
                        }
                        .padding(.top, 8)
                    } else {
                    Picker("Section", selection: $selectedTab) {
                        ForEach(RecipeDetailTab.allCases, id: \.self) { tab in
                            Text(tab.label).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)

                    switch selectedTab {
                    case .ingredients:
                        ingredientsList
                    case .steps:
                        stepsList
                    }
                    }
                }
                .padding()
            }
        }
        .expandableRecipeNavigationTitle(recipe.title)
        
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                RecipeShareMenu(recipe: recipe)
            }
            ToolbarItem(placement: .secondaryAction) {
                Button {
                    renameText = recipe.title
                    isRenaming = true
                } label: {
                    Label("Rename", systemImage: "pencil")
                }
                .accessibilityIdentifier("recipe-rename")
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    recipe.isFavorite.toggle()
                    try? modelContext.save()
                } label: {
                    Label("Favorite", systemImage: recipe.isFavorite ? "star.fill" : "star")
                }
                .tint(.yellow)
                .accessibilityValue(recipe.isFavorite ? "On" : "Off")
            }
        }
        .alert("Rename Recipe", isPresented: $isRenaming) {
            TextField("Title", text: $renameText)
                .accessibilityIdentifier("recipe-rename-field")
            Button("Cancel", role: .cancel) {}
            Button("Rename") { renameRecipe() }
                .accessibilityIdentifier("recipe-rename-confirm")
        }
        .fullScreenCover(isPresented: $isCooking) {
            CookingModeView(recipe: recipe)
        }
        .sheet(isPresented: $isAddingToMealPlan) {
            AddToMealPlanSheet(recipe: recipe) { message in
                showShoppingFeedback(message)
            }
        }
    }

    /// Changes only the title; a hand-picked Library section
    /// (`filingLetter`) is deliberately left as is.
    private func renameRecipe() {
        let title = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != recipe.title else { return }
        recipe.title = title
        recipe.refreshAutoTags()
        try? modelContext.save()
    }

    /// 2.6.0: the user's own tags (tap × to remove) and Cleaver's auto
    /// tags (sparkle; tap for Keep as My Tag / Hide on This Recipe), plus
    /// Add Tag, which opens the full editor (suggestions from the Library,
    /// hidden auto tags). Separate from the single `course` picker below.
    @ViewBuilder
    private var tagsSection: some View {
        FlowLayout(spacing: 8) {
            ForEach(recipe.tags, id: \.self) { tag in
                RemovableTagChip(text: tag) {
                    removeTag(tag)
                }
            }
            if showAutoTags {
                ForEach(recipe.displayedAutoTags) { tag in
                    AutoTagMenuChip(tag: tag, onKeep: {
                        recipe.tags = TagEditing.adding(tag.localizedLabel, to: recipe.tags)
                        saveTags()
                    }, onHide: {
                        recipe.hideAutoTag(tag)
                        saveTags()
                    })
                }
            }
            Button {
                isAddingTag = true
            } label: {
                Group {
                    if recipe.tags.isEmpty {
                        Label("Add Tag", systemImage: "plus.circle.fill")
                    } else {
                        Label("Edit Tags", systemImage: "plus.circle.fill")
                    }
                }
                .font(.subheadline)
            }
            .accessibilityIdentifier("recipe-edit-tags")
        }
        .sheet(isPresented: $isAddingTag) {
            RecipeTagEditorSheet(recipe: recipe)
        }
        .task(id: recipe.id) {
            // Picks up edits made elsewhere (or a recipe from an older build).
            if recipe.refreshAutoTags() { try? modelContext.save() }
        }
    }

    /// A cook's journal — separate from the toolbar favorite star, which
    /// only says "I like this recipe" and feeds `MealPlanSuggester`. This
    /// is "how did it actually go when I made it": a 1–5 rating (tap the
    /// star you're already on to clear it back to unrated) and free-form
    /// notes like "used half the salt."
    @ViewBuilder
    private var notesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("My Notes")
                .font(.subheadline.bold())
                .foregroundStyle(.secondary)

            HStack(spacing: 4) {
                ForEach(1...5, id: \.self) { star in
                    Button {
                        setRating(star)
                    } label: {
                        Image(systemName: star <= (recipe.rating ?? 0) ? "star.fill" : "star")
                            .foregroundStyle(.yellow)
                    }
                    .buttonStyle(.plain)
                }
            }
            // One adjustable "Rating" element for VoiceOver instead of five
            // unlabeled star buttons.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Rating")
            .accessibilityValue((recipe.rating ?? 0) == 0 ? "Not rated" : "\(recipe.rating ?? 0) of 5 stars")
            .accessibilityAdjustableAction { direction in
                let current = recipe.rating ?? 0
                switch direction {
                case .increment: if current < 5 { setRating(current + 1) }
                case .decrement: if current > 1 { setRating(current - 1) }
                @unknown default: break
                }
            }

            ZStack(alignment: .topLeading) {
                if (recipe.personalNotes ?? "").isEmpty {
                    Text("e.g. \u{201C}used half the salt, great with rice\u{201D}")
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 17)
                        .allowsHitTesting(false)
                }
                TextEditor(text: Binding(
                    get: { recipe.personalNotes ?? "" },
                    set: { recipe.personalNotes = $0.isEmpty ? nil : $0 }
                ))
                .scrollContentBackground(.hidden)
                .padding(8)
                .accessibilityLabel("My notes")
            }
            .frame(minHeight: 80)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
            .onChange(of: recipe.personalNotes) { _, _ in try? modelContext.save() }
        }
    }

    private func setRating(_ value: Int) {
        recipe.rating = (recipe.rating == value) ? nil : value
        try? modelContext.save()
    }

    private func removeTag(_ tag: String) {
        recipe.tags = TagEditing.removing(tag, from: recipe.tags)
        saveTags()
    }

    private func saveTags() {
        recipe.refreshAutoTags()
        try? modelContext.save()
    }

    private func setHeroImage(_ image: UIImage) {
        // Same 4:3 / ≤1600 px / compressed treatment as imported photos.
        Task {
            let data = await Task.detached(operation: { RecipeImageProcessor.process(image) }).value
            recipe.heroImage = data ?? image.jpegData(compressionQuality: 0.85)
            try? modelContext.save()
        }
    }

    private func showShoppingFeedback(_ text: String) {
        withAnimation { shoppingListFeedback = text }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation { shoppingListFeedback = nil }
        }
    }

    private func addToShoppingList() {
        do {
            try ShoppingListManager(modelContext: modelContext).addIngredients(from: recipe, servingsMultiplier: servingsMultiplier)
            withAnimation {
                shoppingListFeedback = String(localized: "Added to Shopping List")
            }
            Task {
                try? await Task.sleep(for: .seconds(2))
                withAnimation {
                    shoppingListFeedback = nil
                }
            }
        } catch {
            withAnimation {
                shoppingListFeedback = String(localized: "Couldn't add to Shopping List: \(error.localizedDescription)")
            }
        }
    }

    private func ingredientLine(_ ingredient: Ingredient) -> String {
        var quantity = ingredient.quantity.map { $0 * servingsMultiplier }
        var unit = ingredient.unit

        if useMetricUnits, let currentQuantity = quantity, let currentUnit = unit,
           let converted = UnitConverter.toMetricForDisplay(quantity: currentQuantity, unit: currentUnit) {
            // CK-07: already rounded for display (235 ml, 15 ml, 1.4 l).
            quantity = converted.quantity
            unit = converted.unit
        }

        var parts: [String] = []
        if let quantity {
            parts.append(QuantityFormatter.string(for: quantity, useFractions: !QuantityFormatter.isMetric(unit)))
        }
        if let unit {
            parts.append(L10n.displayUnit(unit, quantity: quantity))
            // Spanish reads "2 tazas de harina".
            if L10n.isSpanish { parts.append("de") }
        }
        parts.append(ingredient.item)
        if let prep = ingredient.prep {
            parts.append("(\(prep))")
        }
        return parts.joined(separator: " ")
    }

}
