import AppIntents
import Core
import SwiftData

/// The Siri/Shortcuts-facing stand-in for `Recipe`, same reasoning as
/// `MealPlanCandidate` in Core: App Intents need a lightweight, codable
/// value they can enumerate and pass around, not the SwiftData model
/// itself. Queries go through `SharedModelContainer` directly rather than
/// any running app's `ModelContext` — an intent can run (e.g. from the
/// Shortcuts app, or Siri) without Cleaver having been launched at all.
struct RecipeEntity: AppEntity {
    let id: UUID
    let title: String

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Recipe"
    static let defaultQuery = RecipeEntityQuery()

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)")
    }
}

struct RecipeEntityQuery: EntityQuery {
    func entities(for identifiers: [RecipeEntity.ID]) async throws -> [RecipeEntity] {
        let context = ModelContext(SharedModelContainer.shared)
        let all = try context.fetch(FetchDescriptor<Recipe>())
        return all.filter { identifiers.contains($0.id) }.map { RecipeEntity(id: $0.id, title: $0.title) }
    }

    func suggestedEntities() async throws -> [RecipeEntity] {
        let context = ModelContext(SharedModelContainer.shared)
        let descriptor = FetchDescriptor<Recipe>(sortBy: [SortDescriptor(\.title)])
        let all = try context.fetch(descriptor)
        return all.filter { !$0.isArchived }.prefix(20).map { RecipeEntity(id: $0.id, title: $0.title) }
    }
}
