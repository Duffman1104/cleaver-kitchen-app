import Core
import SwiftData
import SwiftUI

/// Where an archived recipe (Library grid's long-press → Archive) actually
/// goes — closing the gap the README flagged: archiving with no way back.
struct ArchivedRecipesView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(filter: #Predicate<Recipe> { $0.isArchived }, sort: \Recipe.title) private var archivedRecipes: [Recipe]
    @State private var recipePendingDeletion: Recipe?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if archivedRecipes.isEmpty {
                    ContentUnavailableView(
                        "No Archived Recipes",
                        systemImage: "archivebox",
                        description: Text("Recipes you archive from the Library show up here.")
                    )
                } else {
                    ForEach(archivedRecipes) { recipe in
                        HStack {
                            ExpandableTitleText(title: recipe.title, lineLimit: 2, font: .body)
                            Spacer()
                            Button("Restore") {
                                restore(recipe)
                            }
                            .buttonStyle(.bordered)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                recipePendingDeletion = recipe
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            Button {
                                restore(recipe)
                            } label: {
                                Label("Restore", systemImage: "arrow.uturn.backward")
                            }
                            .tint(.blue)
                        }
                    }
                }
            }
            .navigationTitle("Archived Recipes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert(
                "Delete Recipe?",
                isPresented: Binding(
                    get: { recipePendingDeletion != nil },
                    set: { isPresented in if !isPresented { recipePendingDeletion = nil } }
                ),
                presenting: recipePendingDeletion
            ) { recipe in
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    modelContext.delete(recipe)
                    try? modelContext.save()
                }
            } message: { recipe in
                Text("This permanently deletes \u{201C}\(recipe.title)\u{201D}. This can't be undone.")
            }
        }
    }

    private func restore(_ recipe: Recipe) {
        recipe.isArchived = false
        try? modelContext.save()
    }
}
