import XCTest

/// Restore Purchases gives feedback: spinner while it runs, then a message.
/// The App Store round trip is simulated (`-UITestRestoreSimulates`, DEBUG
/// only) because the simulator would stop at an Apple ID sign-in prompt.
@MainActor
final class RestorePurchasesUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ outcome: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestShowPaywall", "-UITestRestoreSimulates", outcome, "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-appearanceMode", "light"]
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testNothingToRestoreShowsMessage() throws {
        let app = launch("none")
        let button = element(app, "restore-purchases")
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        XCTAssertEqual(button.label, "Restore Purchases")
        button.tap()
        let busy = NSPredicate(format: "label CONTAINS 'Restoring'")
        expectation(for: busy, evaluatedWith: button)
        waitForExpectations(timeout: 3) // spinner + "Restoring…" while it runs
        let message = element(app, "restore-message")
        XCTAssertTrue(message.waitForExistence(timeout: 10))
        XCTAssertEqual(message.label, "No purchases found to restore")
        XCTAssertEqual(button.label, "Restore Purchases", "button usable again")
        try save("restore-purchases-none.png")
    }

    func testRestoredShowsProRestored() throws {
        let app = launch("pro")
        let button = element(app, "restore-purchases")
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        button.tap()
        let message = element(app, "restore-message")
        XCTAssertTrue(message.waitForExistence(timeout: 10))
        XCTAssertEqual(message.label, "Pro restored")
        try save("restore-purchases-restored.png")
    }

    func testOfflineShowsConnectivityMessage() throws {
        let app = launch("offline")
        let button = element(app, "restore-purchases")
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        button.tap()
        let message = element(app, "restore-message")
        XCTAssertTrue(message.waitForExistence(timeout: 10))
        XCTAssertTrue(message.label.hasPrefix("Couldn"))
    }

    private func save(_ name: String) throws {
        let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["RESTORE_SHOTS_DIR"]
            ?? NSTemporaryDirectory() + "cleaver-screenshots")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: dir.appendingPathComponent(name), options: .atomic)
    }
}
