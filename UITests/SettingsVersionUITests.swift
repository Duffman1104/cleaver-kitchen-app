import XCTest

/// Settings shows the installed app's version and build at the bottom
/// ("Cleaver Kitchen 2.1.5 (22)"), read from the bundle, and long-press
/// offers Copy.
@MainActor
final class SettingsVersionUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testSettingsShowsVersionAndBuild() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestEmptyLibrary", "-UITestNoNotificationPrompt", "-hasSeenIntro", "YES",
                                "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        // iPhone: bottom tab bar; iPad / wide Duo: top tab bar exposes plain buttons.
        let tab = app.tabBars.buttons["Settings"]
        if tab.waitForExistence(timeout: 5) { tab.tap() } else { app.buttons["Settings"].firstMatch.tap() }

        let row = app.descendants(matching: .any).matching(identifier: "settings-app-version").firstMatch
        for _ in 0..<8 where !(row.exists && row.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "version row missing from Settings")
        let label = row.label
        print("SETTINGS-VERSION-LABEL: \(label)")
        XCTAssertNotNil(label.range(of: #"^Cleaver Kitchen \d+\.\d+(\.\d+)? \(\d+\)$"#, options: .regularExpression), "unexpected label: \(label)")

        // The UI test bundle is built from the same MARKETING_VERSION /
        // CURRENT_PROJECT_VERSION as the app, so this tracks every bump.
        let info = Bundle(for: Self.self).infoDictionary ?? [:]
        if let version = info["CFBundleShortVersionString"] as? String, let build = info["CFBundleVersion"] as? String {
            XCTAssertEqual(label, "Cleaver Kitchen \(version) (\(build))")
        }

        row.press(forDuration: 1.2)
        let copy = app.buttons["Copy"].firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: 5), "long-press should offer Copy")
        copy.tap()
    }
}
