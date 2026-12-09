//  AppModel.swift — the one observable store. Holds the session, the active household and
//  every shared slice (kitchen, shopping, plan, attendance, history, saved, live vote/quiz),
//  keeps them fresh (pull, realtime, foreground) and exposes intent methods that screens call.
//
//  Conventions for screens:
//  • Read state directly: `model.inventory`, `model.household?.members` …
//  • Mutations: call the intent methods below. They update local state optimistically when
//    it's cheap, call the backend, reload the slice, and post toasts on failure. They return
//    `Bool` (true = success) where a screen needs to react (dismiss, haptic).
//  • One-off reads (one recipe, a vote session, a taste test): `try await model.backend.…`.
//  • Toasts: `model.toast("Saglabāts")`, `model.toast("…", undo: { … })`, `model.failToast(retry:)`.

import SwiftUI
import Observation

enum LoadState: Equatable { case idle, loading, loaded, failed }

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    var text: String
    var isError = false
    var systemImage: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    static func == (a: ToastMessage, b: ToastMessage) -> Bool { a.id == b.id }
}

@MainActor @Observable
final class AppModel {
    let backend: Backend
    let isDemo: Bool

    // MARK: session
    enum Phase: Equatable { case launching, ready, offline }
    var phase: Phase = .launching
    var session: SessionInfo?
    var profile: Profile?
    var userID: String? { session?.userID }

    // MARK: household
    var households: [Household] = []
    var household: Household?
    var householdID: String? { household?.id }
    /// Local flag: onboarding finished on this device (so "no household" shows 10g, not 00).
    var onboarded: Bool { didSet { UserDefaults.standard.set(onboarded, forKey: "virtuve.onboarded") } }
    var needsOnboarding: Bool { phase == .ready && households.isEmpty && !onboarded }

    // MARK: shared slices
    var inventory: [InventoryItem] = []
    var shopping: [ShoppingItem] = []
    var shoppers: [Shopper] = []
    var attendance: [Attendance] = []
    var plan: [PlanEntry] = []                 // today … +6
    var history: [MealHistoryEntry] = []
    var savedRecipes: [Recipe] = []
    var savedIDs: Set<String> = []
    var library: [Recipe] = []
    var requests: [MealRequest] = []
    var activeVote: VoteSession?
    var activeTaste: TasteTest?
    /// Recipe cache (id → full recipe) so detail screens open instantly.
    var recipeCache: [String: Recipe] = [:]

    var loadState: LoadState = .idle
    var libraryState: LoadState = .idle
    var toastMessage: ToastMessage?

    /// Device-local "Sākuma uzdevumi" flags (01d).
    var startTasksDone: Set<String> { didSet { UserDefaults.standard.set(Array(startTasksDone), forKey: "virtuve.startTasks") } }

    private var stocking = false
    private var realtimeTask: Task<Void, Never>?
    private var reloadTasks: [ChangeKind: Task<Void, Never>] = [:]

    init(backend: Backend, isDemo: Bool = false) {
        self.backend = backend
        self.isDemo = isDemo
        let d = UserDefaults.standard
        onboarded = d.bool(forKey: "virtuve.onboarded")
        startTasksDone = Set(d.stringArray(forKey: "virtuve.startTasks") ?? [])
    }

    // MARK: - Derived

    var me: Member? { household?.members.first { $0.userId == userID } }
    var members: [Member] { household?.members ?? [] }
    var isAdmin: Bool { household?.myRole == .admin }
    func member(_ id: String) -> Member? { members.first { $0.id == id } }
    func memberByUser(_ userID: String) -> Member? { members.first { $0.userId == userID } }
    /// Stable identity colour per member (join order).
    func color(for member: Member) -> Color {
        let i = members.firstIndex { $0.id == member.id } ?? 0
        return Palette.members[i % Palette.members.count]
    }
    func color(forUser userID: String) -> Color { memberByUser(userID).map(color(for:)) ?? Palette.label3 }

