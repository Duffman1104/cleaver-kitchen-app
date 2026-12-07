import Foundation

/// Everything an importer extracted from a source, before the user reviews it
/// in the Import Preview screen and it becomes a persisted `Recipe`.
///
/// Kept as plain value types (rather than SwiftData `@Model` instances) so
/// importers, the ingredient parser, and the timer extractor are all
/// testable without a `ModelContext`, and so a rejected/edited import never
/// touches the store.
public struct RecipeDraft: Codable, Hashable, Sendable {
    public var title: String
    public var summary: String?
    public var sourceURL: URL?
    public var sourceName: String?
    public var heroImageURL: URL?
    /// Downloaded bytes for `heroImageURL`, fetched by the app layer after
    /// import (Core does no networking) so the preview and the saved
    /// `Recipe` can both show a real thumbnail instead of just a link.
    public var heroImageData: Data? = nil
    public var videoURL: URL?
    public var servings: Int?
    public var prepMinutes: Int?
    public var cookMinutes: Int?
    public var totalMinutes: Int?
    public var cuisine: String?
    public var tags: [String]
    public var ingredients: [IngredientDraft]
    public var steps: [StepDraft]
    /// Text that came with the source but isn't an ingredient or a step
    /// (intro, tips, credits). Saved as the recipe's notes.
    public var notes: String?
    /// Things the Review Import screen should flag ("no steps were found…").
    /// Not persisted on the saved recipe.
    public var reviewNotices: [String]?
    /// Other photo URLs the source offered (ranked, `heroImageURL` first),
    /// tried in order if the first isn't a usable image.
    public var imageCandidates: [URL]?

    /// Original JSON-LD / export payload, retained for re-parsing later.
    public var importedRaw: Data?

    /// Library A–Z section the user picked on the Review Import screen
    /// ("A"…"Z" / "#"); `nil` = file automatically from the title.
    public var filingLetter: String? = nil

    /// 2.6.0: auto tags (`AutoTag` raw values) the user hid on the Review
    /// Import screen; carried over to `Recipe.hiddenAutoTags`.
    public var hiddenAutoTags: [String]? = nil

    public init(
        title: String,
        summary: String? = nil,
        sourceURL: URL? = nil,
        sourceName: String? = nil,
        heroImageURL: URL? = nil,
        videoURL: URL? = nil,
        servings: Int? = nil,
        prepMinutes: Int? = nil,
        cookMinutes: Int? = nil,
        totalMinutes: Int? = nil,
        cuisine: String? = nil,
        tags: [String] = [],
        ingredients: [IngredientDraft] = [],
        steps: [StepDraft] = [],
        notes: String? = nil,
        reviewNotices: [String]? = nil,
        importedRaw: Data? = nil,
        imageCandidates: [URL]? = nil
    ) {
        self.title = title
        self.summary = summary
        self.sourceURL = sourceURL
        self.sourceName = sourceName
        self.heroImageURL = heroImageURL
        self.videoURL = videoURL
        self.servings = servings
        self.prepMinutes = prepMinutes
        self.cookMinutes = cookMinutes
        self.totalMinutes = totalMinutes
        self.cuisine = cuisine
        self.tags = tags
        self.ingredients = ingredients
        self.steps = steps
        self.notes = notes
        self.reviewNotices = reviewNotices
        self.imageCandidates = imageCandidates
        self.importedRaw = importedRaw
    }
}

public struct IngredientDraft: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var order: Int
    public var originalText: String
    public var quantity: Double?
    public var unit: String?
    public var item: String
    public var prep: String?
    public var note: String?
    public var section: String?
    public var confidence: Double

    public init(
        id: UUID = UUID(),
        order: Int,
        originalText: String,
        quantity: Double? = nil,
        unit: String? = nil,
        item: String,
        prep: String? = nil,
        note: String? = nil,
        section: String? = nil,
        confidence: Double = 1.0
    ) {
        self.id = id
        self.order = order
        self.originalText = originalText
        self.quantity = quantity
        self.unit = unit
        self.item = item
        self.prep = prep
        self.note = note
        self.section = section
        self.confidence = confidence
    }

    /// Below this, the app should route the line through the LLM fallback
    /// extractor rather than trust the deterministic parse.
    public static let confidenceThreshold = 0.5

    public var needsFallback: Bool { confidence < Self.confidenceThreshold }
}

public struct StepDraft: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var order: Int
    public var text: String
    public var section: String?
    public var imageURL: URL?
    public var timers: [TimerSpec]

    public init(
        id: UUID = UUID(),
        order: Int,
        text: String,
        section: String? = nil,
        imageURL: URL? = nil,
        timers: [TimerSpec] = []
    ) {
        self.id = id
        self.order = order
        self.text = text
        self.section = section
        self.imageURL = imageURL
        self.timers = timers
    }
}
