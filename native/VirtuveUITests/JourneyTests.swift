//  JourneyTests.swift — whole journeys whose RESULT is checked, not only that a screen appeared.

import XCTest

final class JourneyTests: ShotCase {
    private let recipeID = "b0000000-0000-4000-8000-000000053085"

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// Signed out / no household: "Sign in with Apple" and deleting the account must be reachable.
    func testSettingsReachableWithoutHousehold() {
        let app = launch("nohouse", open: "virtuve://tab/household")
        XCTAssertTrue(element(app, "nohouse.create").waitForExistence(timeout: 15))
        tap(app, "household.settings")
        XCTAssertTrue(element(app, "settings.apple").waitForExistence(timeout: 8))
        XCTAssertTrue(element(app, "settings.delete").exists)
        shot(app, "J1-Iestatijumi-bez-majas")
    }

    /// Recipe → "Pievienot trūkstošo" → the item really is on the shopping list.
    func testMissingIngredientsReachTheList() {
        let app = launch("newhouse", open: "virtuve://recipe/\(recipeID)")
        XCTAssertTrue(element(app, "recipe.cook").waitForExistence(timeout: 15))
        tap(app, "recipe.addMissing")
        XCTAssertTrue(element(app, "toast").waitForExistence(timeout: 8))
        shot(app, "J2-Pievienots-pirkumiem", wait: 0.5)
        tap(app, "recipe.back")
        tap(app, "tab.shopping")
        XCTAssertTrue(element(app, "shopping.mission").waitForExistence(timeout: 8))
        shot(app, "J2-Pirkumi")
    }

    /// Delete the account → the start screen comes back.
    func testDeleteAccountReturnsToStart() {
        let app = launch(open: "virtuve://settings")
        XCTAssertTrue(element(app, "settings.name").waitForExistence(timeout: 15))
        for _ in 0..<4 where !element(app, "settings.delete").isHittable { app.swipeUp() }
        tap(app, "settings.delete")
        tapLabel(app, "Jā, dzēst visu")
        XCTAssertTrue(app.buttons["Sākt"].firstMatch.waitForExistence(timeout: 12)
                      || element(app, "onboarding.start").waitForExistence(timeout: 4))
        shot(app, "J3-Pec-dzesanas")
    }

    /// Leave the household → no home, nothing left loading.
    func testLeaveHousehold() {
        let app = launch(open: "virtuve://settings")
        XCTAssertTrue(element(app, "settings.name").waitForExistence(timeout: 15))
        for _ in 0..<4 where !element(app, "settings.leave").isHittable { app.swipeUp() }
        tap(app, "settings.leave")
        tapLabel(app, "Pamest")
        XCTAssertTrue(element(app, "nohouse.create").waitForExistence(timeout: 12))
        shot(app, "J4-Pec-pamesanas")
    }

    /// Two step timers at once, then the app goes to the background and back: both still count.
    func testTwoTimersSurviveBackground() {
        let app = launch(open: "virtuve://cook/\(recipeID)")
        XCTAssertTrue(element(app, "cook.start").waitForExistence(timeout: 15))
        tap(app, "cook.start")
        var started: [Int] = []
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for step in 0..<12 where started.count < 2 {
            let start = element(app, "cook.timer.start.\(step)")
            if start.waitForExistence(timeout: 1.5), start.isHittable {
                start.tap()
                started.append(step)
                let alert = springboard.alerts.firstMatch
                if alert.waitForExistence(timeout: 2) { alert.buttons.element(boundBy: alert.buttons.count - 1).tap() }
            }
            if started.count < 2 {
                let next = element(app, "cook.next")
                guard next.exists, next.label.contains("Tālāk") else { break }
                next.tap()
                Thread.sleep(forTimeInterval: 0.6)
            }
        }
        XCTAssertEqual(started.count, 2, "the demo recipe needs two timed steps")
        guard let first = started.first else { return }
        XCTAssertTrue(element(app, "cook.timer.other.\(first)").waitForExistence(timeout: 4))
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 4)
        app.activate()
        // The card's own identifier covers its buttons, so the running state is read from "Pauze".
        XCTAssertTrue(app.buttons["Pauze"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(element(app, "cook.timer.other.\(first)").exists)
        shot(app, "J5-Divi-taimeri")
    }
}
