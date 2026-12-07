import Foundation

/// Dictionary-based course guesser — same pattern as `AisleCategorizer`,
/// applied to a recipe's title instead of an ingredient's name. Used to
/// auto-tag `Recipe.course` at import time (`Recipe(draft:)`) so most
/// recipes never need to be tagged by hand at all.
///
/// Deliberately conservative: only courses with reliably distinctive title
/// words (dessert, soup, salad, appetizer) are guessed. "Main" vs. "side"
/// isn't reliably decidable from a title alone — "garlic bread" and "roast
/// chicken" don't share a pattern a keyword list could catch — so anything
/// that doesn't match one of these keywords is left unset (`nil`) rather
/// than guessed, for the user (or `LibraryView`'s "Set Course" menu) to
/// fill in.
public enum CourseClassifier {
    static let keywordsByCourse: [(course: RecipeCourse, keywords: [String])] = [
        (.dessert, [
            "cake", "pie", "cookie", "brownie", "cupcake", "tart", "ice cream", "pudding",
            "crumble", "cobbler", "dessert", "cheesecake", "macaron", "fudge", "candy",
            "truffle", "donut", "doughnut", "custard", "sorbet",
        ]),
        (.soup, ["soup", "chowder", "bisque", "gazpacho", "minestrone", "consomme", "ramen", "pho"]),
        (.salad, ["salad", "slaw"]),
        (.appetizer, [
            "appetizer", "dip", "bruschetta", "crostini", "deviled egg", "spring roll",
            "finger food", "hors d'oeuvre", "canape",
        ]),
    ]

    public static func course(forTitle title: String) -> RecipeCourse? {
        let normalized = title.lowercased()
        for entry in keywordsByCourse where entry.keywords.contains(where: { normalized.contains($0) }) {
            return entry.course
        }
        return nil
    }
}
