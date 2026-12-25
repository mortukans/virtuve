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

    /// Tick and untick while offline: the item must end as the server has it, not as the first tap left it.
    func testQuickTapsOfflineEndAsSaved() async throws {
        let (model, server) = await started()
        let item = try XCTUnwrap(model.shopping.first { !$0.isBought && $0.status == .todo })
        let anna = try XCTUnwrap(model.me), home = model.isHomeTonight(anna)
        let dish = Recipe(id: "r-x", title: "X"), wasSaved = model.isSaved("r-x")
        let love = model.household?.settings.cookingLove
        await server.setOffline(true)
        func now() -> ShoppingItem { model.shopping.first { $0.id == item.id }! }
        var taps: [Task<Void, Never>] = []
        for _ in 0..<2 {
            taps.append(Task { await model.toggleBought(now()) })
            taps.append(Task { await model.setTonight(anna, home: !model.isHomeTonight(anna)) })
            taps.append(Task { await model.toggleSaved(dish) })
            taps.append(Task { var s = model.household!.settings; s.cookingLove = s.cookingLove == .love ? .duty : .love; await model.updateHousehold(settings: s) })
        }
        for t in taps { await t.value }
        XCTAssertEqual(now(), item)
        XCTAssertEqual(model.isHomeTonight(anna), home)
        XCTAssertEqual(model.isSaved("r-x"), wasSaved)
        XCTAssertEqual(model.household?.settings.cookingLove, love)
    }

    /// The same quick taps with internet: the last one wins, on the server too.
    func testQuickTapsOnlineEndAsLastTapped() async throws {
        let (model, server) = await started()
        let item = try XCTUnwrap(model.shopping.first { $0.status == .todo })
        var taps: [Task<Void, Never>] = []
        for _ in 0..<3 { taps.append(Task { await model.toggleBought(model.shopping.first { $0.id == item.id }!) }) }
        for t in taps { await t.value }
        let list = try await server.getShoppingList(hh)
        XCTAssertEqual(list.first { $0.id == item.id }?.status, .bought)
        XCTAssertEqual(model.shopping.first { $0.id == item.id }?.status, .bought)
    }

    // MARK: slow answers

    func testSlowOldAnswerDoesNotReplaceNewerRows() async throws {
        let (model, server) = await started()
        await server.setReadLags([0.5])
        let slow = Task { await model.reload(.inventory) }
        try await Task.sleep(nanoseconds: 100_000_000)
        let ok = await model.addFood([InventoryDraft(name: "Tests", category: .other, location: .fridge)])
        XCTAssertTrue(ok)
        await slow.value
        XCTAssertTrue(model.inventory.contains { $0.name == "Tests" }, "the list from before the change came last")
    }

    func testSlowOldAnswerDoesNotReplaceNewerSettings() async throws {
        let (model, server) = await started()
        var s = try XCTUnwrap(model.household?.settings)
        s.weeklyBudget = 123
        // refreshAll: the inventory read and then the household read are slow.
        await server.setReadLags([0.4, 0.4])
        let slow = Task { await model.refreshAll() }
        try await Task.sleep(nanoseconds: 500_000_000)
        await model.updateHousehold(settings: s)
        await slow.value
        XCTAssertEqual(model.household?.settings.weeklyBudget, 123)
    }

    func testSwitchingHomesTwiceEndsOnTheLastOne() async throws {
        let (model, server) = await started()
        var other = try XCTUnwrap(model.household); other.id = "h-lauki"; other.name = "Lauki"
        await server.addHousehold(other)
        await model.reload(.members)
        await server.setReadLags([0.5, 0])
        let first = Task { await model.selectHousehold("h-lauki") }
        try await Task.sleep(nanoseconds: 100_000_000)
        await model.selectHousehold(hh)
        await first.value
        XCTAssertEqual(model.householdID, hh)
        XCTAssertEqual(UserDefaults.standard.string(forKey: "virtuve.activeHousehold"), hh)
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

    /// Someone else saved an allergy a second ago and this phone has not heard of it: it must survive.
    func testAllergyThisPhoneHasNotSeenSurvivesASave() async throws {
        let (model, server) = await started()
        let me = try XCTUnwrap(model.me)
        var theirs = me.prefs; theirs.allergies.append("olas")
        _ = try await server.updateMember(me.id, patch: MemberPatch(prefs: theirs))
        var mine = me.prefs; mine.allergies.append("zivis")
        let ok = await model.updateMember(me.id, MemberPatch(prefs: mine), prefsFrom: me.prefs)
        XCTAssertTrue(ok)
        let saved = try await server.getHousehold(hh).members.first { $0.id == me.id }
        XCTAssertTrue(Set(saved?.prefs.allergies ?? []).isSuperset(of: ["olas", "zivis"]))
    }

    // MARK: allergies in everything the app suggests

    func testSuggestionsRespectAllergies() async throws {
        let (model, server) = await started()
        let me = try XCTUnwrap(model.me)
        var prefs = me.prefs; prefs.allergies = ["cūkgaļa", "piens"]
        _ = await model.updateMember(me.id, MemberPatch(prefs: prefs))
        let rules = model.dinnerRules

        let ideas = try await model.generateIdeas(model.defaultQuery())
        XCTAssertFalse(ideas.isEmpty)
        for r in ideas { XCTAssertTrue(DeckFilter.allows(r, rules), r.title) }
        var nobody = model.defaultQuery(); nobody.eaters = []
        for r in try await model.generateIdeas(nobody) { XCTAssertTrue(DeckFilter.allows(r, rules), r.title) }

        _ = await model.planWeek(days: 7)
        for e in model.plan where e.planDate > Day.todayISO {
            if let id = e.recipeId { let r = try await model.recipe(id); XCTAssertTrue(DeckFilter.allows(r, rules), r.title) }
        }

        // The stand-in server's first pick is fried rice with pork.
        let t = try await server.aiTasteStart(hh, slot: .tonight, questions: 5)
        let first = try await server.aiTasteResult(t.id)
        XCTAssertTrue(model.isBlocked(first))
        let result = try await model.tasteResult(t.id)
        XCTAssertFalse(model.isBlocked(result))
        XCTAssertNotNil(result.resultRecipeId)
    }

    /// A guest child who normally isn't counted, but is home tonight.
    func testAllergyOfAGuestWhoIsHomeTonight() async throws {
        let (model, server) = await started()
        let kid = try await server.addMember(household: hh, name: "Ciemiņš", role: .child, portion: .small)
        var prefs = MemberPrefs(); prefs.allergies = ["zivis"]
        _ = try await server.updateMember(kid.id, patch: MemberPatch(eatsByDefault: false, prefs: prefs))
        await model.reload(.members)
        await model.reload(.attendance)
        XCTAssertFalse(model.dinnerRules.allergies.contains("zivis"))
        await model.setTonight(try XCTUnwrap(model.member(kid.id)), home: true)
        XCTAssertTrue(model.dinnerRules.allergies.contains("zivis"))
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
        // Liked earlier: gone from "Manas izvēles" too.
        let eggs = try XCTUnwrap(store.all.values.first { r in r.ingredients.contains { DeckFilter.mentions($0.name, "olas") } })
        store.likes = [eggs.id]
        XCTAssertTrue(store.picks.isEmpty)
        store.reset()
    }

    private func eventually(_ check: () -> Bool) async throws {
        for _ in 0..<60 where !check() { try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertTrue(check())
    }
}
