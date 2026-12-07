import XCTest

/// 2.2.0 iPad layouts, run on the iPad Pro 13" simulator in both
/// orientations. With PAD_SHOTS_DIR set, the portrait run also writes the
/// App Store captures (2064x2752) for the Library, recipe detail, Cooking
/// Mode, Meal Plan and Cook Together. On an iPhone these tests skip.
@MainActor
final class PadLayoutUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private var shotsDir: URL? {
        ProcessInfo.processInfo.environment["PAD_SHOTS_DIR"].map { URL(fileURLWithPath: $0) }
    }

    private func pause(_ s: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }

    private func launch(_ orientation: UIDeviceOrientation, extra: [String] = []) throws -> XCUIApplication {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad-only layout tests")
        XCUIDevice.shared.orientation = orientation
        let app = XCUIApplication()
        app.launchArguments += ["-UITestScreenshots", "-UITestForcePro", "-UITestNoNotificationPrompt", "-appearanceMode", "light",
                                "-UITestOwnedPhotosOnly", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extra
        app.launch()
        XCUIDevice.shared.orientation = orientation
        let stale = app.alerts.firstMatch
        if stale.waitForExistence(timeout: 2), stale.buttons["Cancel"].exists { stale.buttons["Cancel"].tap() }
        pause(1.5)
        return app
    }

    private func save(_ name: String, _ orientation: UIDeviceOrientation) throws {
        guard let dir = shotsDir, orientation == .portrait else { return }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: dir.appendingPathComponent(name), options: .atomic)
    }

    private func openTab(_ app: XCUIApplication, _ label: String) {
        // Wait for the tab (iPad tab bar can lag after a layout change), then tap.
        app.openTab(label, timeout: 5)
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
    }

    private func runLibraryDetailCooking(_ orientation: UIDeviceOrientation) throws {
        let app = try launch(orientation)
        XCTAssertTrue(app.descendants(matching: .any)["library-sidebar"].waitForExistence(timeout: 15), "iPad Library sidebar missing")
        XCTAssertTrue(app.buttons["cook-together-button"].exists)
        let pasta = app.staticTexts["Tuscan Chicken Pasta"].firstMatch
        XCTAssertTrue(pasta.waitForExistence(timeout: 8))
        try save("01-ipad-library.png", orientation)

        pasta.tap()
        XCTAssertTrue(app.descendants(matching: .any)["recipe-detail-ingredients-column"].waitForExistence(timeout: 8), "ingredients column missing")
        XCTAssertTrue(app.descendants(matching: .any)["recipe-detail-steps-column"].exists, "steps column missing")
        XCTAssertFalse(app.segmentedControls.buttons["Steps"].exists, "phone tabs should be gone on iPad")
        pause(0.8)
        try save("02-ipad-recipe-detail.png", orientation)

        app.buttons["Start Cooking"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["pad-cooking-side-panel"].waitForExistence(timeout: 8), "iPad Cooking Mode side panel missing")
        // The visible Next button (hidden keyboard-shortcut buttons share the label).
        let nexts = app.buttons.matching(identifier: "Next Step").allElementsBoundByIndex
        XCTAssertNotNil(nexts.first(where: { $0.isHittable }), "no visible Next button")
        nexts.first(where: { $0.isHittable })?.tap()
        XCTAssertTrue(app.staticTexts["Step 2 of 5"].waitForExistence(timeout: 3), "Next didn't advance")
        pause(1.0)
        try save("03-ipad-cooking-mode.png", orientation)
        app.buttons["Done"].firstMatch.tap()
    }

    func testLibraryDetailCookingPortrait() throws { try runLibraryDetailCooking(.portrait) }
    func testLibraryDetailCookingLandscape() throws { try runLibraryDetailCooking(.landscapeLeft) }

    private func runMealPlanShopping(_ orientation: UIDeviceOrientation) throws {
        let app = try launch(orientation)
        openTab(app, "Meal Plan")
        XCTAssertTrue(app.descendants(matching: .any)["meal-plan-day-column"].waitForExistence(timeout: 8), "Meal Plan side-by-side missing")
        let week = app.buttons["Week"].firstMatch
        if week.exists { week.tap(); pause(0.8) }
        try save("04-ipad-meal-plan.png", orientation)
        openTab(app, "Shopping")
        pause(1)
        openTab(app, "Settings")
        let row = app.descendants(matching: .any)["settings-icloud-status"]
        if !row.waitForExistence(timeout: 5) {
            // iPad mini portrait: the floating tab bar scrolls and Settings
            // sits past the ">" edge. Scroll the bar, then tap Settings.
            try? save("06-ipad-settings-offscreen.png", orientation)
            app.buttons["Timers"].firstMatch.swipeLeft()
            RunLoop.current.run(until: Date().addingTimeInterval(0.8))
            app.buttons.matching(identifier: "gearshape").firstMatch.tap()
        }
        let found = row.waitForExistence(timeout: 5)
        XCTAssertTrue(found, "iCloud status row missing")
    }

    func testMealPlanShoppingPortrait() throws { try runMealPlanShopping(.portrait) }
    func testMealPlanShoppingLandscape() throws { try runMealPlanShopping(.landscapeLeft) }

    /// Picks the first dish combination whose timeline has no note or
    /// warning (same approach as Capture215UITests.testE_CleanTimeline).
    private func runCookTogether(_ orientation: UIDeviceOrientation) throws {
        let app = try launch(orientation)
        let titles = ["Chopped Garden Salad", "Crispy Herb Potatoes", "Maple Dijon Salmon", "Roasted Tomato Soup", "Skillet Apple Crisp", "Tuscan Chicken Pasta"]
        var combos: [[String]] = []
        for a in 0..<titles.count { for b in (a + 1)..<titles.count { for c in (b + 1)..<titles.count { combos.append([titles[a], titles[b], titles[c]]) } } }
        for b in 0..<titles.count { for c in (b + 1)..<titles.count { combos.append([titles[b], titles[c]]) } }
        let entry = app.buttons["cook-together-button"]
        XCTAssertTrue(entry.waitForExistence(timeout: 15))
        for combo in combos {
            entry.tap()
            for title in combo {
                let row = app.staticTexts[title].firstMatch
                XCTAssertTrue(row.waitForExistence(timeout: 5), "missing \(title)")
                if !row.isHittable { app.swipeUp() }
                row.tap()
            }
            app.buttons["cook-together-build"].tap()
            XCTAssertTrue(app.buttons["start-cook-plan"].waitForExistence(timeout: 10))
            pause(1.0)
            let warn = app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] 'earlier than possible' OR label CONTAINS[c] 'before the other' OR label CONTAINS[c] 'too soon'")).firstMatch
            if !warn.exists {
                try save("05-ipad-cook-together.png", orientation)
                return
            }
            app.navigationBars.buttons.element(boundBy: 0).tap(); pause(0.5)
            let close = app.buttons["Close"].firstMatch
            if close.exists { close.tap() }
            pause(0.8)
        }
        XCTFail("every combination shows a timeline note")
    }

    func testCookTogetherPortrait() throws { try runCookTogether(.portrait) }
    func testCookTogetherLandscape() throws { try runCookTogether(.landscapeLeft) }
}
