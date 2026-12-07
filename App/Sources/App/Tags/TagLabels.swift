import Core
import SwiftUI

// 2.6.0 tags rework: display names for Core's auto tags (Core keeps them
// in English, see Shared/CoreLabels+Localized.swift), and the shared
// "Show auto tags" setting.

enum TagSettings {
    /// Settings / Manage Tags toggle. On by default.
    static let showAutoTagsKey = "showAutoTags"
}

extension AutoTag {
    var localizedLabel: String {
        switch self {
        case .breakfast: String(localized: "Breakfast", comment: "Auto tag")
        case .snack: String(localized: "Snack", comment: "Auto tag")
        case .drink: String(localized: "Drink", comment: "Auto tag")
        case .bread: String(localized: "Bread", comment: "Auto tag")
        case .italian: String(localized: "Italian", comment: "Auto tag: cuisine")
        case .mexican: String(localized: "Mexican", comment: "Auto tag: cuisine")
        case .chinese: String(localized: "Chinese", comment: "Auto tag: cuisine")
        case .japanese: String(localized: "Japanese", comment: "Auto tag: cuisine")
        case .korean: String(localized: "Korean", comment: "Auto tag: cuisine")
        case .thai: String(localized: "Thai", comment: "Auto tag: cuisine")
        case .vietnamese: String(localized: "Vietnamese", comment: "Auto tag: cuisine")
        case .indian: String(localized: "Indian", comment: "Auto tag: cuisine")
        case .french: String(localized: "French", comment: "Auto tag: cuisine")
        case .mediterranean: String(localized: "Mediterranean", comment: "Auto tag: cuisine")
        case .middleEastern: String(localized: "Middle Eastern", comment: "Auto tag: cuisine")
        case .cajun: String(localized: "Cajun & Creole", comment: "Auto tag: cuisine")
        case .chicken: String(localized: "Chicken", comment: "Auto tag: main protein")
        case .beef: String(localized: "Beef", comment: "Auto tag: main protein")
        case .pork: String(localized: "Pork", comment: "Auto tag: main protein")
        case .turkey: String(localized: "Turkey", comment: "Auto tag: main protein (the bird)")
        case .lamb: String(localized: "Lamb", comment: "Auto tag: main protein")
        case .seafood: String(localized: "Seafood", comment: "Auto tag: main protein")
        case .vegetarian: String(localized: "Vegetarian", comment: "Auto tag: diet")
        case .vegan: String(localized: "Vegan", comment: "Auto tag: diet")
        case .quick: String(localized: "Quick", comment: "Auto tag: 30 minutes or less")
        case .slowCooker: String(localized: "Slow Cooker", comment: "Auto tag: cooking method")
        case .pressureCooker: String(localized: "Instant Pot", comment: "Auto tag: pressure cooker")
        case .airFryer: String(localized: "Air Fryer", comment: "Auto tag: cooking method")
        case .grill: String(localized: "Grill", comment: "Auto tag: cooking method")
        case .onePot: String(localized: "One Pot", comment: "Auto tag: cooking method")
        case .sheetPan: String(localized: "Sheet Pan", comment: "Auto tag: cooking method")
        case .holiday: String(localized: "Holiday", comment: "Auto tag: occasion")
        }
    }
}

extension AutoTagGroup {
    var localizedLabel: String {
        switch self {
        case .meal: String(localized: "Meal", comment: "Tag group")
        case .cuisine: String(localized: "Cuisine", comment: "Tag group")
        case .protein: String(localized: "Main Protein", comment: "Tag group")
        case .diet: String(localized: "Diet", comment: "Tag group")
        case .time: String(localized: "Time", comment: "Tag group")
        case .method: String(localized: "Method", comment: "Tag group")
        case .occasion: String(localized: "Occasion", comment: "Tag group")
        }
    }

    var systemImage: String {
        switch self {
        case .meal: "sun.horizon"
        case .cuisine: "globe.americas"
        case .protein: "fork.knife"
        case .diet: "leaf"
        case .time: "timer"
        case .method: "frying.pan"
        case .occasion: "gift"
        }
    }
}

extension Recipe {
    /// Auto tags shown on the recipe screen: visible ones the user's own
    /// tags don't already say.
    var displayedAutoTags: [AutoTag] {
        TagEditing.displayedAutoTags(visibleAutoTags, userTags: tags, label: \.localizedLabel)
    }

    /// Every name this recipe can be found by in the Library (its own tags
    /// plus, when shown, its auto tags), for search.
    func searchableTagNames(includeAuto: Bool) -> [String] {
        tags + (includeAuto ? visibleAutoTags.map(\.localizedLabel) : [])
    }

    func taggedRecipe(includeAuto: Bool) -> TaggedRecipe<UUID> {
        TaggedRecipe(id: id, userTags: tags, autoTags: includeAuto ? visibleAutoTags : [])
    }
}

/// A tag capsule. User tags are a solid tint; auto tags carry a sparkle
/// and a dashed outline so they read as "Cleaver added this".
struct TagCapsule: View {
    let name: String
    var isAuto = false
    var isSelected = false
    var count: Int?
    var isDimmed = false

    var body: some View {
        HStack(spacing: 4) {
            if isAuto {
                Image(systemName: "sparkles")
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }
            Text(name)
                .lineLimit(1)
            if let count {
                Text("\(count)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(isSelected ? AnyShapeStyle(.white.opacity(0.25)) : AnyShapeStyle(.quaternary), in: Capsule())
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .foregroundStyle(isSelected ? AnyShapeStyle(.white) : (isAuto ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.primary)))
        .background {
            if isSelected {
                Capsule().fill(Color.accentColor)
            } else if isAuto {
                Capsule().fill(Color.accentColor.opacity(0.08))
                    .overlay(Capsule().strokeBorder(Color.accentColor.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
            } else {
                Capsule().fill(.thinMaterial)
            }
        }
        .opacity(isDimmed ? 0.45 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var accessibilityText: String {
        var text = isAuto ? String(localized: "\(name), auto tag") : name
        if let count { text += ", " + String(localized: "\(count) recipes", comment: "Plural on the count") }
        return text
    }
}
