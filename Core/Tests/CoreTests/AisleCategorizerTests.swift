import XCTest
@testable import Core

final class AisleCategorizerTests: XCTestCase {
    func a(_ s: String) -> String { AisleCategorizer.aisle(forItem: s) }

    func testCommonItems() {
        XCTAssertEqual(a("coffee"), "Beverages")
        XCTAssertEqual(a("eggplant"), "Produce")
        XCTAssertEqual(a("eggs"), "Dairy")
        XCTAssertEqual(a("chicken broth"), "Pantry")
        XCTAssertEqual(a("boneless chicken breasts"), "Meat & Seafood")
        XCTAssertEqual(a("peanut butter"), "Pantry")
        XCTAssertEqual(a("unsalted butter"), "Dairy")
        XCTAssertEqual(a("red bell pepper"), "Produce")
        XCTAssertEqual(a("freshly ground black pepper"), "Spices")
        XCTAssertEqual(a("frozen peas"), "Frozen")
        XCTAssertEqual(a("strawberries"), "Produce")
        XCTAssertEqual(a("tomatoes"), "Produce")
        XCTAssertEqual(a("garlic powder"), "Spices")
        XCTAssertEqual(a("paper towels"), "Household")
        XCTAssertEqual(a("mystery item"), "Other")
    }

    func testStoreOrder() {
        let sorted = ["Other", "Dairy", "Produce", "Beverages", "Zeta"].sorted(by: AisleCategorizer.areInStoreOrder)
        XCTAssertEqual(sorted, ["Produce", "Dairy", "Beverages", "Zeta", "Other"])
    }
}

final class AisleMemoryTests: XCTestCase {
    override func setUp() {
        AisleMemory.defaults = UserDefaults(suiteName: "AisleMemoryTests")!
        AisleMemory.forgetAll()
    }
    override func tearDown() {
        AisleMemory.forgetAll()
        AisleMemory.defaults = .standard
    }

    func testRememberedAisleWins() {
        XCTAssertEqual(AisleCategorizer.aisle(forItem: "Coffee beans"), "Beverages")
        AisleMemory.remember("Pantry", for: "coffee bean")
        XCTAssertEqual(AisleCategorizer.aisle(forItem: "Coffee Beans"), "Pantry")
        XCTAssertEqual(AisleCategorizer.guessedAisle(forItem: "Coffee Beans"), "Beverages")
        XCTAssertEqual(AisleCategorizer.aisle(forItem: "coffee"), "Beverages")
    }
}
