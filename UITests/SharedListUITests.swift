import XCTest

/// 3.12: the Shopping "…" menu offers Share List. With no iCloud account in
/// UI tests, sync stays off, so this only checks the entry point.
@MainActor
final class SharedListUITests: XCTestCase {
    func testShareListInMoreMenu() {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestScreenshots", "-UITestNoNotificationPrompt"]
        app.launch()
        app.tabBars.buttons["Shopping"].tap()
        let more = app.buttons["shopping-more-menu"]
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        more.tap()
        let share = app.buttons["shopping-share-list"]
        XCTAssertTrue(share.waitForExistence(timeout: 3), "Share List… missing from the … menu")
        XCTAssertTrue(share.label.contains("Share List"))
        XCTAssertFalse(app.buttons["shopping-leave-share"].exists)
    }
}
