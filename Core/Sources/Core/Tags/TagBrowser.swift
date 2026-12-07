import Foundation

/// One recipe as the tag browser sees it: the tag names it can be found by
/// (its own tags plus its visible auto tags' labels, de-duplicated by
/// `TagName.key`), and which of those names are the user's own.
public struct TaggedRecipe<ID: Hashable & Sendable>: Sendable {
    public var id: ID
    public var userTags: [String]
    public var autoTags: [AutoTag]

    public init(id: ID, userTags: [String], autoTags: [AutoTag]) {
        self.id = id
        self.userTags = userTags
        self.autoTags = autoTags
    }

    /// Folded keys of every name this recipe answers to.
    public func keys(label: (AutoTag) -> String) -> Set<String> {
        Set(userTags.map(TagName.key)).union(autoTags.map { TagName.key(label($0)) })
    }
}

/// One chip / row in the Library tag browser.
public struct TagEntry: Identifiable, Hashable, Sendable {
    /// `TagName.key` of `name`.
    public var key: String
    public var name: String
    /// Recipes that would show if this tag were added to the current
    /// filter (for a selected tag: recipes showing now).
    public var count: Int
    /// Total recipes with this tag, ignoring the current filter.
    public var totalCount: Int
    /// `true` when no recipe has this as its own tag: it only comes from
    /// auto tags (drawn with a sparkle).
    public var isAuto: Bool
    /// The auto tag behind this name, if any (for grouping).
    public var autoTag: AutoTag?
    public var isSelected: Bool

    public var id: String { key }
}

private struct TagAccumulator {
    var userSpellings: [String: Int] = [:]
    var autoName: String?
    var autoTag: AutoTag?
    var total = 0
    var count = 0
}

/// Library tag filtering: multi-select, a recipe must have every selected
/// tag ("match all"), counts are faceted (how many recipes adding a tag
/// would leave), and search matches titles and tag names.
public enum TagBrowser {
    /// `true` when `keys` holds every selected key (an empty selection
    /// matches everything).
    public static func matches(keys: Set<String>, selected: Set<String>) -> Bool {
        selected.isSubset(of: keys)
    }

    /// Every tag across `recipes`, with faceted counts against `selected`.
    /// Unselected tags that no matching recipe has (count 0) are left out
    /// unless `includeEmpty`; selected tags are always kept so they can be
    /// cleared. Sorted: selected first, then by count, then name.
    public static func entries<ID>(
        for recipes: [TaggedRecipe<ID>],
        selected: Set<String>,
        label: (AutoTag) -> String,
        includeEmpty: Bool = false
    ) -> [TagEntry] {
        var table: [String: TagAccumulator] = [:]
        for recipe in recipes {
            var namesHere: [String: (user: String?, auto: AutoTag?)] = [:]
            for tag in recipe.userTags {
                let key = TagName.key(tag)
                guard !key.isEmpty else { continue }
                if namesHere[key]?.user == nil { namesHere[key, default: (nil, nil)].user = tag }
            }
            for auto in recipe.autoTags {
                let key = TagName.key(label(auto))
                namesHere[key, default: (nil, nil)].auto = auto
            }
            let keys = Set(namesHere.keys)
            let matchesSelection = matches(keys: keys, selected: selected)
            for (key, value) in namesHere {
                var entry = table[key] ?? TagAccumulator()
                if let user = value.user { entry.userSpellings[user, default: 0] += 1 }
                if let auto = value.auto { entry.autoTag = auto; entry.autoName = label(auto) }
                entry.total += 1
                if matchesSelection { entry.count += 1 }
                table[key] = entry
            }
        }
        // A selected key no recipe has any more (renamed or deleted) is
        // still listed so it can be cleared.
        for key in selected where table[key] == nil {
            table[key] = TagAccumulator(userSpellings: [key: 1], total: 0, count: 0)
        }
        var result: [TagEntry] = []
        for (key, value) in table {
            let isSelected = selected.contains(key)
            guard includeEmpty || isSelected || value.count > 0 else { continue }
            // Most-used spelling of the user's own tag, else the auto label.
            let name = value.userSpellings.max { a, b in
                a.value != b.value ? a.value < b.value : a.key > b.key
            }?.key ?? value.autoName ?? key
            result.append(TagEntry(
                key: key, name: name, count: value.count, totalCount: value.total,
                isAuto: value.userSpellings.isEmpty, autoTag: value.autoTag, isSelected: isSelected
            ))
        }
        return sorted(result)
    }

