import Foundation

/// One alphabetical bucket in the Library's "A–Z" layout.
public struct AlphabeticalSection<Item>: Identifiable {
    /// "A"…"Z", or `RecipeGrouping.otherLetter` ("#") for titles that
    /// don't start with a Latin letter (digits, symbols, other scripts).
    public let letter: String
    public let items: [Item]

    public var id: String { letter }
    public var count: Int { items.count }

    public init(letter: String, items: [Item]) {
        self.letter = letter
        self.items = items
    }
}

extension AlphabeticalSection: Sendable where Item: Sendable {}

/// Pure sorting / grouping logic behind the Library tab's A–Z layout.
/// Kept free of SwiftData so it's trivially unit-testable; the view passes
/// recipes in with a title accessor (and, optionally, the recipe's stored
/// `filingLetter` override).
///
/// Auto-filing ("smart A–Z"): a title files under the first letter of its
/// first *meaningful* word. Leading whitespace/punctuation/emoji are
/// skipped, then one leading article (The/A/An), then any run of leading
/// modifiers from a curated list — culinary adjectives, cooking methods,
/// prep styles, dietary labels, "30-minute"-style time tags and regional
/// adjectives — so "Burnt Basque Cheesecake" files under C, "The Best
/// Chili" under C and "Easy One-Pan Pasta" under P. At least one word is
/// always kept ("Fried" alone stays under F), a few dish names where the
/// adjective *is* the name are protected ("French Toast", "Fried Rice"),
/// and a first word starting with a digit or a non-Latin letter goes
/// under "#". A user override (`filingLetter`) always wins.
public enum RecipeGrouping {
    /// Section letter used for titles that don't begin with A–Z.
    public static let otherLetter = "#"

    /// "A"…"Z" then "#": every value a filing override can take, in
    /// picker / section order.
    public static let allLetters: [String] =
        (UInt8(ascii: "A")...UInt8(ascii: "Z")).map { String(UnicodeScalar($0)) } + [otherLetter]

    /// Leading articles ignored when filing. Only stripped when followed by
    /// whitespace and another word, so "The" or "A-1 Sauce" stay as is.
    static let leadingArticles: Set<String> = ["the", "an", "a"]

    /// Curated leading modifiers, as lowercased, diacritic-folded word
    /// sequences. Hyphenated and spaced spellings both match because titles
    /// are split into words on hyphens as well as spaces ("One-Pan",
    /// "One Pan", "Slow-Cooked"). Deliberately *not* included: words that
    /// usually begin a dish's real name — Sweet (Potato), Hot (Dog), Green
    /// (Beans), Black (Bean Soup), Wild (Rice), Mashed (Potatoes), Whipped
    /// (Cream), Sticky (Toffee Pudding), Roast (Beef / Chicken), Pot (Roast).
    static let modifierPhrases: [[String]] = {
        let single = """
        best easy easiest simple quick quickest classic homemade homestyle perfect ultimate favorite favourite \
        famous delicious authentic traditional basic healthy healthier skinny light fresh super amazing awesome \
        incredible tasty yummy gourmet rustic fancy weeknight everyday copycat mini my our \
        crispy crispiest crisp crunchy creamy spicy savory savoury tangy zesty smoky juicy tender fluffy moist \
        chewy fudgy gooey hearty loaded stuffed garlicky herby herbed buttery golden cheesy \
        burnt burned charred roasted grilled baked fried sauteed seared braised broiled steamed poached smoked \
        marinated glazed caramelized caramelised toasted blackened barbecued barbecue bbq bbq'd shredded pulled \
        skillet crockpot \
        vegan vegetarian keto paleo \
        basque thai italian french mexican chinese japanese korean indian greek mediterranean southern cajun \
        creole spanish vietnamese moroccan lebanese turkish persian german irish english british american \
        southwestern hawaiian caribbean jamaican cuban brazilian peruvian filipino indonesian malaysian \
        ethiopian swedish polish russian hungarian asian sichuan szechuan cantonese tuscan sicilian neapolitan \
        provencal
        """
        let multi = [
            "best ever", "home made", "home style", "old fashioned", "restaurant style", "bakery style",
            "lightened up", "one pan", "one pot", "one bowl", "sheet pan", "slow cooked", "slow cooker",
            "slow roasted", "crock pot", "instant pot", "pressure cooker", "air fryer", "air fried",
            "oven roasted", "oven baked", "pan roasted", "fire roasted", "pan fried", "deep fried",
            "stir fried", "pan seared", "no bake", "make ahead", "freezer friendly",
            "gluten free", "dairy free", "sugar free", "low carb", "low fat",
            "tex mex", "middle eastern", "new england", "new york", "new orleans",
        ]
        let singles = single.split(whereSeparator: \.isWhitespace).map { [String($0)] }
        // Longest first so "slow cooker" wins over a shorter match.
        return (multi.map { $0.split(separator: " ").map(String.init) } + singles)
            .sorted { $0.count > $1.count }
    }()

