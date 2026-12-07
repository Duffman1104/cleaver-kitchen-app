import Foundation

// Foundation-only meal-plan value types so planning logic and custom-entry
// rules can be unit-tested on Linux. `MealPlanDay` (the SwiftData model
// that stores `[MealPlanItem]`) stays in PersistentModels.swift.

/// What slot in a meal a recipe fills — drives `MealPlanSuggester`'s
/// grouping, the sections on a `MealPlanDay`, and the filter chips on
/// `LibraryView`. Defaults to `.other`; `CourseClassifier` auto-guesses it
/// from a recipe's title at import time so tagging by hand is the
/// exception, not the rule — `RecipeDetailView` and `LibraryView`'s
/// per-card "Set Course" menu both still let the user correct it. Cases
/// are declared in natural meal order, since that's also the order they're
/// displayed in throughout the app (`allCases` follows declaration order).
public enum RecipeCourse: String, Codable, CaseIterable, Sendable, Identifiable {
    case appetizer
    case soup
    case salad
    case main
    case side
    case dessert
    case other

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .appetizer: "Appetizer"
        case .soup: "Soup"
        case .salad: "Salad"
        case .main: "Main"
        case .side: "Side"
        case .dessert: "Dessert"
        case .other: "Other"
        }
    }
}

/// One entry on a day's meal plan (`MealPlanDay.items`): either a recipe
/// assigned to a course, or a free-text custom meal ("Pizza", "Taco
/// Tuesday") with no recipe. A plain `Codable` value type rather than a
/// `@Relationship` — mirrors `Step.timers: [TimerSpec]`, which already
/// proves an array of a small Codable struct works fine as a SwiftData
/// attribute. Deliberately not how `Recipe.course` stores its enum: that
/// one is a native per-row column, which is what made adding it to an
/// *already-existing* model with existing rows crash (see the comment on
/// `Recipe.course`).
///
/// Custom entries add optional `customTitle` / `note` and make
/// `recipeID` optional. That is *not* a SwiftData schema change —
/// `MealPlanDay.items` is still the same Codable array attribute — so
/// existing plans keep working: a previously encoded item has a present
/// `recipeID` and simply decodes the new keys as nil. New properties stay
/// optional so an older payload never fails to decode (CloudKit-safe;
/// see `CustomMealPlan` for display / uniqueness helpers).
public struct MealPlanItem: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    /// The planned recipe, if this item is tied to one. `nil` for a
    /// free-text entry the user added without choosing a recipe.
    public var recipeID: UUID?
    public var course: RecipeCourse
    /// Title of a custom entry. Ignored for display when a linked recipe
    /// still resolves; kept as a fallback if that recipe is later deleted.
    public var customTitle: String?
    /// Optional note on a custom entry (or a leftover after linking).
    public var note: String?

    public init(id: UUID = UUID(), recipeID: UUID, course: RecipeCourse) {
        self.id = id
        self.recipeID = recipeID
        self.course = course
        self.customTitle = nil
        self.note = nil
    }

    public init(id: UUID = UUID(), recipeID: UUID? = nil, course: RecipeCourse, customTitle: String? = nil, note: String? = nil) {
        self.id = id
        self.recipeID = recipeID
        self.course = course
        self.customTitle = customTitle
        self.note = note
    }

    /// `true` when this item has no linked recipe.
    public var isCustom: Bool { recipeID == nil }

    /// A new item with the same recipe / title / note / course (used when
    /// copying a day or moving an entry).
    public func copying(id: UUID = UUID()) -> MealPlanItem {
        MealPlanItem(id: id, recipeID: recipeID, course: course, customTitle: customTitle, note: note)
    }

    enum CodingKeys: String, CodingKey {
        case id, recipeID, course, customTitle, note
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        recipeID = try container.decodeIfPresent(UUID.self, forKey: .recipeID)
        course = try container.decode(RecipeCourse.self, forKey: .course)
        customTitle = try container.decodeIfPresent(String.self, forKey: .customTitle)
        note = try container.decodeIfPresent(String.self, forKey: .note)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(recipeID, forKey: .recipeID)
        try container.encode(course, forKey: .course)
        try container.encodeIfPresent(customTitle, forKey: .customTitle)
        try container.encodeIfPresent(note, forKey: .note)
    }
}
