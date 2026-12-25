//  AppModelTests.swift — the store against the in-memory server: shopping, two people editing at
//  once, no internet, losing the household, deleting the account.

import XCTest
@testable import Virtuve

@MainActor
final class AppModelTests: XCTestCase {
    private func started(_ scenario: DemoScenario = .default) async -> (AppModel, DemoBackend) {
        let server = DemoBackend(scenario: scenario, delay: 0)
        let model = AppModel(backend: server, isDemo: true)
        await model.start()
        return (model, server)
    }
    private let hh = "h-berzini"

    // MARK: shopping

    /// Library recipes have no `missing` list on the server; the old RPC added nothing for them.
    func testAddMissingAddsWhatTheRecipeShows() async throws {
        let (model, _) = await started()
        let light = try XCTUnwrap(DemoBackend.loadLibrary().first { !RecipeInfo.split($0, haveNames: model.haveNames).missing.isEmpty })
        let recipe = try await model.recipe(light.id)
        let wanted = Set(DinnerRecipeMath.split(recipe, haveNames: model.haveNames).missing.map { $0.name.trimmed.folded })
        let before = model.shopping
        let onList = Set(before.filter { !$0.isBought }.map { $0.name.folded })

        let ok = await model.addMissingToShopping(recipe)
        XCTAssertTrue(ok)
        let new = model.shopping.filter { item in !before.contains { $0.id == item.id } }
        XCTAssertEqual(Set(new.map { $0.name.folded }), wanted.subtracting(onList))
        XCTAssertFalse(new.isEmpty)
        // The toast counts the new items, not the whole list.
        XCTAssertTrue(model.toastMessage?.text.hasPrefix("\(new.count) ") == true, model.toastMessage?.text ?? "-")

        // A second tap adds nothing twice.
        await model.addMissingToShopping(recipe)
        XCTAssertEqual(model.shopping.count, before.count + new.count)
    }

    func testUndoClearTicksOnlyWhatWasBought() async throws {
        let (model, _) = await started()
        let open = Set(model.shopping.filter { !$0.isBought }.map(\.name))
        await model.clearBought()
        XCTAssertTrue(model.shopping.allSatisfy { !$0.isBought })
        model.toastMessage?.action?()
        try await eventually { model.shopping.filter(\.isBought).count == 2 }
        XCTAssertEqual(Set(model.shopping.filter { !$0.isBought }.map(\.name)), open)
    }

    func testStockBoughtKeepsWhatSomeoneTicksMeanwhile() async throws {
        let (model, server) = await started()
        // Jānis ticks "Maize" on his phone; ours has not heard of it yet.
        _ = try await server.updateShoppingItem("p3", ShoppingPatch(status: .bought))
        await model.stockBought()
        XCTAssertTrue(model.shopping.allSatisfy { !$0.isBought })
        XCTAssertTrue(model.inventory.contains { $0.name == "Maize" && $0.location == .pantry }, "ticked by someone else, yet not lost")
        XCTAssertEqual(model.inventory.filter { $0.name == "Ābolu sula" }.count, 1)
    }

    func testChangingCategoryKeepsTheItemsState() async throws {
        let (model, _) = await started()
        let item = try XCTUnwrap(model.shopping.first { $0.name == "Krējums" })   // claimed by me
        await model.changeCategory(item, to: .other)
        let moved = model.shopping.filter { $0.name == "Krējums" }
        XCTAssertEqual(moved.count, 1)
        XCTAssertEqual(moved.first?.category, .other)
        XCTAssertEqual(moved.first?.status, .claimed)
        XCTAssertEqual(moved.first?.claimedBy, model.userID)
    }

    // MARK: no internet

    func testOfflineChangesArePutBack() async throws {
        let (model, server) = await started()
        let list = model.shopping, food = model.inventory
        await server.setOffline(true)
        await model.addShopping("2 l piens")
        XCTAssertEqual(model.shopping, list, "no ghost row that can never be ticked")
        await model.toggleBought(list[0])
        XCTAssertEqual(model.shopping, list)
        await model.useUp(food[0])
        XCTAssertEqual(Set(model.inventory.map(\.id)), Set(food.map(\.id)))
        XCTAssertEqual(model.toastMessage?.isError, true)

        await server.setOffline(false)
        await model.addShopping("2 l piens")
        XCTAssertEqual(model.shopping.count, list.count + 1)
    }

