import Foundation
import SwiftData

// 2.6.0 tags rework: the `Recipe` side of `AutoTagger` / `TagBrowser`.
// (Imports SwiftData so the Linux test shadow leaves it out; the logic it
// calls is all in Core/Tags and tested there.)

extension Recipe {
    /// What `AutoTagger` reads for this recipe.
    public var autoTagInput: AutoTagInput {
        AutoTagInput(
            title: title,
            summary: summary,
            ingredients: (ingredients ?? []).sorted { $0.order < $1.order }.map { $0.originalText.isEmpty ? $0.item : $0.originalText },
            steps: (steps ?? []).sorted { $0.order < $1.order }.map(\.text),
            prepMinutes: prepMinutes,
            cookMinutes: cookMinutes,
            userTags: tags,
            course: course?.rawValue
        )
    }

    /// Every auto tag worked out for this recipe, hidden ones included.
    public var computedAutoTags: [AutoTag] { AutoTag.decode(autoTags) }

    /// Auto tags the recipe is found by: computed minus the ones the user
    /// hid here.
    public var visibleAutoTags: [AutoTag] {
        TagEditing.visibleAutoTags(computed: computedAutoTags, hidden: hiddenAutoTags)
    }

    /// Auto tags the user hid on this recipe (that still apply).
    public var hiddenAutoTagList: [AutoTag] {
        let hidden = Set(hiddenAutoTags ?? [])
        return computedAutoTags.filter { hidden.contains($0.rawValue) }
    }

    func setAutoTags(_ tags: [AutoTag]) {
        let raw = tags.map(\.rawValue)
        if autoTags != raw { autoTags = raw }
        if autoTagsVersion != AutoTagger.version { autoTagsVersion = AutoTagger.version }
    }

    /// Recomputes `autoTags` from the recipe as it is now. Returns `true`
    /// if anything changed (so the caller knows to save). Only writes
    /// properties whose value actually changes, so an unchanged recipe
    /// isn't re-uploaded to iCloud.
    @discardableResult
    public func refreshAutoTags() -> Bool {
        let before = (autoTags, autoTagsVersion)
        setAutoTags(AutoTagger.tags(for: autoTagInput))
        return before.0 != autoTags || before.1 != autoTagsVersion
    }

    /// `true` when this recipe's auto tags were worked out by an older
    /// `AutoTagger` (or never).
    public var needsAutoTagRefresh: Bool { autoTagsVersion != AutoTagger.version }

    /// Hides an auto tag on this recipe only.
    public func hideAutoTag(_ tag: AutoTag) {
        var hidden = hiddenAutoTags ?? []
        guard !hidden.contains(tag.rawValue) else { return }
        hidden.append(tag.rawValue)
        hiddenAutoTags = hidden
    }

    /// Shows a hidden auto tag again.
    public func showAutoTag(_ tag: AutoTag) {
        guard var hidden = hiddenAutoTags, hidden.contains(tag.rawValue) else { return }
        hidden.removeAll { $0 == tag.rawValue }
        hiddenAutoTags = hidden.isEmpty ? nil : hidden
    }

    public var hasHiddenAutoTags: Bool { !(hiddenAutoTags ?? []).isEmpty }

    /// The recipe as the tag browser sees it.
    public var taggedRecipe: TaggedRecipe<UUID> {
        TaggedRecipe(id: id, userTags: tags, autoTags: visibleAutoTags)
    }
}

extension RecipeDraft {
    /// What `AutoTagger` reads for a draft (used when it's saved, and for
    /// the preview on the Review Import screen).
    public func autoTagInput(course: String? = nil, tags: [String]? = nil) -> AutoTagInput {
        AutoTagInput(
            title: title,
            summary: summary,
            ingredients: ingredients.sorted { $0.order < $1.order }.map { $0.originalText.isEmpty ? $0.item : $0.originalText },
            steps: steps.sorted { $0.order < $1.order }.map(\.text),
            prepMinutes: prepMinutes,
            cookMinutes: cookMinutes,
            totalMinutes: totalMinutes,
            userTags: tags ?? TagNormalizer.normalize(self.tags + (cuisine.map { [$0] } ?? [])),
            course: course
        )
    }
}

/// Keeps every recipe's auto tags current: on launch for recipes whose
/// tags came from an older `AutoTagger` (or from before 2.6.0, when there
/// were none). Never touches `tags` or `hiddenAutoTags`.
public enum AutoTagRefresh {
    @MainActor
    @discardableResult
    public static func refreshStale(in context: ModelContext) -> Int {
        guard let recipes = try? context.fetch(FetchDescriptor<Recipe>()) else { return 0 }
        var changed = 0
        for recipe in recipes where recipe.needsAutoTagRefresh {
            if recipe.refreshAutoTags() { changed += 1 }
        }
        if changed > 0 { try? context.save() }
        return changed
    }
}
