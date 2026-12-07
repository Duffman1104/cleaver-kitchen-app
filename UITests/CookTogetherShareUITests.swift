import PDFKit
import XCTest

/// 2.3.1: Share Plan (PDF / image / share sheet), the review prompt gate and
/// the "Ready for the real one?" nudge after a sample menu is finished.
/// Free user throughout (Share Plan and sample menus are free).
@MainActor
final class CookTogetherShareUITests: XCTestCase {
    private let exportDir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHARE_EXPORT_DIR"]
        ?? NSTemporaryDirectory() + "cleaver-screenshots")

    override func setUp() { continueAfterFailure = false }

    private var device: String { UITestDevice.isPad ? "ipad" : "iphone" }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestEmptyLibrary", "-UITestNoNotificationPrompt", "-hasSeenIntro", "YES",
                                "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                                "-UITestStubReviewPrompt"] + extra
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func saveScreenshot(_ name: String) throws {
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
        try XCUIScreen.main.screenshot().pngRepresentation
            .write(to: exportDir.appendingPathComponent("\(device)-\(name)"), options: .atomic)
    }

    // MARK: - Share Plan

    private func shareSheet(_ app: XCUIApplication) -> XCUIElement {
        // The system share sheet: its activity list, or its Print / Save to Files actions.
        app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == 'ActivityListView' OR label == 'Print' OR label == 'Save to Files' OR label == 'Copy'"
        )).firstMatch
    }

    private func dismissShareSheet(_ app: XCUIApplication) {
        let close = app.buttons.matching(NSPredicate(format: "identifier == 'Close' OR label == 'Close'")).firstMatch
        if close.exists, close.isHittable { close.tap() } else {
            // iPad popover: tap outside it.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.9)).tap()
        }
        _ = shareSheet(app).waitForNonExistence(timeout: 5)
    }

    func testThanksgivingPlanSharesMultiPagePDFAndImage() throws {
        let dir = exportDir.appendingPathComponent("share-\(device)", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        let app = launch(["-SharePlanExportDir", dir.path])
        XCTAssertTrue(element(app, "empty-try-thanksgiving").waitForExistence(timeout: 10))
        element(app, "empty-try-thanksgiving").tap()
        XCTAssertTrue(app.staticTexts["Cook Timeline"].waitForExistence(timeout: 20))

        // PDF through the share sheet.
        element(app, "share-plan-menu").tap()
        XCTAssertTrue(app.buttons["share-plan-pdf"].waitForExistence(timeout: 5))
        app.buttons["share-plan-pdf"].tap()
        XCTAssertTrue(shareSheet(app).waitForExistence(timeout: 15), "share sheet didn't appear")
        try saveScreenshot("share-sheet-pdf.png")
        dismissShareSheet(app)

        let pdfURL = dir.appendingPathComponent("Thanksgiving Dinner – Cook Plan.pdf")
        XCTAssertTrue(FileManager.default.fileExists(atPath: pdfURL.path), "PDF not rendered")
        let pdf = try XCTUnwrap(PDFDocument(url: pdfURL))
        XCTAssertGreaterThanOrEqual(pdf.pageCount, 2, "5-dish plan should span pages")
        let text = (pdf.string ?? "").lowercased()
        for expected in ["Thanksgiving Dinner", "Herb Butter Roast Turkey", "Classic Sage Stuffing", "Pumpkin Pie",
                         "Start cooking", "Serve at", "Planned with Cleaver Kitchen", "Plan yours free:", "ct=tg-share"] {
            XCTAssertTrue(text.contains(expected.lowercased()), "PDF missing \(expected)")
        }
        for index in 0..<pdf.pageCount {
            let page = try XCTUnwrap(pdf.page(at: index))
            XCTAssertTrue((page.string ?? "").contains("Planned with Cleaver Kitchen"), "footer missing on page \(index + 1)")
            XCTAssertEqual(page.bounds(for: .mediaBox).size, CGSize(width: 612, height: 792))
            let link = page.annotations.first { $0.url?.absoluteString.contains("id6812535127") == true }
            XCTAssertNotNil(link, "footer link missing on page \(index + 1)")
        }

        // Image.
        element(app, "share-plan-menu").tap()
        XCTAssertTrue(app.buttons["share-plan-image"].waitForExistence(timeout: 5))
        app.buttons["share-plan-image"].tap()
        XCTAssertTrue(shareSheet(app).waitForExistence(timeout: 15), "share sheet didn't appear for the image")
        try saveScreenshot("share-sheet-image.png")
        dismissShareSheet(app)
        let pngURL = dir.appendingPathComponent("Thanksgiving Dinner – Cook Plan.png")
        let image = try XCTUnwrap(UIImage(contentsOfFile: pngURL.path), "image not rendered")
        XCTAssertGreaterThan(image.size.height * image.scale, image.size.width * image.scale * 2, "tall timeline image expected")

        // Print opens the AirPrint sheet.
        element(app, "share-plan-menu").tap()
        XCTAssertTrue(app.buttons["share-plan-print"].waitForExistence(timeout: 5))
        app.buttons["share-plan-print"].tap()
        let printer = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'Printer' OR label == 'Print'")).firstMatch
        XCTAssertTrue(printer.waitForExistence(timeout: 15), "print options didn't appear")
        try saveScreenshot("print-options.png")
    }

    // MARK: - Finish, nudge, review prompt

    /// Ticks every step of the running plan until Finish shows.
    private func cookSampleDinnerToTheEnd(_ app: XCUIApplication, viaSettings: Bool = false) {
        if viaSettings {
            // Library isn't empty any more: Settings → Sample Menus.
            app.openTab("Settings")
            let entry = element(app, "settings-try-sample-dinner")
            _ = entry.waitForExistence(timeout: 5)
            for _ in 0..<6 where !(entry.exists && entry.isHittable) { app.swipeUp() }
            entry.tap()
        } else {
            XCTAssertTrue(element(app, "empty-try-sample-dinner").waitForExistence(timeout: 10))
            element(app, "empty-try-sample-dinner").tap()
        }
        XCTAssertTrue(app.buttons["start-cook-plan"].waitForExistence(timeout: 20))
        app.buttons["start-cook-plan"].tap()
        let rows = app.buttons.matching(identifier: "cook-plan-row")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10), "live plan didn't open")
        XCTAssertFalse(app.buttons["finish-cook-plan-toolbar"].exists, "Finish only at the end of the plan")
        let finish = app.buttons["finish-cook-plan-toolbar"]
        // Tap each step not yet done (taps scroll the list to the row).
        let finishCard = app.buttons["finish-cook-plan"]
        // The list auto-scrolls to the current step, which can leave
        // pending rows above the viewport (tall iPad screens): scan
        // downward first, then back up.
        var emptyScans = 0
        for _ in 0..<60 where !finish.exists && !finishCard.exists {
            let window = app.windows.firstMatch.frame
            // Snapshot frames/values once, then tap by absolute coordinate
            // on the check circle (the dish name is its own expand-title
            // button, and SwiftUI reports these rows as not hittable).
            let snapshot = (try? rows.firstMatch.exists ? app.snapshot() : nil) ?? nil
            func collect(_ e: XCUIElementSnapshot) -> [XCUIElementSnapshot] {
                (e.identifier == "cook-plan-row" ? [e] : []) + e.children.flatMap(collect)
            }
            let pending = (snapshot.map(collect) ?? [])
                .filter { ($0.value as? String) != "Done" }
                .first {
                    // Below the nav bar; the last row can sit near the
                    // bottom edge when the list can't scroll further (iPad).
                    $0.frame.midY > window.minY + 110 && $0.frame.midY < window.maxY - 30
                }
            if let pending {
                emptyScans = 0
                app.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: pending.frame.minX + 22, dy: pending.frame.midY)).tap()
            } else {
                emptyScans += 1
                if (emptyScans / 5) % 2 == 0 { app.swipeUp() } else { app.swipeDown() }
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        if !finish.waitForExistence(timeout: 3), !finishCard.exists {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.lifetime = .keepAlways
            add(shot)
            if let diag = ProcessInfo.processInfo.environment["UITEST_DIAG_DIR"] {
                let dir = URL(fileURLWithPath: diag)
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try? XCUIScreen.main.screenshot().pngRepresentation.write(to: dir.appendingPathComponent("\(device)-finish-missing.png"))
                try? app.debugDescription.write(to: dir.appendingPathComponent("\(device)-finish-missing.txt"), atomically: true, encoding: .utf8)
            }
        }
        XCTAssertTrue(finish.exists || finishCard.exists, "Finish didn't appear after every step was ticked")
        if finish.exists { finish.tap() } else { finishCard.tap() }
    }

    private func reviewRequests(_ app: XCUIApplication) -> Int {
        let label = element(app, "uitest-review-requests")
        guard label.waitForExistence(timeout: 3) else { return -1 }
        return Int(label.label.replacingOccurrences(of: "review-requests-", with: "")) ?? -1
    }

    func testFinishingSampleDinnerNudgesOnceThenSecondSessionAsksForReviewOnce() throws {
        // Launch 1: first finished session → nudge (once), no review.
        // A prior usage day is seeded so launch 2 (same calendar day as this
        // test) still meets the 2-distinct-days gate; launch 1 stays blocked
        // by minimumLaunches.
        var app = launch(["-UITestResetEngagement", "-UITestEngagementPriorDays", "1"])
        cookSampleDinnerToTheEnd(app)
        XCTAssertTrue(element(app, "sample-nudge-title").waitForExistence(timeout: 8), "nudge missing after the sample dinner")
        XCTAssertTrue(app.staticTexts["Ready for the real one?"].exists)
        try saveScreenshot("sample-nudge.png")
        app.buttons["sample-nudge-add-recipes"].tap()
        XCTAssertTrue(element(app, "import-url-field").waitForExistence(timeout: 8), "import sheet didn't open from the nudge")
        app.buttons["Cancel"].firstMatch.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        XCTAssertEqual(reviewRequests(app), 0, "never on first launch / first session")
        app.terminate()

        // Launch 2 (counters kept): second finished session → review once, no nudge again.
        app = launch()
        cookSampleDinnerToTheEnd(app)
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        XCTAssertFalse(element(app, "sample-nudge-title").exists, "nudge shows at most once per sample menu")
        XCTAssertEqual(reviewRequests(app), 1, "second finished 2-dish session on a later launch should ask")

        // Third session, same version: no second prompt.
        cookSampleDinnerToTheEnd(app, viaSettings: true)
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        XCTAssertEqual(reviewRequests(app), 1, "at most once per app version")
    }

    func testNoReviewPromptOnFirstLaunchOrWhenStoppedEarly() throws {
        // Plenty of finished sessions already, but this is the first launch.
        let app = launch(["-UITestResetEngagement", "-UITestEngagementSessions", "5", "-UITestSampleNudgesShown"])
        cookSampleDinnerToTheEnd(app)
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        XCTAssertFalse(element(app, "sample-nudge-title").exists)
        XCTAssertEqual(reviewRequests(app), 0, "never on first launch")
    }

    func testStoppingEarlyDoesNotCountAsFinished() throws {
        let app = launch(["-UITestResetEngagement", "-UITestEngagementLaunches", "3", "-UITestEngagementSessions", "1"])
        XCTAssertTrue(element(app, "empty-try-sample-dinner").waitForExistence(timeout: 10))
        element(app, "empty-try-sample-dinner").tap()
        XCTAssertTrue(app.buttons["start-cook-plan"].waitForExistence(timeout: 20))
        app.buttons["start-cook-plan"].tap()
        XCTAssertTrue(app.buttons["stop-cook-plan"].waitForExistence(timeout: 10))
        app.buttons["stop-cook-plan"].tap()
        app.buttons["Stop Plan"].firstMatch.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        XCTAssertFalse(element(app, "sample-nudge-title").exists, "stopping early isn't finishing")
        XCTAssertEqual(reviewRequests(app), 0)
    }
}
