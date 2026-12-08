//  DinnerShots.swift — screenshots for the Dinner area: 02 Ko ēdam? (composer, focus item,
//  dealing, 3 idejas), 03 Balsojums (open, match), 04 Recepte (ingredients, steps, AI sheet)
//  and 05 Gatavošana (prep, step + timer, help chat, finish).

import XCTest

final class DinnerShots: ShotCase {
    private let recipeID = "b0000000-0000-4000-8000-000000053085"

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    // MARK: 02 Ko ēdam?

    func test02aComposer() {
        let app = launch(open: "virtuve://sheet/composer")
        XCTAssertTrue(element(app, "composer.deal").waitForExistence(timeout: 15))
        shot(app, "02a-Ko-edam")
    }

    func test02bComposerFocusItem() {
        let app = launch(open: "virtuve://sheet/focus/i5")
        XCTAssertTrue(element(app, "composer.focus").waitForExistence(timeout: 15))
        shot(app, "02b-Ko-edam-produkts")
    }

    func test02cdDealAndIdeas() {
        let app = launch(open: "virtuve://sheet/composer")
        XCTAssertTrue(element(app, "composer.deal").waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 0.8)
        element(app, "composer.deal").tap()
        shot(app, "02c-Ko-edam-domaju", wait: 0.15)
        XCTAssertTrue(element(app, "ideas.cook").waitForExistence(timeout: 40))
        shot(app, "02d-Idejas", wait: 1.4)
    }

    // MARK: 03 Balsojums

    func test03aVoteOpen() {
        let app = launch("live", open: "virtuve://vote/v1")
        XCTAssertTrue(element(app, "vote.pick").waitForExistence(timeout: 15))
        shot(app, "03a-Balsojums")
    }

    func test03bVoteMatch() {
        let app = launch("live", open: "virtuve://vote/v1")
        // Jānis already wants the first dish; Anna (me) wants it too → everyone agrees.
        XCTAssertTrue(element(app, "vote.0.want").waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 0.6)
        element(app, "vote.0.want").tap()
        XCTAssertTrue(element(app, "vote.cook").waitForExistence(timeout: 10))
        shot(app, "03b-Balsojums-uzvara", wait: 0.9)
    }

    // MARK: 04 Recepte

    func test04aRecipe() {
        let app = launch(open: "virtuve://recipe/\(recipeID)")
        XCTAssertTrue(element(app, "recipe.cook").waitForExistence(timeout: 15))
        shot(app, "04a-Recepte")
    }

    func test04bRecipeSteps() {
        let app = launch(open: "virtuve://recipe/\(recipeID)")
        XCTAssertTrue(element(app, "recipe.cook").waitForExistence(timeout: 15))
        tapLabel(app, "Soļi")
        Thread.sleep(forTimeInterval: 0.5)
        app.swipeUp()
        shot(app, "04b-Recepte-soli")
    }

    func test04cRecipeAdjust() {
        let app = launch(open: "virtuve://recipe/\(recipeID)")
        XCTAssertTrue(element(app, "recipe.cook").waitForExistence(timeout: 15))
        tap(app, "recipe.more")
        XCTAssertTrue(element(app, "recipe.transform.healthier").waitForExistence(timeout: 6))
        shot(app, "04c-Recepte-pielagot")
    }

    // MARK: 05 Gatavošana

    func test05aCookPrep() {
        let app = launch(open: "virtuve://cook/\(recipeID)")
        XCTAssertTrue(element(app, "cook.start").waitForExistence(timeout: 15))
        for i in 0..<3 { tap(app, "cook.prep.\(i)") }
        shot(app, "05a-Gatavot-sagatavo")
    }

    func test05bcdCookJourney() {
        let app = launch(open: "virtuve://cook/\(recipeID)")
        XCTAssertTrue(element(app, "cook.start").waitForExistence(timeout: 15))
        tap(app, "cook.start")
        tap(app, "cook.next")                       // → 2. solis (has a 4 min timer)
        tap(app, "cook.timer.start.1")
        shot(app, "05b-Gatavot-solis", wait: 2.2)

        tap(app, "cook.help")
        tap(app, "cook.help.suggestion.0")
        _ = element(app, "cook.help.answer").waitForExistence(timeout: 8)
        shot(app, "05c-Gatavot-palidziba", wait: 1.0)
        tap(app, "cook.help.close")
        Thread.sleep(forTimeInterval: 0.8)

        for _ in 0..<20 {
            if element(app, "cook.rating.love").exists { break }
            let next = element(app, "cook.next")
            if next.waitForExistence(timeout: 3) { next.tap() }
            Thread.sleep(forTimeInterval: 0.4)
        }
        XCTAssertTrue(element(app, "cook.rating.love").waitForExistence(timeout: 6))
        element(app, "cook.rating.love").tap()
        tap(app, "cook.feedback.loved")
        shot(app, "05d-Gatavot-pabeigts", wait: 0.8)
    }
}
