import Foundation

/// Imports a `.paprikarecipes` export: a zip archive containing one
/// gzip-compressed JSON file per recipe. Format is community-documented
/// (undocumented officially by Paprika) — see spec §5.1.
///
/// Scaffolded per the architecture diagram in spec §8; scheduled for v1.1
/// (spec §12 Phase 4, "fast win for switchers"). Not implemented yet: needs
/// a zip reader and gzip inflate, which are worth pulling in as a real
/// dependency (e.g. ZIPFoundation) rather than hand-rolling here.
public struct PaprikaImporter: RecipeImporter {
    public init() {}

    public func `import`(from data: Data, sourceURL: URL?) throws -> [RecipeDraft] {
        throw ImportError.unsupportedFormat
    }
}
