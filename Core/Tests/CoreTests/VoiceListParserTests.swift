import XCTest
@testable import Core

final class VoiceListParserTests: XCTestCase {
    func testSingleItem() {
        XCTAssertEqual(VoiceListParser.parse("Milk"), [VoiceListEntry(item: "milk")])
    }
    func testAndSplits() {
        XCTAssertEqual(VoiceListParser.parse("milk and eggs").map(\.item), ["milk", "eggs"])
    }
    func testCommasAndOxfordAnd() {
        XCTAssertEqual(VoiceListParser.parse("milk, eggs, and bread").map(\.item), ["milk", "eggs", "bread"])
    }
    func testNumericAndWordQuantities() {
        XCTAssertEqual(VoiceListParser.parse("2 lemons and three onions"),
                       [VoiceListEntry(item: "lemons", quantity: 2), VoiceListEntry(item: "onions", quantity: 3)])
        XCTAssertEqual(VoiceListParser.parse("a dozen eggs"), [VoiceListEntry(item: "eggs", quantity: 12)])
    }
    func testArticleIsNotQuantity() {
        XCTAssertEqual(VoiceListParser.parse("a loaf of bread"), [VoiceListEntry(item: "loaf of bread")])
        XCTAssertEqual(VoiceListParser.parse("some butter"), [VoiceListEntry(item: "butter")])
    }
    func testDefaultQuantityOnlyForSingle() {
        XCTAssertEqual(VoiceListParser.parse("milk", defaultQuantity: 2), [VoiceListEntry(item: "milk", quantity: 2)])
        XCTAssertNil(VoiceListParser.parse("milk and eggs", defaultQuantity: 2)[0].quantity)
    }
    func testDuplicatesCombine() {
        XCTAssertEqual(VoiceListParser.parse("2 apples and 3 apples"), [VoiceListEntry(item: "apples", quantity: 5)])
    }
    func testEmpty() {
        XCTAssertTrue(VoiceListParser.parse("  , and ").isEmpty)
    }
    func testSpokenList() {
        XCTAssertEqual(VoiceListParser.spokenList(["milk"]), "milk")
        XCTAssertEqual(VoiceListParser.spokenList(["milk", "eggs"]), "milk and eggs")
        XCTAssertEqual(VoiceListParser.spokenList(["a", "b", "c"]), "a, b, and c")
    }

    func testSiriTitlesAsOneString() {
        XCTAssertEqual(VoiceListParser.parse(titles: ["milk and eggs"]).map(\.item), ["milk", "eggs"])
    }
    func testSiriTitlesAlreadySplit() {
        XCTAssertEqual(VoiceListParser.parse(titles: ["Milk", "eggs"]).map(\.item), ["milk", "eggs"])
    }
    func testSiriTitlesWithStrayAnd() {
        XCTAssertEqual(VoiceListParser.parse(titles: ["milk", "and eggs", "and", "Bread."]).map(\.item), ["milk", "eggs", "bread"])
    }
    func testSiriTitlesMergeDuplicates() {
        XCTAssertEqual(VoiceListParser.parse(titles: ["2 lemons", "lemons and 1 lemons"]), [VoiceListEntry(item: "lemons", quantity: 3)])
    }
    func testShoppingListNames() {
        for n in [nil, "", "Shopping", "my shopping list", "Groceries", "Cleaver", "grocery list"] {
            XCTAssertTrue(VoiceListParser.isShoppingListName(n), "\(String(describing: n))")
        }
        XCTAssertFalse(VoiceListParser.isShoppingListName("Work"))
    }

    // Real strings from a device Siri log (no commas between items).
    func testRealLogNoCommasNoAnd() {
        XCTAssertEqual(VoiceListParser.parse("Milk butter eggs").map(\.item), ["milk", "butter", "eggs"])
    }
    func testRealLogPartialAnd() {
        XCTAssertEqual(VoiceListParser.parse("Milk butter and eggs").map(\.item), ["milk", "butter", "eggs"])
    }
    func testRealLogBrandStaysWhole() {
        XCTAssertEqual(VoiceListParser.parse("Coca Cola").map(\.item), ["coca cola"])
    }
    func testUnknownTwoWordStaysWhole() {
        XCTAssertEqual(VoiceListParser.parse("dragon fruit").map(\.item), ["dragon fruit"])
    }
    func testMultiWordKnownAndModifiers() {
        XCTAssertEqual(VoiceListParser.parse("olive oil whole wheat bread paper towels").map(\.item),
                       ["olive oil", "whole wheat bread", "paper towels"])
    }
    func testQuantitiesWithoutCommas() {
        XCTAssertEqual(VoiceListParser.parse("2 lemons 3 onions milk"),
                       [VoiceListEntry(item: "lemons", quantity: 2), VoiceListEntry(item: "onions", quantity: 3), VoiceListEntry(item: "milk")])
    }
    func testNAsAnd() {
        XCTAssertEqual(VoiceListParser.parse("chips n salsa").map(\.item), ["chips", "salsa"])
    }
    func testHistoryWordsSplit() {
        XCTAssertEqual(VoiceListParser.parse("gochujang milk", known: ["Gochujang"]).map(\.item), ["gochujang", "milk"])
    }
    func testSingularPluralMatch() {
        XCTAssertEqual(VoiceListParser.parse("apple banana egg").map(\.item), ["apple", "banana", "egg"])
    }
    func testSiriSingleSpeakableWholePhrase() {
        XCTAssertEqual(VoiceListParser.parse(titles: ["Milk butter eggs"]).map(\.item), ["milk", "butter", "eggs"])
    }
    func testTrailingUnknownIsOwnItem() {
        XCTAssertEqual(VoiceListParser.parse("milk eggs dragon fruit").map(\.item), ["milk", "eggs", "dragon fruit"])
    }

    // Real string from a device log: the spoken phrase was "butter, milk and eggs".
    func testRealLogButtermilkEggsSplits() {
        XCTAssertEqual(VoiceListParser.parse("Buttermilk eggs").map(\.item), ["butter", "milk", "eggs"])
    }
    func testButtermilkKeptWhenInHistory() {
        XCTAssertEqual(VoiceListParser.parse("Buttermilk eggs", known: ["Buttermilk"]).map(\.item), ["buttermilk", "eggs"])
    }
    func testGluedWordAlone() {
        XCTAssertEqual(VoiceListParser.parse("Buttermilk").map(\.item), ["butter", "milk"])
    }
    func testCompoundNotSplitIntoNonFood() {
        XCTAssertEqual(VoiceListParser.parse("pancakes").map(\.item), ["pancakes"])
        XCTAssertEqual(VoiceListParser.parse("popcorn").map(\.item), ["popcorn"])
    }
    func testSiriKitSeparateStrings() {
        XCTAssertEqual(VoiceListParser.parse(titles: ["Butter", "milk", "eggs"]).map(\.item), ["butter", "milk", "eggs"])
    }
}