    func testStartingOfflineDoesNotOfferANewHome() async throws {
        let server = DemoBackend(scenario: .default, delay: 0)
        await server.setOffline(true)
        let model = AppModel(backend: server, isDemo: true)
        model.onboarded = false
        await model.start()
        XCTAssertTrue(model.householdLoadFailed)
        XCTAssertFalse(model.needsOnboarding)
        await server.setOffline(false)
        await model.resume()
        XCTAssertEqual(model.householdID, hh)
        XCTAssertFalse(model.householdLoadFailed)
        XCTAssertEqual(model.loadState, .loaded)
    }

    // MARK: two people

    func testTwoAdminsChangeDifferentSettings() async throws {
        let (model, server) = await started()
        var theirs = try await server.getHousehold(hh).settings
        theirs.weeklyBudget = 80
        _ = try await server.updateHousehold(hh, name: nil, settings: theirs)
        // Our screen still shows the settings without a budget.
        var mine = try XCTUnwrap(model.household?.settings)
        mine.weeklyBudget = nil
        model.household?.settings = mine
        mine.cookingLove = .love
        await model.updateHousehold(settings: mine)
        let saved = try await server.getHousehold(hh).settings
        XCTAssertEqual(saved.weeklyBudget, 80)
        XCTAssertEqual(saved.cookingLove, .love)
    }

    func testStaplesFromTwoPhones() async throws {
        let (model, server) = await started()
        let names = model.staples.map(\.name)
        _ = try await server.setStaples(hh, names: names + ["Medus"])
        async let a: Void = model.changeStaples(add: ["Etiķis"])
        async let b: Void = model.changeStaples(remove: ["Milti"])
        _ = await (a, b)
        XCTAssertEqual(Set(model.staples.map(\.name)), Set(names + ["Medus", "Etiķis"]).subtracting(["Milti"]))
    }

    func testAllergyAddedByTwoPeopleKeepsBoth() {
        var base = MemberPrefs(); base.allergies = ["rieksti"]; base.likes = ["pasta"]
        var mine = base; mine.allergies.append("olas"); mine.likes = []
        var theirs = base; theirs.allergies.append("piens"); theirs.never = ["aknas"]
        let merged = mine.merged(base: base, theirs: theirs)
        XCTAssertEqual(Set(merged.allergies), ["rieksti", "olas", "piens"])
        XCTAssertEqual(merged.never, ["aknas"])
        XCTAssertEqual(merged.likes, [])
    }

    // MARK: household and account

    func testRemovedFromHouseholdLeavesItsScreens() async throws {
        let (model, server) = await started()
        try await server.leaveHousehold(hh)   // the admin removed us
        await model.reload(.members)
        XCTAssertNil(model.household)
        XCTAssertTrue(model.households.isEmpty)
        XCTAssertFalse(model.isLoadingHousehold)
    }

    func testDeletingTheOnlyAdminHandsTheHomeOver() async throws {
        let (model, server) = await started()
        model.startTasksDone = ["food"]
        let ok = await model.deleteAccount()
        XCTAssertTrue(ok)
        let heirIsAdmin = await server.adminsWhenDeleted.contains("m-janis")
        XCTAssertTrue(heirIsAdmin)
        XCTAssertNil(model.household)
        XCTAssertTrue(model.needsOnboarding)
        XCTAssertTrue(model.startTasksDone.isEmpty)
        XCTAssertNil(UserDefaults.standard.string(forKey: "virtuve.activeHousehold"))
    }

    /// The deck was dealt before the allergy was entered; it must not keep the old cards.
    func testNewAllergyAppliesToTheDealtDeck() async throws {
        let (model, _) = await started()
        let store = TonightGameStore.shared
        await store.load(model, force: true)
        XCTAssertTrue(store.deck.contains { r in r.ingredients.contains { DeckFilter.mentions($0.name, "olas") } })
        let me = try XCTUnwrap(model.me)
        var prefs = me.prefs; prefs.allergies = ["olas"]
        _ = await model.updateMember(me.id, MemberPatch(prefs: prefs))
        await store.load(model)
        XCTAssertFalse(store.deck.contains { r in r.ingredients.contains { DeckFilter.mentions($0.name, "olas") } })
        store.reset()
    }

    private func eventually(_ check: () -> Bool) async throws {
        for _ in 0..<60 where !check() { try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertTrue(check())
    }
}
