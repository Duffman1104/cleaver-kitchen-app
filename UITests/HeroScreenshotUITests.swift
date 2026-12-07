import XCTest

final class HeroScreenshotUITests: XCTestCase {
    private let outPath = ProcessInfo.processInfo.environment["HERO_SHOTS_DIR"] ?? NSTemporaryDirectory() + "cleaver-screenshots"

    @MainActor
    func testCaptureHeroScreenshots() throws {
        let fm = FileManager.default
        try fm.createDirectory(atPath: outPath, withIntermediateDirectories: true)

        let shots: [(String, String)] = [
            ("H1", "hero-01-multidish.png"),
            ("H2", "hero-02-conflict.png"),
            ("H3", "hero-03-laptop-cook.png"),
            ("H4", "hero-04-video-import.png"),
            ("H5", "hero-05-export.png"),
            ("H6", "hero-06-standby-or-outer.png"),
        ]

        for (id, file) in shots {
            let app = XCUIApplication()
            app.launchArguments = [
                "-UITestScreenshots",
                "-UITestHeroShot=\(id)",
                "-AppleLanguages", "(en)",
                "-AppleLocale", "en_US",
            ]
            app.launch()

            let deadline = Date().addingTimeInterval(20)
            while Date() < deadline {
                if app.state == .runningForeground { break }
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
            XCTAssertEqual(app.state, .runningForeground, "\(id) failed to foreground")
            // Let layout settle; H3 needs pose override onAppear
            RunLoop.current.run(until: Date().addingTimeInterval(2.0))

            let data = XCUIScreen.main.screenshot().pngRepresentation
            let url = URL(fileURLWithPath: outPath).appendingPathComponent(file)
            try data.write(to: url, options: .atomic)
            NSLog("CleaverHero wrote \(file) bytes=\(data.count)")
            app.terminate()
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
    }
}
