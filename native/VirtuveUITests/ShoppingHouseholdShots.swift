//  ShoppingHouseholdShots.swift — screenshots of the Pirkumi (08a–c) and Mēs (10a–g) areas,
//  named after the V2 mockups. Assertions only check that each screen appeared.

import XCTest

final class ShoppingHouseholdShots: ShotCase {

    // MARK: helpers

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func appeared(_ app: XCUIApplication, _ id: String, timeout: Double = 12) -> Bool {
        element(app, id).waitForExistence(timeout: timeout)
    }

    /// Tap if present (never fails the test — these journeys exist to produce screenshots).
    private func softTap(_ app: XCUIApplication, _ id: String, timeout: Double = 4) {
        let el = element(app, id)
        if el.waitForExistence(timeout: timeout) { el.tap() }
    }

    // MARK: 08 Pirkumi

    /// 08a — list with mission card, other-shopper banner ("live": Jānis is in the store).
    func test08a_Pirkumi() {
        let app = launch("live", open: "virtuve://tab/shopping")
        XCTAssertTrue(appeared(app, "shopping.mission"))
        shot(app, "08a-Pirkumi")

        // Expanded "Nopirkts" group at the bottom of the list.
        app.swipeUp()
        softTap(app, "shopping.bought.toggle")
        shot(app, "08a-Pirkumi-nopirkts")
    }

    /// 08b — store mode after tapping "Esmu veikalā".
    func test08b_PirkumiVeikala() {
        let app = launch("default", open: "virtuve://tab/shopping")
        XCTAssertTrue(appeared(app, "shopping.storeMode"))
        tap(app, "shopping.storeMode")
        XCTAssertTrue(appeared(app, "shopping.finish"))
        shot(app, "08b-Pirkumi-veikala")
    }

    /// 08c — empty list (new household), composer still on top.
    func test08c_PirkumiTukss() {
        let app = launch("newhouse", open: "virtuve://tab/shopping")
        XCTAssertTrue(appeared(app, "shopping.composer"))
        shot(app, "08c-Pirkumi-tukss")
    }

    // MARK: 10 Mēs

    /// 10a — "Mūsu komanda".
    func test10a_Mes() {
        let app = launch("default", open: "virtuve://tab/household")
        XCTAssertTrue(appeared(app, "household.settings"))
        shot(app, "10a-Mes")
    }

    /// 10b — invite sheet (code letters + share).
    func test10b_Uzaicinat() {
        let app = launch("default", open: "virtuve://sheet/invite")
        XCTAssertTrue(appeared(app, "invite.share"))
        shot(app, "10b-Uzaicinat")
    }

    /// 10b (child) — "Pievienot bērnu" form.
    func test10b_PievienotBernu() {
        let app = launch("default", open: "virtuve://sheet/addChild")
        XCTAssertTrue(appeared(app, "sheet.confirm"))
        shot(app, "10b-Pievienot-bernu")
    }

    /// 10c — member profile (child with an allergy).
    func test10c_Majinieks() {
        let app = launch("default", open: "virtuve://member/m-liva")
        XCTAssertTrue(appeared(app, "member.back"))
        shot(app, "10c-Majinieks")
    }

    /// 10d — settings.
    func test10d_Iestatijumi() {
        let app = launch("default", open: "virtuve://settings")
        XCTAssertTrue(appeared(app, "settings.name"))
        shot(app, "10d-Iestatijumi")
    }

    /// 10e — Svarīgākais tile grid.
    func test10e_Svarigakais() {
        let app = launch("default", open: "virtuve://priorities")
        XCTAssertTrue(appeared(app, "priorities.fast"))
        shot(app, "10e-Svarigakais")
    }

    /// 10f — no household on the Mēs tab, then the "Izveidot mājsaimniecību" sheet (10g).
    func test10f_MesNavMajas() {
        let app = launch("nohouse", open: "virtuve://tab/household")
        XCTAssertTrue(appeared(app, "nohouse.create"))
        shot(app, "10f-Mes-nav-majas")

        softTap(app, "nohouse.create")
        if appeared(app, "createHousehold.create", timeout: 6) {
            shot(app, "10g-Izveidot-majsaimniecibu")
        }
    }
}
