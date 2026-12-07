import Foundation

/// 2.4.0 (Fix & Polish 3.4): tidies a title at import time only — existing
/// recipes are never renamed, and the Review Import screen still lets the
/// user edit it. Conservative: drops a trailing "Recipe(s)", "(Video)",
/// "| Site" style suffixes handled elsewhere, and a leading "The Best",
/// "Best Ever", "Easy", "Easiest", "Super Easy" or "Quick and Easy" when at
/// least two words remain ("Easy Peasy" stays).
public enum RecipeTitleCleaner {
    static let leadingFillers: [String] = [
        "the very best", "the best ever", "the best", "best ever", "quick and easy", "quick & easy",
        "super easy", "really easy", "easiest", "easy",
    ]

    public static func clean(_ raw: String) -> String {
        var title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let original = title
        // Trailing "(Video)", "[Video]", "Recipe", "Recipes", "– Recipe".
        for pattern in [#"\s*[\(\[]\s*video\s*[\)\]]\s*$"#, #"[\s\-–—:]*\brecipes?\s*$"#] {
            title = title.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        let lower = title.lowercased()
        for filler in leadingFillers where lower.hasPrefix(filler + " ") {
            let rest = String(title.dropFirst(filler.count)).trimmingCharacters(in: .whitespaces)
            if rest.split(separator: " ").count >= 2 { title = rest }
            break
        }
        title = title.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-–—:|,")))
        guard !title.isEmpty else { return original }
        // Keep the original capitalization style; capitalize a now-leading lowercase word.
        if let first = title.first, first.isLowercase { title = first.uppercased() + title.dropFirst() }
        return title
    }
}
