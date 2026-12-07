import XCTest

/// Importing recipes from X posts: link import (oEmbed), the graceful error
/// for long posts, the opt-in fxtwitter fallback, pasted post text, the
/// in-app browser path, and the free-tier cap. These hit the real network
/// (publish.twitter.com / x.com) with public posts; screenshots go to the
/// v2.1 handoff folder.
@MainActor
final class XImportUITests: XCTestCase {
    private let screenshotDir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["X_IMPORT_SHOTS_DIR"]
        ?? NSTemporaryDirectory() + "cleaver-screenshots")

    /// Public recipe post (long; oEmbed truncates it): Barbara O'Neill's Golden Honey Herbal Elixir.
    private let longPost = "https://x.com/BarbaraOneillAU/status/1847973920655151167"
    /// Same post via a t.co media short link (301 → twitter.com/…/video/1).
    private let shortLink = "https://t.co/Gl68wSce00"
    /// Public recipe thread (11 posts): Adam James Pollock's confit tomato pasta.
    private let threadPost = "https://x.com/AdamPollock/status/1759682244933726378"

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(extra: [String] = [], library: String = "-UITestEmptyLibrary") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [library, "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extra
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10))
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func libraryItem(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", title)).firstMatch
    }

    private func save(_ name: String) throws {
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        try FileManager.default.createDirectory(at: screenshotDir, withIntermediateDirectories: true)
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: screenshotDir.appendingPathComponent(name), options: .atomic)
    }

    private func openImportMenu(_ app: XCUIApplication, item: String) {
        let menu = app.navigationBars.buttons["Import"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        let entry = app.buttons[item]
        XCTAssertTrue(entry.waitForExistence(timeout: 3), "\(item) missing from Import menu")
        entry.tap()
    }

    private func importLink(_ app: XCUIApplication, _ link: String) {
        openImportMenu(app, item: "From URL / Pinterest")
        let field = element(app, "import-url-field")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(link)
        element(app, "import-confirm").tap()
    }

    // MARK: - Link import

    /// oEmbed only returns the first ~280 characters of a long post — the
    /// default path says so and offers the browser / pasted-text fallbacks.
    func testLongPostExplainsTruncationAndOffersFallbacks() throws {
        let app = launch()
        importLink(app, longPost)
        let error = element(app, "import-error")
        XCTAssertTrue(error.waitForExistence(timeout: 30), "no error shown")
        XCTAssertTrue(error.label.contains("cut off"), "unexpected message: \(error.label)")
        XCTAssertTrue(element(app, "import-open-browser").exists)
        XCTAssertTrue(element(app, "import-paste-text").exists)
        try save("x-import-1-long-post-truncated-error.png")
    }

    /// t.co short link → resolved by redirect → same post as above.
    func testShortLinkIsResolvedToThePost() throws {
        let app = launch()
        importLink(app, shortLink)
        let error = element(app, "import-error")
        XCTAssertTrue(error.waitForExistence(timeout: 30))
        // Reaching the "cut off" message proves t.co → x.com status → oEmbed worked.
        XCTAssertTrue(error.label.contains("cut off"), "unexpected message: \(error.label)")
    }

    /// A thread opener: oEmbed gives one post only, so it says so.
    func testThreadOpenerExplainsItNeedsTheBrowser() throws {
        let app = launch()
        importLink(app, threadPost)
        let error = element(app, "import-error")
        XCTAssertTrue(error.waitForExistence(timeout: 30))
        XCTAssertTrue(error.label.contains("starts a thread"), "unexpected message: \(error.label)")
        try save("x-import-2-thread-opener-error.png")
    }

    func testDeletedOrPrivatePostShowsFriendlyError() throws {
        let app = launch()
        importLink(app, "https://twitter.com/nosuchuser_zzqq/status/1")
        let error = element(app, "import-error")
        XCTAssertTrue(error.waitForExistence(timeout: 30))
        XCTAssertTrue(error.label.contains("Couldn't read this post"), "unexpected message: \(error.label)")
        XCTAssertTrue(element(app, "import-open-browser").exists)
    }

    /// Opt-in only (`-xImportUseFxTwitter YES` stands in for the Settings toggle).
    func testLongPostImportsInFullWithFxTwitterOptIn() throws {
        let app = launch(extra: ["-xImportUseFxTwitter", "YES"])
        importLink(app, longPost)
        let title = app.staticTexts["Review Import"]
        XCTAssertTrue(title.waitForExistence(timeout: 30), "preview didn't open")
        XCTAssertTrue(app.textFields.matching(NSPredicate(format: "value CONTAINS 'Golden Honey'")).firstMatch.exists)
        try save("x-import-3-long-post-fxtwitter-preview.png")
        app.buttons["Save"].tap()
        XCTAssertTrue(libraryItem(app, "Golden Honey Herbal Elixir").waitForExistence(timeout: 10), "recipe wasn't saved to the library")
        try save("x-import-4-saved-in-library.png")
    }

    // MARK: - Pasted text

    func testPastedPostTextImportsAndSaves() throws {
        let app = launch()
        openImportMenu(app, item: "From Pasted Text")
        let editor = element(app, "import-text-field")
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText(realisticPost)
        try save("x-import-5-paste-text.png")
        element(app, "import-confirm").tap()
        XCTAssertTrue(app.staticTexts["Review Import"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.textFields.matching(NSPredicate(format: "value CONTAINS 'Weeknight Garlic Shrimp Pasta'")).firstMatch.exists)
        try save("x-import-6-paste-text-preview.png")
        app.buttons["Save"].tap()
        XCTAssertTrue(libraryItem(app, "Weeknight Garlic Shrimp Pasta").waitForExistence(timeout: 10), "recipe wasn't saved to the library")
    }

    // MARK: - Share extension hand-off (SharedImportSheet)

    /// Launch arguments are cut at the first real newline, so post text goes in
    /// with line breaks written as a literal backslash-n (the app's DEBUG
    /// `-UITestSharedText` hook turns them back into newlines).
    private func sharedArg(_ text: String) -> String { text.replacingOccurrences(of: "\n", with: "\\n") }

    /// A realistic recipe post as X shows it when you select its text:
    /// thread markers, emoji headers, bullets, numbered method, hashtags, a
    /// promo line the parser has to strip (no t.co link: a shared string with an X link is imported as that link, by design).
    private let realisticPost = """
    Weeknight Garlic Shrimp Pasta \u{1F364}\u{1F9F5} (1/4)

    Ingredients \u{1F447}
    \u{2022} 8 oz linguine
    \u{2022} 1 lb shrimp, peeled
    \u{2022} 4 tbsp butter
    \u{2022} 4 cloves garlic, minced
    \u{2022} Juice of 1 lemon

    2/4 Method \u{1F447}
    1. Boil the pasta for 9 minutes.
    2. Melt butter, cook garlic 2 minutes, add shrimp, toss with pasta.
    3. Finish with the lemon juice.

    4/4 Save this for later and follow @someone for more!
    #pasta #dinner
    """



    /// Selected recipe text shared from X (or anywhere) → straight to the review screen.
    func testSharedPostTextOpensReviewScreen() throws {
        let app = launch(extra: ["-UITestSharedText", sharedArg(realisticPost)])
        XCTAssertTrue(app.staticTexts["Review Import"].waitForExistence(timeout: 15), "shared text didn't reach the review screen")
        XCTAssertTrue(app.textFields.matching(NSPredicate(format: "value CONTAINS 'Weeknight Garlic Shrimp Pasta'")).firstMatch.exists)
        // Post furniture never reaches the recipe.
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'follow @' OR label CONTAINS[c] 'save this' OR label CONTAINS[c] '#pasta'")).firstMatch.exists)
        try save("x-import-9-share-text-handoff-preview.png")
    }

    /// A shared X link that can't be read in full → friendly error with both fallbacks.
    func testSharedLongPostLinkShowsFallbacks() throws {
        let app = launch(extra: ["-UITestSharedText", longPost + "?s=20"])
        XCTAssertTrue(element(app, "shared-import-error").waitForExistence(timeout: 30))
        XCTAssertTrue(element(app, "shared-import-open-browser").exists)
        XCTAssertTrue(element(app, "shared-import-paste-text").exists)
        try save("x-import-10-share-link-fallbacks.png")
    }


    /// Share-extension hand-off at the free cap (15 recipes, not Pro) → Pro
    /// paywall, not the import review screen. Mirrors `LibraryView.startImport`.
    func testSharedTextAtFreeCapShowsPaywallInsteadOfImporting() throws {
        let app = launch(extra: ["-UITestSharedText", sharedArg(sharedRecipeText)], library: "-UITestFullFreeLibrary")
        XCTAssertTrue(app.staticTexts["Cleaver Kitchen Pro"].waitForExistence(timeout: 15), "paywall should appear for a shared import at the cap")
        XCTAssertFalse(app.staticTexts["Review Import"].exists, "must not import past the free cap")
    }

    /// Same 15 recipes, but Pro → imports normally.
    func testSharedTextAtCapImportsForPro() throws {
        let app = launch(extra: ["-UITestForcePro", "-UITestSharedText", sharedArg(sharedRecipeText)], library: "-UITestFullFreeLibrary")
        XCTAssertTrue(app.staticTexts["Review Import"].waitForExistence(timeout: 15), "Pro users should reach the review screen")
        XCTAssertFalse(app.staticTexts["Cleaver Kitchen Pro"].exists)
    }

    /// Under the cap (empty library), non-Pro still imports.
    func testSharedTextUnderFreeCapStillImports() throws {
        let app = launch(extra: ["-UITestSharedText", sharedArg(sharedRecipeText)])
        XCTAssertTrue(app.staticTexts["Review Import"].waitForExistence(timeout: 15))
    }

    private var sharedRecipeText: String { realisticPost }

    // MARK: - In-app browser

    /// The real user flow: paste the thread link → "starts a thread" → Open in
    /// In-App Browser (lands on the post) → Import This Recipe → whole thread.
    func testInAppBrowserImportsAWholeThread() throws {
        let app = launch()
        importLink(app, threadPost)
        // Needs a live x.com session in the simulator: skip (don't fail) when
        // X is unreachable, serves a login wall, or has removed the post.
        let open = element(app, "import-open-browser")
        guard open.waitForExistence(timeout: 30) else {
            throw XCTSkip("No live X session: the link import never offered the in-app browser (offline, rate-limited, or post removed).")
        }
        open.tap()
        // Let X's JS app render the post and its thread.
        XCTAssertTrue(app.navigationBars["Find a Recipe"].waitForExistence(timeout: 10))
        RunLoop.current.run(until: Date().addingTimeInterval(15))
        let importButton = app.buttons["Import This Recipe"]
        guard importButton.exists else { throw XCTSkip("No live X session: the in-app browser has no Import button.") }
        try save("x-import-7-browser-thread-page.png")
        importButton.tap()
        // The thread is prose with no ingredient list: depending on how X
        // renders it today, the strict parser either imports it for review or
        // explains that it won't guess. Both are correct; mixing chatter into
        // steps is not.
        let review = app.staticTexts["Review Import"]
        let refusal = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "find an ingredient list")).firstMatch
        let deadline = Date().addingTimeInterval(40)
        while !review.exists && !refusal.exists && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.5)) }
        if review.exists {
            XCTAssertTrue(app.staticTexts["X @AdamPollock"].exists || app.textFields.matching(NSPredicate(format: "value CONTAINS 'AdamPollock'")).firstMatch.exists, "the import should name the X author (title or source)")
            try save("x-import-8-browser-thread-preview.png")
        } else if refusal.exists {
            try save("x-import-8-browser-thread-refused.png")
        } else {
            try save("x-import-debug-browser-failure.png")
            XCTFail("browser import neither produced a preview nor the friendly refusal")
        }
    }

    // MARK: - Settings

    func testSettingsHasFxTwitterToggleOffByDefault() throws {
        let app = launch()
        app.openTab("Settings")
        let toggle = app.switches["settings-x-fxtwitter"]
        // Settings is a lazy List and the Importing section sits below the
        // fold on a 6.9" screen, so scroll until the row is loaded.
        for _ in 0..<6 where !toggle.waitForExistence(timeout: 1) { app.swipeUp() }
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "toggle missing")
        XCTAssertEqual(toggle.value as? String, "0", "third-party fallback must be off by default")
        try save("x-import-11-settings-fxtwitter-toggle.png")
    }

    // MARK: - Free-tier cap

    func testFreeCapStillBlocksTextImport() throws {
        let app = launch(library: "-UITestLibraryDemo") // 18 recipes, not Pro
        openImportMenu(app, item: "From Pasted Text")
        XCTAssertTrue(app.staticTexts["Cleaver Kitchen Pro"].waitForExistence(timeout: 5), "paywall should replace the import sheet at the cap")
        XCTAssertFalse(element(app, "import-text-field").exists)
    }
}

private extension XCUIElement {
    func clearAndTypeText(_ text: String) {
        if let current = value as? String, !current.isEmpty {
            typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        typeText(text)
    }
}
