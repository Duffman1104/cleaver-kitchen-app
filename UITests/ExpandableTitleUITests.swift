import XCTest

/// Long recipe names: tap a truncated title to see the full name; long-press
/// is reserved for context menus (e.g. Delete on Library cards). VoiceOver
/// always gets the full string.
@MainActor
final class ExpandableTitleUITests: XCTestCase {
    private let longTitle = "Simple One-Skillet Chicken with Creamy Garlic Spinach and Tomatoes"

    override func setUp() { continueAfterFailure = false }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestEmptyLibrary", "-UITestNoNotificationPrompt",
            "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10))
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func importLongNamedRecipe(_ app: XCUIApplication) {
        app.navigationBars.buttons["Import"].tap()
        let fromURL = app.buttons["From URL / Pinterest"].exists ? app.buttons["From URL / Pinterest"] : app.buttons["From URL"]
        fromURL.tap()
        if element(app, "import-mode-picker").waitForExistence(timeout: 3) {
            app.buttons["Text"].tap()
        }
        let editor = element(app, "import-text-field")
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText("""
        \(longTitle)

        Ingredients
        - 2 chicken breasts
        - 2 cups spinach

        Instructions
        1. Cook the chicken.
        2. Wilt the spinach.
        """)
        element(app, "import-confirm").tap()
        XCTAssertTrue(app.staticTexts["Review Import"].waitForExistence(timeout: 10))
        app.buttons["Save"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Simple One-Skillet")).firstMatch.waitForExistence(timeout: 10))
    }

    func testLibraryCardTapShowsFullTitleWithoutOpeningDeleteMenu() {
        let app = launch()
        importLongNamedRecipe(app)

        let cardTitle = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", longTitle)).firstMatch
        XCTAssertTrue(cardTitle.waitForExistence(timeout: 5))
        cardTitle.tap()

        // Full-name popover — not the context menu.
        XCTAssertTrue(app.staticTexts[longTitle].waitForExistence(timeout: 3), "full title popover didn't appear on tap")
        XCTAssertFalse(app.buttons["Delete Recipe"].exists, "delete context menu should not open on title tap")
        XCTAssertFalse(app.menus.buttons["Delete Recipe"].exists)
    }

    func testLibraryCardLongPressStillOffersDelete() {
        let app = launch()
        importLongNamedRecipe(app)

        let card = element(app, "recipe-card")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        // Long-press the image area (not the title button) so the card's
        // context menu opens without the title popover stealing the gesture.
        card.press(forDuration: 1.0)
        let delete = app.buttons["Delete Recipe"]
        XCTAssertTrue(delete.waitForExistence(timeout: 3), "card long-press should still show Delete")
    }

    func testRecipeDetailNavTitleTapShowsFullTitle() {
        let app = launch()
        importLongNamedRecipe(app)

        // Open via the photo/card body: tap the recipe-card accessibility id's
        // coordinate near the top (image), not the title button.
        let card = element(app, "recipe-card")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()

        let navTitle = element(app, "nav-recipe-title")
        XCTAssertTrue(navTitle.waitForExistence(timeout: 8), "inline expandable nav title missing")
        XCTAssertEqual(navTitle.label, longTitle)
        navTitle.tap()
        XCTAssertTrue(app.staticTexts[longTitle].waitForExistence(timeout: 3), "full title popover didn't appear on detail tap")
    }
}
