import Foundation

public enum ImportError: Error, Equatable, Sendable {
    case noRecipeFound
    case malformedData(String)
    case unsupportedFormat
}

/// A source Cleaver can turn into a `RecipeDraft`. Concrete importers: JSON-LD
/// (§5.1 "From a URL"), Paprika/Mela/AnyList exports, plain text/OCR via the
/// LLM extractor, and Instagram/TikTok captions.
public protocol RecipeImporter: Sendable {
    /// Attempts to produce one or more drafts (an export file can contain many
    /// recipes) from raw source data.
    func `import`(from data: Data, sourceURL: URL?) throws -> [RecipeDraft]
}

/// Importers that need an LLM fallback (photo OCR, captions, unstructured
/// text, or a page with no JSON-LD) call out to this rather than embedding a
/// network client directly, so Core stays testable and provider-agnostic.
/// The app target supplies a concrete implementation backed by the Supabase
/// `/extract` edge function described in the spec's architecture section.
public protocol LLMRecipeExtractor: Sendable {
    func extractRecipe(fromText text: String) async throws -> RecipeDraft
}
