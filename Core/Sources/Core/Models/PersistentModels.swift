import Foundation
import SwiftData

// Persisted models, per spec §9. These are what CloudKit syncs; `RecipeDraft`
// and friends are the pre-save staging area produced by importers.

// `RecipeCourse` and `MealPlanItem` live in MealPlanning/MealPlanTypes.swift
// (Foundation-only, so Core's planning tests can run on Linux).

@Model
public final class Recipe {
    public var id: UUID = UUID()
    public var title: String = ""
    public var summary: String?
    public var sourceURL: URL?
    public var sourceName: String? // "NYT Cooking", "Instagram @handle"
    @Attribute(.externalStorage) public var heroImage: Data? // stored as a CKAsset under CloudKit, not inline
    public var videoURL: URL?
    public var servings: Int = 4
    public var prepMinutes: Int?
    public var cookMinutes: Int?
    public var tags: [String] = []
    // Optional, not `RecipeCourse = .other`: adding a *non-optional*
    // enum-with-default property to an already-existing SwiftData model is
    // a known crash — the lightweight migration doesn't backfill existing
    // rows correctly, and `Recipe.course.getter` hits a
    // `swift_dynamicCastFailure`/SIGABRT the moment a pre-existing recipe
    // (from before this property existed) is read. Confirmed live via a
    // real crash report. A new *optional* property doesn't have this
    // problem — old rows just decode it as nil. `effectiveCourse` below is
    // what call sites actually use.
    public var course: RecipeCourse?
    public var isFavorite: Bool = false
    public var isArchived: Bool = false
    public var timesCooked: Int = 0
    public var lastCookedAt: Date?
    public var createdAt: Date = Date()
    public var importedRaw: Data? // original JSON-LD / export blob, for re-parse

    // A cook's journal, not a discovery signal — separate from
    // `isFavorite` (which drives `MealPlanSuggester`). Both optional, same
    // reasoning as `course` above: genuinely new properties on an
    // already-existing model have to be optional, not non-optional with a
    // default, or SwiftData's lightweight migration crashes reading rows
    // that predate them.
    public var personalNotes: String?
    /// 1...5, or `nil` for not rated.
    public var rating: Int?

    /// `true` for the built-in "Try a sample dinner" recipes. Optional with
    /// no default, exactly like `course`/`rating` above: a new *optional*
    /// attribute is the one kind of addition SwiftData's automatic
    /// lightweight migration handles for existing rows (they read back as
    /// `nil` = "not a sample"). Use `isSampleRecipe` at call sites.
    public var isSample: Bool?

    /// The Library A–Z section the user chose for this recipe: "A"…"Z" or
    /// "#"; `nil` = file automatically from the title (`RecipeGrouping`).
    /// Kept when the title changes, until the user picks "Automatic".
    /// Optional with no default for the same lightweight-migration reason
    /// as `isSample`: existing rows read back as `nil` = automatic.
    public var filingLetter: String?

    /// 2.6.0 tags rework. `tags` above stays the user's own tags (and the
    /// ones an import brought); these three are new, all optional with no
    /// default for the same lightweight-migration / CloudKit reason as
    /// `isSample`, so existing rows read back as `nil` and nothing about
    /// their `tags` changes.
    /// - `autoTags`: `AutoTag` raw values `AutoTagger` worked out from the
    ///   recipe (a cache, recomputed when `autoTagsVersion` is behind
    ///   `AutoTagger.version` or the recipe changes).
    /// - `hiddenAutoTags`: auto tags the user removed from this recipe;
    ///   kept so a recompute never brings them back.
    public var autoTags: [String]?
    public var hiddenAutoTags: [String]?
    public var autoTagsVersion: Int?

    // Optional (rather than a non-optional array with a default), because
    // CloudKit requires every relationship to be optional — see the
    // `cloudKitDatabase` comment in CleaverApp.swift. Call sites read these
    // via `?? []`.
    @Relationship(deleteRule: .cascade, inverse: \Ingredient.recipe)
    public var ingredients: [Ingredient]? = []

    @Relationship(deleteRule: .cascade, inverse: \Step.recipe)
    public var steps: [Step]? = []

