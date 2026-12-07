import Foundation

/// Turns saved `Recipe`s into a single portable JSON file — the answer to
/// "what if I switch phones" or "I just want a backup" without depending on
/// CloudKit sync being finished (see `CleaverApp.swift`'s `cloudKitDatabase`
/// comment). Deliberately Cleaver's own format rather than Paprika's or
/// Mela's export shape: this reads back out exactly what's in the app
/// (personal notes, rating, tags) that those third-party formats have no
/// slot for.
public enum RecipeExporter {
    /// CK-11: photos are included by default (the file can get large — a few
    /// hundred KB per photo — which is why it's built only when the user
    /// taps Export, not on every Settings redraw).
    public static func document(for recipes: [Recipe], includePhotos: Bool = true) -> RecipeExportDocument {
        RecipeExportDocument(
            exportedAt: Date(),
            recipes: recipes.map { export($0, includePhotos: includePhotos) },
            formatVersion: RecipeExportDocument.currentFormatVersion
        )
    }

    public static func jsonData(for recipes: [Recipe], includePhotos: Bool = true) throws -> Data {
        try RecipeExportDocument.encoder().encode(document(for: recipes, includePhotos: includePhotos))
    }

    private static func export(_ recipe: Recipe, includePhotos: Bool) -> RecipeExport {
        RecipeExport(
            id: recipe.id,
            title: recipe.title,
            summary: recipe.summary,
            sourceURL: recipe.sourceURL,
            sourceName: recipe.sourceName,
            videoURL: recipe.videoURL,
            servings: recipe.servings,
            prepMinutes: recipe.prepMinutes,
            cookMinutes: recipe.cookMinutes,
            tags: recipe.tags,
            course: recipe.course?.rawValue,
            isFavorite: recipe.isFavorite,
            timesCooked: recipe.timesCooked,
            rating: recipe.rating,
            personalNotes: recipe.personalNotes,
            filingLetter: recipe.filingLetter,
            ingredients: (recipe.ingredients ?? []).sorted(by: { $0.order < $1.order }).map { ingredient in
                RecipeExportIngredient(
                    originalText: ingredient.originalText,
                    quantity: ingredient.quantity,
                    unit: ingredient.unit,
                    item: ingredient.item,
                    prep: ingredient.prep,
                    note: ingredient.note,
                    section: ingredient.section
                )
            },
            steps: (recipe.steps ?? []).sorted(by: { $0.order < $1.order }).map { step in
                RecipeExportStep(text: step.text, section: step.section)
            },
            heroImage: includePhotos ? recipe.heroImage : nil
        )
    }
}
