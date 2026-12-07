import Foundation

/// Imports a `.melarecipes` export (a zip of JSON files). Scaffolded per the
/// architecture diagram in spec §8; scheduled for v1.1 (spec §12 Phase 4).
/// Not implemented yet — same zip-reading dependency note as
/// `PaprikaImporter`.
public struct MelaImporter: RecipeImporter {
    public init() {}

    public func `import`(from data: Data, sourceURL: URL?) throws -> [RecipeDraft] {
        throw ImportError.unsupportedFormat
    }
}
