import XCTest

/// Live end-to-end: paste the recipesbycarol link (no Recipe JSON-LD) and
/// check Review Import shows the real recipe — 12 ingredients, 8 steps, a
/// "30 sec" timer — and none of the page chrome. Needs network.
@MainActor
final class WebImportLiveUITests: XCTestCase {
    private let shotsDir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["IMPORT_SHOTS_DIR"]
        ?? NSTemporaryDirectory() + "cleaver-screenshots")
    static let carolURL = "https://recipesbycarol.com/chinese-ground-beef-and-cabbage-stir-fry/"

    override func setUp() { continueAfterFailure = false }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func text(_ app: XCUIApplication, containing s: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@ OR value CONTAINS[c] %@", s, s)).firstMatch
    }

    private func scroll(_ app: XCUIApplication, to needle: String, up: Bool = false) -> Bool {
        for _ in 0..<10 {
            let el = text(app, containing: needle)
            if el.exists, el.isHittable { return true }
            up ? app.swipeDown() : app.swipeUp()
        }
        return text(app, containing: needle).exists
    }

    private func shot(_ name: String) throws {
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        let png = XCUIScreen.main.screenshot().pngRepresentation
        try FileManager.default.createDirectory(at: shotsDir, withIntermediateDirectories: true)
        try png.write(to: shotsDir.appendingPathComponent(name), options: .atomic)
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testRecipesByCarolPastedLinkImportsCleanly() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestEmptyLibrary", "-UITestNoNotificationPrompt", "-hasSeenIntro", "YES",
                                "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10))
        app.navigationBars.buttons["Import"].tap()
        let fromURL = app.buttons["From URL / Pinterest"].exists ? app.buttons["From URL / Pinterest"] : app.buttons["From URL"]
        XCTAssertTrue(fromURL.waitForExistence(timeout: 3))
        fromURL.tap()
        let field = element(app, "import-url-field")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(Self.carolURL)
        element(app, "import-confirm").tap()

        XCTAssertTrue(app.navigationBars["Review Import"].waitForExistence(timeout: 45), "Review Import didn't open")
        XCTAssertTrue(element(app, "review-title").waitForExistence(timeout: 5))
        XCTAssertEqual(element(app, "review-title").value as? String, "Chinese Ground Beef and Cabbage Stir-Fry")
        XCTAssertFalse(element(app, "import-review-notices").exists, "clean recipe shouldn't need Please check")
        try shot("carol-review-1-top.png")
        XCTAssertTrue(scroll(app, to: "Ingredients (12)"), "expected 12 ingredients")

        for needle in ["1 pound ground beef", "Cooked rice (for serving)"] {
            var found = text(app, containing: needle).exists
            for _ in 0..<6 where !found { app.swipeUp(); found = text(app, containing: needle).exists }
            XCTAssertTrue(found, "missing ingredient: \(needle)")
        }
        try shot("carol-review-2-ingredients.png")

        var stepFound = text(app, containing: "sautéing for about 30 seconds").exists
        for _ in 0..<6 where !stepFound { app.swipeUp(); stepFound = text(app, containing: "sautéing for about 30 seconds").exists }
        XCTAssertTrue(stepFound, "missing step 2")
        XCTAssertTrue(text(app, containing: "30 sec").exists, "30-second timer should read \"30 sec\"")
        XCTAssertFalse(app.staticTexts["0 min"].exists, "no \"0 min\" timer")
        try shot("carol-review-3-steps.png")

        XCTAssertTrue(scroll(app, to: "Serve hot over cooked rice"), "missing last step")
        XCTAssertTrue(text(app, containing: "Steps (8)").exists || scroll(app, to: "Steps (8)", up: true), "expected 8 steps")
        _ = scroll(app, to: "Serve hot over cooked rice")
        try shot("carol-review-4-steps-end.png")
        for junk in ["Skip to content", "PRIVACY POLICY", "Leave a Comment", "Pin 72K"] {
            XCTAssertFalse(text(app, containing: junk).exists, "page chrome leaked: \(junk)")
        }
    }
}
