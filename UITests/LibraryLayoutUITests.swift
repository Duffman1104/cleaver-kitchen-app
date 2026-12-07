import XCTest

/// Library tab: aligned recipe cards, A–Z sections + jump bar, and the
/// A–Z / Recently added toggle. Launches with `-UITestLibraryDemo`, which
/// (DEBUG only) replaces the store with a mixed set of one-/two-line
/// titles and photo / no-photo recipes.
@MainActor
final class LibraryLayoutUITests: XCTestCase {
    private let screenshotDir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["LIBRARY_SHOTS_DIR"]
        ?? NSTemporaryDirectory() + "cleaver-screenshots")

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(layout: String? = nil, appearance: String = "light") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestLibraryDemo", "-appearanceMode", appearance, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if let layout {
            // Argument-domain override: doesn't touch the persisted choice.
            app.launchArguments += ["-libraryLayout", layout]
        }
        app.launch()
        XCTAssertTrue(app.staticTexts["Apple Fritters"].waitForExistence(timeout: 10), "demo library didn't load")
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func save(_ name: String) throws {
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        try FileManager.default.createDirectory(at: screenshotDir, withIntermediateDirectories: true)
        let data = XCUIScreen.main.screenshot().pngRepresentation
        try data.write(to: screenshotDir.appendingPathComponent(name), options: .atomic)
    }

    func testAlphabeticalLayoutIsDefaultWithHeadersAndIndexBar() {
        let app = launch()
        XCTAssertTrue(element(app, "library-section-A").waitForExistence(timeout: 5), "'A' section header missing")
        XCTAssertTrue(element(app, "library-index-bar").exists, "A–Z index bar missing")
        XCTAssertTrue(app.staticTexts["Apple Fritters"].exists)
        XCTAssertTrue(app.staticTexts["Applesauce"].exists)
        // Smart filing: "The Best Chili" skips "The" and "Best" and files under C (never T).
        XCTAssertTrue(element(app, "library-section-C").exists || app.staticTexts["The Best Chili"].exists)
    }

    /// Every card must be the same size — one- and two-line titles, photo
    /// and placeholder alike — so rows line up.
    func testCardsAreUniformSize() {
        let app = launch()
        let screen = app.windows.firstMatch.frame
        let cards = app.descendants(matching: .any).matching(identifier: "recipe-card").allElementsBoundByIndex
            .map(\.frame)
            .filter { screen.contains($0) }
        // 2.4.0: the untagged banner gained a Hide control (3.3), which pushes row C a few points lower, so 4 cards are fully visible on a 6.3" screen instead of 6.
        XCTAssertGreaterThanOrEqual(cards.count, 4, "expected several fully visible cards")
        let first = cards[0]
        for card in cards {
            XCTAssertEqual(card.width, first.width, accuracy: 0.5)
            XCTAssertEqual(card.height, first.height, accuracy: 0.5)
        }
    }

    /// Flat layout, rows mixing one- and two-line titles: the distance
    /// between consecutive row tops must be identical.
    func testRowSpacingIsUniformInFlatLayout() {
        let app = launch(layout: "recent")
        let screen = app.windows.firstMatch.frame
        let cards = app.descendants(matching: .any).matching(identifier: "recipe-card").allElementsBoundByIndex
            .map(\.frame)
            .filter { screen.contains($0) }
        let tops = Set(cards.map { Int($0.minY.rounded()) }).sorted()
        XCTAssertGreaterThanOrEqual(tops.count, 3, "need at least three visible rows")
        let gaps = zip(tops, tops.dropFirst()).map { $1 - $0 }
        for gap in gaps {
            XCTAssertEqual(Double(gap), Double(gaps[0]), accuracy: 1, "row pitch differs: \(gaps)")
        }
        // 3 columns on an iPhone; the adaptive iPad grid fits at least 4.
        let firstRow = cards.filter { Int($0.minY.rounded()) == tops[0] }.count
        if UITestDevice.isPad {
            XCTAssertGreaterThanOrEqual(firstRow, 4)
        } else {
            XCTAssertEqual(firstRow, 3)
        }
    }

    /// Visible in the window (isHittable is unreliable for SwiftUI text on
    /// iPad's split view, where the sidebar shares the screen).
    private func onScreen(_ app: XCUIApplication, _ element: XCUIElement) -> Bool {
        let window = app.windows.firstMatch.frame
        return element.exists && window.contains(CGPoint(x: element.frame.midX, y: element.frame.midY))
    }

    func testJumpBarScrollsToLetter() {
        let app = launch()
        let bar = element(app, "library-index-bar")
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        // Tap near the very bottom of the bar. On tall iPad screens that's
        // below the letters capsule; the bar must still take the tap (it
        // used to fall through to the recipe card underneath) and pick the
        // last letter ("#": "7-Layer Dip").
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.99)).tap()
        XCTAssertFalse(app.buttons["Start Cooking"].waitForExistence(timeout: 1), "tap fell through to a recipe")
        // iPhone shows titles as text; iPad grid cards are buttons whose
        // label carries the title.
        let target = recipe(app, "7-Layer Dip")
        XCTAssertTrue(target.waitForExistence(timeout: 3))
        XCTAssertTrue(onScreen(app, target), "jump bar didn't scroll to the # section")
        // And back to the top.
        bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.04)).tap()
        XCTAssertFalse(app.buttons["Start Cooking"].exists, "tap fell through to a recipe")
        // The A section header is the jump target. (After a programmatic
        // scroll the iPad grid's newly shown cards can be missing from the
        // accessibility tree for a while, though they're on screen.)
        let sectionA = element(app, "library-section-A")
        XCTAssertTrue(sectionA.waitForExistence(timeout: 3))
        XCTAssertTrue(onScreen(app, sectionA), "jump bar didn't scroll back to A")
    }

    private func recipe(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", title))
            .firstMatch
    }

    func testSortMenuSwitchesLayoutAndRemembersChoice() {
        var app = launch()
        let menu = app.buttons["library-sort-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        app.buttons["Recently added"].tap()

        XCTAssertFalse(element(app, "library-index-bar").waitForExistence(timeout: 2), "flat layout should hide the index bar")
        XCTAssertFalse(element(app, "library-section-A").exists)

        // Remembered across launches (no layout argument this time).
        app.terminate()
        app = launch()
        XCTAssertFalse(element(app, "library-index-bar").exists, "choice wasn't remembered")

        // Restore the default so other runs start in A–Z.
        app.buttons["library-sort-menu"].tap()
        app.buttons["A–Z"].tap()
        XCTAssertTrue(element(app, "library-index-bar").waitForExistence(timeout: 3))
    }

    func testCaptureLibraryScreenshots() throws {
        var app = launch(layout: "alphabetical", appearance: "light")
        try save("library-az-light.png")
        app.terminate()

        app = launch(layout: "alphabetical", appearance: "dark")
        try save("library-az-dark.png")
        // Jump bar mid-list, for the handoff.
        element(app, "library-index-bar").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).tap()
        try save("library-az-jumped-dark.png")
        app.terminate()

        app = launch(layout: "recent", appearance: "dark")
        try save("library-flat-dark.png")
        app.terminate()

        app = launch(layout: "recent", appearance: "light")
        try save("library-flat-light.png")
    }
}