    public static func sorted(_ entries: [TagEntry]) -> [TagEntry] {
        entries.sorted { a, b in
            if a.isSelected != b.isSelected { return a.isSelected }
            if a.count != b.count { return a.count > b.count }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    /// The chip row: selected tags, then the `limit` most useful others.
    /// `hasMore` says whether a "More…" chip is needed.
    public static func barEntries(_ entries: [TagEntry], limit: Int) -> (visible: [TagEntry], hasMore: Bool) {
        let selected = entries.filter(\.isSelected)
        let others = entries.filter { !$0.isSelected && $0.count > 0 }
        return (selected + others.prefix(limit), others.count > limit)
    }

    /// Search: every word of `query` must appear in the title or in one of
    /// the recipe's tag names (accent- and case-insensitive), so "quick
    /// chicken" finds a recipe titled "Lemon Chicken" tagged Quick.
    public static func searchMatches(query: String, title: String, tagNames: [String]) -> Bool {
        let words = TagName.key(query).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return true }
        let haystack = ([title] + tagNames).map(TagName.key).joined(separator: " \u{1F}")
        return words.allSatisfy { haystack.contains($0) }
    }

    /// Tags to offer under the search field: names containing the query
    /// (prefix matches first), skipping ones already selected.
    public static func suggestions(for query: String, in entries: [TagEntry], limit: Int = 5) -> [TagEntry] {
        let key = TagName.key(query)
        guard !key.isEmpty else { return [] }
        let hits = entries.filter { !$0.isSelected && $0.totalCount > 0 && $0.key.contains(key) }
        let ranked = hits.sorted { a, b in
            let ap = a.key.hasPrefix(key), bp = b.key.hasPrefix(key)
            if ap != bp { return ap }
            if a.totalCount != b.totalCount { return a.totalCount > b.totalCount }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
        return Array(ranked.prefix(limit))
    }
}

/// Editing a recipe's own tags (and renaming / deleting one everywhere).
/// Always returns a normalized list (`TagNormalizer`): trimmed, no blanks,
/// no case duplicates, original order kept.
public enum TagEditing {
    /// A typed tag name, cleaned up, or `nil` if it can't be a tag.
    public static func cleanName(_ raw: String) -> String? {
        let collapsed = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let trimmed = collapsed.trimmingCharacters(in: CharacterSet(charactersIn: "#,;|").union(.whitespacesAndNewlines))
        guard !trimmed.isEmpty, trimmed.count <= TagNormalizer.maxLength,
              !trimmed.contains(where: { ",;|\n".contains($0) }) else { return nil }
        return trimmed
    }

    public static func adding(_ raw: String, to tags: [String]) -> [String] {
        guard let name = cleanName(raw) else { return TagNormalizer.normalize(tags) }
        return TagNormalizer.normalize(tags + [name])
    }

    public static func removing(_ name: String, from tags: [String]) -> [String] {
        let key = TagName.key(name)
        return TagNormalizer.normalize(tags.filter { TagName.key($0) != key })
    }

    public static func contains(_ name: String, in tags: [String]) -> Bool {
        let key = TagName.key(name)
        return tags.contains { TagName.key($0) == key }
    }

    /// Renames `old` to `new` in place (same position). If the recipe
    /// already has `new`, the two merge into one. Returns `tags` unchanged
    /// when it doesn't have `old` or `new` isn't a valid name.
    public static func renaming(_ old: String, to new: String, in tags: [String]) -> [String] {
        guard let name = cleanName(new) else { return tags }
        let oldKey = TagName.key(old)
        guard tags.contains(where: { TagName.key($0) == oldKey }) else { return tags }
        let renamed = tags.map { TagName.key($0) == oldKey ? name : $0 }
        // The new name wins over an existing differently-cased copy.
        let newKey = TagName.key(name)
        var seen = false
        var result: [String] = []
        for tag in renamed {
            if TagName.key(tag) == newKey {
                if seen { continue }
                seen = true
                result.append(name)
            } else {
                result.append(tag)
            }
        }
        return TagNormalizer.normalize(result)
    }

    /// Auto tags actually shown on a recipe: computed minus hidden, minus
    /// ones the user's own tags already say (an "Italian" tag hides the
    /// auto "Italian" chip; filtering still finds the recipe either way).
    public static func displayedAutoTags(_ auto: [AutoTag], userTags: [String], label: (AutoTag) -> String) -> [AutoTag] {
        let userKeys = Set(userTags.map(TagName.key))
        return auto.filter { tag in
            !userKeys.contains(TagName.key(label(tag))) && !userKeys.contains(TagName.key(tag.label))
                && !tag.aliases.contains(where: userKeys.contains)
        }
    }

    /// `computed` minus anything in `hidden` (raw values).
    public static func visibleAutoTags(computed: [AutoTag], hidden: [String]?) -> [AutoTag] {
        let hiddenSet = Set(hidden ?? [])
        return computed.filter { !hiddenSet.contains($0.rawValue) }
    }
}
