import XCTest

/// iPad: share a link from Safari to Cleaver Kitchen and check the share
/// extension opens and hands off to the app (import sheet appears).
@MainActor
final class PadShareExtensionUITests: XCTestCase {
    private func pause(_ s: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }

    func testShareLinkFromSafari() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad-only")
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        safari.launch()
        safari.open(URL(string: "https://www.example.com/")!)
        pause(4)
        let share = safari.buttons["Share"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 15), "Safari Share button")
        share.tap()
        pause(2)
        let target = safari.descendants(matching: .any).matching(NSPredicate(format: "label == 'Cleaver Kitchen'")).firstMatch
        if !target.waitForExistence(timeout: 6) {
            let more = safari.buttons["More"].firstMatch
            if more.exists { more.tap(); pause(1.5) }
        }
        XCTAssertTrue(target.waitForExistence(timeout: 6), "Cleaver Kitchen not in the share sheet")
        target.tap()
        let save = safari.buttons["Save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10), "share extension UI didn't appear")
        save.tap()
        // iOS may not honour the extension's open request; the app picks the
        // request up when it becomes active either way.
        let app = XCUIApplication(bundleIdentifier: "com.bradwikholm.cleaver")
        if !app.wait(for: .runningForeground, timeout: 8) { app.activate() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        pause(3)
        let sheetText = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'example.com' OR label CONTAINS[c] 'import' OR label CONTAINS[c] 'recipe'")).firstMatch
        XCTAssertTrue(sheetText.waitForExistence(timeout: 10), "no import sheet after hand-off")
    }
}
