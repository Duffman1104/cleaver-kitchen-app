import XCTest

/// 2.3.1: taking a recipe's items off the shopping list. The default keeps
/// what the user added by hand or put in a store; "remove all" takes every
/// item from the recipe. Items with no recipe are never touched.
@MainActor
final class RecipeItemRemovalUITests: XCTestCase {
    private let shotsDir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHARE_EXPORT_DIR"]
        ?? NSTemporaryDirectory() + "cleaver-screenshots")
    private let keepTitle = "Remove recipe items only, keep my store items"

    override func setUp() { continueAfterFailure = false }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestRecipeShopping", "-UITestNoNotificationPrompt", "-hasSeenIntro", "YES",
                                "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    private func save(_ name: String) throws {
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        try FileManager.default.createDirectory(at: shotsDir, withIntermediateDirectories: true)
        try XCUIScreen.main.screenshot().pngRepresentation
            .write(to: shotsDir.appendingPathComponent("\(UITestDevice.isPad ? "ipad" : "iphone")-\(name)"), options: .atomic)
    }

    /// Rows read "12 oz rigatoni", so match by label.
    private func row(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label ENDSWITH[c] %@", name)).firstMatch
    }

    private func dumpIfMissing(_ app: XCUIApplication, _ e: XCUIElement, _ name: String) -> Bool {
        if e.waitForExistence(timeout: 8) { return true }
        if let diag = ProcessInfo.processInfo.environment["UITEST_DIAG_DIR"] {
            try? FileManager.default.createDirectory(atPath: diag, withIntermediateDirectories: true)
            try? app.debugDescription.write(toFile: diag + "/\(name).txt", atomically: true, encoding: .utf8)
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: diag + "/\(name).png"))
        }
        return false
    }

    private func listed(_ app: XCUIApplication) -> Set<String> {
        Set(["rigatoni", "parmesan", "basil", "paper towels", "bananas"].filter { row(app, $0).exists })
    }

    private func button(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    func testRemoveFromRecipeKeepsMyStoreItemsByDefault() throws {
        let app = launch()
        let name = UITestDevice.isPad ? "ipad" : "iphone"
        app.openTab("Shopping")
        XCTAssertTrue(dumpIfMissing(app, row(app, "rigatoni"), "rm-\(name)"))
        XCTAssertEqual(listed(app), ["rigatoni", "parmesan", "basil", "paper towels", "bananas"])

        app.openTab("Library")
        let card = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Weeknight Rigatoni'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        card.tap()
        let remove = app.buttons["remove-recipe-from-shopping"]
        for _ in 0..<4 where !(remove.exists && remove.isHittable) { app.swipeUp() }
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "Remove from Shopping List missing on a recipe with items on the list")
        remove.tap()
        XCTAssertTrue(button(app, keepTitle).waitForExistence(timeout: 5))
        XCTAssertTrue(button(app, "Remove all items from this recipe").exists)
        try save("remove-recipe-items-choice.png")
        button(app, keepTitle).tap()
        XCTAssertFalse(remove.waitForExistence(timeout: 2) && remove.isHittable, "the recipe still has items on the list")

        app.openTab("Shopping")
        XCTAssertTrue(row(app, "parmesan").waitForExistence(timeout: 5))
        XCTAssertEqual(listed(app), ["parmesan", "basil", "paper towels", "bananas"], "only the recipe-only item should go")
    }

    func testRemoveAllRecipeItemsFromShoppingList() throws {
        let app = launch()
        let name = UITestDevice.isPad ? "ipad" : "iphone"
        app.openTab("Shopping")
        XCTAssertTrue(dumpIfMissing(app, row(app, "rigatoni"), "rm-\(name)"))
        app.buttons["shopping-more-menu"].tap()
        let menuItem = app.buttons["shopping-remove-recipe-items"]
        XCTAssertTrue(menuItem.waitForExistence(timeout: 5))
        menuItem.tap()
        XCTAssertTrue(button(app, keepTitle).waitForExistence(timeout: 5))
        let all = button(app, "Remove all items from these recipes")
        XCTAssertTrue(all.exists)
        all.tap()
        XCTAssertTrue(row(app, "paper towels").waitForExistence(timeout: 5))
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        XCTAssertEqual(listed(app), ["paper towels", "bananas"], "items with no recipe must stay")
        // Nothing left from a recipe: the option goes away.
        app.buttons["shopping-more-menu"].tap()
        XCTAssertFalse(app.buttons["shopping-remove-recipe-items"].waitForExistence(timeout: 2))
    }
}