    /// Tonight's attendance: explicit status, else the member's default.
    func isHomeTonight(_ m: Member) -> Bool {
        if let a = attendance.first(where: { $0.memberId == m.id }), a.status != .unknown { return a.status == .home }
        return m.eatsByDefault
    }
    var eatersTonight: [Member] { members.filter(isHomeTonight) }

    var kitchenItems: [InventoryItem] { inventory.filter { !$0.isStaple } }
    var staples: [InventoryItem] { inventory.filter(\.isStaple) }
    /// Expired, today, ≤ 2 days — most urgent first.
    var expiringSoon: [InventoryItem] {
        kitchenItems.filter { $0.status.needsAttention }.sorted { FreshnessCalc.rank($0.status) < FreshnessCalc.rank($1.status) }
    }
    /// Names (folded) counted as "at home" for recipes: kitchen + staples.
    var haveNames: Set<String> { Set(inventory.map { $0.name.folded }) }

    var shoppingOpenCount: Int { shopping.filter { !$0.isBought }.count }
    var isShoppingNow: Bool { shoppers.contains { $0.userId == userID } }
    var otherShopper: Shopper? { shoppers.first { $0.userId != userID } }

    func planEntry(_ iso: String) -> PlanEntry? { plan.first { $0.planDate == iso } }
    var tonightEntry: PlanEntry? { planEntry(Day.todayISO) }
    /// Tonight's chosen dish (from plan/vote/quiz), if any.
    var tonightRecipeID: String? { tonightEntry?.hasRecipe == true ? tonightEntry?.recipeId : nil }

    func isSaved(_ recipeID: String) -> Bool { savedIDs.contains(recipeID) }
    func rating(for recipeID: String) -> MealRating? { history.first { $0.recipeId == recipeID && $0.rating != nil }?.rating }
    /// Recipes rated "Vairs ne" are excluded from AI ideas and the game deck.
    var neverAgainIDs: Set<String> { Set(history.filter { $0.rating == .never }.map(\.recipeId)) }

    // MARK: - Lifecycle

    func start() async {
        do {
            session = try await backend.bootstrapSession()
            profile = try? await backend.getMyProfile()
            await loadHouseholds()
            phase = .ready
        } catch {
            phase = .offline
        }
    }

    func loadHouseholds(prefer id: String? = nil) async {
        do {
            households = try await backend.getMyHouseholds()
            if households.isEmpty == false { onboarded = true }
            let stored = UserDefaults.standard.string(forKey: "virtuve.activeHousehold")
            let pick = [id, household?.id, stored].compactMap { $0 }.first { want in households.contains { $0.id == want } }
                ?? households.first?.id
            if let pick { await selectHousehold(pick) } else { clearHousehold() }
        } catch {
            if households.isEmpty { loadState = .failed }
        }
    }

    func selectHousehold(_ id: String) async {
        UserDefaults.standard.set(id, forKey: "virtuve.activeHousehold")
        if household?.id != id { clearSlices() }
        household = (try? await backend.getHousehold(id)) ?? households.first { $0.id == id }
        await refreshAll()
        subscribe()
    }

    private func clearHousehold() {
        household = nil
        clearSlices()
        realtimeTask?.cancel()
    }

    private func clearSlices() {
        inventory = []; shopping = []; shoppers = []; attendance = []; plan = []; history = []
        savedRecipes = []; savedIDs = []; requests = []; activeVote = nil; activeTaste = nil
    }

    /// Pull everything (pull-to-refresh, foreground).
    func refreshAll() async {
        guard householdID != nil else { return }
        if loadState != .loaded { loadState = .loading }
        async let a: Void = reload(.inventory)
        async let b: Void = reload(.shopping)
        async let c: Void = reload(.attendance)
        async let d: Void = reload(.plan)
        async let e: Void = reload(.vote)
        async let f: Void = reload(.taste)
        async let g: Void = reload(.shoppers)
        async let h: Void = reloadHistory()
        async let i: Void = reloadSaved()
        async let j: Void = reload(.requests)
        _ = await (a, b, c, d, e, f, g, h, i, j)
        if loadState != .failed { loadState = .loaded }
        if let id = householdID, let fresh = try? await backend.getHousehold(id) { household = fresh }
    }

