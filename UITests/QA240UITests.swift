import XCTest

/// 2.4.0 Fix & Polish sweep: screenshots + accessibility audit of every
/// screen the list touched. Same env as `QASweepUITests` (TEST_RUNNER_QA_DIR,
/// TEST_RUNNER_QA_APPEARANCE, TEST_RUNNER_QA_DTYPE); skipped without QA_DIR.
@MainActor
final class QA240UITests: XCTestCase {
    private var app = XCUIApplication()
    private var out = URL(fileURLWithPath: "/tmp")
    private var auditLines: [String] = []

    private func configure() throws {
        continueAfterFailure = true
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["QA_DIR"], !dir.isEmpty else { throw XCTSkip("QA_DIR not set") }
        out = URL(fileURLWithPath: dir)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        app.launchArguments += [
            "-UITestScreenshots", "-UITestNoNotificationPrompt",
            "-appearanceMode", env["QA_APPEARANCE"] ?? "light",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        if let size = env["QA_DTYPE"], !size.isEmpty {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", size]
        }
    }

    private func pause(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }

    private func shot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: out.appendingPathComponent("\(name).png"), options: .atomic)
    }

    private func capture(_ name: String, audit: Bool = true) {
        pause(0.8)
        shot(name)
        guard audit else { return }
        let found = Box()
        defer {
            auditLines += found.lines
            try? (auditLines.joined(separator: "\n") + "\n").write(to: out.appendingPathComponent("audit-240.txt"), atomically: true, encoding: .utf8)
        }
        do {
            try app.performAccessibilityAudit(for: [.dynamicType, .textClipped, .sufficientElementDescription, .hitRegion, .contrast, .elementDetection, .trait]) { @Sendable issue in
                let el = issue.element
                found.lines.append("[\(name)] \(issue.auditType) | \(issue.compactDescription) | id=\(el?.identifier ?? "") label=\((el?.label ?? "").prefix(80))")
                return true
            }
        } catch {
            auditLines.append("[\(name)] audit error: \(error)")
        }
    }

    private func dismissSheet() {
        for label in ["Cancel", "Done", "Close"] {
            let b = app.buttons[label].firstMatch
            if b.exists && b.isHittable { b.tap(); pause(0.6); return }
        }
        app.swipeDown(velocity: .fast); pause(0.6)
    }

    private func closeMenu() {
        let region = app.otherElements["PopoverDismissRegion"].firstMatch
        if region.exists { region.tap(); pause(0.8); return }
        // Left edge, mid-screen: outside the (right-anchored) menu, and the
        // list's leading margin there isn't a control.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.55)).tap()
        pause(0.8)
    }

    func testSweep240() throws {
        try configure()
        app.launch()
        if app.alerts.firstMatch.waitForExistence(timeout: 2), app.alerts.firstMatch.buttons["Cancel"].exists {
            app.alerts.firstMatch.buttons["Cancel"].tap()
        }
        pause(2)
        capture("a01-library")

        // Sort menu: A–Z, Recently added, Recently cooked, Cook time.
        let sort = app.buttons["library-sort-menu"].firstMatch
        if sort.waitForExistence(timeout: 3) {
            sort.tap()
            capture("a02-sort-menu", audit: false)
            let cookTime = app.buttons["Cook time"].firstMatch
            if cookTime.waitForExistence(timeout: 2) {
                cookTime.tap()
                capture("a03-sort-cook-time")
                sort.tap()
                app.buttons["A\u{2013}Z"].firstMatch.tap()
                pause(0.6)
            } else { XCTFail("Cook time sort missing"); closeMenu() }
        }

        // Card long-press menu (Start Cooking, Add to Meal Plan…).
        let card = app.descendants(matching: .any).matching(identifier: "recipe-card").firstMatch
        if card.waitForExistence(timeout: 5) {
            card.press(forDuration: 1.2)
            capture("a04-card-menu", audit: false)
            XCTAssertTrue(app.buttons["Start Cooking"].firstMatch.exists, "Start Cooking in card menu")
            let addPlan = app.buttons["Add to Meal Plan\u{2026}"].firstMatch
            if addPlan.exists {
                addPlan.tap()
                capture("a05-add-to-plan-sheet")
                dismissSheet()
            } else { XCTFail("Add to Meal Plan missing"); closeMenu() }
        }

        // Meal Plan: Week rows, Plan This Week, Month + Upcoming.
        app.openTab("Meal Plan")
        capture("b01-mealplan-week")
        app.swipeUp()
        capture("b02-mealplan-week-scrolled")
        app.swipeDown(); app.swipeDown()
        let plan = app.buttons["plan-this-week"].firstMatch
        if plan.waitForExistence(timeout: 2) {
            plan.tap()
            capture("b03-plan-week-alert", audit: false)
            app.alerts.firstMatch.buttons.element(boundBy: 1).tap()
            pause(1)
            capture("b04-mealplan-week-planned")
        }
        let month = app.buttons["Month"].firstMatch
        if month.exists {
            month.tap()
            capture("b05-mealplan-month")
            app.swipeUp(); app.swipeUp()
            capture("b06-mealplan-upcoming")
            app.swipeDown(); app.swipeDown(); app.swipeDown()
            app.buttons["Week"].firstMatch.tap()
        }

        // Shopping: "…" menu, item long-press (aisle).
        app.openTab("Shopping")
        capture("c01-shopping")
        let more = app.buttons["shopping-more-menu"].firstMatch
        if more.waitForExistence(timeout: 3) {
            more.tap()
            capture("c02-shopping-more-menu", audit: false)
            closeMenu()
        } else { XCTFail("Shopping … menu missing") }
        let firstItem = app.buttons.matching(NSPredicate(format: "label CONTAINS 'lemons'")).firstMatch
        if firstItem.waitForExistence(timeout: 2) {
            firstItem.press(forDuration: 1.2)
            capture("c03-shopping-item-menu", audit: false)
            closeMenu()
        }

        // Timers: presets, name, running timer with pause / +1.
        app.openTab("Timers")
        capture("d01-timers")
        let preset = app.buttons["timer-preset-10"].firstMatch
        if preset.waitForExistence(timeout: 2) { preset.tap() }
        let name = app.textFields["timer-name-field"].firstMatch
        if name.exists { name.tap(); name.typeText("Pasta\n") }
        let start = app.buttons["timer-start"].firstMatch
        if start.exists { start.tap(); pause(1.2) }
        capture("d02-timer-running")
        let pauseButton = app.buttons["timer-pause-resume"].firstMatch
        if pauseButton.exists { pauseButton.tap(); pause(0.5) } else { XCTFail("pause button missing") }
        let plus = app.buttons["timer-add-minute"].firstMatch
        if plus.exists { plus.tap() }
        capture("d03-timer-paused-plus1")

        // Settings top to bottom.
        app.openTab("Settings")
        capture("e01-settings")
        app.swipeUp()
        capture("e02-settings-2")
        app.swipeUp()
        capture("e03-settings-3")
        app.swipeUp(); app.swipeUp()
        capture("e04-settings-bottom")
    }
}

private final class Box: @unchecked Sendable { var lines: [String] = [] }
