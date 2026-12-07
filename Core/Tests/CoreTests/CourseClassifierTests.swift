import Testing
@testable import Core

@Suite("CourseClassifier")
struct CourseClassifierTests {
    @Test("recognizes a dessert title")
    func dessert() {
        #expect(CourseClassifier.course(forTitle: "Chocolate Chip Cookies") == .dessert)
    }

    @Test("recognizes a soup title")
    func soup() {
        #expect(CourseClassifier.course(forTitle: "Creamy Tomato Soup") == .soup)
    }

    @Test("recognizes a salad title")
    func salad() {
        #expect(CourseClassifier.course(forTitle: "Kale Caesar Salad") == .salad)
    }

    @Test("recognizes an appetizer title")
    func appetizer() {
        #expect(CourseClassifier.course(forTitle: "Spinach Artichoke Dip") == .appetizer)
    }

    @Test("matching is case-insensitive")
    func caseInsensitive() {
        #expect(CourseClassifier.course(forTitle: "BIRTHDAY CAKE") == .dessert)
    }

    @Test("an ambiguous title (main vs. side isn't guessable) is left unset")
    func ambiguousTitleReturnsNil() {
        #expect(CourseClassifier.course(forTitle: "Roast Chicken") == nil)
        #expect(CourseClassifier.course(forTitle: "Garlic Bread") == nil)
    }
}
