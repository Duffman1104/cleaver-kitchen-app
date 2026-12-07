import XCTest

final class ScreenshotUITests: XCTestCase {
    func testCaptureAppStoreScreenshots() throws {
        // iPhone App Store set; iPad captures are PadLayoutUITests / ThanksgivingUITests.
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone screenshot set")
        let app = XCUIApplication()
        app.launchArguments += ["-UITestScreenshots", "-UITestNoNotificationPrompt", "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let staleOpenPrompt = app.alerts.firstMatch
        if staleOpenPrompt.waitForExistence(timeout: 2), staleOpenPrompt.buttons["Cancel"].exists {
            staleOpenPrompt.buttons["Cancel"].tap()
        }

        let out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHOTS_DIR"] ?? NSTemporaryDirectory() + "cleaver-screenshots")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        func save(_ name: String) {
            let data = XCUIScreen.main.screenshot().pngRepresentation
            try? data.write(to: out.appendingPathComponent(name), options: .atomic)
            NSLog("CleaverScreenshot wrote \(name) bytes=\(data.count)")
        }

        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if app.state == .runningForeground { break }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        XCTAssertEqual(app.state, .runningForeground, "app failed to reach foreground; state=\(app.state.rawValue)")
        RunLoop.current.run(until: Date().addingTimeInterval(1.8))
        save("01-library.png")

        let tabBar = app.tabBars.firstMatch
        guard tabBar.waitForExistence(timeout: 8) else {
            save("00-no-tabbar.png")
            XCTFail("tab bar missing")
            return
        }

        let tabs: [(String, String)] = [
            ("Meal Plan", "02-mealplan.png"),
            ("Shopping", "03-shopping.png"),
            ("Timers", "04-timers.png"),
            ("Settings", "05-settings.png"),
        ]
        for (label, file) in tabs {
            let button = tabBar.buttons[label]
            if button.waitForExistence(timeout: 2) {
                button.tap()
                RunLoop.current.run(until: Date().addingTimeInterval(1.1))
                save(file)
            } else {
                NSLog("CleaverScreenshot missing tab \(label)")
            }
        }

        tabBar.buttons["Library"].tap()
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        save("06-library.png")

        let pasta = app.staticTexts["Tuscan Chicken Pasta"]
        if pasta.waitForExistence(timeout: 4) {
            pasta.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(1.3))
            save("07-recipe-detail.png")
            let start = app.buttons["Start Cooking"]
            if start.waitForExistence(timeout: 3) {
                start.tap()
                RunLoop.current.run(until: Date().addingTimeInterval(1.5))
                save("08-cooking-mode.png")
            } else {
                save("08-no-start-cooking.png")
            }
        } else {
            save("07-library-empty.png")
        }
    }
}
