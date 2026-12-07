import Core
import SwiftUI
import UIKit

/// Spec §10 screen 2: editable preview shown before an import is committed
/// to the store, so a bad parse never touches persisted data.
///
/// Everything is editable here — title, servings, every ingredient, every
/// step, and the notes — because imports from social posts are best-effort.
/// Anything the importer wasn't sure about is called out in a banner at the
/// top (`RecipeDraft.reviewNotices`) and leftover text sits in Notes rather
/// than in the steps.
struct ImportPreviewView: View {
    @State private var draft: RecipeDraft
    let onSave: (RecipeDraft) -> Void

    private let ingredientParser = IngredientParser()
    private let timerExtractor = TimerExtractor()

    init(draft: RecipeDraft, onSave: @escaping (RecipeDraft) -> Void) {
        _draft = State(initialValue: draft)
        self.onSave = onSave
    }

    /// The photo that will be saved with the recipe, shown exactly as the
    /// Library tile will show it (4:3, filled, never stretched). It can be
    /// removed or replaced before saving.
    @ViewBuilder
    private var photoSection: some View {
        if let imageData = draft.heroImageData, let uiImage = UIImage(data: imageData) {
            Section {
                Color.clear
                    .aspectRatio(4 / 3, contentMode: .fit)
                    .frame(maxHeight: 360)
                    .overlay {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .listRowInsets(EdgeInsets())
                    .accessibilityElement()
                    .accessibilityLabel("Recipe photo")
                    .accessibilityIdentifier("review-photo")

                Button(role: .destructive) {
                    withAnimation { draft.heroImageData = nil; draft.heroImageURL = nil }
                } label: {
                    Label("Remove Photo", systemImage: "trash")
                }
                .accessibilityIdentifier("review-remove-photo")

                PhotoSourceMenu(label: String(localized: "Replace Photo"), systemImage: "photo.on.rectangle", fillsRow: true) { setPhoto($0) }
            } header: {
                Text("Photo")
            }
        } else {
            Section {
                PhotoSourceMenu(label: String(localized: "Add Photo"), systemImage: "photo.badge.plus", fillsRow: true) { setPhoto($0) }
                    .accessibilityIdentifier("review-add-photo")
            } header: {
                Text("Photo")
            } footer: {
                Text("This recipe has no photo. You can add one now or later.")
            }
        }
    }

    private func setPhoto(_ image: UIImage) {
        Task {
            if let data = await Task.detached(operation: { RecipeImageProcessor.process(image) }).value {
                draft.heroImageData = data
                draft.heroImageURL = nil
            }
        }
    }

    var body: some View {
        Form {
            if let notices = draft.reviewNotices, !notices.isEmpty {
                Section {
                    ForEach(notices, id: \.self) { notice in
                        Label(L10n.reviewNotice(notice), systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                    }
                } header: {
                    Text("Please check")
                }
                .accessibilityIdentifier("import-review-notices")
            }

            photoSection

            Section("Title") {
                TextField("Title", text: $draft.title)
                    .accessibilityIdentifier("review-title")
                // Library A–Z section: follows the title until the user picks one.
                FilingLetterRow(title: draft.title, filingLetter: $draft.filingLetter)
            }

            if let sourceURL = draft.sourceURL {
                Section("Source") {
                    Text(draft.sourceName ?? sourceURL.host ?? sourceURL.absoluteString)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Servings") {
                Stepper(
                    value: Binding(
                        get: { draft.servings ?? 4 },
                        set: { draft.servings = $0 }
                    ),
                    in: 1...50
                ) {
                    Text("\(draft.servings ?? 4) servings")
                }
            }

            Section {
                ForEach($draft.ingredients) { $ingredient in
                    VStack(alignment: .leading, spacing: 2) {
                        if let section = ingredient.section, !section.isEmpty {
                            Text(section.uppercased())
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        TextField("Ingredient", text: ingredientTextBinding($ingredient), axis: .vertical)
                        if ingredient.needsFallback {
                            Label("Couldn't confidently parse this line", systemImage: "exclamationmark.triangle")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                
                    .swipeActions(edge: .leading) {
                        Button { moveIngredientToSteps(ingredient.id) } label: { Label("To Steps", systemImage: "arrow.down.to.line") }
                            .tint(.indigo)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { draft.ingredients.removeAll { $0.id == ingredient.id } } label: { Label("Delete", systemImage: "trash") }
                    }
                    .contextMenu { ingredientMenu(ingredient.id) }
                }
                .onDelete { draft.ingredients.remove(atOffsets: $0) }
                .onMove { draft.ingredients.move(fromOffsets: $0, toOffset: $1) }

                if draft.ingredients.isEmpty {
                    Text("No ingredients were found.")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                }
                Button {
                    draft.ingredients.append(IngredientDraft(order: draft.ingredients.count, originalText: "", item: "", confidence: 1))
                } label: {
                    Label("Add Ingredient", systemImage: "plus.circle")
                }
                .accessibilityIdentifier("review-add-ingredient")
            } header: {
                Text("Ingredients (\(draft.ingredients.count))")
            } footer: {
                Text("Tap a line to edit it. Swipe right to move it to Steps, left to delete, or touch and hold to merge or split.")
            }

            Section {
                ForEach($draft.steps) { $step in
                    VStack(alignment: .leading, spacing: 4) {
                        TextField("Step", text: stepTextBinding($step), axis: .vertical)
                        if !step.timers.isEmpty {
                            HStack(spacing: 6) {
                                ForEach(step.timers) { timer in
                                    Label(timerLabel(timer), systemImage: "timer")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                
                    .swipeActions(edge: .leading) {
                        Button { moveStepToIngredients(step.id) } label: { Label("To Ingredients", systemImage: "arrow.up.to.line") }
                            .tint(.indigo)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { draft.steps.removeAll { $0.id == step.id } } label: { Label("Delete", systemImage: "trash") }
                    }
                    .contextMenu { stepMenu(step.id) }
                }
                .onDelete { draft.steps.remove(atOffsets: $0) }
                .onMove { draft.steps.move(fromOffsets: $0, toOffset: $1) }

                if draft.steps.isEmpty {
                    Text("No steps were found.")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                }
                Button {
                    draft.steps.append(StepDraft(order: draft.steps.count, text: ""))
                } label: {
                    Label("Add Step", systemImage: "plus.circle")
                }
                .accessibilityIdentifier("review-add-step")
            } header: {
                Text("Steps (\(draft.steps.count))")
            } footer: {
                Text("Swipe right to move a line to Ingredients. Touch and hold to merge with the step above or split. Use Edit to reorder.")
            }

            // 2.6.0: the source's tags plus auto tags, editable before saving.
            DraftTagsSection(draft: $draft)

            if draft.summary != nil {
                Section("Description") {
                    TextField("Description", text: Binding(get: { draft.summary ?? "" }, set: { draft.summary = $0 }), axis: .vertical)
                        .lineLimit(2...10)
                        .accessibilityIdentifier("review-summary")
                }
            }

            Section {
                TextField("Notes", text: notesBinding, axis: .vertical)
                    .lineLimit(2...12)
                    .accessibilityIdentifier("review-notes")
            } header: {
                Text("Notes")
            } footer: {
                Text("Intro text, tips and anything else that wasn't clearly an ingredient or a step. Saved with the recipe.")
            }
        }
        .navigationTitle("Review Import")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { onSave(cleanedDraft()) }
                    .accessibilityIdentifier("review-save")
            }
        }
    }

    // MARK: - Line fixes (move / merge / split)

    @ViewBuilder
    private func ingredientMenu(_ id: UUID) -> some View {
        Button { moveIngredientToSteps(id) } label: { Label("Move to Steps", systemImage: "arrow.down.to.line") }
        if (draft.ingredients.firstIndex { $0.id == id } ?? 0) > 0 {
            Button { mergeIngredientWithAbove(id) } label: { Label("Merge with Line Above", systemImage: "arrow.up.and.line.horizontal.and.arrow.down") }
        }
        Button { splitIngredient(id) } label: { Label("Split Line", systemImage: "scissors") }
        Button(role: .destructive) { draft.ingredients.removeAll { $0.id == id } } label: { Label("Delete", systemImage: "trash") }
    }

    @ViewBuilder
    private func stepMenu(_ id: UUID) -> some View {
        Button { moveStepToIngredients(id) } label: { Label("Move to Ingredients", systemImage: "arrow.up.to.line") }
        if (draft.steps.firstIndex { $0.id == id } ?? 0) > 0 {
            Button { mergeStepWithAbove(id) } label: { Label("Merge with Step Above", systemImage: "arrow.up.and.line.horizontal.and.arrow.down") }
        }
        Button { splitStep(id) } label: { Label("Split Step", systemImage: "scissors") }
        Button(role: .destructive) { draft.steps.removeAll { $0.id == id } } label: { Label("Delete", systemImage: "trash") }
    }

    private static let parser = IngredientParser()
    private static let timers = TimerExtractor()

    private func makeStep(_ text: String) -> StepDraft {
        StepDraft(order: 0, text: text, timers: Self.timers.extractTimers(from: text))
    }

    private func renumber() {
        for i in draft.ingredients.indices { draft.ingredients[i].order = i }
        for i in draft.steps.indices { draft.steps[i].order = i }
    }

    private func moveIngredientToSteps(_ id: UUID) {
        guard let i = draft.ingredients.firstIndex(where: { $0.id == id }) else { return }
        let text = draft.ingredients.remove(at: i).originalText
        // A line that was mis-read as the last ingredient usually starts the method.
        draft.steps.insert(makeStep(text), at: 0)
        renumber()
    }

    private func moveStepToIngredients(_ id: UUID) {
        guard let i = draft.steps.firstIndex(where: { $0.id == id }) else { return }
        let text = draft.steps.remove(at: i).text
        draft.ingredients.append(Self.parser.parse(text, order: draft.ingredients.count))
        renumber()
    }

    private func mergeIngredientWithAbove(_ id: UUID) {
        guard let i = draft.ingredients.firstIndex(where: { $0.id == id }), i > 0 else { return }
        let joined = draft.ingredients[i - 1].originalText + " " + draft.ingredients[i].originalText
        draft.ingredients[i - 1] = Self.parser.parse(joined, order: i - 1)
        draft.ingredients.remove(at: i)
        renumber()
    }

    private func mergeStepWithAbove(_ id: UUID) {
        guard let i = draft.steps.firstIndex(where: { $0.id == id }), i > 0 else { return }
        draft.steps[i - 1] = makeStep(draft.steps[i - 1].text + " " + draft.steps[i].text)
        draft.steps.remove(at: i)
        renumber()
    }

    /// Splits at a line break if there is one, else at the first ", " (for an
    /// ingredient) or the first sentence end (for a step).
    private static func splitParts(_ text: String, sentence: Bool) -> [String]? {
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if lines.count > 1 { return lines }
        let sep = sentence ? ". " : ", "
        guard let r = text.range(of: sep) else { return nil }
        let a = String(text[..<r.lowerBound]) + (sentence ? "." : "")
        let b = String(text[r.upperBound...]).trimmingCharacters(in: .whitespaces)
        return b.isEmpty ? nil : [a, b]
    }

    private func splitIngredient(_ id: UUID) {
        guard let i = draft.ingredients.firstIndex(where: { $0.id == id }),
              let parts = Self.splitParts(draft.ingredients[i].originalText, sentence: false) else { return }
        draft.ingredients.replaceSubrange(i...i, with: parts.map { Self.parser.parse($0, order: 0) })
        renumber()
    }

    private func splitStep(_ id: UUID) {
        guard let i = draft.steps.firstIndex(where: { $0.id == id }),
              let parts = Self.splitParts(draft.steps[i].text, sentence: true) else { return }
        draft.steps.replaceSubrange(i...i, with: parts.map(makeStep))
        renumber()
    }

    // MARK: - Bindings

    private var notesBinding: Binding<String> {
        Binding(
            get: { draft.notes ?? "" },
            set: { draft.notes = $0.isEmpty ? nil : $0 }
        )
    }

    /// Editing a line re-parses it (quantity / unit / item) but keeps the
    /// text exactly as typed, spaces included.
    private func ingredientTextBinding(_ ingredient: Binding<IngredientDraft>) -> Binding<String> {
        Binding(
            get: { ingredient.wrappedValue.originalText },
            set: { newValue in
                var parsed = ingredientParser.parse(newValue, order: ingredient.wrappedValue.order)
                parsed.id = ingredient.wrappedValue.id
                parsed.section = ingredient.wrappedValue.section
                parsed.originalText = newValue
                ingredient.wrappedValue = parsed
            }
        )
    }

    private func stepTextBinding(_ step: Binding<StepDraft>) -> Binding<String> {
        Binding(
            get: { step.wrappedValue.text },
            set: { newValue in
                step.wrappedValue.text = newValue
                step.wrappedValue.timers = timerExtractor.extractTimers(from: newValue)
            }
        )
    }

    /// Drops blank rows, trims text, and renumbers before saving.
    private func cleanedDraft() -> RecipeDraft {
        var result = draft
        let title = result.title.trimmingCharacters(in: .whitespacesAndNewlines)
        result.title = title.isEmpty ? String(localized: "Untitled Recipe") : title
        result.ingredients = result.ingredients
            .filter { !$0.originalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .enumerated()
            .map { index, ingredient in
                var copy = ingredient
                copy.order = index
                copy.originalText = ingredient.originalText.trimmingCharacters(in: .whitespacesAndNewlines)
                return copy
            }
        result.steps = result.steps
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .enumerated()
            .map { index, step in
                var copy = step
                copy.order = index
                copy.text = step.text.trimmingCharacters(in: .whitespacesAndNewlines)
                return copy
            }
        if let notes = result.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            result.notes = notes
        } else {
            result.notes = nil
        }
        result.reviewNotices = nil
        return result
    }

    private func timerLabel(_ timer: TimerSpec) -> String {
        L10n.timerDuration(timer)
    }
}

/// Offered next to an import error when the text was read but couldn't be
/// sorted into ingredients and steps reliably: imports it as notes only, for
/// the user to build the recipe by hand on the Review screen.
struct NotesOnlyImportButton: View {
    @ObservedObject var coordinator: ImportCoordinator
    let onChoose: (RecipeDraft) -> Void

    var body: some View {
        if let notesDraft = coordinator.notesOnlyDraft {
            Button {
                onChoose(notesDraft)
            } label: {
                Label("Import Text as Notes, Then Edit", systemImage: "square.and.pencil")
            }
            .accessibilityIdentifier("import-notes-only")
        }
    }
}
