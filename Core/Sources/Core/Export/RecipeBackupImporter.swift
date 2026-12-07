import Foundation

/// Restores `Recipe`s from a JSON file written by `RecipeExporter` — the
/// undo for "I deleted my recipes" or "I reinstalled the app." Unlike the
/// `RecipeImporter` conformers (JSON-LD, Paprika, OCR text...), this
/// deliberately skips `RecipeDraft`/`ImportPreviewView`: the data already
/// came from this exact app, there's nothing to reconcile, and reviewing
/// dozens of recipes one at a time to restore a backup would defeat the
/// point of restoring one.
public enum RecipeBackupImporter {
    public struct Result {
        public var imported: [Recipe]
        public var skippedDuplicateTitles: [String]
    }

    /// `existingRecipes` is only used to skip anything already present
    /// (matched by title + source URL) so restoring the same backup twice
    /// doesn't duplicate the whole library.
    public static func recipes(fromJSON data: Data, existing existingRecipes: [Recipe] = []) throws -> Result {
        let decoder = RecipeExportDocument.decoder()
        let document: RecipeExportDocument
        do {
            document = try decoder.decode(RecipeExportDocument.self, from: data)
        } catch {
            throw ImportError.malformedData("This doesn't look like a Cleaver Kitchen backup file.")
        }

        let existingKeys = Set(existingRecipes.map { dedupeKey(title: $0.title, sourceURL: $0.sourceURL) })
        var imported: [Recipe] = []
        var skippedDuplicateTitles: [String] = []

        for export in document.recipes {
            if existingKeys.contains(dedupeKey(title: export.title, sourceURL: export.sourceURL)) {
                skippedDuplicateTitles.append(export.title)
            } else {
                imported.append(recipe(from: export))
            }
        }

        return Result(imported: imported, skippedDuplicateTitles: skippedDuplicateTitles)
    }

    private static func dedupeKey(title: String, sourceURL: URL?) -> String {
        "\(title.lowercased())|\(sourceURL?.absoluteString ?? "")"
    }

    private static func recipe(from export: RecipeExport) -> Recipe {
        let recipe = Recipe(
            id: export.id ?? UUID(),
            title: export.title,
            summary: export.summary,
            sourceURL: export.sourceURL,
            sourceName: export.sourceName,
            videoURL: export.videoURL,
            servings: export.servings,
            prepMinutes: export.prepMinutes,
            cookMinutes: export.cookMinutes,
            tags: TagNormalizer.normalize(export.tags),
            // 2.4.0 (3.3): a backup without a course gets the same title guess as an import.
            course: export.course.flatMap(RecipeCourse.init(rawValue:)) ?? CourseClassifier.course(forTitle: export.title),
            isFavorite: export.isFavorite,
            timesCooked: export.timesCooked
        )
        recipe.rating = export.rating
        recipe.personalNotes = export.personalNotes
        recipe.setFilingLetter(export.filingLetter)
        recipe.ingredients = export.ingredients.enumerated().map { index, ingredient in
            Ingredient(
                order: index,
                originalText: ingredient.originalText,
                quantity: ingredient.quantity,
                unit: ingredient.unit,
                item: ingredient.item,
                prep: ingredient.prep,
                note: ingredient.note,
                section: ingredient.section,
                aisle: AisleCategorizer.aisle(forItem: ingredient.item)
            )
        }
        // Timers aren't in the backup; restore them from the step text, as
        // an import would (restored recipes used to come back with no timer
        // chips at all).
        let timers = TimerExtractor()
        recipe.steps = export.steps.enumerated().map { index, step in
            Step(order: index, text: step.text, section: step.section, timers: timers.extractTimers(from: step.text))
        }
        // CK-11: the photo, when the backup has one.
        recipe.heroImage = export.heroImage
        return recipe
    }
}
