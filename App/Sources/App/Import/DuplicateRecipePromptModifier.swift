import Core
import SwiftData
import SwiftUI

/// CK-09: "Already in your library. Open it, or save a copy?" — shown when
/// `ImportCoordinator.saveDraft` finds the draft's link already imported.
/// "Open It" shows the existing recipe; "Save a Copy" saves anyway.
/// `onDone` runs after a copy is saved or the opened recipe is closed (the
/// import sheets use it to dismiss themselves).
private struct DuplicateRecipePromptModifier: ViewModifier {
    @ObservedObject var coordinator: ImportCoordinator
    let modelContext: ModelContext
    let onDone: () -> Void
    @State private var openedRecipe: Recipe?

    func body(content: Content) -> some View {
        content
            .alert(
                "Already in Your Library",
                isPresented: Binding(
                    get: { coordinator.duplicatePrompt != nil },
                    set: { if !$0 { coordinator.duplicatePrompt = nil } }
                ),
                presenting: coordinator.duplicatePrompt
            ) { prompt in
                Button("Open It") {
                    coordinator.duplicatePrompt = nil
                    openedRecipe = prompt.existing
                }
                .accessibilityIdentifier("duplicate-open")
                Button("Save a Copy") {
                    coordinator.duplicatePrompt = nil
                    if coordinator.saveDraft(prompt.draft, in: modelContext, allowDuplicate: true) {
                        onDone()
                    }
                }
                .accessibilityIdentifier("duplicate-save-copy")
                Button("Cancel", role: .cancel) {}
            } message: { prompt in
                Text("\u{201C}\(prompt.existing.title)\u{201D} was already imported from this link. Open it, or save a copy?")
            }
            .sheet(item: $openedRecipe, onDismiss: onDone) { recipe in
                NavigationStack {
                    RecipeDetailView(recipe: recipe)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") { openedRecipe = nil }
                            }
                        }
                }
            }
    }
}

extension View {
    func duplicateRecipePrompt(coordinator: ImportCoordinator, modelContext: ModelContext, onDone: @escaping () -> Void) -> some View {
        modifier(DuplicateRecipePromptModifier(coordinator: coordinator, modelContext: modelContext, onDone: onDone))
    }
}
