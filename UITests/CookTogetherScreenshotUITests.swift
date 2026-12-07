import XCTest

/// Captures the Cook Together (v2.0) screens with the DEBUG demo library.
/// Output folder can be overridden with the COOK_SHOTS_DIR environment variable.
@MainActor
final class CookTogetherScreenshotUITests: XCTestCase {
    func testCaptureCookTogether() throws {
        let app = XCUIApplication()
        // 3 dishes => needs Pro; -UITestForcePro is DEBUG-only.
        app.launchArguments += ["-UITestScreenshots", "-UITestForcePro", "-CookPlanDemoNow", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let outPath = ProcessInfo.processInfo.environment["COOK_SHOTS_DIR"]
            ?? NSTemporaryDirectory() + "cleaver-screenshots"
        let out = URL(fileURLWithPath: outPath)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        func save(_ name: String) {
            let data = XCUIScreen.main.screenshot().pngRepresentation
            try? data.write(to: out.appendingPathComponent(name), options: .atomic)
        }
        func pause(_ s: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }

        pause(2)
        let entry = app.buttons["cook-together-button"]
        XCTAssertTrue(entry.waitForExistence(timeout: 10), "Library Cook Together button missing")
        save("00-library-entry.png")
        entry.tap()

        for title in ["Tuscan Chicken Pasta", "Crispy Herb Potatoes", "Maple Dijon Salmon"] {
            let row = app.staticTexts[title].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "missing \(title)")
            row.tap()
        }
        pause(0.8)
        save("01-picker.png")

        save("01b-before-build.png"); let build = app.buttons["cook-together-build"]
        XCTAssertTrue(build.waitForExistence(timeout: 3))
        build.tap()
        pause(1.2)
        save("02-timeline-by-time.png")

        let byDish = app.buttons["By dish"]
        if byDish.waitForExistence(timeout: 2) {
            byDish.tap()
            pause(0.8)
            save("03-timeline-by-dish.png")
            app.buttons["By time"].tap()
        }

        let start = app.buttons["start-cook-plan"]
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        start.tap()
        pause(3)
        save("04-live-run.png")
        pause(4)
        save("05-live-run-later.png")
        // Wait (don't race the clock): on a loaded machine the first step can start several seconds late.
        let nowStep = app.otherElements["cook-plan-current-step"]
        let nowLabel = app.staticTexts["NOW"]
        let deadline = Date().addingTimeInterval(45)
        while Date() < deadline, !(nowStep.exists || nowLabel.exists) { pause(1) }
        XCTAssertTrue(nowStep.exists || nowLabel.exists, "no current step highlighted")

        app.buttons["Minimize"].firstMatch.tap()
        pause(1)
        save("06-minimized-pill.png")
        app.openTab("Timers")
        pause(1)
        save("07-timers-started-by-plan.png")
        app.openTab("Library")
        pause(0.5)
        let pill = app.buttons["cook-plan-pill"]
        XCTAssertTrue(pill.waitForExistence(timeout: 3), "running pill missing after minimize")
        pill.tap()
        pause(0.8)
        app.buttons["stop-cook-plan"].tap()
        app.buttons["Stop Plan"].tap()
        pause(1)
        XCTAssertFalse(app.buttons["cook-plan-pill"].exists)
    }

