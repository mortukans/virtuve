//  RecipesKitchenShots.swift — screenshots for 06 Receptes and 07 Virtuve (named like the
//  V2 mockups). One launch per test; assertions only check that the screen appeared.

import XCTest

final class RecipesKitchenShots: ShotCase {

    // MARK: helpers

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @discardableResult
    private func waitFor(_ app: XCUIApplication, _ id: String, timeout: Double = 15) -> Bool {
        element(app, id).waitForExistence(timeout: timeout)
    }

    private func waitForPrefix(_ app: XCUIApplication, _ prefix: String, timeout: Double = 12) -> Bool {
        let predicate = NSPredicate(format: "identifier BEGINSWITH %@", prefix)
        return app.descendants(matching: .any).matching(predicate).firstMatch.waitForExistence(timeout: timeout)
    }

    // MARK: 06 Receptes

    func test06aRecipes() {
        let app = launch(open: "virtuve://tab/recipes")
        XCTAssertTrue(waitFor(app, "recipes.search"))
        XCTAssertTrue(waitForPrefix(app, "recipes.tile."))
        shot(app, "06a-Receptes")
    }

    func test06bRecipesCooked() {
        let app = launch(open: "virtuve://tab/recipes")
        XCTAssertTrue(waitFor(app, "recipes.filter.cooked"))
        tap(app, "recipes.filter.cooked")
        XCTAssertTrue(waitFor(app, "recipes.trophy"))
        shot(app, "06b-Receptes-gatavotas")
    }

    func test06cRecipesNoResults() {
        let app = launch(open: "virtuve://tab/recipes")
        XCTAssertTrue(waitFor(app, "recipes.search"))
        let field = element(app, "recipes.search")
        field.tap()
        field.typeText("susi ar zemenem")
        XCTAssertTrue(waitFor(app, "recipes.clearSearch", timeout: 8))
        shot(app, "06c-Receptes-nekas")
    }

    func test06dImport() {
        let app = launch(open: "virtuve://sheet/import")
        XCTAssertTrue(waitFor(app, "import.url"))
        let field = element(app, "import.url")
        field.tap()
        field.typeText("delfi.lv/tasty/rudens-kirbju-zupa")
        shot(app, "06d-Importet")
    }

    // MARK: 07 Virtuve

    func test07aKitchen() {
        let app = launch(open: "virtuve://tab/kitchen")
        XCTAssertTrue(waitFor(app, "kitchen.add"))
        XCTAssertTrue(waitFor(app, "kitchen.useExpiring"))
        shot(app, "07a-Virtuve", wait: 2.2)
    }

    func test07bKitchenFreezer() {
        let app = launch(open: "virtuve://tab/kitchen")
        XCTAssertTrue(waitFor(app, "kitchen.filter.freezer"))
        _ = waitFor(app, "kitchen.useExpiring")
        tap(app, "kitchen.filter.freezer")
        shot(app, "07b-Virtuve-saldetava")
    }

    func test07cAddFood() {
        let app = launch(open: "virtuve://sheet/addFood")
        XCTAssertTrue(waitFor(app, "addFood.name"))
        let field = element(app, "addFood.name")
        field.tap()
        field.typeText("Vistas fileja")
        shot(app, "07c-Jauns-produkts")
    }

    func test07dFoodItem() {
        let app = launch(open: "virtuve://sheet/food/i5")
        XCTAssertTrue(waitFor(app, "food.useTonight"))
        shot(app, "07d-Produkts")
    }

    func test07eStaples() {
        let app = launch(open: "virtuve://staples")
        XCTAssertTrue(waitFor(app, "staples.field"))
        shot(app, "07e-Vienmer-majas")
    }

    func test07fKitchenEmpty() {
        let app = launch("newhouse", open: "virtuve://tab/kitchen")
        XCTAssertTrue(waitFor(app, "kitchen.empty.add"))
        shot(app, "07f-Virtuve-tuksa")
    }
}