    /// Reload one slice. Errors on the first load flip `loadState` to .failed (11a).
    func reload(_ kind: ChangeKind) async {
        guard let hh = householdID else { return }
        do {
            switch kind {
            case .inventory: inventory = try await backend.getInventory(hh)
            case .shopping: shopping = try await backend.getShoppingList(hh)
            case .shoppers: shoppers = try await backend.getShoppers(hh)
            case .requests: requests = try await backend.getRequests(hh)
            case .attendance: attendance = try await backend.getAttendance(hh, date: Day.todayISO)
            case .plan: plan = try await backend.getMealPlan(hh, from: Day.isoPlus(-7), to: Day.isoPlus(6))
            case .vote:
                let v = try await backend.getActiveVote(hh)
                if let v, v.id != activeVote?.id, v.createdBy != userID, loadState == .loaded {
                    let who = memberByUser(v.createdBy)?.displayName ?? "Kāds"
                    LocalNotifications.notifyNow(title: "Balsojums par vakariņām", body: "\(who) sāka balsojumu. Nobalso!", url: "virtuve://vote/\(v.id)")
                }
                activeVote = v
            case .taste:
                let t = try await backend.getActiveTasteTest(hh)
                if let t, t.id != activeTaste?.id, t.createdBy != userID, loadState == .loaded {
                    LocalNotifications.notifyNow(title: "Garšas tests", body: "\(t.createdByName) sāka testu. Tava kārta atbildēt!", url: "virtuve://taste/\(t.id)")
                }
                activeTaste = t
            case .members:
                household = try await backend.getHousehold(hh)
                households = (try? await backend.getMyHouseholds()) ?? households
            }
        } catch {
            if loadState == .loading { loadState = .failed }
        }
    }

    func reloadHistory() async {
        guard let hh = householdID else { return }
        if let h = try? await backend.getHistory(hh) { history = h }
    }

    func reloadSaved() async {
        guard let hh = householdID else { return }
        if let s = try? await backend.getRecipes(hh, filter: "saved") {
            savedRecipes = s
            savedIDs = Set(s.map(\.id))
        }
    }

    func loadLibraryIfNeeded() async {
        guard library.isEmpty, libraryState != .loading else { return }
        libraryState = .loading
        do { library = try await backend.getLibrary(); libraryState = .loaded } catch { libraryState = .failed }
    }

    /// Full recipe (cached). Throws when it can't be loaded (04 error state).
    func recipe(_ id: String) async throws -> Recipe {
        if let r = recipeCache[id], r.isComplete { return r }
        let r = try await backend.getRecipe(id)
        recipeCache[id] = r
        return r
    }
    func cache(_ recipes: [Recipe]) { for r in recipes where r.isComplete { recipeCache[r.id] = r } }

    private func subscribe() {
        realtimeTask?.cancel()
        guard let hh = householdID else { return }
        let stream = backend.changes(household: hh)
        realtimeTask = Task { [weak self] in
            for await kind in stream { self?.scheduleReload(kind) }
        }
    }

