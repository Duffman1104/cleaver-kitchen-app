import XCTest

/// Pinterest import (no API / no scraping of boards): a board link is
/// refused with guidance; the URL field's footer mentions Pinterest.
@MainActor
final class PinterestImportUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestEmptyLibrary", "-UITestNoNotificationPrompt", "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10))
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testBoardLinkExplainsLimitation() {
        let app = launch()
        app.navigationBars.buttons["Import"].tap()
        // Menu label may be "From URL / Pinterest" (build 15) or "From URL".
        let fromURL = app.buttons["From URL / Pinterest"].exists ? app.buttons["From URL / Pinterest"] : app.buttons["From URL"]
        XCTAssertTrue(fromURL.waitForExistence(timeout: 3))
        fromURL.tap()
        let field = element(app, "import-url-field")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("https://www.pinterest.com/foodie/weeknight-dinners/")
        element(app, "import-confirm").tap()
        let error = element(app, "import-error")
        XCTAssertTrue(error.waitForExistence(timeout: 8), "board link should fail with a clear message")
        let text = error.label
        XCTAssertTrue(text.localizedCaseInsensitiveContains("board"), "expected board guidance, got: \(text)")
        XCTAssertTrue(text.localizedCaseInsensitiveContains("share") || text.localizedCaseInsensitiveContains("pin"),
                      "expected share/pin guidance, got: \(text)")
    }
}
