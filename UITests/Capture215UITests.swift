import XCTest

/// 2.1.5 App Store captures for screens whose UI changed in 2.1.5 (Settings
/// version footer + Redeem Offer Code, paywall Redeem Offer Code, Cook
/// Together picker copy) plus Timers with several running. Same output
/// convention as DuoCaptureUITests: `<screen>-<DUO_TAG>-<orientation>.png` in
/// DUO_SHOTS_DIR. Seeded demo data only (our own sample recipes).
@MainActor
final class Capture215UITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private var out: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["DUO_SHOTS_DIR"] ?? "/tmp/duo") }
    private var tag: String { ProcessInfo.processInfo.environment["DUO_TAG"] ?? "capture" }

    private func pause(_ s: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }

    private func launch(extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestScreenshots", "-UITestNoNotificationPrompt", "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extra
        app.launch()
        if XCUIDevice.shared.orientation != .portrait { XCUIDevice.shared.orientation = .portrait; pause(1.0) }
        let stale = app.alerts.firstMatch
        if stale.waitForExistence(timeout: 2), stale.buttons["Cancel"].exists { stale.buttons["Cancel"].tap() }
        XCTAssertTrue(app.buttons["cook-together-button"].waitForExistence(timeout: 15), "library didn't load")
        pause(1.5)
        return app
    }

    private func save(_ screen: String) throws {
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let name = "\(screen)-\(tag)-portrait.png"
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: out.appendingPathComponent(name), options: .atomic)
    }

    private func openTab(_ app: XCUIApplication, _ label: String) {
        let tab = app.tabBars.buttons[label]
        if tab.waitForExistence(timeout: 2) { tab.tap(); return }
        app.buttons[label].firstMatch.tap()
    }

    func testA_SettingsFooter() throws {
        let app = launch()
        openTab(app, "Settings")
        let version = app.descendants(matching: .any)["settings-app-version"]
        for _ in 0..<8 where !(version.exists && version.isHittable) { app.swipeUp() }
        XCTAssertTrue(version.exists, "version footer missing")
        XCTAssertTrue(app.buttons["settings-redeem-offer-code"].exists, "Redeem Offer Code missing")
        pause(0.8)
        try save("08-settings-version")
    }

    /// -UITestShowPaywall opens the paywall at launch with the ASC-review
    /// plan rows (same names/prices as App Store Connect), since UI-test runs
    /// have no StoreKit configuration attached.
    func testB_Paywall() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestScreenshots", "-UITestShowPaywall", "-UITestNoNotificationPrompt", "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["restore-purchases"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["redeem-offer-code"].exists, "Redeem Offer Code missing on paywall")
        pause(2.5)
        try save("09-paywall")
    }

    func testC_CookTogetherPicker() throws {
        let app = launch()
        app.buttons["cook-together-button"].tap()
        XCTAssertTrue(app.staticTexts["Cleaver Kitchen works backward from your serve time and tells you when to start each step."].waitForExistence(timeout: 5))
        for title in ["Maple Dijon Salmon", "Tuscan Chicken Pasta"] {
            let row = app.staticTexts[title].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5)); row.tap()
        }
        pause(1.0)
        try save("10-cook-together-picker")
    }

    /// Seeded timers plus one more started from a Cooking Mode step chip.
    func testD_TimersSeveral() throws {
        let app = launch()
        let card = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'recipe-card' AND label CONTAINS 'Tuscan Chicken Pasta'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
        let start = app.buttons["Start Cooking"]
        for _ in 0..<4 where !(start.exists && start.isHittable) { app.swipeUp() }
        start.tap()
        pause(1.0)
        // Step 1's timer is already running in the seed; start step 2's.
        app.buttons["Next Step"].firstMatch.tap(); pause(0.6)
        var started = false
        for _ in 0..<5 {
            let chip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Start ' AND label ENDSWITH ' timer'")).firstMatch
            if chip.exists { chip.tap(); started = true; break }
            app.buttons["Next Step"].firstMatch.tap(); pause(0.6)
        }
        XCTAssertTrue(started, "no timer chip found")
        pause(0.5)
        app.buttons["Done"].firstMatch.tap()
        pause(1.0)
        openTab(app, "Timers")
        pause(1.5)
        XCTAssertGreaterThanOrEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Stop '")).count, 3, "expected 3+ running timers")
        try save("04-timers-several")
    }

    /// Cook Together timeline with no notes/warnings: tries dish combinations
    /// (3 dishes, Pro) until one has neither the "earlier than possible" nor
    /// the "finishes about N min before the other" note.
    func testE_CleanTimeline() throws {
        let titles = ["Chopped Garden Salad", "Crispy Herb Potatoes", "Maple Dijon Salmon", "Roasted Tomato Soup", "Skillet Apple Crisp", "Tuscan Chicken Pasta"]
        var combos: [[String]] = []
        for a in 0..<titles.count { for b in (a + 1)..<titles.count { for c in (b + 1)..<titles.count { combos.append([titles[a], titles[b], titles[c]]) } } }
        for b in 0..<titles.count { for c in (b + 1)..<titles.count { combos.append([titles[b], titles[c]]) } }
        let app = launch(extra: ["-UITestForcePro"])
        for combo in combos {
            app.buttons["cook-together-button"].tap()
            for title in combo {
                let row = app.staticTexts[title].firstMatch
                XCTAssertTrue(row.waitForExistence(timeout: 5))
                if !row.isHittable { app.swipeUp() }
                row.tap()
            }
            app.buttons["cook-together-build"].tap()
            XCTAssertTrue(app.staticTexts["Cook Timeline"].waitForExistence(timeout: 10))
            pause(1.0)
            let warn = app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] 'earlier than possible' OR label CONTAINS[c] 'before the other' OR label CONTAINS[c] 'too soon'")).firstMatch
            print("CLEAN-COMBO \(combo) warning=\(warn.exists)")
            if !warn.exists {
                try save("02-cook-together-timeline")
                return
            }
            app.navigationBars.buttons.element(boundBy: 0).tap(); pause(0.5)
            let close = app.buttons["Close"].firstMatch
            if close.exists { close.tap() }
            pause(0.8)
        }
        XCTFail("every combination shows a timeline note")
    }
}
