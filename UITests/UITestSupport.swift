import XCTest

extension XCUIApplication {
    /// Switches tab on both layouts: iPhone's bottom tab bar, and iPad's
    /// top tab bar (iOS 18+), whose tabs are plain buttons rather than a
    /// `TabBar` element.
    func openTab(_ label: String, timeout: TimeInterval = 3) {
        let tab = tabBars.buttons[label]
        if tab.waitForExistence(timeout: timeout) {
            tab.tap()
            return
        }
        let button = buttons[label].firstMatch
        _ = button.waitForExistence(timeout: timeout)
        button.tap()
    }
}

extension XCUIApplication {
    /// Back out of a pushed screen. On iPad the first nav-bar button can be
    /// the split view's sidebar toggle, so prefer the real back button.
    func goBack() {
        let back = navigationBars.buttons.matching(NSPredicate(
            format: "identifier == 'BackButton' OR label == 'Back' OR label == 'Cleaver Kitchen' OR label == 'All Recipes'"
        )).firstMatch
        if back.exists, back.isHittable { back.tap() } else { navigationBars.buttons.element(boundBy: 0).tap() }
    }
}

enum UITestDevice {
    static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
}
