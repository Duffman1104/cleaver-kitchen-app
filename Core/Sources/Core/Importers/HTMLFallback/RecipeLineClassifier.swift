import Foundation

/// Sorts loose recipe-page lines into ingredients, steps, section labels,
/// meta (times/servings), notes and page junk. Shared by
/// `HTMLRecipeExtractor` and `ImportQualityGate`.
public enum RecipeLineClassifier {
    // MARK: - Ingredients

    private static let quantityLead = try! NSRegularExpression(
        pattern: #"^(\d|[¼½¾⅓⅔⅕⅖⅗⅘⅙⅚⅛⅜⅝⅞]|(a|an|one|two|three|four|five|six|half|quarter)\s+(cup|tbsp|tsp|tablespoon|teaspoon|pinch|dash|handful|few|couple|can|clove|bunch|large|medium|small|slice|piece|sprig|stick|pound|lb|ounce|oz|tin|jar|thumb|knob|bag|packet|head)|handful|pinch|dash|juice of|zest of|a (few|couple|little|splash|drizzle|squeeze|knob|thumb|slice|sprig|bunch))"#,
        options: [.caseInsensitive]
    )
    private static let unitWithNumber = try! NSRegularExpression(
        pattern: #"\d+(?:[.,/]\d+)?\s*(g|kg|grams?|ml|l|litres?|liters?|oz|ounces?|lbs?|pounds?|cups?|tbsp|tbs|tsp|tablespoons?|teaspoons?|inch(es)?|cloves?|pcs|pieces?)\b"#,
        options: [.caseInsensitive]
    )
    /// "Chicken - 2 lbs", "salt - as per the taste"
    static let dashQuantity = try! NSRegularExpression(
        pattern: #"^(.{2,60}?)\s+[-–:]\s+((?:\d|[¼½¾⅓⅔⅛]|as per|to taste|as needed|as required|a pinch|few|some|handful)[^.]{0,40})$"#,
        options: [.caseInsensitive]
    )
    private static let ingredientSuffixes = [
        "to taste", "for serving", "for garnish", "to serve", "to garnish", "(optional)", "optional", "as needed",
        "as required", "for frying", "for greasing", "for dusting", "for drizzling", "for topping",
    ]

    public static func isIngredientLike(_ line: String) -> Bool {
        let text = line.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, text.count <= 160 else { return false }
        let words = wordCount(text)
        if startsWithImperative(text) && !matches(quantityLead, text) { return false }
        if matches(quantityLead, text) { return words <= 30 }
        if matches(dashQuantity, text) { return true }
        let lower = text.lowercased()
            .replacingOccurrences(of: #"[()\[\].,;:]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if words <= 10, ingredientSuffixes.contains(where: { lower.hasSuffix($0.trimmingCharacters(in: CharacterSet(charactersIn: "()"))) || lower.contains(" \($0.trimmingCharacters(in: CharacterSet(charactersIn: "()"))) ") }) {
            return true
        }
        if words <= 15, matches(unitWithNumber, text), !text.hasSuffix(".") { return true }
        return false
    }

    /// Short noun phrase that could be an ingredient on a list without
    /// quantities ("fresh basil", "Cooked rice").
    static func isBareIngredientPhrase(_ line: String) -> Bool {
        let words = wordCount(line)
        return words >= 1 && words <= 6 && !line.hasSuffix(".") && !line.hasSuffix(":")
            && !startsWithImperative(line) && !isJunk(line) && !isNoteLike(line)
    }

