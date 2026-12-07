import XCTest

/// Captures Cleaver Kitchen Pro paywall for App Store Connect IAP Review Information.
final class PaywallScreenshotUITests: XCTestCase {
    @MainActor
    func testCapturePaywallForASCReview() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestShowPaywall",
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US",
        ]
        app.launch()

        let title = app.staticTexts["Cleaver Kitchen Pro"]
        XCTAssertTrue(title.waitForExistence(timeout: 15), "paywall header missing")

        // Wait until ASC prices are visible (all three preferred)
        let deadline = Date().addingTimeInterval(20)
        var sawYearly = false
        var sawMonthly = false
        var sawLifetime = false
        while Date() < deadline {
            let tree = app.debugDescription
            sawYearly = tree.contains("29.99") || tree.contains("$29.99")
            sawMonthly = tree.contains("4.99") || tree.contains("$4.99")
            sawLifetime = tree.contains("79.99") || tree.contains("$79.99")
            if sawYearly && sawMonthly && sawLifetime { break }
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        }
        NSLog("PaywallScreenshot prices yearly=\(sawYearly) monthly=\(sawMonthly) lifetime=\(sawLifetime)")
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))

        let outDir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PAYWALL_SHOTS_DIR"] ?? NSTemporaryDirectory() + "cleaver-screenshots")
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        let data = XCUIScreen.main.screenshot().pngRepresentation
        for name in ["Cleaver_Pro_Paywall_Review.png", "Cleaver_Pro_Paywall_Review_ASC.png"] {
            let out = outDir.appendingPathComponent(name)
            try data.write(to: out, options: .atomic)
            NSLog("PaywallScreenshot wrote \(out.path) bytes=\(data.count)")
        }
        XCTAssertGreaterThan(data.count, 40_000)
        XCTAssertTrue(sawYearly, "missing yearly $29.99")
        XCTAssertTrue(sawLifetime, "missing lifetime $79.99")
        // Monthly is required for ASC reuse — fail if absent so we don't ship a bad shot
        XCTAssertTrue(sawMonthly, "missing monthly $4.99 — StoreKit config may still be wrong")
    }
}
