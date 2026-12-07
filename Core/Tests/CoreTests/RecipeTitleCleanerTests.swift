import XCTest
@testable import Core

final class RecipeTitleCleanerTests: XCTestCase {
    func testCleans() {
        XCTAssertEqual(RecipeTitleCleaner.clean("Bruschetta Recipe"), "Bruschetta")
        XCTAssertEqual(RecipeTitleCleaner.clean("Easy Chicken Pot Pie"), "Chicken Pot Pie")
        XCTAssertEqual(RecipeTitleCleaner.clean("The Best Banana Bread Recipe (Video)"), "Banana Bread")
        XCTAssertEqual(RecipeTitleCleaner.clean("Easy Peasy"), "Easy Peasy")
        XCTAssertEqual(RecipeTitleCleaner.clean("Easy Lasagna"), "Easy Lasagna")
        XCTAssertEqual(RecipeTitleCleaner.clean("Recipe"), "Recipe")
        XCTAssertEqual(RecipeTitleCleaner.clean("Recipe for Disaster Cake"), "Recipe for Disaster Cake")
    }
}
