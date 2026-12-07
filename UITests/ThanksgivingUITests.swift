import XCTest

/// 2.3.0 Thanksgiving practice run: the 5-dish sample menu from the empty
/// Library, Settings and the `cleaver://sample/thanksgiving` deep link (App
/// Store In-App Event), plus App Store captures of its Cook Together plan.
/// Runs as a free user (no -UITestForcePro): sample menus aren't limited.
@MainActor
final class ThanksgivingUITests: XCTestCase {
    private let shotsDir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["THANKSGIVING_SHOTS_DIR"]
        ?? NSTemporaryDirectory() + "cleaver-screenshots")

    override func setUp() { continueAfterFailure = false }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestEmptyLibrary", "-UITestNoNotificationPrompt", "-hasSeenIntro", "YES",
                                "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func text(_ app: XCUIApplication, containing s: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", s)).firstMatch
    }

    private func save(_ name: String) throws {
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        try FileManager.default.createDirectory(at: shotsDir, withIntermediateDirectories: true)
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: shotsDir.appendingPathComponent("\(device)-\(name)"), options: .atomic)
    }

    private func assertThanksgivingTimeline(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.staticTexts["Cook Timeline"].waitForExistence(timeout: 20), "timeline didn't open", file: file, line: line)
        for name in ["Turkey", "Stuffing", "Mashed", "Green Beans", "Pumpkin Pie"] {
            XCTAssertTrue(text(app, containing: name).waitForExistence(timeout: 5), "\(name) missing from the plan", file: file, line: line)
        }
    }

    private func backToPickerExpectFive(_ app: XCUIApplication) {
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Build Timeline (5 dishes)"].waitForExistence(timeout: 5), "all 5 dishes should stay ticked for a free user")
    }

    func testEmptyLibraryThanksgivingOpensFiveDishPlanForFreeUser() throws {
        let app = launch()
        XCTAssertTrue(element(app, "empty-try-thanksgiving").waitForExistence(timeout: 10))
        element(app, "empty-try-thanksgiving").tap()
        assertThanksgivingTimeline(app)
        backToPickerExpectFive(app)
        XCTAssertFalse(element(app, "cook-together-pro-note-button").exists, "no Pro trimming for sample menus")
        app.buttons["Close"].tap()
        // Exactly five recipes in the library (the All chip counts them).
        XCTAssertTrue(element(app, "remove-sample-recipes").waitForExistence(timeout: 5))
        XCTAssertTrue(allChip(app, 5).waitForExistence(timeout: 5), "library should hold exactly 5 recipes")
    }

    /// Note: `XCUIApplication.open(_:)` relaunches the app (same launch
    /// arguments, so the library is reset), so this covers the cold-launch
    /// link; repeat adds go through Settings (same `openSampleMenu` path).
    func testDeepLinkAddsOnceAndOpensPlan() throws {
        let app = launch()
        XCTAssertTrue(element(app, "empty-try-thanksgiving").waitForExistence(timeout: 10))
        app.open(URL(string: "cleaver://sample/thanksgiving")!)
        assertThanksgivingTimeline(app)
        backToPickerExpectFive(app)
        app.buttons["Close"].tap()
        XCTAssertTrue(element(app, "remove-sample-recipes").waitForExistence(timeout: 5))
        XCTAssertTrue(allChip(app, 5).waitForExistence(timeout: 5), "library should hold exactly 5 recipes")
        // Adding Thanksgiving again doesn't duplicate anything.
        openSettingsEntry(app, "settings-try-thanksgiving")
        assertThanksgivingTimeline(app)
        backToPickerExpectFive(app)
        app.buttons["Close"].tap()
        // The weeknight sample adds just its 2 dishes.
        openSettingsEntry(app, "settings-try-sample-dinner")
        XCTAssertTrue(app.staticTexts["Cook Timeline"].waitForExistence(timeout: 20))
        XCTAssertTrue(text(app, containing: "Salmon").exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Build Timeline (2 dishes)"].waitForExistence(timeout: 5))
        app.buttons["Close"].tap()
        app.buttons["Library"].firstMatch.tap()
        XCTAssertTrue(allChip(app, 7).waitForExistence(timeout: 5), "library should hold exactly 7 recipes")
    }

    private func allChip(_ app: XCUIApplication, _ n: Int) -> XCUIElement {
        // iPhone: "All (n)" filter chip. iPad: sidebar "All Recipes" row with its count.
        app.descendants(matching: .any).matching(NSPredicate(
            format: "label == %@ OR (label BEGINSWITH 'All Recipes' AND label ENDSWITH %@) OR (label == 'All Recipes' AND value == %@)",
            "All (\(n))", "\(n)", "\(n)")).firstMatch
    }

    private func openSettingsEntry(_ app: XCUIApplication, _ id: String) {
        // iPhone: bottom tab bar; iPad: top tab bar exposes plain buttons.
        let tab = app.tabBars.buttons["Settings"]
        if tab.waitForExistence(timeout: 3) { tab.tap() } else { app.buttons["Settings"].firstMatch.tap() }
        let entry = element(app, id)
        _ = entry.waitForExistence(timeout: 5)
        for _ in 0..<6 where !(entry.exists && entry.isHittable) { app.swipeUp() }
        entry.tap()
    }

    func testSettingsEntryOpensThanksgivingPlan() throws {
        let app = launch()
        XCTAssertTrue(element(app, "empty-try-thanksgiving").waitForExistence(timeout: 10))
        openSettingsEntry(app, "settings-try-thanksgiving")
        assertThanksgivingTimeline(app)
    }

    /// App Store captures (owned illustrations only). Run with the status
    /// bar overridden to 9:41.
    func testCaptureThanksgivingScreens() throws {
        let app = launch()
        XCTAssertTrue(element(app, "empty-try-thanksgiving").waitForExistence(timeout: 10))
        try save("00-empty-library.png")
        app.open(URL(string: "cleaver://sample/thanksgiving")!)
        assertThanksgivingTimeline(app)
        try save("01-thanksgiving-timeline.png")
        if app.buttons["By dish"].waitForExistence(timeout: 2) {
            app.buttons["By dish"].tap()
            try save("02-thanksgiving-by-dish.png")
            app.buttons["By time"].tap()
        }
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Build Timeline (5 dishes)"].waitForExistence(timeout: 5))
        try save("03-thanksgiving-picker.png")
        app.buttons["Close"].tap()
        XCTAssertTrue(element(app, "remove-sample-recipes").waitForExistence(timeout: 5))
        try save("04-thanksgiving-library.png")
    }
}
