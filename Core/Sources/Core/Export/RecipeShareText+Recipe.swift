import Foundation
import SwiftData // Linux Core tests skip files that import SwiftData

extension RecipeShareText {
    /// Renders a saved recipe: ingredients and steps in order, grouped by
    /// section, using each ingredient's original text (falling back to its
    /// parsed parts when that's blank). Personal notes, tags, and ratings
    /// stay off the share — those are private to the cook.
    public static func plainText(for recipe: Recipe, labels: Labels = .english) -> String {
        let ingredients = (recipe.ingredients ?? []).sorted(by: { $0.order < $1.order })
        let steps = (recipe.steps ?? []).sorted(by: { $0.order < $1.order })
        return plainText(
            title: recipe.title,
            summary: recipe.summary,
            servings: recipe.servings,
            prepMinutes: recipe.prepMinutes,
            cookMinutes: recipe.cookMinutes,
            ingredientSections: groupedLines(ingredients, section: \.section, line: ingredientLine),
            stepSections: groupedLines(steps, section: \.section, line: { $0.text }),
            sourceName: recipe.sourceName,
            sourceURL: recipe.sourceURL,
            labels: labels
        )
    }

    private static func ingredientLine(_ ingredient: Ingredient) -> String {
        ingredientLine(
            originalText: ingredient.originalText,
            quantity: ingredient.quantity,
            unit: ingredient.unit,
            item: ingredient.item,
            prep: ingredient.prep
        )
    }
}
