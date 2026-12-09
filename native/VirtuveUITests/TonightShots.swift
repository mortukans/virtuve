//  TonightShots.swift — screenshots of the Šovakar area: 01a–d Šovakar, 09a/b plan,
//  12a–d Švīko, 13a–d Garšas tests. Names follow the mockups (v2-<code>.png).
//
//  Local UserDefaults state of this area is pinned via the launch-argument domain so every
//  test starts clean (game likes, swipe-hint counter, start tasks, reminder flag, first-load
//  confetti). The app only reads these once at start, so in-session writes still work.

import XCTest

final class TonightShots: ShotCase {

    // MARK: helpers

    @discardableResult
    private func start(_ scenario: String = "default", open: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", scenario, "-uitest",
                               "-virtuve.game.likes", "()",
                               "-virtuve.game.swipes", "0",
                               "-virtuve.startTasks", "()",
                               "-virtuve.reminder.enabled", "NO",
                               "-virtuve.celebrateFirstLoad", "NO"]
        if let open { app.launchArguments += ["-open", open] }
        app.launch()
        return app
    }

    @discardableResult
    private func waitFor(_ app: XCUIApplication, _ id: String, timeout: Double = 12) -> Bool {
        app.descendants(matching: .any).matching(identifier: id).firstMatch.waitForExistence(timeout: timeout)
    }

    /// 13a → 13b: start a new test and answer all 8 statements, then submit → 13c.
    private func answerNewQuiz(_ app: XCUIApplication) {
        XCTAssertTrue(waitFor(app, "taste.start"))
        tap(app, "taste.start")
        XCTAssertTrue(waitFor(app, "taste.q0.0"))
        let picks = [4, 3, 1, 4, 0, 3, 2, 4]
        for (i, k) in picks.enumerated() {
            tap(app, "taste.q\(i).\(k)")
            Thread.sleep(forTimeInterval: 0.35)
        }
        tap(app, "taste.submit")
        XCTAssertTrue(waitFor(app, "taste.reveal"))
    }

    // MARK: 01 Šovakar

    func test01a_Sovakar() {
        let app = start()
        XCTAssertTrue(waitFor(app, "tonight.ideas"))
        shot(app, "01a-Sovakar", wait: 2.0)
    }

    /// Scrolled: the greeting must slide under a solid status-bar strip, not over the clock.
    func test01e_SovakarScrolled() {
        let app = start()
        XCTAssertTrue(waitFor(app, "tonight.ideas"))
        app.swipeUp()
        shot(app, "01e-Sovakar-scrolled", wait: 1.5)
    }

    func test01b_SovakarLive() {
        let app = start("live")
        XCTAssertTrue(waitFor(app, "tonight.liveVote"))
        shot(app, "01b-Sovakar-live", wait: 2.0)
    }

    func test01c_SovakarIzlemts() {
        let app = start("decided")
        // Home keeps the game modes; tonight's dish sits at the top of the week plan.
        XCTAssertTrue(waitFor(app, "tonight.game"))
        app.swipeUp()
        tap(app, "tonight.week")
        XCTAssertTrue(waitFor(app, "tonight.cook"))
        shot(app, "01c-Sovakar-izlemts", wait: 2.2)
    }

    func test01d_SovakarJaunaMaja() {
        let app = start("newhouse")
        XCTAssertTrue(waitFor(app, "tonight.task.food"))
        shot(app, "01d-Sovakar-jauna-maja", wait: 2.0)
    }

    // MARK: 09 Plāns

    func test09a_Plans() {
        let app = start(open: "virtuve://plan")
        XCTAssertTrue(waitFor(app, "plan.ai"))
        shot(app, "09a-Plans", wait: 1.8)
    }

    func test09b_PlansAI() {
        let app = start(open: "virtuve://plan")
        XCTAssertTrue(waitFor(app, "plan.ai"))
        tap(app, "plan.ai")
        XCTAssertTrue(waitFor(app, "plan.ai.5"))
        shot(app, "09b-Plans-AI", wait: 1.4)
    }

    // MARK: 12 Švīko

    func test12a_Sviko() {
        let app = start(open: "virtuve://game")
        XCTAssertTrue(waitFor(app, "game.card"))
        shot(app, "12a-Sviko", wait: 2.0)
    }

    /// Mid-drag can't be captured reliably; this is the deck right after one "Garšo" swipe.
    func test12b_SvikoGarso() {
        let app = start(open: "virtuve://game")
        XCTAssertTrue(waitFor(app, "game.card"))
        Thread.sleep(forTimeInterval: 1.0)
        tap(app, "game.like")
        shot(app, "12b-Sviko-garso", wait: 1.2)
    }

    func test12c_SvikoIzveles() {
        let app = start(open: "virtuve://game")
        XCTAssertTrue(waitFor(app, "game.card"))
        Thread.sleep(forTimeInterval: 1.0)
        for id in ["game.like", "game.nope", "game.like", "game.like"] {
            tap(app, id)
            Thread.sleep(forTimeInterval: 0.8)
        }
        tap(app, "game.picks")
        XCTAssertTrue(waitFor(app, "game.picks.continue"))
        shot(app, "12c-Sviko-izveles", wait: 1.8)
    }

    func test12d_SvikoAtgadinajums() {
        let app = start(open: "virtuve://game")
        XCTAssertTrue(waitFor(app, "game.card"))
        tap(app, "game.bell")
        // First run on a simulator: the system asks for notification permission.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let banner = app.descendants(matching: .any).matching(identifier: "game.banner").firstMatch
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline, !banner.exists {
            let alert = springboard.alerts.firstMatch
            if alert.exists {
                let allow = alert.buttons["Allow"]
                if allow.exists { allow.tap() } else if alert.buttons.count > 1 { alert.buttons.element(boundBy: alert.buttons.count - 1).tap() }
            }
            Thread.sleep(forTimeInterval: 0.3)
        }
        shot(app, "12d-Sviko-atgadinajums", wait: 0.7)
    }

    // MARK: 13 Garšas tests

    func test13a_GarsasTests() {
        let app = start(open: "virtuve://taste")
        XCTAssertTrue(waitFor(app, "taste.start"))
        shot(app, "13a-Garsas-tests", wait: 1.8)
    }

    /// Scenario `live` has a running quiz (t1, started by Jānis) that Anna hasn't answered.
    func test13b_GarsasTestsJautajumi() {
        let app = start("live", open: "virtuve://taste/t1")
        XCTAssertTrue(waitFor(app, "taste.q0.4"))
        tap(app, "taste.q0.4")
        Thread.sleep(forTimeInterval: 0.4)
        tap(app, "taste.q1.3")
        Thread.sleep(forTimeInterval: 0.4)
        tap(app, "taste.q2.1")
        shot(app, "13b-Garsas-tests-jautajumi", wait: 1.2)
    }

    /// Anna starts a test in the default household and answers; Jānis hasn't yet → 13c.
    func test13c_GarsasTestsGaidam() {
        let app = start(open: "virtuve://taste")
        answerNewQuiz(app)
        shot(app, "13c-Garsas-tests-gaidam", wait: 1.6)
    }

    func test13d_GarsasTestsRezultats() {
        let app = start(open: "virtuve://taste")
        answerNewQuiz(app)
        tap(app, "taste.reveal")
        XCTAssertTrue(waitFor(app, "taste.cook", timeout: 15))
        shot(app, "13d-Garsas-tests-rezultats", wait: 1.0)
    }
}
