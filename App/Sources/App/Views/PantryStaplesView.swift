import Core
import SwiftData
import SwiftUI

/// Spec §5.6 "already have it" pantry toggle: a managed list of items the
/// user always has on hand. `ShoppingListManager` skips any ingredient whose
/// name matches one of these when populating the shopping list, so staples
/// like salt or olive oil don't clutter a list built from several recipes.
///
/// Backed by a single `Pantry` record, created lazily the first time a
/// staple is actually added (not just on opening this screen). The shopping
/// list and the staple list stay in sync in both directions: adding a
/// staple prunes it off the shopping list if it's already there, and
/// removing one (it ran out?) adds it to the shopping list as something to
/// buy.
struct PantryStaplesView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var pantries: [Pantry]
    @State private var newStapleText = ""
    @State private var feedbackMessage: String?
    @State private var feedbackIcon = "cart.badge.plus"

    private var pantry: Pantry? { pantries.first }

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("Add a staple item, e.g. \u{201C}salt\u{201D}", text: $newStapleText)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onSubmit(addStaple)
                    Button("Add", action: addStaple)
                        .disabled(newStapleText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } footer: {
                Text("Ingredients matching a staple by name are left off the shopping list when you add a recipe. Remove a staple (it ran out?) to add it to the shopping list instead.")
            }

            if let feedbackMessage {
                Label(feedbackMessage, systemImage: feedbackIcon)
                    .font(.footnote)
                    .foregroundStyle(.green)
                    .transition(.opacity)
            }

            if let pantry, !pantry.stapleItems.isEmpty {
                Section("Staples") {
                    ForEach(pantry.stapleItems, id: \.self) { item in
                        Text(item)
                    }
                    .onDelete { offsets in removeStaples(at: offsets, from: pantry) }
                }
            }
        }
        .navigationTitle("Pantry Staples")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func addStaple() {
        let trimmed = newStapleText.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }

        let targetPantry: Pantry
        if let pantry {
            targetPantry = pantry
        } else {
            targetPantry = Pantry()
            modelContext.insert(targetPantry)
        }

        let normalized = trimmed.lowercased()
        guard !targetPantry.stapleItems.contains(where: { $0.lowercased() == normalized }) else {
            newStapleText = ""
            return
        }

        targetPantry.stapleItems.append(trimmed)
        try? modelContext.save()
        newStapleText = ""

        // Already sitting on the shopping list from an earlier "Add to
        // Shopping List"? No reason to keep it there now that it's marked
        // as something you always have.
        let removedFromShoppingList = (try? ShoppingListManager(modelContext: modelContext).removeItem(named: trimmed)) ?? false
        if removedFromShoppingList {
            showFeedback(String(localized: "Removed \u{201C}\(trimmed)\u{201D} from your shopping list"), icon: "checkmark.circle.fill")
        }
    }

    private func removeStaples(at offsets: IndexSet, from pantry: Pantry) {
        let removedItems = offsets.map { pantry.stapleItems[$0] }
        pantry.stapleItems.remove(atOffsets: offsets)
        try? modelContext.save()

        let shoppingListManager = ShoppingListManager(modelContext: modelContext)
        for item in removedItems {
            try? shoppingListManager.addManualItem(named: item)
        }

        showFeedback(
            removedItems.count == 1
                ? String(localized: "Added \u{201C}\(removedItems[0])\u{201D} to your shopping list")
                : String(localized: "Added \(removedItems.count) items to your shopping list", comment: "Plural on the count"),
            icon: "cart.badge.plus"
        )
    }

    private func showFeedback(_ message: String, icon: String) {
        withAnimation {
            feedbackMessage = message
            feedbackIcon = icon
        }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation { feedbackMessage = nil }
        }
    }
}
