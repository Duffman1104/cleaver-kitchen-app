import XCTest

/// Smart A–Z filing: the "Filed under" row on Review Import (auto letter
/// that follows the title, manual override that sticks), and the same row
/// on Recipe detail with "Reset to Automatic" and rename.
@MainActor
final class FilingLetterUITests: XCTestCase {
    private let screenshotDir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["FILING_SHOTS_DIR"] ?? NSTemporaryDirectory() + "cleaver-screenshots")

    private let cheesecakeText = """
    Burnt Basque Cheesecake

    Ingredients
    - 2 lb cream cheese
    - 1 1/2 cups sugar
    - 5 eggs
    - 2 cups heavy cream

    Instructions
    1. Heat the oven to 400F.
    2. Beat everything smooth and pour into a lined pan.
    3. Bake for 60 minutes until deeply browned.
    """

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestEmptyLibrary", "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10))
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func save(_ name: String) throws {
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        try FileManager.default.createDirectory(at: screenshotDir, withIntermediateDirectories: true)
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: screenshotDir.appendingPathComponent(name), options: .atomic)
    }

    private func filedUnder(_ app: XCUIApplication) -> String {
        element(app, "filing-letter-menu").label
    }

    private func waitForFiled(_ app: XCUIApplication, _ letter: String, file: StaticString = #filePath, line: UInt = #line) {
        let menu = element(app, "filing-letter-menu")
        let predicate = NSPredicate(format: "label == %@", "Filed under \(letter)")
        let ok = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: menu)], timeout: 5) == .completed
        XCTAssertTrue(ok, "expected 'Filed under \(letter)', got '\(menu.label)'", file: file, line: line)
    }

    private func pick(_ app: XCUIApplication, _ letter: String) {
        element(app, "filing-letter-menu").tap()
        var option = element(app, "filing-letter-\(letter)")
        if !option.waitForExistence(timeout: 3) { option = app.buttons[letter] }
        XCTAssertTrue(option.waitForExistence(timeout: 3), "letter \(letter) missing from the picker")
        if !option.isHittable { app.swipeUp() }
        option.tap()
    }

    private func scrollTo(_ app: XCUIApplication, _ identifier: String) {
        let target = element(app, identifier)
        var tries = 0
        while !(target.exists && target.isHittable) && tries < 6 {
            app.swipeUp()
            tries += 1
        }
        XCTAssertTrue(target.isHittable, "\(identifier) not reachable")
    }

    private func importCheesecake(_ app: XCUIApplication) {
        let menu = app.navigationBars.buttons["Import"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        app.buttons["From Pasted Text"].tap()
        let editor = element(app, "import-text-field")
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText(cheesecakeText)
        element(app, "import-confirm").tap()
        XCTAssertTrue(app.staticTexts["Review Import"].waitForExistence(timeout: 10))
    }

    private func setReviewTitle(_ app: XCUIApplication, _ title: String) {
        let field = element(app, "review-title")
        field.tap()
        if let current = field.value as? String, !current.isEmpty {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        field.typeText(title)
    }

    func testReviewImportSuggestsLetterFollowsTitleAndSavesOverride() throws {
        let app = launch()
        importCheesecake(app)

        // Smart auto-filing: Burnt + Basque are skipped.
        waitForFiled(app, "C")
        XCTAssertTrue(element(app, "filing-letter-mode").label.hasPrefix("Automatic"))
        try save("filing-1-review-auto-C.png")

        // Automatic follows the title as it's edited.
        setReviewTitle(app, "Classic Tiramisu")
        waitForFiled(app, "T")
        setReviewTitle(app, "Burnt Basque Cheesecake")
        waitForFiled(app, "C")

        // Manual pick sticks through a title edit.
        pick(app, "B")
        waitForFiled(app, "B")
        XCTAssertTrue(element(app, "filing-letter-mode").label.hasPrefix("Chosen by you"))
        try save("filing-2-review-override-B.png")
        setReviewTitle(app, "Burnt Basque Cheesecake (Viña style)")
        waitForFiled(app, "B")

        app.buttons["Save"].tap()
        XCTAssertTrue(element(app, "library-section-B").waitForExistence(timeout: 10), "saved recipe should file under B")
        XCTAssertFalse(element(app, "library-section-C").exists)
        try save("filing-3-library-B.png")

        // Detail shows the override; Reset returns it to automatic (C).
        // Open via the card's photo: tapping a truncated title shows the full
        // name instead (build 17+).
        element(app, "recipe-card").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
        scrollTo(app, "filing-letter-menu")
        waitForFiled(app, "B")
        XCTAssertTrue(element(app, "filing-letter-reset").exists)
        try save("filing-4-detail-override.png")
        element(app, "filing-letter-reset").tap()
        waitForFiled(app, "C")
        XCTAssertFalse(element(app, "filing-letter-reset").exists)

        app.goBack()
        XCTAssertTrue(element(app, "library-section-C").waitForExistence(timeout: 5), "reset recipe should file under C")
    }

    func testDetailOverrideSurvivesRenameUntilReset() throws {
        let app = launch()
        importCheesecake(app)
        app.buttons["Save"].tap()
        XCTAssertTrue(element(app, "library-section-C").waitForExistence(timeout: 10))

        // Open via the card's photo: tapping a truncated title shows the full
        // name instead (build 17+).
        element(app, "recipe-card").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
        scrollTo(app, "filing-letter-menu")
        waitForFiled(app, "C")
        pick(app, "B")
        waitForFiled(app, "B")

        // Rename (toolbar; may live in the overflow menu).
        var rename = app.buttons["recipe-rename"]
        if !rename.waitForExistence(timeout: 2) {
            app.navigationBars.buttons["More"].tap()
            rename = app.buttons["Rename"]
        }
        XCTAssertTrue(rename.waitForExistence(timeout: 3))
        rename.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        if let current = field.value as? String, !current.isEmpty {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        field.typeText("Smoky Tomato Soup")
        app.alerts.buttons.matching(NSPredicate(format: "label == %@", "Rename")).allElementsBoundByIndex.last?.tap()
        // iPad's detail column may show the title as text rather than a bar id.
        XCTAssertTrue(app.navigationBars["Smoky Tomato Soup"].waitForExistence(timeout: 5)
                      || app.staticTexts["Smoky Tomato Soup"].firstMatch.waitForExistence(timeout: 2))

        scrollTo(app, "filing-letter-menu")
        waitForFiled(app, "B") // override kept through the rename
        try save("filing-5-renamed-keeps-B.png")
        element(app, "filing-letter-reset").tap()
        waitForFiled(app, "T") // automatic for the new title: Smoky is skipped
        XCTAssertTrue(element(app, "filing-letter-mode").label.hasPrefix("Automatic"))
    }
}
