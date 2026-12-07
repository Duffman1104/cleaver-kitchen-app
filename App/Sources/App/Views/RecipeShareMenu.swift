import Core
import SwiftUI
import UIKit

/// Share a recipe as plain text (plus its photo when there is one) through
/// the system share sheet. Used from the recipe detail toolbar and the
/// Library context menu so sharing is obvious in both places. Messages
/// and Mail are offered by the share sheet itself, so they aren't listed
/// separately here.
struct RecipeShareMenu: View {
    let recipe: Recipe
    var accessibilityIdentifier: String = "recipe-share"

    var body: some View {
        Button {
            RecipeShareComposer.presentShareSheet(for: recipe)
        } label: {
            Label("Share", systemImage: "square.and.arrow.up")
        }
        .accessibilityIdentifier(accessibilityIdentifier)
    }
}

/// The Share button, also used directly in a Library context menu.
struct RecipeShareActions: View {
    let recipe: Recipe

    var body: some View {
        Button {
            RecipeShareComposer.presentShareSheet(for: recipe)
        } label: {
            Label("Share", systemImage: "square.and.arrow.up")
        }
        .accessibilityIdentifier("recipe-share-sheet")
    }
}

/// Builds the share payload and presents the system share sheet from the
/// front-most view controller (same pattern as `SharePresenter`).
@MainActor
enum RecipeShareComposer {
    static func presentShareSheet(for recipe: Recipe) {
        SharePresenter.presentShareSheet(items: activityItems(for: recipe))
    }

    static func shareText(for recipe: Recipe) -> String {
        RecipeShareText.plainText(for: recipe, labels: .localized)
    }

    static func activityItems(for recipe: Recipe) -> [Any] {
        var items: [Any] = [shareText(for: recipe)]
        if let data = recipe.heroImage, let image = UIImage(data: data) {
            items.insert(image, at: 0)
        }
        return items
    }
}
