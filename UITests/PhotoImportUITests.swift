import XCTest

/// Photos on imports: a recipe page's photo (schema.org / og:image) and an X
/// post's photo (via the opt-in fxtwitter mirror) show in Review Import, can
/// be removed there, and display cleanly in the Library tile and recipe
/// detail. These hit the real network with public pages/posts; screenshots go
/// to the v2.1 handoff folder.
@MainActor
final class PhotoImportUITests: XCTestCase {
    private let screenshotDir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PHOTO_IMPORT_SHOTS_DIR"]
        ?? NSTemporaryDirectory() + "cleaver-screenshots")
    /// Public recipe page with Recipe JSON-LD and a landscape photo.
    private let recipePage = "https://www.bbcgoodfood.com/recipes/easy-pancakes"
    /// Public X recipe post whose media is a portrait (720×1280) video.
    private let xPost = "https://x.com/BarbaraOneillAU/status/1847973920655151167"

    override func setUp() { continueAfterFailure = false }

    private func launch(extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestEmptyLibrary", "-UITestNoNotificationPrompt", "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extra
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

    private func importLink(_ app: XCUIApplication, _ link: String) {
        let menu = app.navigationBars.buttons["Import"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        // Menu label is "From URL / Pinterest" since build 15.
        let fromURL = app.buttons["From URL / Pinterest"].exists ? app.buttons["From URL / Pinterest"] : app.buttons["From URL"]
        XCTAssertTrue(fromURL.waitForExistence(timeout: 3))
        fromURL.tap()
        let field = element(app, "import-url-field")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(link)
        element(app, "import-confirm").tap()
        XCTAssertTrue(app.staticTexts["Review Import"].waitForExistence(timeout: 45), "preview didn't open")
    }

    func testPhotosShowInReviewLibraryAndDetail() throws {
        let app = launch(extra: ["-xImportUseFxTwitter", "YES"])

        // 1. A web recipe page: JSON-LD / og:image photo.
        importLink(app, recipePage)
        XCTAssertTrue(element(app, "review-photo").waitForExistence(timeout: 5), "no photo in Review Import")
        XCTAssertTrue(element(app, "review-remove-photo").exists, "no way to remove the photo")
        try save("photo-import-1-review-web-page.png")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Easy pancakes"].waitForExistence(timeout: 10))

        // 2. An X post whose media is a portrait video poster (cropped to 4:3, not stretched).
        importLink(app, xPost)
        XCTAssertTrue(element(app, "review-photo").waitForExistence(timeout: 5), "no X photo in Review Import")
        try save("photo-import-2-review-x-post-portrait.png")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Golden Honey Herbal Elixir"].waitForExistence(timeout: 10)
                      || app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'Golden Honey'")).firstMatch.waitForExistence(timeout: 5))
        try save("photo-import-3-library-tiles.png")

        // 3. Detail screens.
        app.staticTexts["Easy pancakes"].tap()
        XCTAssertTrue(element(app, "recipe-hero-photo").waitForExistence(timeout: 8), "no hero photo on detail")
        try save("photo-import-4-detail-web-page.png")
    }

    func testPhotoCanBeRemovedBeforeSaving() throws {
        let app = launch()
        importLink(app, recipePage)
        XCTAssertTrue(element(app, "review-photo").waitForExistence(timeout: 5))
        element(app, "review-remove-photo").tap()
        XCTAssertFalse(element(app, "review-photo").exists, "photo still showing after Remove")
        XCTAssertTrue(element(app, "review-add-photo").waitForExistence(timeout: 3), "no Add Photo after removing")
        try save("photo-import-5-review-photo-removed.png")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Easy pancakes"].waitForExistence(timeout: 10))
        try save("photo-import-6-library-no-photo-placeholder.png")
    }
}