    /// Starts a plan whose first step is timed and checks that TimerStore
    /// receives the timer, then that Stop cancels it (no orphan timers).
    /// App Store screenshot 02 (Cook Together picker, three dishes ticked),
    /// recaptured for the "Cleaver Kitchen" name. Writes `02-cook-together-picker.png`
    /// to COOK_SHOTS_DIR.
    func testCapturePickerForStore() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestScreenshots", "-UITestForcePro", "-UITestNoNotificationPrompt", "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["COOK_SHOTS_DIR"] ?? "/tmp")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let entry = app.buttons["cook-together-button"]
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
        for title in ["Maple Dijon Salmon", "Roasted Tomato Soup", "Tuscan Chicken Pasta"] {
            let row = app.staticTexts[title].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "missing \(title)")
            row.tap()
        }
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: out.appendingPathComponent("02-cook-together-picker.png"), options: .atomic)
    }

    /// App Store screenshot 01 (combined timeline for three dishes), recaptured
    /// for the "Cleaver Kitchen" name and the current date. Writes
    /// `01-cook-together-timeline.png` to COOK_SHOTS_DIR.
    func testCaptureTimelineForStore() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestScreenshots", "-UITestForcePro", "-UITestNoNotificationPrompt", "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["COOK_SHOTS_DIR"] ?? "/tmp")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let entry = app.buttons["cook-together-button"]
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
        for title in ["Maple Dijon Salmon", "Roasted Tomato Soup", "Tuscan Chicken Pasta"] {
            let row = app.staticTexts[title].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "missing \(title)")
            row.tap()
        }
        let build = app.buttons["cook-together-build"]
        XCTAssertTrue(build.waitForExistence(timeout: 5))
        build.tap()
        XCTAssertTrue(app.staticTexts["Cook Timeline"].waitForExistence(timeout: 10))
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: out.appendingPathComponent("01-cook-together-timeline.png"), options: .atomic)
    }

    func testPlanStartsAndCancelsStepTimers() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestScreenshots", "-CookPlanDemoNow", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        func pause(_ s: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }
        pause(2)
        let entry = app.buttons["cook-together-button"]
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
        for title in ["Roasted Tomato Soup", "Chopped Garden Salad"] {
            let row = app.staticTexts[title].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            row.tap()
        }
        XCTAssertTrue(app.buttons["cook-together-build"].waitForExistence(timeout: 5))
        app.buttons["cook-together-build"].tap()
        let startPlan = app.buttons["start-cook-plan"]
        XCTAssertTrue(startPlan.waitForExistence(timeout: 8), "Start Cook Plan button missing")
        startPlan.tap()
        pause(3)
        XCTAssertTrue(app.buttons["Minimize"].firstMatch.waitForExistence(timeout: 15), "live view not shown")
        app.buttons["Minimize"].firstMatch.tap()
        pause(1)
        app.openTab("Timers")
        pause(1)
        let out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["COOK_SHOTS_DIR"] ?? NSTemporaryDirectory() + "cleaver-screenshots")
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: out.appendingPathComponent("08-plan-timer-in-timers-tab.png"))
        XCTAssertTrue(app.staticTexts["Roasted Tomato Soup — Step 1"].waitForExistence(timeout: 3), "plan timer was not started in TimerStore")
        app.buttons["cook-plan-pill"].tap()
        app.buttons["stop-cook-plan"].tap()
        app.buttons["Stop Plan"].tap()
        pause(1.5)
        XCTAssertFalse(app.staticTexts["Roasted Tomato Soup — Step 1"].exists, "plan timer survived Stop")
    }

    /// Meal Plan path: Meal Plan tab -> View Day -> Cook Together (recipes preselected).
    func testMealPlanDayEntryPoint() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestScreenshots", "-CookPlanDemoNow", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        func pause(_ s: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }
        pause(2)
        let out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["COOK_SHOTS_DIR"] ?? NSTemporaryDirectory() + "cleaver-screenshots")
        app.openTab("Meal Plan")
        // 2.4.0: Meal Plan opens in Week view; the "View Day" card is in Month.
        let month = app.buttons["Month"].firstMatch
        if month.waitForExistence(timeout: 3) { month.tap() }
        let viewDay = app.buttons["View Day"]
        XCTAssertTrue(viewDay.waitForExistence(timeout: 8))
        viewDay.tap()
        let cook = app.buttons["cook-together-day-button"]
        if !cook.waitForExistence(timeout: 5) { app.swipeUp() }
        XCTAssertTrue(cook.waitForExistence(timeout: 5), "Meal Plan day Cook Together button missing")
        while !cook.isHittable { app.swipeUp(); pause(0.3) }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: out.appendingPathComponent("09-mealplan-day-entry.png"))
        cook.tap()
        pause(1)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: out.appendingPathComponent("10-mealplan-day-picker.png"))
        let build = app.buttons["cook-together-build"]
        XCTAssertTrue(build.waitForExistence(timeout: 3))
        XCTAssertTrue(build.isEnabled, "day recipes should be preselected")
    }

    // MARK: - Free-tier gating (2 dishes free, 3+ needs Cleaver Kitchen Pro)

    private func shotsDir() -> URL {
        URL(fileURLWithPath: ProcessInfo.processInfo.environment["COOK_SHOTS_DIR"] ?? NSTemporaryDirectory() + "cleaver-screenshots")
    }

    private func save(_ name: String) {
        let dir = shotsDir()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: dir.appendingPathComponent(name), options: .atomic)
    }

    private func pause(_ s: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }

    /// Free user: 2 dishes are fine; tapping a 3rd does not select it and shows the Pro upsell -> paywall.
    func testFreeUserCappedAtTwoDishes() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestScreenshots", "-CookPlanDemoNow", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        pause(2)
        let entry = app.buttons["cook-together-button"]
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()

        for title in ["Tuscan Chicken Pasta", "Crispy Herb Potatoes"] {
            let row = app.staticTexts[title].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "missing \(title)")
            row.tap()
        }
        XCTAssertTrue(app.buttons["cook-together-build"].label.contains("2 dishes"), "two dishes should be selectable for free")
        XCTAssertTrue(app.staticTexts["cook-together-free-footer"].exists || app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Free plans include up to 2 dishes'")).firstMatch.exists)

        // Third dish: blocked, upsell shown.
        app.staticTexts["Maple Dijon Salmon"].firstMatch.tap()
        let alert = app.alerts["Cook 3 or more dishes at once with Cleaver Kitchen Pro"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3), "free-cap upsell did not appear")
        pause(0.5)
        save("11-free-cap-upsell.png")
        alert.buttons["Not Now"].tap()
        pause(0.5)
        XCTAssertTrue(app.buttons["cook-together-build"].label.contains("2 dishes"), "3rd dish must not be selected")

        // Upsell -> paywall.
        app.staticTexts["Maple Dijon Salmon"].firstMatch.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        alert.buttons["See Cleaver Kitchen Pro"].tap()
        XCTAssertTrue(app.staticTexts["Cleaver Kitchen Pro"].waitForExistence(timeout: 8), "paywall did not open from upsell")
        pause(1.5)
        save("12-paywall-from-cook-together.png")
        app.buttons["Close"].firstMatch.tap()
        pause(0.8)

        // Deselecting frees a slot: swap a dish and build + start a 2-dish plan (free).
        app.staticTexts["Crispy Herb Potatoes"].firstMatch.tap()
        app.staticTexts["Maple Dijon Salmon"].firstMatch.tap()
        XCTAssertFalse(alert.exists, "swapping within the limit should not show the upsell")
        XCTAssertTrue(app.buttons["cook-together-build"].label.contains("2 dishes"))
        app.buttons["cook-together-build"].tap()
        let start = app.buttons["start-cook-plan"]
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        start.tap()
        pause(2)
        XCTAssertTrue(app.buttons["Minimize"].firstMatch.waitForExistence(timeout: 5), "free 2-dish plan should run")
        app.buttons["Minimize"].firstMatch.tap()
        app.buttons["cook-plan-pill"].tap()
        app.buttons["stop-cook-plan"].tap()
        app.buttons["Stop Plan"].tap()
    }

    /// Pro user: a 3rd dish selects normally and no upsell appears.
    func testProUserCanSelectThreeDishes() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestScreenshots", "-UITestForcePro", "-CookPlanDemoNow", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        pause(2)
        let entry = app.buttons["cook-together-button"]
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
        for title in ["Tuscan Chicken Pasta", "Crispy Herb Potatoes", "Maple Dijon Salmon", "Chopped Garden Salad"] {
            let row = app.staticTexts[title].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "missing \(title)")
            row.tap()
        }
        XCTAssertFalse(app.alerts.firstMatch.exists, "Pro must never see the cap upsell")
        XCTAssertTrue(app.buttons["cook-together-build"].label.contains("4 dishes"))
    }

    /// Meal Plan day with 3+ recipes, free: only the first 2 are preselected, with a Pro note + paywall button.
    func testMealPlanDayFreeUserPreselectionTrimmed() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestScreenshots", "-CookPlanDemoNow", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        pause(2)
        app.openTab("Meal Plan")
        // 2.4.0: Meal Plan opens in Week view; the "View Day" card is in Month.
        let month = app.buttons["Month"].firstMatch
        if month.waitForExistence(timeout: 3) { month.tap() }
        let viewDay = app.buttons["View Day"]
        XCTAssertTrue(viewDay.waitForExistence(timeout: 8))
        viewDay.tap()
        let cook = app.buttons["cook-together-day-button"]
        if !cook.waitForExistence(timeout: 5) { app.swipeUp() }
        XCTAssertTrue(cook.waitForExistence(timeout: 5))
        while !cook.isHittable { app.swipeUp(); pause(0.3) }
        cook.tap()
        pause(1)
        let build = app.buttons["cook-together-build"]
        XCTAssertTrue(build.waitForExistence(timeout: 3))
        XCTAssertTrue(build.label.contains("2 dishes"), "free user should get only 2 preselected, got: \(build.label)")
        let note = app.buttons["cook-together-pro-note-button"]
        XCTAssertTrue(note.waitForExistence(timeout: 3), "Pro upsell note missing")
        save("13-mealplan-free-trimmed-note.png")
        note.tap()
        XCTAssertTrue(app.staticTexts["Cleaver Kitchen Pro"].waitForExistence(timeout: 8), "note button should open the paywall")
    }

    /// Meal Plan day with 3+ recipes, Pro: everything stays preselected, no note.
    func testMealPlanDayProKeepsAllPreselected() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestScreenshots", "-UITestForcePro", "-CookPlanDemoNow", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        pause(2)
        app.openTab("Meal Plan")
        // 2.4.0: Meal Plan opens in Week view; the "View Day" card is in Month.
        let month = app.buttons["Month"].firstMatch
        if month.waitForExistence(timeout: 3) { month.tap() }
        let viewDay = app.buttons["View Day"]
        XCTAssertTrue(viewDay.waitForExistence(timeout: 8))
        viewDay.tap()
        let cook = app.buttons["cook-together-day-button"]
        if !cook.waitForExistence(timeout: 5) { app.swipeUp() }
        while !cook.isHittable { app.swipeUp(); pause(0.3) }
        cook.tap()
        pause(1)
        let build = app.buttons["cook-together-build"]
        XCTAssertTrue(build.waitForExistence(timeout: 3))
        XCTAssertTrue(build.label.contains("4 dishes"), "Pro keeps all day recipes, got: \(build.label)")
        XCTAssertFalse(app.buttons["cook-together-pro-note-button"].exists)
    }

    /// Paywall copy (mentions Cook Together) must not be clipped.
    func testPaywallCopyFits() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestShowPaywall", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Cleaver Kitchen Pro"].waitForExistence(timeout: 15))
        pause(1.5)
        let copy = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Cook Together'")).firstMatch
        XCTAssertTrue(copy.exists, "paywall subtitle should mention Cook Together")
        XCTAssertEqual(copy.label, "Unlimited recipes, plus Cook Together for 3 or more dishes at once.")
        XCTAssertTrue(copy.frame.minX >= 0 && copy.frame.maxX <= app.windows.firstMatch.frame.width, "subtitle exceeds screen width")
        save("14-paywall-new-copy.png")
    }

    // MARK: - 2.4.0 inline step ingredients

    private var stepIngredientsDir: URL {
        URL(fileURLWithPath: ProcessInfo.processInfo.environment["STEP_ING_DIR"]
            ?? NSTemporaryDirectory() + "cleaver-screenshots")
    }

    private func shot(_ name: String) {
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        try? FileManager.default.createDirectory(at: stepIngredientsDir, withIntermediateDirectories: true)
        let url = stepIngredientsDir.appendingPathComponent(name)
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: url)
    }

    func testStepIngredientsInlineCookingMode() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestScreenshots", "-UITestNoNotificationPrompt", "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let title = app.staticTexts["Tuscan Chicken Pasta"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 15))
        title.tap()
        let start = app.buttons["Start Cooking"]
        XCTAssertTrue(start.waitForExistence(timeout: 6))
        start.tap()
        // iPhone: inline "For this step" box. iPad (wide): the existing "This step" side panel.
        let inline = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'inline-step-ingredients' OR identifier == 'cooking-step-ingredients-header'")).firstMatch
        XCTAssertTrue(inline.waitForExistence(timeout: 6), "no step ingredients on step 1")
        shot("iphone-cooking-step1.png")
        let next = app.buttons["Next Step"]
        for n in 2...4 where next.isEnabled {
            next.tap()
            shot("iphone-cooking-step\(n).png")
        }
    }

    func testStepIngredientsInlineThanksgivingLive() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestEmptyLibrary", "-UITestForcePro", "-UITestNoNotificationPrompt", "-hasSeenIntro", "YES", "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let tg = app.descendants(matching: .any).matching(identifier: "empty-try-thanksgiving").firstMatch
        XCTAssertTrue(tg.waitForExistence(timeout: 10))
        tg.tap()
        XCTAssertTrue(app.staticTexts["Cook Timeline"].waitForExistence(timeout: 20))
        let startPlan = app.buttons["start-cook-plan"]
        XCTAssertTrue(startPlan.waitForExistence(timeout: 8))
        startPlan.tap()
        let now = app.descendants(matching: .any)["cook-plan-current-step"]
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline, !now.exists { RunLoop.current.run(until: Date().addingTimeInterval(1)) }
        shot("iphone-cooktogether-thanksgiving-now.png")
        let inline = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'inline-step-ingredients' OR label CONTAINS 'For this step'")).firstMatch
        XCTAssertTrue(inline.waitForExistence(timeout: 5), "no inline ingredients on live plan (NOW/NEXT)")
        for n in 2...3 {
            let done = app.buttons["Done"].firstMatch
            guard done.exists else { break }
            done.tap()
            shot("iphone-cooktogether-thanksgiving-now-\(n).png")
        }
    }

    // MARK: - 2.4.0 Plan This Week (balanced, no repeats, variety note)

    func testPlanThisWeekBalancedShots() throws {
        let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MEAL_PLAN_DIR"]
            ?? NSTemporaryDirectory() + "cleaver-screenshots")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func shot(_ name: String) {
            RunLoop.current.run(until: Date().addingTimeInterval(1.0))
            let url = dir.appendingPathComponent(name)
            guard !FileManager.default.fileExists(atPath: url.path) else { return }
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: url)
        }
        let app = XCUIApplication()
        app.launchArguments += ["-UITestScreenshots", "-UITestNoNotificationPrompt", "-appearanceMode", "light",
                                "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Tuscan Chicken Pasta"].firstMatch.waitForExistence(timeout: 15))
        app.openTab("Meal Plan")
        shot("01-before.png")
        let note = app.descendants(matching: .any).matching(identifier: "meal-plan-variety-note").firstMatch
        if note.waitForExistence(timeout: 2) {
            app.swipeUp()
            shot("02-variety-note.png")
        }
        let plan = app.buttons["plan-this-week"]
        XCTAssertTrue(plan.waitForExistence(timeout: 5))
        plan.tap()
        let confirm = app.alerts.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plan '")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        app.swipeDown()
        shot("03-planned-week-top.png")
        app.swipeUp()
        shot("04-planned-week-bottom.png")
        if note.exists {
            app.buttons["meal-plan-variety-dismiss"].tap()
            XCTAssertTrue(note.waitForNonExistence(timeout: 3))
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: dir.appendingPathComponent("05-note-dismissed.png"))
        }
    }
}