    /// Debounce bursts of realtime events per slice.
    private func scheduleReload(_ kind: ChangeKind) {
        reloadTasks[kind]?.cancel()
        reloadTasks[kind] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            await self?.reload(kind)
        }
    }

    // MARK: - Toasts

    func toast(_ text: String, systemImage: String? = nil, undo: (() -> Void)? = nil) {
        toastMessage = ToastMessage(text: text, systemImage: systemImage, actionTitle: undo == nil ? nil : "Atsaukt", action: undo)
    }
    func toast(_ text: String, actionTitle: String, action: @escaping () -> Void) {
        toastMessage = ToastMessage(text: text, actionTitle: actionTitle, action: action)
    }
    func failToast(_ text: String = "Neizdevās. Pamēģini vēlreiz.", retry: (() -> Void)? = nil) {
        toastMessage = ToastMessage(text: text, isError: true, actionTitle: retry == nil ? nil : "Mēģināt", action: retry)
    }

    /// Run a backend call; on failure show the error toast (with retry) and return false.
    @discardableResult
    func perform(_ work: @escaping () async throws -> Void, failure: String = "Neizdevās. Pamēģini vēlreiz.") async -> Bool {
        do { try await work(); return true } catch {
            failToast(failure) { Task { await self.perform(work, failure: failure) } }
            return false
        }
    }

    // MARK: - Intents: session & profile

    func signInWithApple(idToken: String, nonce: String?) async -> Bool {
        do {
            session = try await backend.signInWithApple(idToken: idToken, nonce: nonce)
            profile = try? await backend.getMyProfile()
            await loadHouseholds()
            return true
        } catch { failToast("Neizdevās pierakstīties."); return false }
    }

    func signOut() async {
        session = try? await backend.signOut()
        profile = try? await backend.getMyProfile()
        clearHousehold(); households = []
        await loadHouseholds()
    }

    func deleteAccount() async -> Bool {
        do {
            try await backend.deleteMe()
            onboarded = false
            session = try? await backend.bootstrapSession()
            clearHousehold(); households = []
            return true
        } catch { failToast(); return false }
    }

    func setDisplayName(_ name: String) async {
        await perform {
            self.profile = try await self.backend.setDisplayName(name)
            await self.reload(.members)
        }
    }

    // MARK: - Intents: household

    /// Creates the household (onboarding 00d / 10g). Optional settings + diet/never prefs for me.
    func createHousehold(name: String, settings: HouseholdSettings? = nil, myPrefs: MemberPrefs? = nil) async throws {
        var h = try await backend.createHousehold(name: name)
        // Settings are best effort: the household exists now, so never throw (a retry would create a second one).
        if let settings, let updated = try? await backend.updateHousehold(h.id, name: nil, settings: settings) { h = updated }
        if let myPrefs, let me = h.members.first(where: { $0.userId == userID }) {
            _ = try? await backend.updateMember(me.id, patch: MemberPatch(prefs: myPrefs))
        }
        onboarded = true
        await loadHouseholds(prefer: h.id)
    }

    func joinHousehold(code: String) async throws {
        let h = try await backend.joinHousehold(code: code.uppercased())
        onboarded = true
        await loadHouseholds(prefer: h.id)
    }

    func updateHousehold(name: String? = nil, settings: HouseholdSettings? = nil) async {
        guard let hh = householdID else { return }
        if let settings { household?.settings = settings }
        if let name { household?.name = name }
        await perform {
            self.household = try await self.backend.updateHousehold(hh, name: name, settings: settings)
            self.households = (try? await self.backend.getMyHouseholds()) ?? self.households
        }
    }

    func leaveHousehold() async -> Bool {
        guard let hh = householdID else { return false }
        let ok = await perform { try await self.backend.leaveHousehold(hh) }
        if ok { household = nil; await loadHouseholds() }
        return ok
    }

    func rotateInvite() async -> String? {
        guard let hh = householdID else { return nil }
        guard let code = try? await backend.rotateInvite(hh) else { failToast(); return nil }
        household?.inviteCode = code
        return code
    }

    func updateMember(_ id: String, _ patch: MemberPatch) async -> Bool {
        let ok = await perform { _ = try await self.backend.updateMember(id, patch: patch) }
        await reload(.members)
        return ok
    }

    func addChild(name: String, portion: Portion) async -> Bool {
        guard let hh = householdID else { return false }
        let ok = await perform { _ = try await self.backend.addMember(household: hh, name: name, role: .child, portion: portion) }
        await reload(.members)
        return ok
    }

    func removeMember(_ id: String) async -> Bool {
        let ok = await perform { try await self.backend.removeMember(id) }
        await reload(.members)
        return ok
    }

    // MARK: - Intents: attendance

    func setTonight(_ member: Member, home: Bool) async {
        guard let hh = householdID else { return }
        // optimistic
        attendance.removeAll { $0.memberId == member.id }
        attendance.append(Attendance(memberId: member.id, memberName: member.displayName, date: Day.todayISO, status: home ? .home : .away))
        await perform {
            try await self.backend.setAttendance(hh, date: Day.todayISO, status: home ? .home : .away, member: member.id)
        }
        await reload(.attendance)
    }

    // MARK: - Intents: kitchen

    func addFood(_ drafts: [InventoryDraft]) async -> Bool {
        guard let hh = householdID else { return false }
        let ok = await perform { _ = try await self.backend.addInventoryItems(hh, drafts) }
        await reload(.inventory)
        return ok
    }

    func updateFood(_ id: String, _ patch: InventoryPatch) async -> Bool {
        let ok = await perform { _ = try await self.backend.updateInventoryItem(id, patch) }
        await reload(.inventory)
        return ok
    }

    /// "Viss izlietots" / swipe "Izlietots": removes + toast with undo (re-adds).
    func useUp(_ item: InventoryItem) async {
        inventory.removeAll { $0.id == item.id }
        let ok = await perform { try await self.backend.markUsed(item.id, amount: "all") }
        if ok { toast("\(item.name) izlietots", undo: { Task { await self.restore(item) } }) }
        await reload(.inventory)
    }

    /// "Daļa izlietota": keeps the item with a new amount text (or "Mazliet").
    func usePart(_ item: InventoryItem, remaining: String?) async {
        let text = remaining?.trimmed.isEmpty == false ? remaining!.trimmed : "Mazliet"
        _ = await updateFood(item.id, InventoryPatch(qtyText: .some(text)))
    }

    func deleteFood(_ item: InventoryItem) async {
        inventory.removeAll { $0.id == item.id }
        let ok = await perform { try await self.backend.removeInventoryItem(item.id) }
        if ok { toast("\(item.name) dzēsts", undo: { Task { await self.restore(item) } }) }
        await reload(.inventory)
    }

    private func restore(_ item: InventoryItem) async {
        _ = await addFood([InventoryDraft(name: item.name, category: item.category, location: item.location,
                                          qtyText: item.qtyText, expiresOn: item.expiresOn)])
    }

    func setStaples(_ names: [String]) async {
        guard let hh = householdID else { return }
        await perform { _ = try await self.backend.setStaples(hh, names: names) }
        await reload(.inventory)
    }

    // MARK: - Intents: shopping

    /// Composer row: parses "2 l piens", guesses the category, merges duplicates server-side.
    func addShopping(_ input: String) async {
        guard let hh = householdID, !input.trimmed.isEmpty else { return }
        let p = ShoppingParse.parse(input)
        let draft = ShoppingDraft(name: p.name, category: ShoppingParse.category(for: p.name), qtyText: p.qty)
        shopping.append(ShoppingItem(id: "tmp-\(UUID())", householdId: hh, name: draft.name, category: draft.category, qtyText: draft.qtyText))
        await perform { _ = try await self.backend.addShoppingItems(hh, [draft]) }
        await reload(.shopping)
    }

    func updateShopping(_ item: ShoppingItem, _ patch: ShoppingPatch) async {
        if let i = shopping.firstIndex(where: { $0.id == item.id }) {
            if let s = patch.status { shopping[i].status = s }
            if let c = patch.claim { shopping[i].status = c ? .claimed : .todo; shopping[i].claimedBy = c ? userID : nil }
        }
        await perform { _ = try await self.backend.updateShoppingItem(item.id, patch) }
        await reload(.shopping)
    }

    func toggleBought(_ item: ShoppingItem) async {
        await updateShopping(item, ShoppingPatch(status: item.isBought ? .todo : .bought))
    }

    /// The RPC can't change a category, so re-add under the new one (same name/qty/status).
    func changeCategory(_ item: ShoppingItem, to category: FoodCategory) async {
        guard let hh = householdID else { return }
        await perform {
            try await self.backend.removeShoppingItem(item.id)
            _ = try await self.backend.addShoppingItems(hh, [ShoppingDraft(name: item.name, category: category, qtyText: item.qtyText)])
        }
        await reload(.shopping)
    }

    func deleteShopping(_ item: ShoppingItem) async {
        guard let hh = householdID else { return }
        shopping.removeAll { $0.id == item.id }
        let ok = await perform { try await self.backend.removeShoppingItem(item.id) }
        if ok {
            toast("\(item.name) dzēsts", undo: {
                Task { await self.perform { _ = try await self.backend.addShoppingItems(hh, [ShoppingDraft(name: item.name, category: item.category, qtyText: item.qtyText)]) }
                    await self.reload(.shopping) }
            })
        }
        await reload(.shopping)
    }

    /// Adds a recipe's missing ingredients. Toast "{n} preces pievienotas pirkumiem" + Atsaukt.
    @discardableResult
    func addMissingToShopping(_ recipe: Recipe) async -> Bool {
        guard let hh = householdID else { return false }
        do {
            let before = Set(shopping.map(\.id))
            let added = try await backend.addMissingFromRecipe(hh, recipeID: recipe.id)
            await reload(.shopping)
            let new = added.filter { !before.contains($0.id) }
            let n = max(added.count, new.count)
            toast("\(n) \(Plural.lv(n, "prece pievienota", "preces pievienotas")) pirkumiem", undo: {
                Task {
                    for it in new { try? await self.backend.removeShoppingItem(it.id) }
                    await self.reload(.shopping)
                }
            })
            return true
        } catch {
            failToast { Task { await self.addMissingToShopping(recipe) } }
            return false
        }
    }

    func setStoreMode(_ on: Bool) async {
        guard let hh = householdID else { return }
        await perform { on ? try await self.backend.startShopping(hh) : try await self.backend.endShopping(hh) }
        await reload(.shoppers)
    }

    func stockBought() async {
        guard let hh = householdID else { return }
        let n = shopping.filter(\.isBought).count
        guard n > 0, !stocking else { return }   // second tap while the first is in flight
        stocking = true
        defer { stocking = false }
        let ok = await perform { try await self.backend.stockBought(hh) }
        if ok { toast("\(n) \(Plural.lv(n, "produkts pārvietots", "produkti pārvietoti")) uz virtuvi") }
        await reload(.shopping); await reload(.inventory)
    }

    func clearBought() async {
        guard let hh = householdID else { return }
        let bought = shopping.filter(\.isBought)
        shopping.removeAll(where: \.isBought)
        let ok = await perform { try await self.backend.clearBought(hh) }
        if ok {
            toast("Nopirktais notīrīts", undo: {
                Task {
                    let drafts = bought.map { ShoppingDraft(name: $0.name, category: $0.category, qtyText: $0.qtyText) }
                    if let added = try? await self.backend.addShoppingItems(hh, drafts) {
                        for it in added { _ = try? await self.backend.updateShoppingItem(it.id, ShoppingPatch(status: .bought)) }
                    }
                    await self.reload(.shopping)
                }
            })
        }
        await reload(.shopping)
    }

    // MARK: - Intents: recipes

    func toggleSaved(_ recipe: Recipe) async {
        let on = !isSaved(recipe.id)
        if on { savedIDs.insert(recipe.id) } else { savedIDs.remove(recipe.id) }
        await perform { try await self.backend.saveRecipe(recipe.id, saved: on) }
        await reloadSaved()
    }

    /// Cook finish (05d): rating + feedback, optionally mark the used kitchen items.
    func finishCooking(_ recipe: Recipe, rating: MealRating, feedback: [String], notes: String?, markUsedItemIDs: [String]) async -> Bool {
        let ok = await perform {
            try await self.backend.rateMeal(recipe.id, rating: rating, feedback: feedback, notes: notes, household: self.householdID)
            for id in markUsedItemIDs { try? await self.backend.markUsed(id, amount: "all") }
        }
        if ok { toast("Saglabāts") }
        await reloadHistory(); await reload(.inventory)
        return ok
    }

    /// Kitchen items a recipe uses (server ids when present, else name match).
    func itemsUsed(by recipe: Recipe) -> [InventoryItem] {
        let ids = Set(recipe.usesItemIds)
        let byID = kitchenItems.filter { ids.contains($0.id) }
        if !byID.isEmpty { return byID }
        let names = recipe.ingredients.map { $0.name.folded }
        return kitchenItems.filter { item in let n = item.name.folded; return names.contains { $0.contains(n) || n.contains($0) } }
    }

    // MARK: - Intents: plan

    func setPlan(_ iso: String, _ patch: PlanPatch) async {
        guard let hh = householdID else { return }
        await perform { _ = try await self.backend.setPlanEntry(hh, date: iso, patch: patch) }
        await reload(.plan)
    }

    /// "Gatavot šovakar" / vote / quiz result → tonight's dish.
    func setTonightDish(_ recipe: Recipe) async { await setPlan(Day.todayISO, .recipe(recipe.id)) }

    /// AI plans `days` of the EMPTY days in today…+6. The ai-plan function fills consecutive days
    /// from (server) today and overwrites, so: ask for enough days to cover the target empties,
    /// then put back every day the household had already chosen ("Jau izvēlētās dienas nemainīsim").
    func planWeek(days: Int) async -> Int? {
        guard let hh = householdID else { return nil }
        await reload(.plan)
        let window = (0..<7).map { Day.isoPlus($0) }
        func isChosen(_ e: PlanEntry?) -> Bool { e.map { $0.hasRecipe || $0.status == .eating_out || $0.status == .not_cooking } ?? false }
        let before = Dictionary(uniqueKeysWithValues: window.map { ($0, planEntry($0)) })
        let empties = window.filter { !isChosen(before[$0] ?? nil) }
        let targets = Array(empties.prefix(days))
        guard let last = targets.last, let lastIndex = window.firstIndex(of: last) else { return 0 }
        do {
            // +1: the server's "today" is UTC and can be yesterday in Latvia after midnight.
            _ = try await backend.aiPlanWeek(hh, days: min(7, lastIndex + 2))
            for iso in window {
                guard let old = before[iso] ?? nil, isChosen(old) else { continue }
                let patch: PlanPatch = old.hasRecipe ? .recipe(old.recipeId!) : (old.status == .eating_out ? .eatingOut : .notCooking)
                _ = try? await backend.setPlanEntry(hh, date: iso, patch: patch)
            }
            await reload(.plan)
            return targets.filter { iso in planEntry(iso)?.hasRecipe == true }.count
        } catch {
            failToast("Neizdevās saplānot. Pamēģini vēlreiz.") { Task { _ = await self.planWeek(days: days) } }
            return nil
        }
    }

    func addWish(_ text: String) async {
        guard let hh = householdID, !text.trimmed.isEmpty else { return }
        await perform { _ = try await self.backend.addRequest(hh, text: text.trimmed) }
        await reload(.requests)
    }
    func removeWish(_ id: String) async {
        requests.removeAll { $0.id == id }
        await perform { try await self.backend.removeRequest(id) }
        await reload(.requests)
    }

    // MARK: - Intents: AI ideas & vote

    /// Default composer query: tonight's eaters, 30 min, any mood, expiring ON if anything ≤ 2 days.
    func defaultQuery() -> MealQuery {
        var q = MealQuery()
        q.eaters = eatersTonight.map(\.id)
        q.prioritiseExpiring = !expiringSoon.isEmpty
        q.effort = MealQuery.effort(for: household?.settings.cookingLove ?? .fine)
        return q
    }

    func generateIdeas(_ query: MealQuery) async throws -> [Recipe] {
        guard let hh = householdID else { throw BackendError.noHousehold }
        let r = try await backend.aiRecipes(hh, query: query)
        cache(r)
        return r
    }

    func startVote(_ recipes: [Recipe]) async throws -> VoteSession {
        guard let hh = householdID else { throw BackendError.noHousehold }
        let v = try await backend.startVote(hh, recipeIDs: recipes.map(\.id))
        activeVote = v
        LocalNotifications.requestPermissionIfNeeded()
        return v
    }
}
