import XCTest

/// Marketing captures on the iPhone Duo simulator (test-only; not committed).
/// Writes `<DUO_TAG>-<screen>.png` into DUO_SHOTS_DIR. Posture is set by hand
/// in Device Hub before the run; this test never touches the debug Pose menu.
@MainActor
final class DuoCaptureUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private var out: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["DUO_SHOTS_DIR"] ?? "/tmp/duo") }
    private var tag: String { ProcessInfo.processInfo.environment["DUO_TAG"] ?? "posture" }

    private func launch(pro: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-UITestScreenshots", "-UITestNoNotificationPrompt", "-appearanceMode", "light", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if pro { app.launchArguments.append("-UITestForcePro") }
        if let extra = ProcessInfo.processInfo.environment["DUO_LAUNCH_EXTRA"], !extra.isEmpty {
            app.launchArguments += extra.split(separator: " ").map(String.init)
        }
        app.launch()
        // Optional: DUO_ORIENT=landscape rotates before capturing.
        if ProcessInfo.processInfo.environment["DUO_ORIENT"] == "keep" {
            // Orientation set on the host (hinge orient); leave it alone.
        } else if ProcessInfo.processInfo.environment["DUO_ORIENT"] == "landscape" {
            XCUIDevice.shared.orientation = .landscapeLeft
            pause(1.5)
        } else if XCUIDevice.shared.orientation != .portrait {
            XCUIDevice.shared.orientation = .portrait
            pause(1.0)
        }
        let stale = app.alerts.firstMatch
        if stale.waitForExistence(timeout: 2), stale.buttons["Cancel"].exists { stale.buttons["Cancel"].tap() }
        XCTAssertTrue(app.buttons["cook-together-button"].waitForExistence(timeout: 15), "library didn't load")
        pause(1.5)
        return app
    }

    private func pause(_ s: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }

    private func save(_ screen: String) throws {
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let orient = ProcessInfo.processInfo.environment["DUO_ORIENT"] == "keep" ? "host" : (XCUIDevice.shared.orientation.isLandscape ? "landscape" : "portrait")
        let name = "\(screen)-\(tag)-\(orient).png"
        if ProcessInfo.processInfo.environment["DUO_HOST_CAPTURE"] == "1" {
            // XCUIScreen returns a blank frame on the Duo sim in any posture
            // other than closed (FB25073243). Ask the host-side watcher to take
            // the shot with `simctl io screenshot` (the real framebuffer).
            let req = out.appendingPathComponent(".request-\(name)")
            let done = out.appendingPathComponent(".done-\(name)")
            try? FileManager.default.removeItem(at: done)
            try Data().write(to: req)
            let deadline = Date().addingTimeInterval(60)
            while !FileManager.default.fileExists(atPath: done.path), Date() < deadline { pause(0.3) }
            XCTAssertTrue(FileManager.default.fileExists(atPath: done.path), "host capture timed out for \(name)")
            return
        }
        try XCUIScreen.main.screenshot().pngRepresentation
            .write(to: out.appendingPathComponent(name), options: .atomic)
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// Tab bar on compact width, sidebar / other chrome on regular width.
    private func openTab(_ app: XCUIApplication, _ label: String) {
        let tab = app.tabBars.buttons[label]
        if tab.waitForExistence(timeout: 2) { tab.tap(); return }
        let any = app.buttons[label].firstMatch
        XCTAssertTrue(any.waitForExistence(timeout: 3), "no \(label) tab/sidebar item")
        any.tap()
    }

    func test1Library() throws {
        _ = launch()
        try save("01-library")
    }

    func test2CookTogetherTimeline() throws {
        let app = launch()
        app.buttons["cook-together-button"].tap()
        try pickDishes(app, ["Maple Dijon Salmon", "Roasted Tomato Soup", "Tuscan Chicken Pasta"])
        if ProcessInfo.processInfo.environment["DUO_SERVE_LATER"] == "1" {
            try serveLater(app)
        }
        let build = app.buttons["cook-together-build"]
        XCTAssertTrue(build.waitForExistence(timeout: 5))
        if !build.label.contains("3 dishes") {
            print("DUO-PICKER", app.debugDescription.components(separatedBy: "\n").filter { $0.contains("checkmark") || $0.contains("circle") || $0.contains("StaticText") }.joined(separator: "\n"))
            try save("debug-picker")
        }
        XCTAssertTrue(build.label.contains("3 dishes"), "expected 3 dishes, got \(build.label)")
        build.tap()
        XCTAssertTrue(app.staticTexts["Cook Timeline"].waitForExistence(timeout: 10))
        pause(1.2)
        let warning = app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] 'earlier than possible'")).firstMatch
        XCTAssertFalse(warning.exists, "serve-time warning is showing")
        try save("02-cook-together-timeline")
    }

    func test3CookingModeStep() throws {
        // XCTest on the Duo sim sometimes starts the app without its launch
        // arguments; the DEBUG Pose menu then shows. Never save that frame:
        // relaunch until the shipping UI is on screen.
        for attempt in 1...4 {
            let app = launch()
            let title = app.staticTexts["Tuscan Chicken Pasta"].firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 5))
            // Open via the card (a truncated title would show its full name instead).
            let card = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'recipe-card' AND label CONTAINS 'Tuscan Chicken Pasta'")).firstMatch
            if card.exists {
                card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
            } else {
                title.tap()
            }
            let start = app.buttons["Start Cooking"]
            XCTAssertTrue(start.waitForExistence(timeout: 6), "detail didn't open")
            start.tap()
            pause(1.8)
            if app.buttons["Pose"].exists {
                print("DUO-RELAUNCH attempt \(attempt): launch arguments dropped")
                app.terminate(); pause(1.0); continue
            }
            let layout = ["standard", "laptopFolded", "flatOpen", "closedOuterDisplay"]
                .first { app.descendants(matching: .any)["cooking-layout-\($0)"].exists } ?? "none"
            print("DUO-LAYOUT \(layout)")
            if layout == "laptopFolded" || layout == "flatOpen" {
                let header = app.staticTexts["cooking-step-ingredients-header"]
                XCTAssertTrue(header.waitForExistence(timeout: 4))
                XCTAssertEqual(header.label, "This step")
                let rows = app.staticTexts.matching(identifier: "cooking-step-ingredient").allElementsBoundByIndex.map(\.label)
                print("DUO-STEP-INGREDIENTS \(rows)")
                XCTAssertEqual(rows, ["12 oz rigatoni"])
            }
            try save("03-cooking-mode-step-\(layout)")
            return
        }
        XCTFail("launch arguments kept getting dropped")
    }

    func test4Timers() throws {
        let app = launch()
        openTab(app, "Timers")
        pause(1.5)
        try save("04-timers")
    }

    func test5MealPlanWeek() throws {
        let app = launch()
        openTab(app, "Meal Plan")
        let week = app.buttons["Week"].firstMatch
        XCTAssertTrue(week.waitForExistence(timeout: 4), "no Week segment")
        week.tap()
        pause(1.5)
        try save("05-meal-plan-week")
    }

    func test6ShoppingList() throws {
        let app = launch()
        openTab(app, "Shopping")
        pause(1.5)
        try save("06-shopping-list")
    }

    func test7PinterestImportSheet() throws {
        let app = launch()
        let importButton = app.navigationBars.buttons["Import"].firstMatch.exists ? app.navigationBars.buttons["Import"].firstMatch : app.buttons["Import"].firstMatch
        XCTAssertTrue(importButton.waitForExistence(timeout: 5))
        importButton.tap()
        let fromURL = app.buttons["From URL / Pinterest"]
        XCTAssertTrue(fromURL.waitForExistence(timeout: 3))
        fromURL.tap()
        let field = element(app, "import-url-field")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("https://www.pinterest.com/pin/4855512092349682/")
        pause(1.0)
        try save("07-pinterest-import-sheet")
    }

    /// Moves the picker's serve time one hour later than the suggested
    /// (earliest-possible, rounded) time, via the compact DatePicker's time
    /// wheel, so the timeline never shows the "earlier than possible" warning.

    // On the unfolded, rotated Duo inner display XCUITest taps can land on a
    // neighbouring row. Calibrate the offset from what actually toggled.
    private func pickerRow(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label == %@", title)).allElementsBoundByIndex.last!
    }
    private func flatten(_ n: XCUIElementSnapshot, _ out: inout [XCUIElementSnapshot]) {
        out.append(n); for c in n.children { flatten(c, &out) }
    }
    /// One accessibility snapshot -> picked state + row midY for every title.
    private func pickerState(_ app: XCUIApplication, _ titles: [String]) -> [String: (picked: Bool, y: CGFloat)] {
        var all: [XCUIElementSnapshot] = []
        if let snap = try? app.snapshot() { flatten(snap, &all) }
        var res: [String: (Bool, CGFloat)] = [:]
        for t in titles {
            let icons = all.filter { $0.elementType == .image && $0.frame.minX < 80 && $0.identifier.lowercased().contains("circle") }
            let near: (XCUIElementSnapshot) -> [XCUIElementSnapshot] = { r in icons.filter { abs($0.frame.midY - r.frame.midY) < 22 } }
            guard let row = all.first(where: { $0.elementType == .staticText && $0.label == t && !near($0).isEmpty }) else { continue }
            let y = row.frame.midY
            let picked = near(row).contains { $0.identifier != "circle" }
            res[t] = (picked, y)
        }
        return res
    }
    private func pickDishes(_ app: XCUIApplication, _ wanted: [String]) throws {
        let all = ["Chopped Garden Salad", "Crispy Herb Potatoes", "Maple Dijon Salmon", "Roasted Tomato Soup", "Skillet Apple Crisp", "Tuscan Chicken Pasta"]
        XCTAssertTrue(app.staticTexts[all[0]].firstMatch.waitForExistence(timeout: 5)); pause(0.6)
        // Probe which point transform the synthesized touch really uses.
        let W = app.frame.width, H = app.frame.height
        let maps: [(String, (CGFloat, CGFloat) -> CGVector)] = [
            ("id", { x, y in CGVector(dx: x, dy: y) }),
            ("swap", { x, y in CGVector(dx: y, dy: x) }),
            ("rotL", { x, y in CGVector(dx: y, dy: W - x) }),
            ("rotR", { x, y in CGVector(dx: H - y, dy: x) }),
            ("flip", { x, y in CGVector(dx: W - x, dy: H - y) }),
            ("scaleY", { x, y in CGVector(dx: x * H / W, dy: y * W / H) }),
        ]
        var mi = 0
        print("DUO-APPFRAME \(app.frame)")
        for _ in 0..<20 {
            let st = pickerState(app, all)
            guard let t = all.first(where: { (st[$0]?.picked ?? false) != wanted.contains($0) }) else { break }
            let v = maps[mi % maps.count].1(200, st[t]!.y)
            app.coordinate(withNormalizedOffset: .zero).withOffset(v).tap()
            pause(0.7)
            let after = pickerState(app, all)
            let hits = all.filter { after[$0]?.picked != st[$0]?.picked }
            print("DUO-PROBE \(maps[mi % maps.count].0) target=\(t) hits=\(hits)")
            if hits != [t] { mi += 1 }
        }
        print("DUO-PICKED", pickerState(app, all).filter { $0.value.picked }.keys.sorted())
    }

    private func serveLater(_ app: XCUIApplication) throws {
        let picker = app.datePickers["cook-together-serve-time"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5), "no serve-time picker")
        let timeButton = picker.buttons.allElementsBoundByIndex.last { $0.label.contains(":") }!
        let build = app.buttons["cook-together-build"]
        // Keep the time button clear of the floating Build Timeline button
        // (only an issue on small screens). Drag from the list's top area,
        // never from the picker itself.
        for _ in 0..<3 where build.exists && build.frame.intersects(timeButton.frame) {
            let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.35))
            top.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.15)))
            pause(0.8)
        }
        print("DUO-SERVE before: \(picker.value as? String ?? timeButton.label)")
        timeButton.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let hourWheel = app.pickerWheels.firstMatch
        if !hourWheel.waitForExistence(timeout: 5) {
            print("DUO-SERVE-TREE", app.debugDescription.components(separatedBy: "\n").filter { $0.contains("Picker") || $0.contains("Wheel") || $0.contains("PM") || $0.contains("AM") || $0.contains("Hour") || $0.contains("Minute") }.joined(separator: "\n"))
            XCTFail("no time wheels"); return
        }
        let wheels = app.pickerWheels.allElementsBoundByIndex
        print("DUO-SERVE wheels: \(wheels.map { $0.value as? String ?? "?" })")
        let raw = (hourWheel.value as? String) ?? ""
        let hour = Int(raw.prefix { $0.isNumber }) ?? 0
        // +2 h keeps it a normal-looking time well after the earliest serve
        // time; skip crossing 11→12 (AM/PM flip) by going back 1 h instead.
        let next = hour >= 10 ? hour - 1 : hour + 2
        hourWheel.adjust(toPickerWheelValue: "\(next)")
        pause(0.8)
        print("DUO-SERVE wheels after: \(app.pickerWheels.allElementsBoundByIndex.map { $0.value as? String ?? "?" })")
        let dismissRegion = app.otherElements["PopoverDismissRegion"].firstMatch
        if dismissRegion.exists {
            dismissRegion.tap()
        } else {
            // iOS 26 compact pickers: tap the list's empty header area instead.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        }
        pause(0.8)
        print("DUO-SERVE after: \(picker.buttons.allElementsBoundByIndex.map { $0.label })")
    }

    func test8PinterestReviewImport() throws {
        let app = launch()
        let importButton = app.navigationBars.buttons["Import"].firstMatch.exists ? app.navigationBars.buttons["Import"].firstMatch : app.buttons["Import"].firstMatch
        XCTAssertTrue(importButton.waitForExistence(timeout: 5))
        importButton.tap()
        let fromURL = app.buttons["From URL / Pinterest"]
        XCTAssertTrue(fromURL.waitForExistence(timeout: 3))
        fromURL.tap()
        let field = element(app, "import-url-field")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("https://www.pinterest.com/pin/4855512092349682/")
        element(app, "import-confirm").tap()
        XCTAssertTrue(app.staticTexts["Review Import"].waitForExistence(timeout: 45), "pin import did not reach Review Import")
        pause(5.0) // let the recipe photo load
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] 'YouTube'")).firstMatch.exists, "YouTube help text visible")
        try save("07-pinterest-review-import")
    }
}
