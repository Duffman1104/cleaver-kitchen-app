import XCTest

/// Cooking Mode pose layouts on the iPhone Duo simulator.
///
/// - `testEachPoseLayoutRenders` forces every pose through the DEBUG override
///   (launch-argument domain) and checks the layout appears and stays usable.
/// - `testRealHingeDetection` uses NO override: set the posture in Device Hub,
///   pass `TEST_RUNNER_EXPECT_POSE=<closedOuterDisplay|laptopFolded|flatOpen|standard>`
///   and it asserts real hinge detection picked that layout. Skipped when unset.
///   Needs a build with DUO_SDK (Xcode 27.1+ SDK).
@MainActor
final class DuoCookingLayoutUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func pause(_ s: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }

    /// On the iPhone Duo simulator (Xcode 27.1 beta) XCTest occasionally starts
    /// the app WITHOUT its launch arguments; the DEBUG Pose menu then shows up
    /// (it is only hidden under -UITestScreenshots). Detect that and relaunch.
    private func openCookingMode(extraArgs: [String]) -> XCUIApplication {
        for attempt in 1...4 {
            let app = openCookingModeOnce(extraArgs: extraArgs)
            if !app.buttons["Pose"].exists { return app }
            print("DUO-RELAUNCH attempt \(attempt): launch arguments were dropped; relaunching")
            app.terminate()
            pause(1.0)
        }
        XCTFail("launch arguments kept getting dropped")
        return XCUIApplication()
    }

    private func openCookingModeOnce(extraArgs: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestScreenshots", "-UITestNoNotificationPrompt", "-appearanceMode", "light",
                                "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extraArgs
        app.launch()
        let stale = app.alerts.firstMatch
        if stale.waitForExistence(timeout: 2), stale.buttons["Cancel"].exists { stale.buttons["Cancel"].tap() }
        let title = app.staticTexts["Tuscan Chicken Pasta"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 15), "library didn't load")
        let card = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'recipe-card' AND label CONTAINS 'Tuscan Chicken Pasta'")).firstMatch
        if card.exists { card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap() } else { title.tap() }
        let start = app.buttons["Start Cooking"]
        XCTAssertTrue(start.waitForExistence(timeout: 6), "detail didn't open")
        start.tap()
        pause(1.5)
        return app
    }

    private func layout(_ app: XCUIApplication, _ pose: String) -> XCUIElement {
        app.descendants(matching: .any)["cooking-layout-\(pose)"]
    }

    /// Laptop and flat poses show a per-step ingredient panel: step 1 of the
    /// demo pasta ("Boil the rigatoni…") lists only the rigatoni under "This step".
    private func assertStepIngredients(_ app: XCUIApplication, _ pose: String) {
        guard pose == "laptopFolded" || pose == "flatOpen" else { return }
        // Forced flat on a taller-than-wide canvas (sim not actually flat) shows
        // the step list alone by design (horizontal-only ArrangementView), so
        // there's no detail pane to check.
        let window = app.windows.firstMatch.frame
        if pose == "flatOpen" && window.width < window.height {
            print("DUO-INGREDIENTS flatOpen skipped: portrait canvas \(window.size), step list only")
            return
        }
        let header = app.staticTexts["cooking-step-ingredients-header"]
        if !header.waitForExistence(timeout: 4) {
            print("DUO-TREE \(pose)\n" + app.debugDescription.components(separatedBy: "\n")
                .filter { $0.contains("StaticText") || $0.contains("ScrollView") || $0.contains("cooking") }.joined(separator: "\n"))
        }
        XCTAssertTrue(header.exists, "\(pose): no ingredient panel")
        XCTAssertEqual(header.label, "This step", "\(pose): step 1 should be step-specific")
        let rows = app.staticTexts.matching(identifier: "cooking-step-ingredient").allElementsBoundByIndex.map(\.label)
        XCTAssertEqual(rows, ["12 oz rigatoni"], "\(pose): step 1 ingredients")
        app.buttons["Next Step"].firstMatch.tap()
        pause(0.8)
        let rows2 = app.staticTexts.matching(identifier: "cooking-step-ingredient").allElementsBoundByIndex.map(\.label)
        XCTAssertEqual(rows2, ["1 lb chicken breast, sliced"], "\(pose): step 2 ingredients")
        app.buttons["Previous Step"].firstMatch.tap()
        pause(0.5)
    }

    func testEachPoseLayoutRenders() throws {
        for pose in ["standard", "laptopFolded", "flatOpen", "closedOuterDisplay"] {
            let app = openCookingMode(extraArgs: ["-cleaver.debugDevicePose", pose])
            XCTAssertTrue(layout(app, pose).waitForExistence(timeout: 6), "\(pose): layout not shown")
            XCTAssertFalse(app.buttons["Pose"].exists, "\(pose): DEBUG Pose menu visible in screenshot run")
            // Demo steps have no photos: no empty grey placeholder in any pose.
            XCTAssertFalse(app.staticTexts["Step reference photo"].exists, "\(pose): empty photo placeholder shown")
            XCTAssertFalse(app.descendants(matching: .any)["cooking-step-photo"].exists, "\(pose): photo shown for a step without one")
            XCTAssertTrue(app.buttons["Done"].isHittable, "\(pose): Done not hittable")
            assertStepIngredients(app, pose)
            XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] 'Step'")).firstMatch.exists
                          || app.staticTexts.count > 3, "\(pose): no step content")
            app.buttons["Done"].tap()
            XCTAssertTrue(app.buttons["Start Cooking"].waitForExistence(timeout: 5), "\(pose): Done didn't close")
            app.terminate()
        }
    }

    func testRealHingeDetection() throws {
        guard let expected = ProcessInfo.processInfo.environment["EXPECT_POSE"] else {
            throw XCTSkip("Set TEST_RUNNER_EXPECT_POSE to check real hinge detection")
        }
        let app = openCookingMode(extraArgs: [])
        pause(1.0)
        XCTAssertFalse(app.buttons["Pose"].exists, "DEBUG Pose menu visible in screenshot run")
        let found = ["standard", "laptopFolded", "flatOpen", "closedOuterDisplay"].first { layout(app, $0).exists } ?? "none"
        XCTAssertEqual(found, expected, "real hinge detection picked \(found)")
    }
}
