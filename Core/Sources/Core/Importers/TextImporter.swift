import Foundation

/// Structures unstructured text into a `RecipeDraft` via the LLM fallback.
/// This is the shared endpoint for every import path that isn't JSON-LD:
/// pasted text, Apple Notes, Instagram/TikTok captions, and Vision-OCR'd
/// photos (the app performs the on-device OCR with the Vision framework and
/// hands the resulting text here — Core has no UIKit/Vision dependency).
public struct TextImporter: Sendable {
    private let extractor: LLMRecipeExtractor

    public init(extractor: LLMRecipeExtractor) {
        self.extractor = extractor
    }

    public func importText(_ text: String, sourceURL: URL? = nil, sourceName: String? = nil) async throws -> RecipeDraft {
        var draft = try await extractor.extractRecipe(fromText: text)
        if draft.sourceURL == nil { draft.sourceURL = sourceURL }
        if draft.sourceName == nil { draft.sourceName = sourceName }
        return draft
    }
}
