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
    /// True while onboarding creates/joins the household and loads it: keeps the onboarding
    /// cover up until the new household is fully selected (no empty tab flashes behind it).
    private(set) var finishingOnboarding = false
    var needsOnboarding: Bool { phase == .ready && ((households.isEmpty && !onboarded && !householdLoadFailed) || finishingOnboarding) }
    /// The household list could not be read (offline / server down). The user may well have a home,
    /// so nothing may offer to create a new one: every tab shows the retry state instead.
    private(set) var householdLoadFailed = false
    /// Households exist but the active one isn't selected yet → screens show skeletons, not 10g.
    var isLoadingHousehold: Bool { household == nil && (phase == .launching || !households.isEmpty) }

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
    /// Recipe ids of every vote seen this session (open or since closed) — lets 01c tag a dish
    /// that came out of a vote even after `activeVote` went back to nil.
    private(set) var votedRecipeIDs: Set<String> = []
    /// Recipe cache (id → full recipe) so detail screens open instantly.
    var recipeCache: [String: Recipe] = [:]

    var loadState: LoadState = .idle
    var libraryState: LoadState = .idle
    var toastMessage: ToastMessage?

    /// Device-local "Sākuma uzdevumi" flags (01d).
    var startTasksDone: Set<String> { didSet { UserDefaults.standard.set(Array(startTasksDone), forKey: "virtuve.startTasks") } }

    private var stocking = false
    private var recovering = false
    /// Writes under way per slice, and a counter of all writes started. A read that began before
    /// (or during) a write holds old rows: applying it would undo the user's tap on screen.
    private var writing: [ChangeKind: Int] = [:]
    private var writeCount: [ChangeKind: Int] = [:]
    /// Reads started / newest read shown, per slice: a slow old answer must not replace a newer one.
    private var readCount: [ChangeKind: Int] = [:]
    private var shownRead: [ChangeKind: Int] = [:]
    /// The latest household switch: a slow answer about the previous one is dropped.
    private var selection = 0
    private var starting = false
    /// Days the AI may have filled while the allergy check could not finish (connection lost).
    private var recheckDays: [String] = []
    private var shoppingTaps = Taps<ShoppingItem>()
    private var homeTaps = Taps<[Attendance]>()
    private var savedTaps = Taps<Bool>()
    private var householdEdits = Taps<Household>()
    /// Read-modify-write saves of the same data run one after another.
    private var queues: [String: Task<Void, Never>] = [:]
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
    /// What no suggested dinner may contain: allergies, "neēd nekad" and diets of everyone who usually
    /// eats here, plus whoever is home tonight (a guest child who normally doesn't count).
    var dinnerRules: DeckFilter.Rules {
        DeckFilter.rules(for: members.map { m in var x = m; x.eatsByDefault = m.eatsByDefault || isHomeTonight(m); return x })
    }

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

    /// Nothing decided for that day: no dish, not eating out, not "negatavojam".
    func isUndecided(_ iso: String) -> Bool {
        guard let e = planEntry(iso) else { return true }
        return !(e.hasRecipe || e.status == .eating_out || e.status == .not_cooking)
    }

    func isSaved(_ recipeID: String) -> Bool { savedIDs.contains(recipeID) }
    func rating(for recipeID: String) -> MealRating? { history.first { $0.recipeId == recipeID && $0.rating != nil }?.rating }
    /// Recipes rated "Vairs ne" are excluded from AI ideas and the game deck.
    var neverAgainIDs: Set<String> { Set(history.filter { $0.rating == .never }.map(\.recipeId)) }

    // MARK: - Lifecycle

    func start() async {
        guard !starting else { return }
        starting = true
        defer { starting = false }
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
            householdLoadFailed = false
            if households.isEmpty == false { onboarded = true }
            let stored = UserDefaults.standard.string(forKey: "virtuve.activeHousehold")
            let pick = [id, household?.id, stored].compactMap { $0 }.first { want in households.contains { $0.id == want } }
                ?? households.first?.id
            if let pick { await selectHousehold(pick) } else { clearHousehold() }
        } catch {
            if households.isEmpty { householdLoadFailed = true; loadState = .failed }
        }
    }

    /// Back in front (or a new day began): refresh, or try again for a household that never loaded.
    func resume() async {
        if phase == .offline { await start(); return }
        guard phase == .ready, !finishingOnboarding else { return }
        if household != nil { await refreshAll() } else if householdLoadFailed { await loadHouseholds() }
    }

    /// The server no longer accepts what we hold: we were removed from the household, or the
    /// sign-in ended. Without this the app kept showing the old home while every action failed.
    private func handleLostAccess(_ error: Error, household hh: String) async {
        guard hh == householdID, case .server(let code)? = error as? BackendError else { return }
        if code == "not_member" {
            households.removeAll { $0.id == hh }
            clearHousehold()
            await loadHouseholds()
        } else if code == "sign_in_required" {
            await recoverSession()
        }
    }

    private func recoverSession() async {
        guard !recovering else { return }
        recovering = true
        defer { recovering = false }
        guard let fresh = try? await backend.bootstrapSession() else { return }   // offline: keep everything
        let changed = fresh.userID != userID
        session = fresh
        guard changed else { return }
        profile = try? await backend.getMyProfile()
        clearHousehold(); households = []
        await loadHouseholds()
    }

    func selectHousehold(_ id: String) async {
        UserDefaults.standard.set(id, forKey: "virtuve.activeHousehold")
        selection += 1
        let mine = selection
        let switching = household?.id != id
        if switching {
            clearSlices()
            loadState = .idle   // the other home's data is not "loaded" yet: skeletons, no "started a vote" notices
        }
        let loaded = try? await backend.getHousehold(id)
        guard mine == selection else { return }   // another home was picked meanwhile
        if switching { clearSlices() }            // rows of the old home that arrived while waiting
        household = loaded ?? households.first { $0.id == id }
        await refreshAll()
        subscribe()
    }

    private func clearHousehold() {
        selection += 1
        household = nil
        clearSlices()
        realtimeTask?.cancel()
    }

    private func clearSlices() {
        inventory = []; shopping = []; shoppers = []; attendance = []; plan = []; history = []
        recheckDays = []; savedRecipes = []; savedIDs = []; requests = []; activeVote = nil; activeTaste = nil; votedRecipeIDs = []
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
        guard let id = householdID else { return }
        let read = beginRead(.members)
        do {
            let fresh = try await backend.getHousehold(id)
            if householdID == id, accept(read) { household = fresh }
        } catch { await handleLostAccess(error, household: id) }
    }

    /// Reload one slice. Errors on the first load flip `loadState` to .failed (11a).
    func reload(_ kind: ChangeKind) async {
        guard let hh = householdID else { return }
        let read = beginRead(kind)
        func current() -> Bool { hh == householdID && accept(read) }
        do {
            switch kind {
            case .inventory: let v = try await backend.getInventory(hh); if current() { inventory = v }
            case .shopping: let v = try await backend.getShoppingList(hh); if current() { shopping = v }
            case .shoppers:
                // "Pabeidzu" is easily forgotten: nobody shops for more than 6 hours.
                let v = try await backend.getShoppers(hh).filter { !Day.isOlder($0.startedAt, thanHours: 6) }
                if current() { shoppers = v }
            case .requests: let v = try await backend.getRequests(hh); if current() { requests = v }
            case .attendance: let v = try await backend.getAttendance(hh, date: Day.todayISO); if current() { attendance = v }
            case .plan:
                let v = try await backend.getMealPlan(hh, from: Day.isoPlus(-7), to: Day.isoPlus(6))
                if current() { plan = v }
            case .vote:
                // The server keeps a vote open until someone closes it; yesterday's is not tonight's.
                var v = try await backend.getActiveVote(hh)
                if Day.isOlder(v?.createdAt, thanHours: 24) { v = nil }
                guard current() else { return }
                if let v, v.id != activeVote?.id, v.createdBy != userID, loadState == .loaded {
                    let who = memberByUser(v.createdBy)?.displayName ?? "Kāds"
                    LocalNotifications.notifyNow(title: "Balsojums par vakariņām", body: "\(who) sāka balsojumu. Nobalso!", url: "virtuve://vote/\(v.id)")
                }
                if let v { votedRecipeIDs.formUnion(v.recipeIds) }
                activeVote = v
            case .taste:
                var t = try await backend.getActiveTasteTest(hh)
                if Day.isOlder(t?.createdAt, thanHours: 24) { t = nil }
                guard current() else { return }
                if let t, t.id != activeTaste?.id, t.createdBy != userID, loadState == .loaded {
                    LocalNotifications.notifyNow(title: "Garšas tests", body: "\(t.createdByName) sāka testu. Tava kārta atbildēt!", url: "virtuve://taste/\(t.id)")
                }
                activeTaste = t
            case .members:
                let h = try await backend.getHousehold(hh)
                let all = (try? await backend.getMyHouseholds()) ?? households
                guard current() else { return }
                household = h
                households = all
            }
        } catch {
            guard hh == householdID else { return }
            if loadState == .loading { loadState = .failed }
            if kind == .members { await handleLostAccess(error, household: hh) }
        }
    }

    private struct Read { let kind: ChangeKind, number: Int, writes: Int }

    private func beginRead(_ kind: ChangeKind) -> Read {
        readCount[kind, default: 0] += 1
        return Read(kind: kind, number: readCount[kind, default: 0], writes: writeCount[kind, default: 0])
    }

    /// May this answer be shown? Not when something was written here since the read began (the write
    /// reloads the slice itself when it is done), and not when a later read has already been shown.
    private func accept(_ r: Read) -> Bool {
        guard r.writes == writeCount[r.kind, default: 0], writing[r.kind, default: 0] == 0,
              r.number > shownRead[r.kind, default: 0] else { return false }
        shownRead[r.kind] = r.number
        return true
    }

    func reloadHistory() async {
        guard let hh = householdID else { return }
        if let h = try? await backend.getHistory(hh), hh == householdID { history = h }
    }

    func reloadSaved() async {
        guard let hh = householdID else { return }
        if let s = try? await backend.getRecipes(hh, filter: "saved"), hh == householdID, savedTaps.isEmpty {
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

    /// An optimistic change of one slice: the caller has already updated the screen. On failure
    /// `revert` puts it back (offline there is no reload to do it) and the error toast offers a retry.
    /// `order`: taps on the same thing reach the server in the order they were made.
    /// `settled` hears the outcome before anything is reloaded.
    @discardableResult
    private func mutate(_ kind: ChangeKind, order: String? = nil, revert: @escaping () -> Void = {},
                        settled: @escaping (Bool) -> Void = { _ in }, _ work: @escaping () async throws -> Void) async -> Bool {
        beginWrite(kind)
        var ok = true
        func run() async {
            do { try await work() } catch {
                ok = false
                revert()
                if case .server("not_found")? = error as? BackendError {
                    failToast()   // someone else already removed it: trying again can't help
                } else {
                    failToast { Task { await self.mutate(kind, order: order, work) } }
                }
            }
            settled(ok)
        }
        if let order { await inOrder(order, run) } else { await run() }
        await endWrite(kind)
        return ok
    }

    private func beginWrite(_ kind: ChangeKind) {
        writing[kind, default: 0] += 1
        writeCount[kind, default: 0] += 1
    }

    private func endWrite(_ kind: ChangeKind) async {
        writing[kind, default: 1] -= 1
        await reload(kind)
    }

    /// Quick taps on the same thing (tick, untick) while the first is still being sent. Each one used
    /// to put back what it found on screen; when all failed, the last put back an unsaved state.
    /// Remembers what the server is known to have, and gives it back once the last tap has failed.
    private struct Taps<Value> {
        private var open: [String: (saved: Value, count: Int)] = [:]
        var isEmpty: Bool { open.isEmpty }
        mutating func begin(_ id: String, saved: Value) {
            open[id] = (open[id]?.saved ?? saved, (open[id]?.count ?? 0) + 1)
        }
        /// `now` = what this tap wrote. Returns the state to show when the last tap failed.
        mutating func end(_ id: String, ok: Bool, now: Value) -> Value? {
            guard var o = open[id] else { return nil }
            if ok { o.saved = now }
            o.count -= 1
            open[id] = o.count > 0 ? o : nil
            return o.count == 0 && !ok ? o.saved : nil
        }
    }

    /// Runs `work` after every earlier piece of work with the same key.
    private func inOrder(_ key: String, _ work: @escaping () async -> Void) async {
        let before = queues[key]
        let task = Task { await before?.value; await work() }
        queues[key] = task
        await task.value
    }

    // MARK: - Intents: session & profile

    func signInWithApple(idToken: String, nonce: String?) async -> Bool {
        // From onboarding (00d): a returning Apple account may bring its households — keep the
        // cover up until one is selected instead of flashing an empty tab.
        let fromOnboarding = needsOnboarding
        if fromOnboarding { finishingOnboarding = true }
        defer { if fromOnboarding { finishingOnboarding = false } }
        do {
            session = try await backend.signInWithApple(idToken: idToken, nonce: nonce)
            profile = try? await backend.getMyProfile()
            await loadHouseholds()
            return true
        } catch { failToast("Neizdevās pierakstīties."); return false }
    }

    func signOut() async {
        session = try? await backend.signOut()
        clearHousehold(); households = []
        // Signed out but no new session (offline): the retry screen, not a dead "create a home" one.
        guard session != nil else { profile = nil; phase = .offline; return }
        profile = try? await backend.getMyProfile()
        await loadHouseholds()
    }

    func deleteAccount() async -> Bool {
        do {
            await handOverHouseholds()
            try await backend.deleteMe()
        } catch { failToast(); return false }
        clearHousehold(); households = []
        await wipeDevice()
        session = try? await backend.bootstrapSession()
        if session == nil { phase = .offline }
        profile = session == nil ? nil : try? await backend.getMyProfile()
        return true
    }

    /// Deleting an account does not pass the admin role on (leaving does), so a home whose only
    /// admin deletes their account could never change its settings or invite code again.
    private func handOverHouseholds() async {
        for h in (try? await backend.getMyHouseholds()) ?? households where h.myRole == .admin {
            let others = h.members.filter { $0.userId != nil && $0.userId != userID }
            guard let heir = others.first, !others.contains(where: { $0.role == .admin }) else { continue }
            _ = try? await backend.updateMember(heir.id, patch: MemberPatch(role: .admin))
        }
    }

    /// "Visi tavi dati tiks dzēsti" includes what this phone remembers.
    private func wipeDevice() async {
        _ = await LocalNotifications.setGameReminder(false)
        TonightGameStore.shared.reset()
        onboarded = false
        startTasksDone = []
        householdLoadFailed = false
        recipeCache = [:]
        for key in ["virtuve.activeHousehold", "virtuve.tonight.source"] { UserDefaults.standard.removeObject(forKey: key) }
    }

    /// Profile name + my member row in every household (set_display_name only touches the
    /// profile; members see `household_members.display_name` in votes and on Mēs).
    func setDisplayName(_ name: String) async {
        let clean = name.trimmed
        guard !clean.isEmpty else { return }
        await perform {
            self.profile = try await self.backend.setDisplayName(clean)
            var all = self.households
            if let h = self.household, !all.contains(where: { $0.id == h.id }) { all.append(h) }
            for h in all {
                if let mine = h.members.first(where: { $0.userId != nil && $0.userId == self.userID }), mine.displayName != clean {
                    _ = try? await self.backend.updateMember(mine.id, patch: MemberPatch(displayName: clean))
                }
            }
            await self.reload(.members)
        }
    }

    // MARK: - Intents: household

    /// Creates the household (onboarding 00d / 10g). Optional settings + diet/never prefs and
    /// my display name (saved to the profile first, so the new member row gets it, not "Es").
    func createHousehold(name: String, settings: HouseholdSettings? = nil, myPrefs: MemberPrefs? = nil, myName: String? = nil) async throws {
        let fromOnboarding = needsOnboarding
        if fromOnboarding { finishingOnboarding = true }
        defer { if fromOnboarding { finishingOnboarding = false } }
        let cleanName = Self.cleanDisplayName(myName)
        await saveProfileName(cleanName)
        var h = try await backend.createHousehold(name: name)
        // Settings are best effort: the household exists now, so never throw (a retry would create a second one).
        if let settings, let updated = try? await backend.updateHousehold(h.id, name: nil, settings: settings) { h = updated }
        if let me = h.members.first(where: { $0.userId == userID }) {
            let rename: String? = (cleanName != nil && cleanName != me.displayName) ? cleanName : nil
            if myPrefs != nil || rename != nil {
                _ = try? await backend.updateMember(me.id, patch: MemberPatch(displayName: rename, prefs: myPrefs))
            }
        }
        onboarded = true
        await loadHouseholds(prefer: h.id)
    }

    func joinHousehold(code: String, myName: String? = nil) async throws {
        let fromOnboarding = needsOnboarding
        if fromOnboarding { finishingOnboarding = true }
        defer { if fromOnboarding { finishingOnboarding = false } }
        let cleanName = Self.cleanDisplayName(myName)
        await saveProfileName(cleanName)
        let h = try await backend.joinHousehold(code: code.uppercased())
        if let cleanName, let me = h.members.first(where: { $0.userId == userID }), me.displayName != cleanName {
            _ = try? await backend.updateMember(me.id, patch: MemberPatch(displayName: cleanName))
        }
        onboarded = true
        await loadHouseholds(prefer: h.id)
    }

    /// Trimmed, ≤ 40 chars (set_display_name limit), nil when empty.
    private static func cleanDisplayName(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let t = String(raw.trimmed.prefix(40)).trimmed
        return t.isEmpty ? nil : t
    }

    /// Best effort: the household call that follows must not fail because of the name.
    private func saveProfileName(_ name: String?) async {
        guard let name, name != profile?.displayName else { return }
        if let p = try? await backend.setDisplayName(name) { profile = p }
    }

    /// `settings` is the full edited copy. Only what the user changed is written: the rest is read
    /// fresh, so two admins editing different settings don't undo each other.
    func updateHousehold(name: String? = nil, settings: HouseholdSettings? = nil) async {
        guard let hh = householdID, let before = household else { return }
        householdEdits.begin(hh, saved: before)
        beginWrite(.members)   // a slow answer from before this edit must not put the old settings back on screen
        if let settings { household?.settings = settings }
        if let name { household?.name = name }
        let edited = household ?? before
        await inOrder("settings") {
            var failed = false
            await self.perform {
                do {
                    var merged = settings
                    if let mine = settings {
                        merged = mine.merged(base: before.settings, theirs: try await self.backend.getHousehold(hh).settings)
                    }
                    let saved = try await self.backend.updateHousehold(hh, name: name, settings: merged)
                    if self.householdID == hh, self.writing[.members, default: 0] <= 1 { self.household = saved }
                } catch { failed = true; throw error }
            }
            if let saved = self.householdEdits.end(hh, ok: !failed, now: edited), self.householdID == hh {
                self.household?.settings = saved.settings
                self.household?.name = saved.name
            }
        }
        await endWrite(.members)
    }

    func leaveHousehold() async -> Bool {
        guard let hh = householdID else { return false }
        let ok = await perform { try await self.backend.leaveHousehold(hh) }
        if ok {
            households.removeAll { $0.id == hh }
            clearHousehold()
            await loadHouseholds()
        }
        return ok
    }

    func rotateInvite() async -> String? {
        guard let hh = householdID else { return nil }
        guard let code = try? await backend.rotateInvite(hh) else { failToast(); return nil }
        household?.inviteCode = code
        return code
    }

    /// `prefsFrom`: the preferences the edit started from. The server only takes the whole set, so what
    /// is stored now is read right before writing: an allergy someone else added a moment ago stays,
    /// also when this phone has not heard of it yet.
    func updateMember(_ id: String, _ patch: MemberPatch, prefsFrom base: MemberPrefs? = nil) async -> Bool {
        let hh = householdID
        let ok = await perform {
            var patch = patch
            if let mine = patch.prefs, let base, let hh,
               let now = try await self.backend.getHousehold(hh).members.first(where: { $0.id == id }) {
                patch.prefs = mine.merged(base: base, theirs: now.prefs)
            }
            _ = try await self.backend.updateMember(id, patch: patch)
        }
        // Renaming myself: keep the profile in step (new households copy the profile name).
        if ok, let name = Self.cleanDisplayName(patch.displayName), let m = member(id), m.userId != nil, m.userId == userID {
            await saveProfileName(name)
        }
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
        let before = attendance.filter { $0.memberId == member.id }
        func show(_ rows: [Attendance]) {
            attendance.removeAll { $0.memberId == member.id }
            attendance += rows
        }
        let mine = [Attendance(memberId: member.id, memberName: member.displayName, date: Day.todayISO, status: home ? .home : .away)]
        homeTaps.begin(member.id, saved: before)
        show(mine)
        await mutate(.attendance, order: "home-\(member.id)", settled: { ok in
            if let saved = self.homeTaps.end(member.id, ok: ok, now: mine) { show(saved) }
        }) {
            try await self.backend.setAttendance(hh, date: Day.todayISO, status: home ? .home : .away, member: member.id)
        }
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
        let ok = await mutate(.inventory, revert: { self.inventory.append(item) }) {
            // Already used up by someone else: the result is what we wanted.
            do { try await self.backend.markUsed(item.id, amount: "all") } catch BackendError.server("not_found") {}
        }
        if ok { toast("\(item.name) izlietots", undo: { Task { await self.restore(item) } }) }
    }

    /// "Daļa izlietota": keeps the item with a new amount text (or "Mazliet").
    func usePart(_ item: InventoryItem, remaining: String?) async {
        let text = remaining?.trimmed.isEmpty == false ? remaining!.trimmed : "Mazliet"
        _ = await updateFood(item.id, InventoryPatch(qtyText: .some(text)))
    }

    func deleteFood(_ item: InventoryItem) async {
        inventory.removeAll { $0.id == item.id }
        let ok = await mutate(.inventory, revert: { self.inventory.append(item) }) { try await self.backend.removeInventoryItem(item.id) }
        if ok { toast("\(item.name) dzēsts", undo: { Task { await self.restore(item) } }) }
    }

    private func restore(_ item: InventoryItem) async {
        _ = await addFood([InventoryDraft(name: item.name, category: item.category, location: item.location,
                                          qtyText: item.qtyText, expiresOn: item.expiresOn)])
    }

    /// Adds / removes "Vienmēr mājās" names. The server only takes the whole list, so it is read
    /// again right before writing: someone else's additions survive.
    func changeStaples(add: [String] = [], remove: [String] = []) async {
        guard let hh = householdID else { return }
        beginWrite(.inventory)
        await inOrder("staples") {
            await self.perform {
                var names = try await self.backend.getInventory(hh).filter(\.isStaple).map(\.name)
                names.removeAll { n in remove.contains { $0.folded == n.folded } }
                for n in add where !names.contains(where: { $0.folded == n.folded }) { names.append(n) }
                _ = try await self.backend.setStaples(hh, names: names)
            }
        }
        await endWrite(.inventory)
    }

    // MARK: - Intents: shopping

    /// Composer row: parses "2 l piens", guesses the category.
    func addShopping(_ input: String) async {
        guard let hh = householdID, !input.trimmed.isEmpty else { return }
        let p = ShoppingParse.parse(input)
        let draft = ShoppingDraft(name: p.name, category: ShoppingParse.category(for: p.name), qtyText: p.qty)
        let tmp = "tmp-\(UUID())"
        shopping.append(ShoppingItem(id: tmp, householdId: hh, name: draft.name, category: draft.category, qtyText: draft.qtyText))
        await mutate(.shopping, revert: { self.shopping.removeAll { $0.id == tmp } }) {
            _ = try await self.backend.addShoppingItems(hh, [draft])
        }
    }

    func updateShopping(_ item: ShoppingItem, _ patch: ShoppingPatch) async {
        let before = shopping.first { $0.id == item.id } ?? item
        shoppingTaps.begin(item.id, saved: before)
        if let i = shopping.firstIndex(where: { $0.id == item.id }) {
            if let s = patch.status { shopping[i].status = s }
            if let c = patch.claim { shopping[i].status = c ? .claimed : .todo; shopping[i].claimedBy = c ? userID : nil }
        }
        let mine = shopping.first { $0.id == item.id } ?? before
        await mutate(.shopping, order: "item-\(item.id)", settled: { ok in
            if let saved = self.shoppingTaps.end(item.id, ok: ok, now: mine),
               let i = self.shopping.firstIndex(where: { $0.id == item.id }) { self.shopping[i] = saved }
        }) { _ = try await self.backend.updateShoppingItem(item.id, patch) }
    }

    func toggleBought(_ item: ShoppingItem) async {
        await updateShopping(item, ShoppingPatch(status: item.isBought ? .todo : .bought))
    }

    /// The RPC can't change a category: add a copy under the new one, give it the old one's state,
    /// then remove the old row (in this order, so a lost connection never loses the item).
    func changeCategory(_ item: ShoppingItem, to category: FoodCategory) async {
        guard let hh = householdID, category != item.category else { return }
        beginWrite(.shopping)
        do {
            let known = Set(shopping.map(\.id))
            let list = try await backend.addShoppingItems(hh, [ShoppingDraft(name: item.name, category: category, qtyText: item.qtyText, fromRecipeId: item.fromRecipeId)])
            if let copy = list.last(where: { !known.contains($0.id) && $0.name == item.name && $0.category == category }) {
                if item.status == .claimed, item.claimedBy == userID {
                    _ = try await backend.updateShoppingItem(copy.id, ShoppingPatch(claim: true))
                } else if item.isBought || item.status == .unavailable {
                    _ = try await backend.updateShoppingItem(copy.id, ShoppingPatch(status: item.status))
                }
            }
            try await backend.removeShoppingItem(item.id)
        } catch { failToast() }
        await endWrite(.shopping)
    }

    func deleteShopping(_ item: ShoppingItem) async {
        guard let hh = householdID else { return }
        shopping.removeAll { $0.id == item.id }
        let ok = await mutate(.shopping, revert: { self.shopping.append(item) }) { try await self.backend.removeShoppingItem(item.id) }
        if ok {
            toast("\(item.name) dzēsts", undo: {
                Task { await self.mutate(.shopping) { _ = try await self.backend.addShoppingItems(hh, [ShoppingDraft(name: item.name, category: item.category, qtyText: item.qtyText)]) } }
            })
        }
    }

    /// Adds the ingredients the recipe screen shows under "Jāpērk". Worked out here, not by the
    /// add_missing_from_recipe RPC: library recipes carry no `missing` list on the server, so the
    /// RPC added nothing for them (every AI idea is a library recipe).
    @discardableResult
    func addMissingToShopping(_ recipe: Recipe) async -> Bool {
        guard let hh = householdID else { return false }
        do {
            let full = recipe.isComplete ? recipe : try await self.recipe(recipe.id)
            var listed = Set(try await backend.getShoppingList(hh).filter { !$0.isBought }.map { $0.name.folded })
            var drafts: [ShoppingDraft] = []
            for ing in DinnerRecipeMath.split(full, haveNames: haveNames).missing {
                let name = String(ing.name.trimmed.capitalizedFirst.prefix(80)).trimmed
                guard !name.isEmpty, listed.insert(name.folded).inserted else { continue }
                let guess = ShoppingParse.category(for: name)
                let category = guess == .other ? (ing.category.flatMap(FoodCategory.init(rawValue:)) ?? .other) : guess
                drafts.append(ShoppingDraft(name: name, category: category, qtyText: ing.qty.trimmed.isEmpty ? nil : ing.qty.trimmed, fromRecipeId: full.id))
            }
            guard !drafts.isEmpty else {
                toast("Viss jau ir pirkumu sarakstā")
                await reload(.shopping)
                return true
            }
            let before = Set(shopping.map(\.id))
            let names = Set(drafts.map(\.name))
            // The server answers with the WHOLE list; ours are the new rows from this recipe.
            let new = try await backend.addShoppingItems(hh, drafts)
                .filter { !before.contains($0.id) && $0.fromRecipeId == full.id && names.contains($0.name) }
            await reload(.shopping)
            let n = drafts.count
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

    /// "Uz virtuvi". Done client-side because the stock_bought RPC puts everything in the fridge:
    /// here each item goes to its category's place (bread, salt → Pieliekamais, frozen →
    /// Saldētava) and an "other" category is re-guessed from the name first. Works from a fresh
    /// list and removes exactly the rows it moved, so what someone else ticks meanwhile stays.
    func stockBought() async {
        guard let hh = householdID, !stocking else { return }   // second tap while the first is in flight
        stocking = true
        beginWrite(.shopping)
        defer { stocking = false }
        do {
            let bought = try await backend.getShoppingList(hh).filter(\.isBought)
            if !bought.isEmpty {
                let drafts: [InventoryDraft] = bought.map { item in
                    let category = item.category == .other ? ShoppingParse.category(for: item.name) : item.category
                    return InventoryDraft(name: item.name, category: category, location: category.defaultLocation,
                                          qtyText: item.qtyText, source: "shopping")
                }
                _ = try await backend.addInventoryItems(hh, drafts)
                // The food is in the kitchen now; only the list cleanup can still fail (its retry only clears).
                let ids = Set(bought.map(\.id)), n = bought.count
                shopping.removeAll { ids.contains($0.id) }
                let cleared = await perform { for id in ids { try await self.backend.removeShoppingItem(id) } }
                if cleared { toast("\(n) \(Plural.lv(n, "produkts pārvietots", "produkti pārvietoti")) uz virtuvi") }
            }
        } catch {
            failToast { Task { await self.stockBought() } }
        }
        await endWrite(.shopping)
        await reload(.inventory)
    }

    func clearBought() async {
        guard let hh = householdID else { return }
        let bought = shopping.filter(\.isBought)
        shopping.removeAll(where: \.isBought)
        let ok = await mutate(.shopping, revert: { self.shopping += bought }) { try await self.backend.clearBought(hh) }
        guard ok else { return }
        toast("Nopirktais notīrīts", undo: {
            Task {
                await self.mutate(.shopping) {
                    // add_shopping_items answers with the whole list: tick only the rows put back.
                    let known = Set(try await self.backend.getShoppingList(hh).map(\.id))
                    let names = Set(bought.map(\.name))
                    let drafts = bought.map { ShoppingDraft(name: $0.name, category: $0.category, qtyText: $0.qtyText) }
                    for it in try await self.backend.addShoppingItems(hh, drafts) where !known.contains(it.id) && names.contains(it.name) {
                        _ = try? await self.backend.updateShoppingItem(it.id, ShoppingPatch(status: .bought))
                    }
                }
            }
        })
    }

    // MARK: - Intents: recipes

    func toggleSaved(_ recipe: Recipe) async {
        let on = !isSaved(recipe.id)
        func show(_ on: Bool) { if on { savedIDs.insert(recipe.id) } else { savedIDs.remove(recipe.id) } }
        savedTaps.begin(recipe.id, saved: !on)
        show(on)
        await inOrder("save-\(recipe.id)") {
            let ok = await self.perform { try await self.backend.saveRecipe(recipe.id, saved: on); await self.reloadSaved() }
            if let saved = self.savedTaps.end(recipe.id, ok: ok, now: on) { show(saved) }
        }
        await reloadSaved()
    }

    /// Cook finish (05d): rating + feedback, optionally mark the used kitchen items.
    /// On failure the error toast's "Mēģināt" calls `retry` (the screen's own save, so a
    /// retry that succeeds also closes the screen); the caller keeps the user's choices.
    func finishCooking(_ recipe: Recipe, rating: MealRating, feedback: [String], notes: String?, markUsedItemIDs: [String],
                       retry: (() -> Void)? = nil) async -> Bool {
        var ok = true
        do {
            try await backend.rateMeal(recipe.id, rating: rating, feedback: feedback, notes: notes, household: householdID)
            for id in markUsedItemIDs { try? await backend.markUsed(id, amount: "all") }
        } catch {
            ok = false
            failToast("Vērtējums netika saglabāts. Pamēģini vēlreiz.", retry: retry)
        }
        if ok { toast("Saglabāts") }
        await reloadHistory(); await reload(.inventory)
        // Šovakar switches to "Pagatavots!" from today's history entry. The server stamps
        // cooked_on with its own (UTC) date, so make sure today's entry exists locally.
        if ok, !history.contains(where: { $0.recipeId == recipe.id && $0.cookedOn.hasPrefix(Day.todayISO) }) {
            history.insert(MealHistoryEntry(id: "local-\(UUID().uuidString)", recipeId: recipe.id, recipeTitle: recipe.title,
                                            cookedOn: Day.todayISO, rating: rating, feedback: feedback), at: 0)
        }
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

    /// "Gatavot šovakar" / vote / quiz result → tonight's dish. `source` feeds the 01c tag
    /// (device-local); nil = a recipe from a vote → .vote, otherwise the Idejas composer → .ideas.
    func setTonightDish(_ recipe: Recipe, source: TonightDishSource? = nil) async {
        TonightDishSource.remember(source ?? (votedRecipeIDs.contains(recipe.id) ? .vote : .ideas), recipeID: recipe.id)
        await setPlan(Day.todayISO, .recipe(recipe.id))
    }

    /// AI plans `days` of the EMPTY days in today…+6. Days already decided (a dish, "ēdam ārpus
    /// mājas", "negatavojam") are never sent and the server skips them too. As a belt-and-braces
    /// guard (older server), any decided day that changed is put back afterwards.
    func planWeek(days: Int) async -> Int? {
        guard let hh = householdID else { return nil }
        await reload(.plan)
        if !recheckDays.isEmpty {
            do { _ = try await dropBlockedDishes(on: recheckDays, household: hh); recheckDays = [] } catch {
                failToast("Neizdevās saplānot. Pamēģini vēlreiz.") { Task { _ = await self.planWeek(days: days) } }
                return nil
            }
        }
        let window = (0..<7).map { Day.isoPlus($0) }
        func isChosen(_ e: PlanEntry?) -> Bool { e.map { $0.hasRecipe || $0.status == .eating_out || $0.status == .not_cooking } ?? false }
        let before = Dictionary(uniqueKeysWithValues: window.map { ($0, planEntry($0)) })
        let targets = Array(window.filter { !isChosen(before[$0] ?? nil) }.prefix(days))
        guard !targets.isEmpty else { return 0 }
        recheckDays = targets
        do {
            // Days emptied by the allergy check get another try.
            for attempt in 0..<3 {
                let empty = targets.filter { planEntry($0)?.hasRecipe != true }
                guard !empty.isEmpty else { break }
                do { _ = try await backend.aiPlanWeek(hh, dates: empty) } catch { if attempt == 0 { throw error } else { break } }
                await reload(.plan)
                guard try await dropBlockedDishes(on: empty, household: hh) else { break }
            }
            recheckDays = []
            for iso in window {
                guard let old = before[iso] ?? nil, isChosen(old) else { continue }
                let now = planEntry(iso)
                if now?.recipeId == old.recipeId && now?.status == old.status { continue }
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

    /// The server compares allergies by exact word form ("olas" misses "ola", "piens" misses cheese), so
    /// check the AI's picks here too and empty a day whose dish someone at home must not eat, or whose
    /// ingredients can't be read. Throws when a day could not be emptied. True = something was dropped.
    private func dropBlockedDishes(on days: [String], household hh: String) async throws -> Bool {
        var rules = dinnerRules
        rules.veg = false   // leaving out meat stays the server's job
        guard !rules.isEmpty else { return false }
        let check = DeckFilter.Checker(rules)
        var dropped = false
        for iso in days {
            guard let id = planEntry(iso)?.recipeId else { continue }
            if let r = try? await recipe(id), check.allows(r) { continue }
            for attempt in 0..<3 {
                do { _ = try await backend.setPlanEntry(hh, date: iso, patch: .clear); break } catch {
                    if attempt == 2 { throw error }
                    try? await Task.sleep(nanoseconds: 700_000_000)
                }
            }
            dropped = true
        }
        if dropped { await reload(.plan) }
        return dropped
    }

    func addWish(_ text: String) async {
        guard let hh = householdID, !text.trimmed.isEmpty else { return }
        await perform { _ = try await self.backend.addRequest(hh, text: text.trimmed) }
        await reload(.requests)
    }
    func removeWish(_ id: String) async {
        let before = requests
        requests.removeAll { $0.id == id }
        await mutate(.requests, revert: { self.requests = before }) { try await self.backend.removeRequest(id) }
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
        // Same second look at allergies / "neēd nekad" as in `dropBlockedDishes`.
        let eaters = members.filter { query.eaters.contains($0.id) }
        var rules = eaters.isEmpty ? dinnerRules : DeckFilter.rules(for: eaters, everyone: true)
        rules.veg = false
        let check = DeckFilter.Checker(rules)
        let began = Date()
        var out: [Recipe] = []
        // Some of the three may be blocked: ask again for the rest, but not until the screen gives up.
        for attempt in 0..<3 where out.count < 3 && (attempt == 0 || !rules.isEmpty && Date().timeIntervalSince(began) < 20) {
            do {
                for r in try await backend.aiRecipes(hh, query: query) where check.allows(r) && !out.contains(where: { $0.id == r.id }) { out.append(r) }
            } catch { if out.isEmpty { throw error } }
        }
        cache(out)
        return Array(out.prefix(3))
    }

    /// The server's allergy check is weaker than ours: a taste-test dinner someone here must not eat
    /// is not shown and not planned.
    func isBlocked(_ t: TasteTest) -> Bool {
        guard t.isRevealed, t.resultRecipeId != nil else { return false }
        var rules = dinnerRules
        rules.veg = false
        guard !rules.isEmpty else { return false }
        guard let r = t.resultRecipe, r.isComplete || !r.ingredients.isEmpty else { return true }   // can't check = not safe
        return !DeckFilter.allows(r, rules)
    }

    /// Asks for the taste-test dinner until it is one everybody may eat (each call picks again).
    func tasteResult(_ id: String) async throws -> TasteTest {
        for _ in 0..<5 {
            let t = try await backend.aiTasteResult(id)
            if !isBlocked(t) { return t }
        }
        throw BackendError.server("no_safe_dinner")
    }

    func startVote(_ recipes: [Recipe]) async throws -> VoteSession {
        guard let hh = householdID else { throw BackendError.noHousehold }
        let v = try await backend.startVote(hh, recipeIDs: recipes.map(\.id))
        votedRecipeIDs.formUnion(v.recipeIds)
        activeVote = v
        LocalNotifications.requestPermissionIfNeeded()
        return v
    }
}
