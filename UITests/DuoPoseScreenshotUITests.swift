import XCTest

/// Captures Cooking Mode for each DEBUG DevicePose on iPhone Duo (or any sim).
final class DuoPoseScreenshotUITests: XCTestCase {
    @MainActor
    func testCaptureDuoCookingPoses() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone (Duo) capture; iPad has no bottom tab bar or fold poses")
        let outDir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["POSE_SHOTS_DIR"] ?? NSTemporaryDirectory() + "cleaver-screenshots")
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let poses: [(String, String)] = [
            ("laptopFolded", "01-duo-laptop.png"),
            ("flatOpen", "02-duo-flat-open.png"),
            ("closedOuterDisplay", "03-duo-closed-outer.png"),
            ("standard", "04-iphone-standard.png"),
        ]

        for (poseRaw, filename) in poses {
            let app = XCUIApplication()
            app.launchArguments = [
                "-UITestScreenshots",
                "-AppleLanguages", "(en)",
                "-AppleLocale", "en_US",
                // The Pose menu is hidden in screenshot runs; force the pose
                // through the DEBUG override's launch-argument domain instead.
                "-cleaver.debugDevicePose", poseRaw,
            ]
            // Force pose via UserDefaults before launch
            app.launch()
            // Set override through settings menu after entering cooking mode
            dismissAlerts(app)

            let tabBar = app.tabBars.firstMatch
            XCTAssertTrue(tabBar.waitForExistence(timeout: 15), "no tab bar for \(poseRaw)")
            tabBar.buttons["Library"].tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.8))

            // Prefer seeded Tuscan recipe
            let pasta = app.staticTexts["Tuscan Chicken Pasta"]
            if pasta.waitForExistence(timeout: 6) {
                pasta.tap()
            } else {
                // first recipe cell
                let cell = app.collectionViews.cells.firstMatch
                if cell.waitForExistence(timeout: 4) {
                    cell.tap()
                } else {
                    app.tables.cells.firstMatch.tap()
                }
            }
            RunLoop.current.run(until: Date().addingTimeInterval(1.0))

            let start = app.buttons["Start Cooking"]
            XCTAssertTrue(start.waitForExistence(timeout: 8), "no Start Cooking")
            start.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(1.2))

            XCTAssertTrue(app.descendants(matching: .any)["cooking-layout-\(poseRaw)"].waitForExistence(timeout: 6), "layout \(poseRaw) not shown")

            let data = XCUIScreen.main.screenshot().pngRepresentation
            let dest = outDir.appendingPathComponent(filename)
            try data.write(to: dest, options: .atomic)
            NSLog("DuoPoseScreenshot wrote \(dest.path) bytes=\(data.count)")

            app.terminate()
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
    }

    @MainActor
    private func dismissAlerts(_ app: XCUIApplication) {
        let alert = app.alerts.firstMatch
        if alert.waitForExistence(timeout: 2) {
            if alert.buttons["Allow"].exists { alert.buttons["Allow"].tap() }
            else if alert.buttons["OK"].exists { alert.buttons["OK"].tap() }
            else if alert.buttons["Cancel"].exists { alert.buttons["Cancel"].tap() }
        }
    }
}
