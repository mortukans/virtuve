//  OnboardingShots.swift — 00 Ievads screenshots.
//  • testOnboardingFlow: 00a → 00b (2 diets + 2 "Neēdam" tags) → 00c (2 priorities) → 00d →
//    "Sākt spēli!" → Šovakar (00f, first-load confetti).
//  • testJoinSheet: `virtuve://sheet/join` in `nohouse` → 00e empty → wrong code (error) →
//    K7M2QX → joins.
//  • testJoinFromWelcome: 00a "Man ir ielūguma kods" → 00e inside the cover → joins.

import XCTest

final class OnboardingShots: ShotCase {

    func testOnboardingFlow() {
        let app = launch("onboarding")

        // 00a
        XCTAssertTrue(element(app, "onboarding.start").waitForExistence(timeout: 15), "00a did not appear")
        shot(app, "00a-Sveiki", wait: 2.4)

        // 00b
        tap(app, "onboarding.start")
        XCTAssertTrue(app.staticTexts["Vai kaut ko neēdat?"].waitForExistence(timeout: 8), "00b did not appear")
        tap(app, "onboarding.diet.no_pork")
        tap(app, "onboarding.diet.gluten_free")
        let field = app.textFields["onboarding.never.field"]
        if field.waitForExistence(timeout: 5) {
            field.tap()
            field.typeText("Aknas")
            tap(app, "onboarding.never.add")
            field.tap()
            field.typeText("Selerija\n")   // return adds the tag and closes the keyboard
        }
        shot(app, "00b-Needam")

        // 00c
        tap(app, "onboarding.next.diet")
        XCTAssertTrue(app.staticTexts["Kas jums ir svarīgākais?"].waitForExistence(timeout: 8), "00c did not appear")
        Thread.sleep(forTimeInterval: 0.8)
        tap(app, "onboarding.priority.fast")
        tap(app, "onboarding.priority.tasty")
        shot(app, "00c-Svarigakais")

        // 00d
        tap(app, "onboarding.next.priorities")
        XCTAssertTrue(app.staticTexts["Kā sauksim jūsu māju?"].waitForExistence(timeout: 8), "00d did not appear")
        shot(app, "00d-Majas-nosaukums")

        // Finish → household created, cover dismissed → Šovakar with confetti
        let finish = element(app, "onboarding.finish")
        tap(app, "onboarding.finish")
        XCTAssertTrue(waitGone(finish, timeout: 15), "onboarding cover did not dismiss")
        XCTAssertTrue(element(app, "tab.tonight").waitForExistence(timeout: 10), "Šovakar did not appear")
        shot(app, "00f-pirmais-sovakars", wait: 0.7)
    }

    /// iOS 27.3 keeps reporting the bottom button where it was BEFORE the keyboard came up, so a plain
    /// tap lands on the keyboard. The button is drawn right above the keyboard: tap it there.
    private func tapSubmit(_ app: XCUIApplication) {
        let button = element(app, "join.submit")
        XCTAssertTrue(button.waitForExistence(timeout: 6), "missing join.submit")
        let keyboard = app.keyboards.firstMatch
        // The keyboard's own frame is also only right once it is fully up.
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline, !(keyboard.exists && keyboard.frame.height > 150 && keyboard.frame.minY < app.frame.maxY - 200) {
            Thread.sleep(forTimeInterval: 0.3)
        }
        guard keyboard.exists, keyboard.frame.height > 150 else { button.tap(); return }   // hardware keyboard
        Thread.sleep(forTimeInterval: 0.5)
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: keyboard.frame.midX, dy: keyboard.frame.minY - 45)).tap()
    }

    func testJoinSheet() {
        let app = launch("nohouse", open: "virtuve://sheet/join")

        // 00e empty
        let boxes = element(app, "join.boxes")
        XCTAssertTrue(boxes.waitForExistence(timeout: 15), "00e did not appear")
        shot(app, "00e-Pievienoties", wait: 1.8)

        // wrong code → shake + "Nederīgs ielūguma kods."
        boxes.tap()
        app.typeText("ABC123")
        tapSubmit(app)
        XCTAssertTrue(app.staticTexts["Nederīgs ielūguma kods."].waitForExistence(timeout: 8), "error did not appear")
        shot(app, "00e-Pievienoties-kluda", wait: 0.9)

        // correct demo code → joins and dismisses
        boxes.tap()
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6))
        app.typeText("K7M2QX")
        shot(app, "00e-Pievienoties-kods", wait: 0.9)
        tap(app, "join.submit")
        XCTAssertTrue(waitGone(boxes, timeout: 12), "join sheet did not dismiss")
        shot(app, "00e-Pievienoties-pievienojies", wait: 1.6)
    }

    func testJoinFromWelcome() {
        let app = launch("onboarding")
        XCTAssertTrue(element(app, "onboarding.join").waitForExistence(timeout: 15), "00a did not appear")
        tap(app, "onboarding.join")

        let boxes = element(app, "join.boxes")
        XCTAssertTrue(boxes.waitForExistence(timeout: 8), "00e did not open from 00a")
        boxes.tap()
        app.typeText("K7M2QX")
        shot(app, "00e-Pievienoties-no-ievada", wait: 0.9)
        tap(app, "join.submit")
        XCTAssertTrue(waitGone(boxes, timeout: 12), "join sheet did not dismiss")
        XCTAssertTrue(element(app, "tab.tonight").waitForExistence(timeout: 10), "Šovakar did not appear after joining")
        shot(app, "00e-Pievienoties-sovakars", wait: 1.6)
    }

    // MARK: helpers

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func waitGone(_ element: XCUIElement, timeout: Double) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter.wait(for: [gone], timeout: timeout) == .completed
    }
}
