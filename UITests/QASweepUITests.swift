import XCTest

/// Release-readiness sweep: walks every main screen with seeded demo data,
/// saves a screenshot of each and runs Xcode's accessibility audit on it
/// (clipped text, Dynamic Type, missing labels, hit regions, contrast).
/// Audit issues are written to `<QA_DIR>/audit.txt`; they don't fail the test
/// (the point is the report), but a missing screen does.
///
/// Configure with TEST_RUNNER_QA_DIR, TEST_RUNNER_QA_APPEARANCE (light|dark)
/// and TEST_RUNNER_QA_DTYPE (a UIContentSizeCategory name, e.g.
/// UICTContentSizeCategoryAccessibilityL). Skipped when QA_DIR isn't set so the
/// normal suite stays fast.
@MainActor
final class QASweepUITests: XCTestCase {
    private var app = XCUIApplication()
    private var out = URL(fileURLWithPath: "/tmp")
    private var auditLines: [String] = []

    private func configure() throws {
        continueAfterFailure = true
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["QA_DIR"], !dir.isEmpty else {
            throw XCTSkip("QA_DIR not set")
        }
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

    private func writeAudit() {
        let text = auditLines.joined(separator: "\n") + "\n"
        try? text.write(to: out.appendingPathComponent("audit.txt"), atomically: true, encoding: .utf8)
    }

    private func pause(_ seconds: Double) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func shot(_ name: String) {
        let data = XCUIScreen.main.screenshot().pngRepresentation
        try? data.write(to: out.appendingPathComponent("\(name).png"), options: .atomic)
    }

    /// Screenshot + accessibility audit of whatever is on screen.
    private func capture(_ name: String) {
        pause(0.8)
        shot(name)
        let found = AuditBox()
        defer { auditLines += found.lines; writeAudit() }
        do {
            try app.performAccessibilityAudit(for: [.dynamicType, .textClipped, .sufficientElementDescription, .hitRegion, .contrast, .elementDetection, .trait]) { @Sendable issue in
                let el = issue.element
                let id = el?.identifier ?? ""
                let label = el?.label ?? ""
                found.lines.append("[\(name)] \(issue.auditType) | \(issue.compactDescription) | id=\(id) label=\(label.prefix(80)) frame=\(el.map { "\($0.frame)" } ?? "-")")
                return true
            }
        } catch {
            auditLines.append("[\(name)] audit error: \(error)")
        }
    }

    func testSweep() throws {
        try configure()
        app.launch()
        if app.alerts.firstMatch.waitForExistence(timeout: 2), app.alerts.firstMatch.buttons["Cancel"].exists {
            app.alerts.firstMatch.buttons["Cancel"].tap()
        }
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 15), "tab bar missing")
        pause(1.5)
        capture("01-library")

        // Recipe detail, scrolled, then Cooking Mode.
        // Open via the card photo: at large text sizes the title is
        // truncated, and tapping a truncated title shows the full name.
        let card = app.descendants(matching: .any).matching(identifier: "recipe-card").firstMatch
        if card.waitForExistence(timeout: 5) {
            card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
            capture("02-detail")
            app.swipeUp(); app.swipeUp()
            capture("03-detail-scrolled")
            app.swipeDown(); app.swipeDown(); app.swipeDown()
            let start = app.buttons["Start Cooking"]
            if start.waitForExistence(timeout: 3) || { app.swipeUp(); return start.waitForExistence(timeout: 2) }() {
                start.tap()
                capture("04-cooking")
                let next = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Next'")).firstMatch
                if next.exists { next.tap(); capture("05-cooking-step2") }
                app.buttons["Done"].firstMatch.tap()
                pause(0.8)
            } else {
                XCTFail("Start Cooking missing"); shot("04-no-start")
            }
            app.navigationBars.buttons.element(boundBy: 0).tap()
            pause(0.8)
        } else {
            XCTFail("seeded recipe missing")
        }

        // Cook Together picker (free tier).
        let cookTogether = app.buttons["cook-together-button"]
        if cookTogether.waitForExistence(timeout: 3) {
            cookTogether.tap()
            capture("06-cook-together")
            let rows = app.buttons.matching(identifier: "cook-together-recipe-row")
            if rows.count >= 3 {
                for i in 0..<3 { rows.element(boundBy: i).tap(); pause(0.3) }
                capture("07-cook-together-3")
                if app.alerts.firstMatch.exists { app.alerts.firstMatch.buttons.firstMatch.tap(); pause(0.5) }
            }
            let cancel = app.buttons["Cancel"].firstMatch
            if cancel.exists { cancel.tap() } else { app.swipeDown(velocity: .fast) }
            pause(0.8)
        }

        // Import → From URL sheet.
        let importMenu = app.buttons["Import"].firstMatch
        if importMenu.waitForExistence(timeout: 3) {
            importMenu.tap()
            capture("08-import-menu")
            let fromURL = app.buttons["From URL / Pinterest"].firstMatch
            if fromURL.waitForExistence(timeout: 2) {
                fromURL.tap()
                capture("09-import-url")
                let cancel = app.buttons["Cancel"].firstMatch
                if cancel.exists { cancel.tap() } else { app.swipeDown(velocity: .fast) }
                pause(0.8)
            } else {
                app.tap()
            }
        }

        for (tab, name) in [("Meal Plan", "10-mealplan"), ("Shopping", "11-shopping"), ("Timers", "12-timers"), ("Settings", "13-settings")] {
            let button = tabBar.buttons[tab]
            if button.waitForExistence(timeout: 2) {
                button.tap()
                capture(name)
            } else {
                XCTFail("missing tab \(tab)")
            }
        }
        // Settings bottom (version footer) and paywall.
        app.swipeUp(); app.swipeUp(); app.swipeUp()
        capture("14-settings-bottom")
        let upgrade = app.buttons["Upgrade to Cleaver Kitchen Pro"]
        for _ in 0..<6 where !(upgrade.exists && upgrade.isHittable) { app.swipeDown() }
        if upgrade.exists {
            upgrade.tap()
            pause(2.5)
            capture("15-paywall")
            app.swipeUp()
            capture("16-paywall-bottom")
            app.buttons["Close"].firstMatch.tap()
        }
    }
}

private final class AuditBox: @unchecked Sendable {
    var lines: [String] = []
}