    /// Rewrites "Chicken - 2 lbs" as "2 lbs Chicken" so `IngredientParser`
    /// reads the quantity.
    public static func normalizedIngredientText(_ line: String) -> String {
        var text = line
            .replacingOccurrences(of: #"\s*\[[^\]]{0,30}\]\s*$"#, with: "", options: .regularExpression) // "[94]" calorie notes
            .trimmingCharacters(in: CharacterSet(charactersIn: " •·*-–").union(.whitespaces))
        let ns = text as NSString
        if let match = dashQuantity.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
           !matches(quantityLead, text) {
            let name = ns.substring(with: match.range(at: 1))
            let amount = ns.substring(with: match.range(at: 2))
            let lower = amount.lowercased()
            if lower.first?.isNumber == true || "¼½¾⅓⅔⅛".contains(lower.first ?? " ") {
                text = "\(amount) \(name)"
            } else {
                text = "\(name), \(amount)"
            }
        }
        return text
    }

    // MARK: - Steps

    static let imperativeVerbs: Set<String> = [
        "add", "adjust", "allow", "arrange", "bake", "baste", "beat", "blend", "blanch", "boil", "braise", "bring",
        "broil", "brown", "brush", "chill", "chop", "coat", "combine", "cook", "cool", "cover", "crack", "crush",
        "cut", "deglaze", "dice", "dip", "discard", "dissolve", "divide", "drain", "drizzle", "dust", "fill",
        "finish", "flip", "fold", "fry", "garnish", "grate", "grease", "grill", "grind", "heat", "julienne",
        "knead", "ladle", "layer", "let", "line", "marinate", "mash", "measure", "melt", "microwave", "mince",
        "mix", "moisten", "pat", "peel", "pierce", "pit", "place", "plate", "poach", "pound", "pour", "preheat",
        "prepare", "press", "process", "pulse", "puree", "purée", "put", "reduce", "refrigerate", "reheat", "remove",
        "repeat", "rest", "return", "rinse", "roast", "roll", "rub", "saute", "sauté", "scatter", "scoop", "score",
        "scrape", "sear", "season", "separate", "serve", "set", "shake", "shape", "shred", "sift", "simmer",
        "skim", "slice", "soak", "spoon", "spread", "sprinkle", "squeeze", "steam", "steep", "stir", "strain",
        "stuff", "swirl", "taste", "thicken", "thread", "toast", "top", "toss", "transfer", "trim", "turn",
        "wash", "whip", "whisk", "wipe", "wrap", "zest", "halve", "quarter", "split", "use", "make", "start",
        "begin", "keep", "leave", "check", "insert", "tear", "char", "dredge", "fluff", "freeze", "lower", "raise",
        "warm", "smash", "squash", "crumble", "drop", "slide", "lift", "pick",
        // sequence words that open a step
        "then", "now", "next", "finally", "meanwhile", "once", "when", "while", "after", "before", "first",
        "lastly", "gently", "carefully", "slowly", "quickly", "in", "on", "using", "with",
    ]

    public static func startsWithImperative(_ line: String) -> Bool {
        guard let first = firstWord(line) else { return false }
        return imperativeVerbs.contains(first)
    }

    public static func isStepLike(_ line: String) -> Bool {
        let words = wordCount(line)
        if isJunk(line) { return false }
        if startsWithImperative(line) { return words >= 2 }
        return words >= 6 && (line.hasSuffix(".") || line.hasSuffix("!") || line.contains(". "))
    }

    // MARK: - Notes, labels, meta, junk

    private static let noteOpeners = [
        "enjoy", "hope you", "this ", "these ", "that ", "it's ", "it is ", "i like", "i love", "i hope", "we ",
        "my ", "our ", "must watch", "note:", "notes:", "tip:", "tips:", "verdict", "recently", "watch ",
        "click ", "follow ", "subscribe", "posted by", "if you like", "if you enjoyed", "thank you", "thanks for",
    ]
    private static let noteWords = ["video", "youtube", "subscribe", "follow me", "click here", "check out my", "link below", "pin it"]

    /// Commentary that ends the method on plain blogs ("Enjoy this…",
    /// "This 2 part video shows…").
    public static func isNoteLike(_ line: String) -> Bool {
        let lower = line.lowercased()
        if noteOpeners.contains(where: { lower.hasPrefix($0) }) { return true }
        return noteWords.contains { lower.contains($0) }
    }

    private static let metaPattern = try! NSRegularExpression(
        pattern: #"^(prep(aration)?|cook(ing)?|total|active|inactive|resting|rest|bake|baking|chill(ing)?|marinating|ready in)\s*(time)?\s*[:\-–]|^(servings?|serves|yield|yields|makes|kcal|calories|course|cuisine|difficulty|author|keyword)\s*[:\-–]|\|\s*(cook(ing)?|total|servings?)\s*(time)?\s*:"#,
        options: [.caseInsensitive]
    )

    public static func isMeta(_ line: String) -> Bool { matches(metaPattern, line) }

    private static let junkExact: Set<String> = [
        "edit", "[edit]", "edit source",
        "skip to content", "skip to main content", "skip to recipe", "jump to recipe", "jump to video", "print recipe",
        "print", "pin", "pin it", "pin recipe", "save recipe", "share", "tweet", "email", "facebook", "pinterest",
        "instagram", "twitter", "x", "youtube", "tiktok", "whatsapp", "menu", "home", "about", "about me", "about us",
        "contact", "contact us", "privacy policy", "privacy", "terms", "terms of use", "terms of service",
        "disclaimer", "search", "recent recipes", "recent posts", "related posts", "related recipes",
        "you may also like", "leave a comment", "leave a reply", "cancel reply", "comment", "comments", "name",
        "website", "subscribe", "newsletter", "recipe rating", "rate this recipe", "read more", "load more",
        "newer post", "older post", "home page", "main menu", "close", "toggle navigation", "categories",
        "archives", "gdpr", "lunch", "dinner", "breakfast", "desserts", "dessert", "recipes", "blog", "shop",
        "labels", "share this", "like this", "related", "previous", "next", "post comment",
    ]

    public static func isJunk(_ line: String) -> Bool {
        let lower = line.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " :|•·").union(.whitespaces))
        if lower.isEmpty { return true }
        if junkExact.contains(lower) { return true }
        if lower.hasPrefix("©") || lower.contains("all rights reserved") || lower.hasPrefix("copyright") { return true }
        if lower.hasPrefix("posted by") || lower.hasPrefix("posted on") || lower.hasPrefix("published") || lower.hasPrefix("updated on") || lower.hasPrefix("last updated") { return true }
        if lower.hasPrefix("save my name") || lower.hasPrefix("your email address") || lower.hasPrefix("this site uses") { return true }
        if lower.hasPrefix("labels:") || lower.hasPrefix("categories") || lower.hasPrefix("tags:") || lower.hasPrefix("filed under") { return true }
        // "Pin 72K Share Tweet 72K Shares"
        if lower.range(of: #"\b(share|shares|tweet|pin)\b.*\b(share|shares|tweet|pin)\b"#, options: .regularExpression) != nil, wordCount(line) <= 10 { return true }
        // "February 9, 2025 by Carol" / "… By Carol"
        if lower.range(of: #"^(january|february|march|april|may|june|july|august|september|october|november|december)\s+\d{1,2},?\s+\d{4}"#, options: .regularExpression) != nil { return true }
        if lower.range(of: #"\sby\s+[a-z]+$"#, options: .regularExpression) != nil, wordCount(line) <= 16, !line.hasSuffix(".") { return true }
        if lower.hasPrefix("footer") || lower.hasPrefix("hi, i") || lower.hasPrefix("hi! i") || lower.hasPrefix("hi there") { return true }
        return false
    }

    // MARK: - Helpers

    static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).count
    }

    static func firstWord(_ line: String) -> String? {
        line.lowercased()
            .trimmingCharacters(in: CharacterSet.letters.inverted)
            .split(whereSeparator: { !$0.isLetter && $0 != "é" })
            .first
            .map(String.init)
    }

    static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}