    /// Dish names where a modifier is part of the name itself: these file
    /// under their first word ("French Toast" under F, not T).
    static let protectedPhrases: [[String]] = [
        ["french", "toast"], ["french", "fries"], ["french", "fry"], ["french", "onion"], ["french", "bread"],
        ["baked", "alaska"], ["fried", "rice"],
    ]

    /// Units that make a leading number a time/size tag to skip
    /// ("30-Minute Chicken", "5 Ingredient Cookies").
    static let countedUnits: Set<String> = [
        "minute", "minutes", "min", "mins", "hour", "hours", "ingredient", "ingredients", "step", "steps",
    ]

    // MARK: - Filing

    /// Normalized key used to order and bucket a title automatically:
    /// leading noise, one article and leading modifiers dropped, then case-
    /// and diacritic-folded ("Burnt Basque Cheesecake" → "cheesecake").
    public static func sortKey(for title: String) -> String {
        let text = trimmed(title)
        let words = wordRanges(in: text)
        guard !words.isEmpty else { return fold(text) }
        return fold(text[words[autoStartWord(in: text, words: words)].lowerBound...])
    }

    /// Sort key honoring a filing override: when the override names a
    /// different letter than auto-filing would, the recipe sorts by the
    /// earliest word that starts with that letter ("Burnt Basque
    /// Cheesecake" filed under B sorts as "burnt basque cheesecake"), or by
    /// its article-less title if no word does.
    public static func sortKey(for title: String, filingLetter: String?) -> String {
        guard let letter = normalizedFilingLetter(filingLetter), letter != sectionLetter(for: title) else {
            return sortKey(for: title)
        }
        let text = trimmed(title)
        let words = wordRanges(in: text)
        guard !words.isEmpty else { return fold(text) }
        if let match = words.firstIndex(where: { letterFor(firstOf: text[$0]) == letter }) {
            return fold(text[words[match].lowerBound...])
        }
        let start = articleSkipped(in: text, words: words) ? 1 : 0
        return fold(text[words[start].lowerBound...])
    }

    /// 2.4.0 optional "Plain A–Z" (Settings): files by the first letter of
    /// the title exactly as shown — no article/descriptor skipping and no
    /// per-recipe override. Smart filing stays the default.
    public static func plainSortKey(for title: String) -> String {
        fold(trimmed(title))
    }

    public static func plainSectionLetter(for title: String) -> String {
        letterFor(firstOf: Substring(plainSortKey(for: title)))
    }

    /// The automatic section: "A"…"Z" for titles whose filing word starts
    /// with a Latin letter, otherwise "#".
    public static func sectionLetter(for title: String) -> String {
        letterFor(firstOf: Substring(sortKey(for: title)))
    }

    /// The section a recipe actually lands in: its override when it has a
    /// valid one, otherwise the automatic letter.
    public static func sectionLetter(for title: String, filingLetter: String?) -> String {
        normalizedFilingLetter(filingLetter) ?? sectionLetter(for: title)
    }

    /// "A"…"Z" or "#" for a stored/picked override value (case-insensitive,
    /// trimmed); `nil` for nil, empty or anything else — i.e. "automatic".
    public static func normalizedFilingLetter(_ value: String?) -> String? {
        guard let raw = value?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(), raw.count == 1
        else { return nil }
        return allLetters.contains(raw) ? raw : nil
    }

    // MARK: - Ordering / grouping

    /// Orders titles by `sortKey` (natural/numeric aware, so "Recipe 2"
    /// precedes "Recipe 10"), falling back to the raw title for ties.
    public static func areInIncreasingOrder(_ lhs: String, _ rhs: String) -> Bool {
        compare(lhs, sortKey(for: lhs), rhs, sortKey(for: rhs))
    }

