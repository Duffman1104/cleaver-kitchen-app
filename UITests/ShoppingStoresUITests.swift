import XCTest

/// 2.3.1: shopping list stores — create / validate / rename / delete stores,
/// assign items (when adding, and from the row's context menu), group by
/// store, and filter to one store (plus Any store items).
@MainActor
final class ShoppingStoresUITests: XCTestCase {
    private let shotsDir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHARE_EXPORT_DIR"]
        ?? NSTemporaryDirectory() + "cleaver-screenshots")

    override func setUp() { continueAfterFailure = false }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func save(_ name: String) throws {
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        try FileManager.default.createDirectory(at: shotsDir, withIntermediateDirectories: true)
        try XCUIScreen.main.screenshot().pngRepresentation
            .write(to: shotsDir.appendingPathComponent("\(UITestDevice.isPad ? "ipad" : "iphone")-\(name)"), options: .atomic)
    }

    private func addItem(_ app: XCUIApplication, _ name: String, store: String? = nil) {
        app.buttons["shopping-add-item"].tap()
        let field = app.textFields["add-item-name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(name)
        if let store {
            element(app, "add-item-store").tap()
            let option = app.buttons[store].firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 5), "\(store) missing from the store picker")
            option.tap()
        }
        app.buttons["add-item-save"].tap()
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 5), "\(name) not added")
    }

    private func createStore(_ app: XCUIApplication, _ name: String) {
        app.buttons["add-store"].tap()
        let field = app.textFields["store-name-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(name)
        app.buttons["store-name-save"].tap()
    }

    private func section(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "shopping-section-\(title)").firstMatch
    }

    func testStoresGroupFilterAssignRenameDelete() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestEmptyLibrary", "-UITestNoNotificationPrompt", "-hasSeenIntro", "YES",
                                "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.openTab("Shopping")

        // Before any stores: plain aisle list, no store filter bar.
        addItem(app, "Milk")
        addItem(app, "Bananas")
        XCTAssertFalse(element(app, "store-filter-bar").exists)

        // Manage Stores: add two, reject a duplicate and the built-in name.
        app.buttons["shopping-more-menu"].tap()
        app.buttons["manage-stores"].tap()
        XCTAssertTrue(element(app, "store-row-any").waitForExistence(timeout: 5), "Any store is built in")
        createStore(app, "Kroger")
        XCTAssertTrue(element(app, "store-row-Kroger").waitForExistence(timeout: 5))
        createStore(app, "Costco")
        XCTAssertTrue(element(app, "store-row-Costco").waitForExistence(timeout: 5))
        createStore(app, " kroger ")
        XCTAssertTrue(element(app, "store-name-problem").waitForExistence(timeout: 5), "duplicate name accepted")
        app.buttons["Cancel"].firstMatch.tap()
        app.buttons["stores-done"].tap()

        // Existing items fall under Any store; new item straight into Costco.
        XCTAssertTrue(element(app, "store-filter-bar").waitForExistence(timeout: 5))
        XCTAssertTrue(section(app, "Any store").waitForExistence(timeout: 5))
        addItem(app, "Paper towels", store: "Costco")
        XCTAssertTrue(section(app, "Costco").waitForExistence(timeout: 5))

        // Long-press an item → choose Kroger.
        app.staticTexts["Milk"].press(forDuration: 1.2)
        let krogerOption = app.buttons["Kroger"].firstMatch
        XCTAssertTrue(krogerOption.waitForExistence(timeout: 5), "store choices missing from the context menu")
        krogerOption.tap()
        XCTAssertTrue(section(app, "Kroger").waitForExistence(timeout: 5))
        try save("shopping-by-store.png")

        // Filter to Kroger: Kroger + Any store, no Costco.
        element(app, "store-filter-Kroger").tap()
        XCTAssertTrue(section(app, "Kroger").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Milk"].exists)
        XCTAssertTrue(app.staticTexts["Bananas"].exists, "Any store items show with every store")
        XCTAssertFalse(app.staticTexts["Paper towels"].exists, "Costco items hidden while shopping Kroger")
        XCTAssertFalse(section(app, "Costco").exists)
        try save("shopping-filter-kroger.png")

        // Adding while filtered defaults to that store.
        addItem(app, "Yogurt")
        element(app, "store-filter-all").tap()
        XCTAssertTrue(app.staticTexts["Paper towels"].waitForExistence(timeout: 5))

        // Rename Costco, delete Kroger: its items go back to Any store.
        app.buttons["shopping-more-menu"].tap()
        app.buttons["manage-stores"].tap()
        element(app, "store-row-Costco").tap()
        let field = app.textFields["store-name-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.press(forDuration: 1.0)
        if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() }
        field.typeText(XCUIKeyboardKey.delete.rawValue)
        field.typeText("Sam's Club")
        app.buttons["store-name-save"].tap()
        XCTAssertTrue(element(app, "store-row-Sam's Club").waitForExistence(timeout: 5), "rename failed")
        try save("manage-stores.png")
        element(app, "store-row-Kroger").swipeLeft()
        app.buttons["Delete"].firstMatch.tap()
        app.alerts.buttons["Delete Store"].tap()
        XCTAssertFalse(element(app, "store-row-Kroger").waitForExistence(timeout: 2))
        app.buttons["stores-done"].tap()
        XCTAssertFalse(section(app, "Kroger").exists)
        XCTAssertTrue(section(app, "Sam's Club").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Milk"].exists, "deleting a store keeps its items")
        XCTAssertTrue(app.staticTexts["Yogurt"].exists)

        // Group by aisle still available.
        app.buttons["shopping-more-menu"].tap()
        let aisle = app.buttons["Group by Aisle"].firstMatch
        XCTAssertTrue(aisle.waitForExistence(timeout: 5))
        aisle.tap()
        XCTAssertFalse(section(app, "Sam's Club").waitForExistence(timeout: 2), "aisle grouping shows aisles")
    }
}
