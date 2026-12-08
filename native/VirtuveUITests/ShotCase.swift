//  ShotCase.swift — base class for screenshot journeys. Launches the in-memory demo
//  household (`-demo <scenario> -uitest`), optionally routes via an internal deep link
//  (`-open virtuve://…`, see AppRouter.open) and saves PNGs named by the design inventory
//  code into $TEST_RUNNER_SCREENSHOT_DIR (CI artifact "screenshots").
//
//  Scenarios: default · live · decided · newhouse · nohouse · onboarding

import XCTest

class ShotCase: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    @discardableResult
    func launch(_ scenario: String = "default", open: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", scenario, "-uitest"]
        if let open { app.launchArguments += ["-open", open] }
        app.launch()
        return app
    }

    /// Waits `wait` seconds (animations land), then saves "<name>.png".
    func shot(_ app: XCUIApplication, _ name: String, wait: Double = 1.6) {
        Thread.sleep(forTimeInterval: wait)
        let png = app.windows.firstMatch.screenshot().pngRepresentation
        let att = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        att.name = name; att.lifetime = .keepAlways
        add(att)
        let env = ProcessInfo.processInfo.environment
        if let dir = env["SCREENSHOT_DIR"] ?? env["TEST_RUNNER_SCREENSHOT_DIR"] {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    /// Tap the first hittable element with this accessibility identifier (any type).
    @discardableResult
    func tap(_ app: XCUIApplication, _ id: String, timeout: Double = 6) -> Bool {
        let el = app.descendants(matching: .any).matching(identifier: id).firstMatch
        guard el.waitForExistence(timeout: timeout) else { XCTFail("missing \(id)"); return false }
        el.tap()
        return true
    }

    /// Tap a button by its visible label.
    @discardableResult
    func tapLabel(_ app: XCUIApplication, _ label: String, timeout: Double = 6) -> Bool {
        let el = app.buttons[label].firstMatch
        guard el.waitForExistence(timeout: timeout) else { XCTFail("missing button \(label)"); return false }
        el.tap()
        return true
    }
}
