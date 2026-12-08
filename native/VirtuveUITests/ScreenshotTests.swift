//  ScreenshotTests.swift — launches the demo household and saves a PNG per screen into
//  $TEST_RUNNER_SCREENSHOT_DIR (CI artifact "screenshots"). Names follow the design
//  inventory (01a, 07c …) so the designer can match them.

import XCTest

final class ScreenshotTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    /// `open` = an internal deep link applied after launch (see AppRouter.open).
    func launch(_ scenario: String = "default", open: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", scenario, "-uitest"]
        if let open { app.launchArguments += ["-open", open] }
        app.launch()
        return app
    }

    func shot(_ app: XCUIApplication, _ name: String, wait: Double = 1.6) {
        Thread.sleep(forTimeInterval: wait)
        let png = app.windows.firstMatch.screenshot().pngRepresentation
        let att = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        att.name = name; att.lifetime = .keepAlways
        add(att)
        if let dir = ProcessInfo.processInfo.environment["TEST_RUNNER_SCREENSHOT_DIR"] ?? ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    func testTabs() {
        let app = launch()
        XCTAssertTrue(app.otherElements["tabbar"].waitForExistence(timeout: 10) || app.buttons["Šovakar"].waitForExistence(timeout: 5))
        shot(app, "01a-Sovakar")
        for (tab, name) in [("recipes", "06a-Receptes"), ("kitchen", "07a-Virtuve"), ("shopping", "08a-Pirkumi"), ("household", "10a-Mes")] {
            let a = launch(open: "virtuve://tab/\(tab)")
            shot(a, name, wait: 2.2)
        }
    }
}
