import XCTest

/// Adding a photo to a recipe that has none (a pasted-text import): the
/// detail screen's Add Photo menu → Choose from Library (PhotosPicker)
/// must open, attach the picked image, and the photo must survive a
/// relaunch. Needs at least one image in the simulator's Photos library
/// (`xcrun simctl addmedia <udid> some.jpg`).
@MainActor
final class RecipePhotoUITests: XCTestCase {
    private let screenshotDir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PHOTO_SHOTS_DIR"] ?? NSTemporaryDirectory() + "cleaver-screenshots")

    private let boursinText = """
    Boursin Stuffed Chicken Breasts

    Prep Time
    15 minutes mins
    Cook Time
    35 minutes mins

    Ingredients
    - 4 chicken breasts
    - 1 package Boursin cheese
    - 2 cups fresh spinach
    - 1 tbsp olive oil

    Instructions
    1. Heat the oven to 400F.
    2. Cut a pocket in each breast and stuff with Boursin and spinach.
    3. Sear in olive oil, then bake for 25 minutes.
    """

    override func setUp() { continueAfterFailure = false }

    private func launch(_ args: [String] = ["-UITestEmptyLibrary"]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += args + ["-UITestNoNotificationPrompt", "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10))
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func save(_ name: String) throws {
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        try FileManager.default.createDirectory(at: screenshotDir, withIntermediateDirectories: true)
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: screenshotDir.appendingPathComponent(name), options: .atomic)
    }

    private func importBoursin(_ app: XCUIApplication) {
        app.navigationBars.buttons["Import"].tap()
        app.buttons["From Pasted Text"].tap()
        let editor = element(app, "import-text-field")
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText(boursinText)
        element(app, "import-confirm").tap()
        XCTAssertTrue(app.staticTexts["Review Import"].waitForExistence(timeout: 10))
    }

    private func openRecipe(_ app: XCUIApplication) {
        let tile = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Boursin")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
    }

    /// Picks the first image in the system Photos picker.
    private func pickFirstLibraryImage(_ app: XCUIApplication) {
        // Picker cells are labelled "Photo, <date>"; the app's own SF Symbol
        // images ("photo.badge.plus") must not match.
        let photo = NSPredicate(format: "label BEGINSWITH 'Photo,' AND NOT (label CONTAINS ', Photo,')")
        var image = app.images.matching(photo).firstMatch
        if !image.waitForExistence(timeout: 12) { image = app.cells.matching(photo).firstMatch }
        let appeared = image.waitForExistence(timeout: 3)
        if !appeared { print(app.debugDescription) }
        XCTAssertTrue(appeared, "Photos picker didn't open (or shows no photos)")
        // The picker runs out of process; its cells report "not hittable", so tap by coordinate.
        image.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        // Single-selection pickers return immediately; some versions need "Add"/"Done".
        for name in ["Add", "Done"] where app.buttons[name].exists { app.buttons[name].tap(); break }
    }

    func testChooseFromLibraryAddsPhotoToTextImportedRecipeAndPersists() throws {
        var app = launch()
        importBoursin(app)
        let notes = element(app, "review-notes")
        if notes.exists, let value = notes.value as? String {
            XCTAssertFalse(value.localizedCaseInsensitiveContains("minutes mins"), "duplicated 'mins' in notes: \(value)")
        }
        app.buttons["Save"].tap()
        openRecipe(app)

        let add = app.buttons["Add Photo"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), "no Add Photo on a recipe without a photo")
        add.tap()
        let choose = app.buttons["Choose from Library"]
        XCTAssertTrue(choose.waitForExistence(timeout: 3))
        let hasFiles = app.buttons["Choose from Files"].exists
        try save("recipe-photo-1-menu.png")
        choose.tap()
        pickFirstLibraryImage(app)

        XCTAssertTrue(element(app, "recipe-hero-photo").waitForExistence(timeout: 10), "picked photo wasn't attached")
        try save("recipe-photo-2-attached.png")
        XCTAssertTrue(hasFiles, "no Choose from Files option")

        // Persisted: relaunch without reseeding.
        app.terminate()
        app = launch([])
        openRecipe(app)
        XCTAssertTrue(element(app, "recipe-hero-photo").waitForExistence(timeout: 10), "photo didn't persist after relaunch")
    }

    /// Choose from Files: needs `cleaver-test-photo.png` in the simulator's
    /// Files › On My iPhone (File Provider LocalStorage), copied there by the
    /// test runner script. Without it, only the picker opening is checked.
    func testChooseFromFilesAddsPhotoToRecipe() throws {
        let app = launch()
        importBoursin(app)
        app.buttons["Save"].tap()
        openRecipe(app)

        let add = app.buttons["Add Photo"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        let files = app.buttons["Choose from Files"]
        XCTAssertTrue(files.waitForExistence(timeout: 3), "no Choose from Files option")
        files.tap()

        let file = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH[c] 'cleaver-test-photo'")).firstMatch
        if !file.waitForExistence(timeout: 6) {
            let browse = app.buttons["Browse"].firstMatch
            if browse.waitForExistence(timeout: 4) { browse.tap() }
            let onDevice = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'On My iPhone'")).firstMatch
            if onDevice.waitForExistence(timeout: 4) { onDevice.tap() }
        }
        guard file.waitForExistence(timeout: 8) else {
            // Picker at least opened (Cancel is the document picker's own button).
            XCTAssertTrue(app.buttons["Cancel"].exists, "Files picker didn't open")
            print(app.debugDescription)
            throw XCTSkip("cleaver-test-photo.png not found in the simulator's Files")
        }
        try save("recipe-photo-3-files-picker.png")
        file.tap()
        if app.buttons["Open"].waitForExistence(timeout: 2) { app.buttons["Open"].tap() }
        XCTAssertTrue(element(app, "recipe-hero-photo").waitForExistence(timeout: 10), "file photo wasn't attached")
        try save("recipe-photo-4-files-attached.png")
    }

    /// Review Import offers the same three sources on its Add Photo menu.
    func testReviewImportPhotoMenuOffersLibraryAndFiles() throws {
        let app = launch()
        importBoursin(app)
        let add = app.buttons["Add Photo"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        if !app.buttons["Choose from Library"].waitForExistence(timeout: 3) {
            try save("recipe-photo-debug-review-menu.png")
            add.tap() // first tap can land while the import sheet's keyboard is still going away
        }
        XCTAssertTrue(app.buttons["Choose from Library"].exists, "Add Photo menu didn't open")
        XCTAssertTrue(app.buttons["Choose from Files"].exists)
        app.buttons["Choose from Library"].tap()
        pickFirstLibraryImage(app)
        XCTAssertTrue(element(app, "review-photo").waitForExistence(timeout: 10), "picked photo didn't show in Review Import")
        app.buttons["Save"].tap()
        openRecipe(app)
        XCTAssertTrue(element(app, "recipe-hero-photo").waitForExistence(timeout: 10), "photo from Review Import wasn't saved")
    }
}
