import XCTest

/// Duo launch demo segments (closed -> half-open -> flat Cooking Mode, then
/// Cook Together with 2 dishes). Each test navigates, then signals the
/// recorder via marker files in /tmp so the clip contains only clean UI.
@MainActor
final class FoldhuntDemoUITests: XCTestCase {
    private func pause(_ s: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }
    private func signal(_ name: String) {
        FileManager.default.createFile(atPath: "/tmp/foldhunt-\(name)", contents: Data())
    }
    private func launch(pose: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestScreenshots", "-UITestNoNotificationPrompt", "-appearanceMode", "light",
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-cleaver.debugDevicePose", pose]
        app.launch()
        return app
    }
    private func cooking(pose: String, hold: TimeInterval) {
        let app = launch(pose: pose)
        let tab = app.tabBars.firstMatch
        if tab.waitForExistence(timeout: 15) { tab.buttons["Library"].tap() }
        pause(0.8)
        let pasta = app.staticTexts["Tuscan Chicken Pasta"].firstMatch
        XCTAssertTrue(pasta.waitForExistence(timeout: 8)); pasta.tap()
        let start = app.buttons["Start Cooking"]
        XCTAssertTrue(start.waitForExistence(timeout: 8)); start.tap()
        XCTAssertTrue(app.descendants(matching: .any)["cooking-layout-\(pose)"].waitForExistence(timeout: 8))
        pause(1.0)
        signal("ready")
        pause(hold / 2)
        // Advance one step so the clip shows motion.
        let next = app.buttons["Next"].firstMatch
        if next.exists && next.isHittable { next.tap() }
        pause(hold / 2)
        signal("done")
        pause(1)
    }
    func test1Closed() { cooking(pose: "closedOuterDisplay", hold: 5) }
    func test2HalfOpen() { cooking(pose: "laptopFolded", hold: 6) }
    func test3Flat() { cooking(pose: "flatOpen", hold: 6) }
    func test4CookTogether() {
        let app = launch(pose: "flatOpen")
        pause(2)
        let entry = app.buttons["cook-together-button"]
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        signal("ready")
        pause(1)
        entry.tap()
        for title in ["Tuscan Chicken Pasta", "Crispy Herb Potatoes"] {
            let row = app.staticTexts[title].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5)); row.tap(); pause(0.8)
        }
        let build = app.buttons["cook-together-build"]
        XCTAssertTrue(build.waitForExistence(timeout: 3)); build.tap()
        pause(4)
        signal("done")
        pause(1)
    }
}
