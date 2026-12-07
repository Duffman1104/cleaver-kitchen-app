import XCTest
@testable import Core

final class TagNormalizerTests: XCTestCase {
    func testSplitsCommaJoinedArrayElements() {
        XCTAssertEqual(
            TagNormalizer.normalize(["American, Christmas, Breakfast", "breakfast", " Brunch "]),
            ["American", "Christmas", "Breakfast", "Brunch"]
        )
    }

    func testJSONLDKeywordsArrayOfJoinedStrings() {
        XCTAssertEqual(JSONLDImporter.keywords(["Easy, Quick", "Dinner"]), ["Easy", "Quick", "Dinner"])
        XCTAssertEqual(JSONLDImporter.keywords("a, b ,a"), ["a", "b"])
    }

    func testDropsSentenceLengthTags() {
        XCTAssertEqual(TagNormalizer.normalize([String(repeating: "x", count: 60), "ok"]), ["ok"])
    }
}

final class PlainAZTests: XCTestCase {
    func testPlainFilesByVisibleFirstLetter() {
        let titles = ["Crock-Pot Breakfast Casserole", "The Best Brownies", "Boursin Stuffed Chicken Breast"]
        let smart = RecipeGrouping.sections(of: titles, title: { $0 })
        XCTAssertEqual(smart.map(\.letter), ["B"])
        let plain = RecipeGrouping.sections(of: titles, title: { $0 }, filingLetter: { _ in "Z" }, plain: true)
        XCTAssertEqual(plain.map(\.letter), ["B", "C", "T"])
    }
}