    /// Groups `items` into A–Z sections (then "#" last), each sorted by
    /// sort key. Empty letters are omitted. Items that tie on title keep
    /// their original relative order. `filingLetter` supplies each item's
    /// override (nil = automatic).
    public static func sections<Item>(
        of items: [Item],
        title: (Item) -> String,
        filingLetter: (Item) -> String? = { _ in nil },
        plain: Bool = false
    ) -> [AlphabeticalSection<Item>] {
        let keyed = items.enumerated().map { entry -> (index: Int, item: Item, title: String, key: String, letter: String) in
            let t = title(entry.element)
            if plain {
                let key = plainSortKey(for: t)
                return (entry.offset, entry.element, t, key, letterFor(firstOf: Substring(key)))
            }
            let override = filingLetter(entry.element)
            return (entry.offset, entry.element, t, sortKey(for: t, filingLetter: override),
                    sectionLetter(for: t, filingLetter: override))
        }
        let sorted = keyed.sorted { lhs, rhs in
            if lhs.title == rhs.title && lhs.key == rhs.key { return lhs.index < rhs.index }
            return compare(lhs.title, lhs.key, rhs.title, rhs.key)
        }

        var buckets: [String: [Item]] = [:]
        for entry in sorted {
            buckets[entry.letter, default: []].append(entry.item)
        }
        return allLetters.compactMap { letter in
            buckets[letter].map { AlphabeticalSection(letter: letter, items: $0) }
        }
    }

    // MARK: - Internals

    private static func compare(_ lhsTitle: String, _ lhsKey: String, _ rhsTitle: String, _ rhsKey: String) -> Bool {
        let result = lhsKey.compare(rhsKey, options: [.numeric])
        if result != .orderedSame { return result == .orderedAscending }
        return lhsTitle.compare(rhsTitle, options: [.numeric]) == .orderedAscending
    }

    private static func trimmed(_ title: String) -> Substring {
        dropLeadingNonAlphanumerics(Substring(title.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    private static func fold<S: StringProtocol>(_ text: S) -> String {
        String(text).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Lowercased, diacritic-folded word with curly apostrophes made straight.
    private static func normalizedWord(_ word: Substring) -> String {
        fold(word).replacingOccurrences(of: "\u{2019}", with: "'")
    }

    /// Maximal runs of letters, digits and apostrophes ("Grandma's" is one
    /// word; "One-Pan" is two).
    private static func wordRanges(in text: Substring) -> [Range<Substring.Index>] {
        var ranges: [Range<Substring.Index>] = []
        var start: Substring.Index?
        var index = text.startIndex
        while index < text.endIndex {
            let c = text[index]
            let isWordChar = c.isLetter || c.isNumber || ((c == "'" || c == "\u{2019}") && start != nil)
            if isWordChar {
                if start == nil { start = index }
            } else if let s = start {
                ranges.append(s..<index)
                start = nil
            }
            index = text.index(after: index)
        }
        if let s = start { ranges.append(s..<text.endIndex) }
        return ranges
    }

    private static func articleSkipped(in text: Substring, words: [Range<Substring.Index>]) -> Bool {
        guard words.count > 1, leadingArticles.contains(normalizedWord(text[words[0]])),
              words[0].upperBound < text.endIndex, text[words[0].upperBound].isWhitespace
        else { return false }
        return true
    }

    /// Index of the word the title files under.
    private static func autoStartWord(in text: Substring, words: [Range<Substring.Index>]) -> Int {
        let normalized = words.map { normalizedWord(text[$0]) }
        var i = articleSkipped(in: text, words: words) ? 1 : 0

        func matches(_ phrase: [String], at position: Int) -> Bool {
            guard position + phrase.count <= normalized.count else { return false }
            return Array(normalized[position..<position + phrase.count]) == phrase
        }

        while i < normalized.count - 1 {
            if protectedPhrases.contains(where: { matches($0, at: i) }) { break }
            var length = 0
            if normalized[i].allSatisfy(\.isNumber), countedUnits.contains(normalized[i + 1]) {
                length = 2
            } else if let phrase = modifierPhrases.first(where: { matches($0, at: i) }) {
                length = phrase.count
            }
            // Never strip the last word: something has to be left to file under.
            guard length > 0, i + length < normalized.count else { break }
            i += length
        }
        return i
    }

    private static func letterFor(firstOf text: Substring) -> String {
        guard let first = fold(text.prefix(1)).unicodeScalars.first,
              first.isASCII, first.value >= 97 && first.value <= 122 // a–z
        else { return otherLetter }
        return String(Character(first)).uppercased()
    }

    private static func dropLeadingNonAlphanumerics(_ text: Substring) -> Substring {
        text.drop { !$0.isLetter && !$0.isNumber }
    }
}