    public init(
        id: UUID = UUID(),
        title: String,
        summary: String? = nil,
        sourceURL: URL? = nil,
        sourceName: String? = nil,
        heroImage: Data? = nil,
        videoURL: URL? = nil,
        servings: Int = 4,
        prepMinutes: Int? = nil,
        cookMinutes: Int? = nil,
        tags: [String] = [],
        course: RecipeCourse? = nil,
        isFavorite: Bool = false,
        timesCooked: Int = 0,
        lastCookedAt: Date? = nil,
        createdAt: Date = Date(),
        importedRaw: Data? = nil,
        isSample: Bool? = nil
    ) {
        self.isSample = isSample
        self.id = id
        self.title = title
        self.summary = summary
        self.sourceURL = sourceURL
        self.sourceName = sourceName
        self.heroImage = heroImage
        self.videoURL = videoURL
        self.servings = servings
        self.prepMinutes = prepMinutes
        self.cookMinutes = cookMinutes
        self.tags = tags
        self.course = course
        self.isFavorite = isFavorite
        self.timesCooked = timesCooked
        self.lastCookedAt = lastCookedAt
        self.createdAt = createdAt
        self.importedRaw = importedRaw
    }
}

@Model
public final class Ingredient {
    public var order: Int = 0
    public var originalText: String = ""
    public var quantity: Double?
    public var unit: String? // normalized: "cup", "g", "tbsp"...
    public var item: String = ""
    public var prep: String? // "diced"
    public var note: String?
    public var section: String? // "For the sauce"
    public var aisle: String? // derived
    public var stepIndices: [Int] = [] // which steps use it

    public var recipe: Recipe?

    public init(
        order: Int,
        originalText: String,
        quantity: Double? = nil,
        unit: String? = nil,
        item: String,
        prep: String? = nil,
        note: String? = nil,
        section: String? = nil,
        aisle: String? = nil,
        stepIndices: [Int] = []
    ) {
        self.order = order
        self.originalText = originalText
        self.quantity = quantity
        self.unit = unit
        self.item = item
        self.prep = prep
        self.note = note
        self.section = section
        self.aisle = aisle
        self.stepIndices = stepIndices
    }
}

@Model
public final class Step {
    public var order: Int = 0
    public var text: String = ""
    public var section: String?
    @Attribute(.externalStorage) public var imageData: Data?
    public var timers: [TimerSpec] = []

    public var recipe: Recipe?

    public init(
        order: Int,
        text: String,
        section: String? = nil,
        imageData: Data? = nil,
        timers: [TimerSpec] = []
    ) {
        self.order = order
        self.text = text
        self.section = section
        self.imageData = imageData
        self.timers = timers
    }
}

@Model
public final class ShoppingItem {
    public var item: String = ""
    public var quantity: Double?
    public var unit: String?
    public var aisle: String = "Other"
    public var isChecked: Bool = false
    public var sourceRecipeIDs: [UUID] = []
    public var isManual: Bool = false
    /// 2.3.1: the `ShoppingStore.id` this item is filed under; `nil` = "Any
    /// store". Optional with no default (CloudKit-safe additive migration,
    /// same rule as `Recipe.isSample`): items from before 2.3.1 read back as
    /// `nil`. A plain id rather than a relationship, so deleting a store, or
    /// a store that hasn't synced down yet, just leaves the item under Any
    /// store (`ShoppingStores.sections`).
    public var storeID: UUID?

    public init(
        item: String,
        quantity: Double? = nil,
        unit: String? = nil,
        aisle: String = "Other",
        isChecked: Bool = false,
        sourceRecipeIDs: [UUID] = [],
        isManual: Bool = false,
        storeID: UUID? = nil
    ) {
        self.storeID = storeID
        self.item = item
        self.quantity = quantity
        self.unit = unit
        self.aisle = aisle
        self.isChecked = isChecked
        self.sourceRecipeIDs = sourceRecipeIDs
        self.isManual = isManual
    }
}

/// 2.3.1: a store the user shops at ("Kroger", "Costco"). User-defined
/// and editable; shopping items point at one by `ShoppingItem.storeID`.
/// "Any store" is not a record, it's `storeID == nil`. Every attribute has a
/// default and there are no unique constraints (CloudKit); duplicates by
/// name from two devices are merged by `SyncDeduper`.
@Model
public final class ShoppingStore {
    public var id: UUID = UUID()
    public var name: String = ""
    public var sortOrder: Int = 0
    public var createdAt: Date = Date()

