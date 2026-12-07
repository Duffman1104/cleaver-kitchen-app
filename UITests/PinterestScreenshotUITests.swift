import XCTest

/// Engineering capture for the Pinterest pin import (real public pin that links
/// to a recipe site). Writes PNGs to PIN_SHOTS_DIR. Needs network access.
@MainActor
final class PinterestScreenshotUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// Public Pinch of Yum pin; its outbound link is
    /// https://pinchofyum.com/cilantro-orange-chicken-with-rice-and-beans
    static let pinURL = "https://www.pinterest.com/pin/4855512092349682/"

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testCapturePinImportForStore() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestScreenshots", "-UITestForcePro", "-UITestNoNotificationPrompt", "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PIN_SHOTS_DIR"] ?? "/tmp")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        func shot(_ name: String) throws {
            try XCUIScreen.main.screenshot().pngRepresentation.write(to: out.appendingPathComponent(name), options: .atomic)
        }
        let importButton = app.navigationBars.buttons["Import"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 10))
        importButton.tap()
        let fromURL = app.buttons["From URL / Pinterest"]
        XCTAssertTrue(fromURL.waitForExistence(timeout: 3))
        fromURL.tap()
        let field = element(app, "import-url-field")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(Self.pinURL)
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        try shot("pin-1-url-sheet.png")
        element(app, "import-confirm").tap()
        let review = app.staticTexts["Review Import"]
        XCTAssertTrue(review.waitForExistence(timeout: 45), "pin import did not reach Review Import")
        // Let the recipe photo load.
        RunLoop.current.run(until: Date().addingTimeInterval(5.0))
        try shot("pin-2-review-import.png")
        let notices = element(app, "import-review-notices")
        let noticeText = notices.exists ? notices.label : "(no notices)"
        try noticeText.write(to: out.appendingPathComponent("pin-notices.txt"), atomically: true, encoding: .utf8)
    }
}
