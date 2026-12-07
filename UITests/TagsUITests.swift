import XCTest

/// 2.6.0 tags rework, on the `-UITestLibraryDemo` library: auto tag chips,
/// multi-select "match all" filtering, Clear, the All Tags sheet + Manage
/// Tags, and adding a tag of your own on a recipe.
@MainActor
final class TagsUITests: XCTestCase {
    /// Screenshots go here (never into a handoff folder by default).
    private let screenshotDir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TAGS_SHOTS_DIR"]
        ?? NSTemporaryDirectory() + "cleaver-tags-shots")

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestLibraryDemo", "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-libraryLayout", "alphabetical"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Apple Fritters"].waitForExistence(timeout: 10), "demo library didn't load")
        return app
    }

    private func save(_ name: String) {
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        try? FileManager.default.createDirectory(at: screenshotDir, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: screenshotDir.appendingPathComponent(name), options: .atomic)
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// A tag chip in the Library row, by its visible name.
    private func chip(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        app.buttons.matching(identifier: "tag-chip").matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    private func scrollChipIntoView(_ app: XCUIApplication, _ target: XCUIElement) {
        let row = element(app, "tag-browser-chip")
        var tries = 0
        while !target.isHittable && tries < 6 {
            row.coordinate(withNormalizedOffset: CGVector(dx: 6, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)))
            tries += 1
        }
    }

    func testAutoTagChipsFilterMatchAllAndClear() {
        let app = launch()
        XCTAssertTrue(element(app, "tag-browser-chip").waitForExistence(timeout: 5), "tag row missing")
        let italian = chip(app, "Italian")
        XCTAssertTrue(italian.waitForExistence(timeout: 5), "auto tag Italian missing")
        XCTAssertTrue(italian.label.contains("auto tag"), "auto chips are announced as auto tags: \(italian.label)")
        save("tags-1-library-row.png")

        italian.tap()
        XCTAssertTrue(element(app, "tag-clear-chip").waitForExistence(timeout: 3), "Clear chip missing after selecting a tag")
        XCTAssertTrue(app.staticTexts["Tuscan Chicken Pasta"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Baked Ziti with Italian Sausage"].exists)
        XCTAssertFalse(app.staticTexts["Apple Fritters"].exists, "non-Italian recipe still showing")

        // Match all: Italian + Chicken leaves only the Tuscan chicken pasta.
        let chicken = chip(app, "Chicken")
        scrollChipIntoView(app, chicken)
        XCTAssertTrue(chicken.exists, "Chicken chip missing while Italian is selected")
        chicken.tap()
        XCTAssertTrue(app.staticTexts["Tuscan Chicken Pasta"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Baked Ziti with Italian Sausage"].exists, "match-all should drop the ziti")
        save("tags-2-italian-and-chicken.png")

        element(app, "tag-clear-chip").tap()
        XCTAssertTrue(app.staticTexts["Apple Fritters"].waitForExistence(timeout: 3), "Clear didn't restore the Library")
    }

    func testSearchOffersTagsAndMatchesTagNames() {
        let app = launch()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("slow cook")
        XCTAssertTrue(element(app, "tag-search-suggestion").waitForExistence(timeout: 3), "no tag suggestion for 'slow cook'")
        XCTAssertTrue(app.staticTexts["Slow Cooker Chicken and Rice"].exists)
        save("tags-3-search-suggestion.png")
        element(app, "tag-search-suggestion").tap()
        XCTAssertTrue(element(app, "tag-clear-chip").waitForExistence(timeout: 3), "suggestion didn't become a tag filter")
    }

    func testAllTagsSheetAndManageTags() {
        let app = launch()
        element(app, "tag-browser-chip").tap()
        XCTAssertTrue(app.navigationBars["Tags"].waitForExistence(timeout: 3), "All Tags sheet didn't open")
        XCTAssertTrue(app.staticTexts["Cuisine"].exists || app.buttons["Cuisine"].exists || app.otherElements["Cuisine"].exists,
                      "auto tags aren't grouped")
        save("tags-4-all-tags-sheet.png")
        let manage = element(app, "manage-tags-link")
        var swipes = 0
        while !manage.isHittable && swipes < 6 { app.swipeUp(); swipes += 1 }
        manage.tap()
        XCTAssertTrue(app.navigationBars["Manage Tags"].waitForExistence(timeout: 3))
        XCTAssertTrue(element(app, "show-auto-tags-toggle").exists)
        save("tags-5-manage-tags.png")
    }

    func testAddOwnTagOnRecipe() {
        let app = launch()
        app.staticTexts["Apple Fritters"].tap()
        let edit = element(app, "recipe-edit-tags")
        var swipes = 0
        while !edit.waitForExistence(timeout: 1) && swipes < 4 { app.swipeUp(); swipes += 1 }
        while !edit.isHittable && swipes < 6 { app.swipeUp(); swipes += 1 }
        edit.tap()
        let field = element(app, "tag-editor-field")
        XCTAssertTrue(field.waitForExistence(timeout: 3), "tag editor didn't open")
        field.tap()
        field.typeText("Date Night")
        element(app, "tag-editor-add").tap()
        XCTAssertTrue(app.buttons["Remove tag Date Night"].waitForExistence(timeout: 3), "new tag not on the recipe")
        save("tags-6-editor.png")
        element(app, "tag-editor-done").tap()
        XCTAssertTrue(app.buttons["Remove tag Date Night"].waitForExistence(timeout: 3), "new tag not shown on the recipe screen")
        save("tags-7-recipe-detail.png")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(chip(app, "Date Night").waitForExistence(timeout: 3), "new tag not in the Library row")
    }
}
