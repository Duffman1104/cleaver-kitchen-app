import XCTest

/// First-run experience: the skippable 3-screen intro, the Library empty
/// state, the "Add your first recipe" sources, and "Try a sample dinner"
/// (2 sample dishes → Cook Together with one combined timeline). Screenshots
/// go to the v2.1 handoff folder.
@MainActor
final class FirstRunUITests: XCTestCase {
    private let screenshotDir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["FIRSTRUN_SHOTS_DIR"] ?? NSTemporaryDirectory() + "cleaver-screenshots")

    override func setUp() { continueAfterFailure = false }

    private func launch(showIntro: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        var args = ["-UITestEmptyLibrary", "-UITestNoNotificationPrompt", "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if showIntro { args += ["-UITestShowIntro", "-hasSeenIntro", "NO"] } else { args += ["-hasSeenIntro", "YES"] }
        app.launchArguments += args
        app.launch()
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

    func testIntroHasThreeSkippableScreensThenShowsEmptyState() throws {
        let app = launch(showIntro: true)
        XCTAssertTrue(element(app, "intro-page-1").waitForExistence(timeout: 10), "intro didn't appear")
        XCTAssertTrue(element(app, "intro-skip").exists, "Skip missing on screen 1")
        try save("first-run-1-intro-cook-more-than-one-dish.png")

        element(app, "intro-next").tap()
        XCTAssertTrue(element(app, "intro-page-2").waitForExistence(timeout: 3))
        XCTAssertTrue(element(app, "intro-skip").exists, "Skip missing on screen 2")
        try save("first-run-2-intro-one-timeline.png")

        element(app, "intro-next").tap()
        XCTAssertTrue(element(app, "intro-page-3").waitForExistence(timeout: 3))
        XCTAssertTrue(element(app, "intro-skip").exists, "Skip missing on screen 3")
        try save("first-run-3-intro-step-by-step.png")

        XCTAssertTrue(element(app, "intro-try-sample").exists, "screen 3 should offer the sample dinner")
        element(app, "intro-own-recipes").tap()
        XCTAssertTrue(element(app, "empty-add-first-recipe").waitForExistence(timeout: 5), "intro should lead into the empty state")
        XCTAssertFalse(element(app, "intro-page-3").exists)
        try save("first-run-4-empty-library.png")
    }

    /// Spec acceptance: screen 3 "Try it with a sample dinner" reaches the built
    /// two-dish timeline directly (serve time preset one hour out).
    func testIntroSampleDinnerButtonOpensTimeline() throws {
        let app = launch(showIntro: true)
        XCTAssertTrue(element(app, "intro-next").waitForExistence(timeout: 10))
        element(app, "intro-next").tap()
        element(app, "intro-next").tap()
        XCTAssertTrue(element(app, "intro-try-sample").waitForExistence(timeout: 3))
        element(app, "intro-try-sample").tap()
        XCTAssertTrue(app.staticTexts["Cook Timeline"].waitForExistence(timeout: 20), "timeline didn't open from the intro")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Salmon'")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Potatoes'")).firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Cleaver Kitchen Pro"].exists, "no paywall in the walkthrough")
    }

    /// Settings > "How Cleaver Kitchen works" re-opens the intro (no sample buttons there).
    func testSettingsReopensIntro() throws {
        let app = launch(showIntro: false)
        app.openTab("Settings")
        let row = element(app, "settings-how-it-works")
        // 2.4.0: it lives in the Help section near the bottom of Settings.
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(element(app, "intro-page-1").waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "intro-skip").exists)
        element(app, "intro-next").tap()
        element(app, "intro-next").tap()
        XCTAssertFalse(element(app, "intro-try-sample").exists)
        element(app, "intro-next").tap() // Done
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "intro-page-1").exists)
    }

    func testSkipOnFirstScreenLeadsToEmptyState() {
        let app = launch(showIntro: true)
        XCTAssertTrue(element(app, "intro-skip").waitForExistence(timeout: 10))
        element(app, "intro-skip").tap()
        XCTAssertTrue(element(app, "empty-add-first-recipe").waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "empty-try-sample-dinner").exists)
    }

    func testAddFirstRecipeOffersLinkPhotoAndShareSheet() throws {
        let app = launch(showIntro: false)
        XCTAssertTrue(element(app, "empty-add-first-recipe").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "empty-library-description").exists)
        element(app, "empty-add-first-recipe").tap()
        XCTAssertTrue(app.buttons["From a link"].firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["From a photo"].firstMatch.exists)
        XCTAssertTrue(app.buttons["Share from another app"].firstMatch.exists)
        app.buttons["Share from another app"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Share from another app"].waitForExistence(timeout: 3))
        try save("first-run-5-share-howto.png")
        element(app, "share-howto-done").tap()
        // "From a link" opens the normal URL import sheet.
        element(app, "empty-add-first-recipe").tap()
        app.buttons["From a link"].firstMatch.tap()
        XCTAssertTrue(element(app, "import-url-field").waitForExistence(timeout: 5))
    }

    func testSampleDinnerOpensCookTogetherTimelineAndCanBeRemoved() throws {
        let app = launch(showIntro: false)
        XCTAssertTrue(element(app, "empty-try-sample-dinner").waitForExistence(timeout: 10))
        element(app, "empty-try-sample-dinner").tap()

        // Straight to the combined timeline of both dishes.
        XCTAssertTrue(app.staticTexts["Cook Timeline"].waitForExistence(timeout: 15), "timeline didn't open")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Salmon'")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Potatoes'")).firstMatch.exists)
        try save("first-run-6-sample-dinner-timeline.png")

        // Back to the picker: both dishes are ticked.
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Build Timeline (2 dishes)"].waitForExistence(timeout: 5))
        try save("first-run-7-sample-dinner-picker.png")
        app.buttons["Close"].tap()

        // Library: two tiles labelled Sample, plus the remove action.
        XCTAssertTrue(app.staticTexts["Lemon Garlic Sheet-Pan Salmon"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Rosemary Roasted Baby Potatoes"].exists)
        XCTAssertTrue(element(app, "remove-sample-recipes").exists)
        try save("first-run-8-sample-dinner-library.png")

        // Detail shows the Sample note. Open via the card's photo: tapping a
        // truncated title shows the full name instead (build 17+).
        app.descendants(matching: .any).matching(identifier: "recipe-card").element(boundBy: 0)
            .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
        XCTAssertTrue(element(app, "sample-recipe-note").waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "recipe-hero-photo").exists)
        try save("first-run-9-sample-recipe-detail.png")
        app.goBack()

        // Remove sample recipes → back to the empty state.
        element(app, "remove-sample-recipes").tap()
        app.alerts.buttons["Remove"].tap()
        XCTAssertTrue(element(app, "empty-add-first-recipe").waitForExistence(timeout: 5), "samples should be gone")
    }
}
