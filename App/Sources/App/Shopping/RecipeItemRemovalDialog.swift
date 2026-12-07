import Core
import SwiftData
import SwiftUI

/// 2.3.1: the choice shown whenever recipe items come off the shopping list
/// (Recipe ▸ Remove from Shopping List, Shopping List ▸ Remove Recipe
/// Items…). The first option is the default and protects what the user
/// added by hand or filed under a store (`RecipeItemRemoval`).
struct RecipeItemRemovalDialog: ViewModifier {
    @Binding var isPresented: Bool
    let target: RecipeItemRemoval.Target
    let items: [ShoppingItem]
    var onDone: (RecipeItemRemoval.Result) -> Void = { _ in }
    @Environment(\.modelContext) private var modelContext

    static var keepTitle: String { String(localized: "Remove recipe items only, keep my store items") }
    static var allTitle: String { String(localized: "Remove all items from this recipe") }
    static var allTitlePlural: String { String(localized: "Remove all items from these recipes") }

    private var isSingleRecipe: Bool {
        if case .recipes(let ids) = target { return ids.count == 1 }
        return false
    }

    func body(content: Content) -> some View {
        content.confirmationDialog(
            isSingleRecipe ? "Remove this recipe's items?" : "Remove recipe items?",
            isPresented: $isPresented,
            titleVisibility: .visible
        ) {
            Button(Self.keepTitle) { run(.keepMyItems) }
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("remove-recipe-items-keep")
            Button(isSingleRecipe ? Self.allTitle : Self.allTitlePlural, role: .destructive) { run(.removeAll) }
                .accessibilityIdentifier("remove-recipe-items-all")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(message)
        }
    }

    private var message: String {
        let keep = RecipeItemRemoval.plan(items: items, target: target, mode: .keepMyItems)
        let all = RecipeItemRemoval.plan(items: items, target: target, mode: .removeAll)
        let deleting = all.delete.count
        var parts = [isSingleRecipe
            ? String(localized: "\(deleting) items from this recipe.", comment: "Shopping list removal summary; plural on the count")
            : String(localized: "\(deleting) items from recipes.", comment: "Shopping list removal summary; plural on the count")]
        let protected = keep.protected.count
        if protected > 0 {
            parts.append(String(localized: "\(protected) items you added yourself or put in a store will stay unless you remove all.", comment: "Plural on the count"))
        }
        let shared = all.unlink.count
        if shared > 0 {
            parts.append(String(localized: "\(shared) items also needed by another recipe will stay either way.", comment: "Plural on the count"))
        }
        return parts.joined(separator: " ")
    }

    private func run(_ mode: RecipeItemRemoval.Mode) {
        if let result = try? RecipeItemRemoval.apply(target: target, mode: mode, in: modelContext) {
            onDone(result)
        }
    }
}

extension View {
    func recipeItemRemovalDialog(
        isPresented: Binding<Bool>,
        target: RecipeItemRemoval.Target,
        items: [ShoppingItem],
        onDone: @escaping (RecipeItemRemoval.Result) -> Void = { _ in }
    ) -> some View {
        modifier(RecipeItemRemovalDialog(isPresented: isPresented, target: target, items: items, onDone: onDone))
    }
}
