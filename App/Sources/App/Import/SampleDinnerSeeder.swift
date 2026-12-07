import Core
import Foundation
import SwiftData

/// App-side half of "Try a sample dinner": prepares the bundled dish photos
/// (cropped to the 4:3 tile like any imported photo) and hands them to
/// `SampleDinner.seed`, which is idempotent.
@MainActor
enum SampleDinnerSeeder {
    /// Returns the two sample recipes (main first), or `nil` if saving failed.
    static func addSampleDinner(in context: ModelContext) async -> [Recipe]? {
        await addSampleMenu(.dinner, in: context)
    }

    /// Adds the menu's missing dishes (with their bundled illustrations) and
    /// returns all of the menu's recipes, or `nil` if saving failed or a dish
    /// is missing afterwards.
    static func addSampleMenu(_ menu: SampleDinner.Menu, in context: ModelContext) async -> [Recipe]? {
        let existing = (try? SampleDinner.samples(in: context)) ?? []
        let missing = menu.dishes.filter { dish in
            !existing.contains { SampleDinner.isCopy($0, of: dish) }
        }
        let photos = await photos(for: missing)
        guard let made = try? SampleDinner.seed(menu, in: context, photos: photos, language: L10n.isSpanish ? .spanish : .english), made.count == menu.dishes.count else { return nil }
        return made
    }

    /// Sample recipes saved by an earlier build carry the old photo; give them
    /// the bundled illustration (no-op when there are no samples).
    static func refreshExistingSamplePhotos(in context: ModelContext) async {
        guard let existing = try? SampleDinner.samples(in: context), !existing.isEmpty else { return }
        let photos = await photos(for: SampleDinner.allDishes.filter { dish in existing.contains { SampleDinner.isCopy($0, of: dish) } })
        _ = try? SampleDinner.refreshPhotos(in: context, photos: photos)
    }

    private static func photos(for dishes: [SampleDinner.Dish]) async -> [String: Data] {
        var photos: [String: Data] = [:]
        for dish in dishes {
            guard let url = Bundle.main.url(forResource: SampleDinner.photoResourceName(for: dish), withExtension: "jpg"),
                  let raw = try? Data(contentsOf: url)
            else { continue }
            // Best effort: no photo just means a tile without one.
            photos[dish.key] = await Task.detached { RecipeImageProcessor.process(raw, enforceMinimumSize: false) }.value ?? raw
        }
        return photos
    }
}