    public init(id: UUID = UUID(), name: String, sortOrder: Int = 0, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
        self.createdAt = createdAt
    }
}

@Model
public final class Pantry {
    public var stapleItems: [String] = []

    public init(stapleItems: [String] = []) {
        self.stapleItems = stapleItems
    }
}

/// One calendar day's meal plan — spec extension: "add a calendar so the
/// user sees the month and can click on a day and add a main dish, sides,
/// desserts, soups, appetizers." `date` is normalized to the start of day
/// (`Calendar.current.startOfDay`) so a given day has at most one
/// `MealPlanDay`; `MealPlanDayView` finds-or-creates by that normalized
/// date rather than this model enforcing uniqueness itself.
@Model
public final class MealPlanDay {
    public var date: Date = Date()
    public var items: [MealPlanItem] = []

    public init(date: Date, items: [MealPlanItem] = []) {
        self.date = date
        self.items = items
    }
}

extension Recipe {
    /// `course` is optional at the storage layer (see its declaration
    /// above); everywhere else just wants "what course is this, defaulting
    /// to other" — this is that.
    public var effectiveCourse: RecipeCourse { course ?? .other }

    /// `true` for the built-in sample-dinner recipes (see `SampleDinner`).
    public var isSampleRecipe: Bool { isSample == true }

    /// The Library section this recipe files under: its override if set,
    /// otherwise the automatic letter for its current title.
    public var effectiveFilingLetter: String {
        RecipeGrouping.sectionLetter(for: title, filingLetter: filingLetter)
    }

    /// `true` when the user has picked a section by hand.
    public var hasFilingOverride: Bool { RecipeGrouping.normalizedFilingLetter(filingLetter) != nil }

    /// Sets (normalized) or clears (`nil`) the filing override.
    public func setFilingLetter(_ letter: String?) {
        filingLetter = RecipeGrouping.normalizedFilingLetter(letter)
    }

    /// Builds a persisted `Recipe` (with its `Ingredient`/`Step` children)
    /// from an import draft. Caller is responsible for inserting it into a
    /// `ModelContext`.
    public convenience init(draft: RecipeDraft) {
        self.init(
            title: draft.title,
            summary: draft.summary,
            sourceURL: draft.sourceURL,
            sourceName: draft.sourceName,
            heroImage: draft.heroImageData,
            videoURL: draft.videoURL,
            servings: draft.servings ?? 4,
            prepMinutes: draft.prepMinutes,
            cookMinutes: draft.cookMinutes,
            tags: TagNormalizer.normalize(draft.tags),
            course: CourseClassifier.course(forTitle: draft.title),
            importedRaw: draft.importedRaw
        )
        self.filingLetter = RecipeGrouping.normalizedFilingLetter(draft.filingLetter)
        // 2.6.0: the site's own cuisine ("Italian") is kept as a tag, like
        // its keywords, and auto tags are worked out from the draft now so
        // a new recipe shows them straight away.
        if let cuisine = draft.cuisine {
            self.tags = TagNormalizer.normalize(self.tags + [cuisine])
        }
        self.setAutoTags(AutoTagger.tags(for: draft.autoTagInput(course: self.course?.rawValue, tags: self.tags)))
        if let hidden = draft.hiddenAutoTags, !hidden.isEmpty {
            self.hiddenAutoTags = hidden
        }
        if let notes = draft.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            self.personalNotes = notes
        }
        self.ingredients = draft.ingredients.map { ingredientDraft in
            Ingredient(
                order: ingredientDraft.order,
                originalText: ingredientDraft.originalText,
                quantity: ingredientDraft.quantity,
                unit: ingredientDraft.unit,
                item: ingredientDraft.item,
                prep: ingredientDraft.prep,
                note: ingredientDraft.note,
                section: ingredientDraft.section,
                aisle: AisleCategorizer.aisle(forItem: ingredientDraft.item)
            )
        }
        self.steps = draft.steps.map { stepDraft in
            Step(
                order: stepDraft.order,
                text: stepDraft.text,
                section: stepDraft.section,
                timers: stepDraft.timers
            )
        }
    }
}
