//  DemoBackend.swift — in-memory Backend with the demo household "Bērziņu ģimene"
//  (Anna = me, Jānis, child Līva). Used by UI tests / screenshots (`-demo <scenario>`)
//  and SwiftUI previews. Recipes come from Resources/DemoRecipes.json (64 real library
//  rows). AI calls answer after a short delay with plausible results.
//
//  Scenarios: default · live (vote + taste test running) · decided (tonight's dish set) ·
//  newhouse (just me, empty kitchen) · nohouse (left household) · onboarding (first launch)

import Foundation

enum DemoScenario: String {
    case `default`, live, decided, newhouse, nohouse, onboarding
}

actor DemoBackend: Backend {
    nonisolated let scenario: DemoScenario
    /// AI latency (UI tests set 0.3 s to stay fast).
    private let delay: Double

    static let me = "u-anna"
    private var households: [Household] = []
    private var inventory: [InventoryItem] = []
    private var shopping: [ShoppingItem] = []
    private var shoppers: [Shopper] = []
    private var plan: [String: PlanEntry] = [:]
    private var attendance: [String: AttendanceStatus] = [:]   // memberID → today
    private var history: [MealHistoryEntry] = []
    private var saved: Set<String> = []
    private var library: [Recipe] = []
    private var extraRecipes: [String: Recipe] = [:]
    private var vote: VoteSession?
    private var taste: TasteTest?
    private var requests: [MealRequest] = []
    private var profile = Profile(id: DemoBackend.me, displayName: "Anna")
    private var linked = false
    private var counter = 0
    private var listeners: [UUID: AsyncStream<ChangeKind>.Continuation] = [:]
    /// Unit tests: every call that goes through `online()` fails as if there were no internet.
    private var offline = false
    func setOffline(_ on: Bool) { offline = on }
    private func online() throws { if offline { throw BackendError.offline } }
    /// Unit tests: seconds the next reads take. The answer is made first and then travels slowly.
    private var lags: [Double] = []
    func setReadLags(_ s: [Double]) { lags = s }
    private func travel() async { if !lags.isEmpty { try? await Task.sleep(nanoseconds: UInt64(lags.removeFirst() * 1_000_000_000)) } }
    private var tasteAsked = 0
    func addHousehold(_ h: Household) { households.append(h) }

    init(scenario: DemoScenario = .default, delay: Double = 1.2) {
        self.scenario = scenario
        self.delay = delay
        let lib = Self.loadLibrary()
        let built = Self.build(scenario, library: lib)
        library = lib
        households = built.households
        inventory = built.inventory
        shopping = built.shopping
        plan = built.plan
        attendance = built.attendance
        history = built.history
        saved = built.saved
        vote = built.vote
        taste = built.taste
        shoppers = built.shoppers
        requests = built.requests
    }

    // MARK: data

    static func loadLibrary() -> [Recipe] {
        guard let url = Bundle.main.url(forResource: "DemoRecipes", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let list = try? JSON.decoder.decode(Lossy<Recipe>.self, from: data) else { return [] }
        return list.values
    }

    private struct Built {
        var households: [Household] = []; var inventory: [InventoryItem] = []; var shopping: [ShoppingItem] = []
        var plan: [String: PlanEntry] = [:]; var attendance: [String: AttendanceStatus] = [:]
        var history: [MealHistoryEntry] = []; var saved: Set<String> = []; var vote: VoteSession?; var taste: TasteTest?
        var shoppers: [Shopper] = []; var requests: [MealRequest] = []
    }

    private static func build(_ s: DemoScenario, library lib: [Recipe]) -> Built {
        var b = Built()
        if s == .nohouse || s == .onboarding { return b }
        let hh = "h-berzini"
        var anna = Member(id: "m-anna", householdId: hh, userId: me, role: .admin, displayName: "Anna", portion: .normal)
        anna.prefs.likes = ["itāļu virtuve", "pasta", "zivis"]; anna.prefs.dislikes = ["sēnes"]
        var janis = Member(id: "m-janis", householdId: hh, userId: "u-janis", role: .member, displayName: "Jānis", portion: .large)
        janis.prefs.likes = ["gaļa", "kartupeļi"]; janis.prefs.dislikes = ["burkāni"]
        var liva = Member(id: "m-liva", householdId: hh, userId: nil, role: .child, displayName: "Līva", portion: .small)
        liva.prefs.allergies = ["rieksti"]; liva.prefs.likes = ["pankūkas"]
        var settings = HouseholdSettings()
        settings.setSelectedPriorities([.fast, .tasty])
        settings.equipment = ["stove", "oven", "microwave", "air_fryer"]
        let members = s == .newhouse ? [anna] : [anna, janis, liva]
        b.households = [Household(id: hh, name: s == .newhouse ? "Mūsu mājas" : "Bērziņu ģimene", inviteCode: "K7M2QX",
                                  settings: settings, createdBy: me, members: members, myRole: .admin)]
        if s == .newhouse { b.attendance = ["m-anna": .home]; return b }

        func item(_ id: String, _ n: String, _ c: FoodCategory, _ l: StorageLocation, _ q: String?, _ d: Int?) -> InventoryItem {
            InventoryItem(id: id, householdId: hh, name: n, category: c, location: l, qtyText: q, expiresOn: d.map { Day.isoPlus($0) })
        }
        b.inventory = [
            item("i1", "Spināti", .produce, .fridge, "1 paka", 0), item("i2", "Tomāti", .produce, .fridge, "4 gab.", 0),
            item("i3", "Biezpiens", .dairy, .fridge, "200 g", 1), item("i4", "Jogurts", .dairy, .fridge, "2 gab.", 1),
            item("i5", "Vistas fileja", .meat, .fridge, "~600 g", 2), item("i6", "Olas", .dairy, .fridge, "10 gab.", 14),
            item("i7", "Siers", .dairy, .fridge, "~300 g", 12), item("i8", "Paprika", .produce, .fridge, "2 gab.", 6),
            item("i9", "Kefīrs", .dairy, .fridge, "1 l", 5), item("i10", "Kartupeļi", .produce, .pantry, "2 kg", nil),
            item("i11", "Pelmeņi", .frozen, .freezer, "1 paka", nil), item("i12", "Zaļie zirnīši", .frozen, .freezer, "400 g", nil),
            item("i13", "Lasis", .fish, .freezer, "2 gab.", nil), item("i14", "Makaroni", .pantry_dry, .pantry, "500 g", nil),
            item("i15", "Rīsi", .pantry_dry, .pantry, "1 kg", nil), item("i16", "Tomātu mērce", .condiments, .pantry, "1 burka", nil),
            item("s1", "Sāls", .condiments, .staple, nil, nil), item("s2", "Pipari", .condiments, .staple, nil, nil),
            item("s3", "Eļļa", .condiments, .staple, nil, nil), item("s4", "Milti", .pantry_dry, .staple, nil, nil),
            item("s5", "Cukurs", .pantry_dry, .staple, nil, nil), item("s6", "Sviests", .dairy, .staple, nil, nil),
        ]
        func shop(_ id: String, _ n: String, _ c: FoodCategory, _ q: String?, _ st: ShoppingStatus = .todo, by: String? = nil, name: String? = nil) -> ShoppingItem {
            ShoppingItem(id: id, householdId: hh, name: n, category: c, qtyText: q, status: st, claimedBy: by, claimedByName: name)
        }
        b.shopping = [
            shop("p1", "Piens", .dairy, "2 l"), shop("p2", "Krējums", .dairy, "200 g", .claimed, by: me, name: "Anna"),
            shop("p3", "Maize", .bakery, nil), shop("p4", "Citroni", .produce, "3 gab.", .claimed, by: "u-janis", name: "Jānis"),
            shop("p5", "Banāni", .produce, "1 ķekars"), shop("p6", "Gurķi", .produce, "2 gab."),
            shop("p7", "Malta gaļa", .meat, "500 g"), shop("p8", "Kafija", .drinks, nil, .unavailable),
            shop("p9", "Auzu pārslas", .pantry_dry, nil), shop("p10", "Ābolu sula", .drinks, "1 l", .bought),
            shop("p11", "Sviests", .dairy, nil, .bought),
        ]
        b.attendance = ["m-anna": .home, "m-janis": .home, "m-liva": .away]
        let r = lib.isEmpty ? [] : lib
        func rec(_ i: Int) -> Recipe? { r.isEmpty ? nil : r[i % r.count] }
        // This week's path: cooked days get a star (history), one day eating out.
        let wd = Day.calendar.component(.weekday, from: Day.now())          // 1 = Sun
        let daysSinceMonday = (wd + 5) % 7
        var hid = 0
        for back in stride(from: daysSinceMonday, through: 1, by: -1) {
            let iso = Day.isoPlus(-back)
            if back == 1 && daysSinceMonday >= 3 { b.plan[iso] = PlanEntry(planDate: iso, status: .eating_out); continue }
            if let x = rec(back * 7) {
                hid += 1
                b.history.append(MealHistoryEntry(id: "hist\(hid)", recipeId: x.id, recipeTitle: x.title, cookedOn: iso,
                                                  rating: [MealRating.love, .ok, .love][hid % 3]))
            }
        }
        for back in 8...20 where back % 2 == 0 {
            if let x = rec(back * 3) {
                hid += 1
                b.history.append(MealHistoryEntry(id: "hist\(hid)", recipeId: x.id, recipeTitle: x.title, cookedOn: Day.isoPlus(-back),
                                                  rating: [MealRating.love, .ok, .never, .love][hid % 4]))
            }
        }
        if let x = rec(11) { b.plan[Day.isoPlus(1)] = PlanEntry(planDate: Day.isoPlus(1), recipeId: x.id, recipeTitle: x.title) }
        b.plan[Day.isoPlus(3)] = PlanEntry(planDate: Day.isoPlus(3), status: .not_cooking)
        if s == .decided, let x = rec(36) { b.plan[Day.todayISO] = PlanEntry(planDate: Day.todayISO, recipeId: x.id, recipeTitle: x.title) }
        b.saved = Set([5, 14, 22, 37, 41].compactMap { rec($0)?.id })
        b.requests = [MealRequest(id: "w1", text: "lazanja", requesterName: "Jānis", userId: "u-janis")]

        if s == .live, r.count > 30 {
            let picks = [r[30], r[3], r[44]]
            b.vote = VoteSession(id: "v1", householdId: hh, createdBy: "u-janis", recipes: picks,
                                 votes: [VoteTally(voter: "u-janis", voterName: "Jānis", recipeId: picks[0].id, choice: .want),
                                         VoteTally(voter: "u-janis", voterName: "Jānis", recipeId: picks[1].id, choice: .ok),
                                         VoteTally(voter: "u-janis", voterName: "Jānis", recipeId: picks[2].id, choice: .no)])
            b.taste = TasteTest(id: "t1", householdId: hh, createdBy: "u-janis", createdByName: "Jānis",
                                questions: Array(tasteQuestions.prefix(8)),
                                answers: [TasteAnswerRow(voter: "u-janis", voterName: "Jānis", answers: [2, 1, 0, -1, 2, 1, -2, 0])])
            b.shoppers = [Shopper(userId: "u-janis", name: "Jānis", startedAt: nil)]
        }
        return b
    }

    static let tasteQuestions: [TasteQuestion] = [
        "Šovakar gribas kaut ko siltu un sātīgu.", "Būtu labi kaut kas ar daudz dārzeņu.", "Gribas kaut ko pikantu.",
        "Šodien negribas ilgi stāvēt pie plīts.", "Kaut kas krēmīgs tagad būtu īstais.", "Gribas gaļu.",
        "Gribas kaut ko vieglu un svaigu.", "Būtu labi kaut kas no krāsns.", "Gribas pastu vai nūdeles.",
        "Gribas kaut ko, ko var ēst ar rokām.", "Zivis šovakar izklausās labi.", "Gribas kaut ko pavisam jaunu.",
    ].map { TasteQuestion(text: $0, axis: nil) }

    // MARK: helpers

    private var hh: Household? { households.first }
    private func nextID(_ p: String) -> String { counter += 1; return "\(p)-\(counter)" }
    private func pause(_ factor: Double = 1) async { try? await Task.sleep(nanoseconds: UInt64(delay * factor * 1_000_000_000)) }
    private func emit(_ k: ChangeKind) { for c in listeners.values { c.yield(k) } }
    private func recipe(_ id: String) -> Recipe? { extraRecipes[id] ?? library.first { $0.id == id } }
    private var haveNames: Set<String> { Set(inventory.map { $0.name.folded }) }
    /// Recipe with have/missing marked against the demo kitchen.
    private func annotated(_ r: Recipe) -> Recipe {
        var x = r
        let split = RecipeInfo.split(r, haveNames: haveNames)
        x.ingredients = r.ingredients.map { i in var j = i; j.have = split.have.contains(i); return j }
        x.missing = split.missing
        return x
    }

    // MARK: auth & profile

    func bootstrapSession() async throws -> SessionInfo { SessionInfo(userID: Self.me, isAnonymous: !linked, isAppleLinked: linked) }
    func signInWithApple(idToken: String, nonce: String?) async throws -> SessionInfo {
        linked = true; return SessionInfo(userID: Self.me, isAnonymous: false, isAppleLinked: true)
    }
    func signOut() async throws -> SessionInfo { linked = false; return SessionInfo(userID: Self.me, isAnonymous: true, isAppleLinked: false) }
    func getMyProfile() async throws -> Profile { profile }
    func setDisplayName(_ name: String) async throws -> Profile {
        profile.displayName = name
        if var h = hh, let i = h.members.firstIndex(where: { $0.userId == Self.me }) { h.members[i].displayName = name; households[0] = h }
        return profile
    }
    /// Unit tests: who was an admin at the moment the account was deleted.
    private(set) var adminsWhenDeleted: Set<String> = []
    func deleteMe() async throws {
        adminsWhenDeleted = Set(households.flatMap(\.members).filter { $0.role == .admin }.map(\.id))
        households = []; inventory = []; shopping = []
    }

    // MARK: household

    func createHousehold(name: String) async throws -> Household {
        await pause(0.5)
        let id = nextID("h")
        let me = Member(id: nextID("m"), householdId: id, userId: Self.me, role: .admin, displayName: profile.displayName ?? "Es")
        let h = Household(id: id, name: name, inviteCode: "R4ND0M", members: [me], myRole: .admin)
        households.insert(h, at: 0)
        return h
    }
    func joinHousehold(code: String) async throws -> Household {
        await pause(0.5)
        guard code.uppercased() == "K7M2QX" else { throw BackendError.server("invite_invalid") }
        if let h = households.first(where: { $0.inviteCode == "K7M2QX" }) { return h }
        let built = Self.build(.default, library: library)
        households.insert(contentsOf: built.households, at: 0)
        inventory = built.inventory; shopping = built.shopping; plan = built.plan; history = built.history
        return built.households[0]
    }
    func getMyHouseholds() async throws -> [Household] { try online(); return households }
    func getHousehold(_ id: String) async throws -> Household {
        try online()
        guard let h = households.first(where: { $0.id == id }) else { throw BackendError.server("not_member") }
        await travel()
        return h
    }
    func updateHousehold(_ id: String, name: String?, settings: HouseholdSettings?) async throws -> Household {
        try online()
        guard let i = households.firstIndex(where: { $0.id == id }) else { throw BackendError.server("not_found") }
        if let name { households[i].name = name }
        if let settings { households[i].settings = settings }
        emit(.members)
        return households[i]
    }
    func leaveHousehold(_ id: String) async throws { households.removeAll { $0.id == id } }
    func rotateInvite(_ id: String) async throws -> String {
        let code = String("ABCDEFGHJKLMNPQRSTUVWXYZ23456789".shuffled().prefix(6))
        if let i = households.firstIndex(where: { $0.id == id }) { households[i].inviteCode = code }
        return code
    }
    func updateMember(_ memberID: String, patch: MemberPatch) async throws -> Member {
        guard var h = hh, let i = h.members.firstIndex(where: { $0.id == memberID }) else { throw BackendError.server("not_found") }
        if let v = patch.displayName { h.members[i].displayName = v }
        if let v = patch.portion { h.members[i].portion = v }
        if let v = patch.eatsByDefault { h.members[i].eatsByDefault = v }
        if let v = patch.prefs { h.members[i].prefs = v }
        if let v = patch.role { h.members[i].role = v }
        households[0] = h
        emit(.members)
        return h.members[i]
    }
    func addMember(household: String, name: String, role: MemberRole, portion: Portion) async throws -> Member {
        let m = Member(id: nextID("m"), householdId: household, userId: nil, role: role, displayName: name, portion: portion)
        if let i = households.firstIndex(where: { $0.id == household }) { households[i].members.append(m) }
        emit(.members)
        return m
    }
    func removeMember(_ memberID: String) async throws {
        if !households.isEmpty { households[0].members.removeAll { $0.id == memberID } }
        emit(.members)
    }

    // MARK: kitchen

    func getInventory(_ household: String) async throws -> [InventoryItem] {
        try online()
        let rows = inventory.sorted { FreshnessCalc.rank($0.status) < FreshnessCalc.rank($1.status) }
        await travel()
        return rows
    }
    func addInventoryItems(_ household: String, _ items: [InventoryDraft]) async throws -> [InventoryItem] {
        let new = items.map { d in
            InventoryItem(id: nextID("i"), householdId: household, name: d.name, category: d.category, location: d.location,
                          qtyText: d.qtyText, expiresOn: d.expiresOn)
        }
        inventory.append(contentsOf: new)
        emit(.inventory)
        return new
    }
    func updateInventoryItem(_ id: String, _ patch: InventoryPatch) async throws -> InventoryItem {
        guard let i = inventory.firstIndex(where: { $0.id == id }) else { throw BackendError.server("not_found") }
        if let v = patch.name { inventory[i].name = v }
        if let v = patch.category { inventory[i].category = v }
        if let v = patch.location { inventory[i].location = v }
        if let v = patch.qtyText { inventory[i].qtyText = v }
        if let v = patch.expiresOn { inventory[i].expiresOn = v }
        emit(.inventory)
        return inventory[i]
    }
    func removeInventoryItem(_ id: String) async throws { try online(); inventory.removeAll { $0.id == id }; emit(.inventory) }
    func setStaples(_ household: String, names: [String]) async throws -> [InventoryItem] {
        inventory.removeAll { $0.location == .staple }
        let staples = names.map { InventoryItem(id: nextID("s"), householdId: household, name: $0, category: ShoppingParse.category(for: $0), location: .staple) }
        inventory.append(contentsOf: staples)
        emit(.inventory)
        return staples
    }
    func markUsed(_ id: String, amount: String) async throws {
        try online()
        guard inventory.contains(where: { $0.id == id }) else { throw BackendError.server("not_found") }
        if amount == "all" { inventory.removeAll { $0.id == id } }
        else if let i = inventory.firstIndex(where: { $0.id == id }) { inventory[i].qtyText = "Mazliet" }
        emit(.inventory)
    }

    // MARK: recipes

    func getRecipe(_ id: String) async throws -> Recipe {
        guard let r = recipe(id) else { throw BackendError.server("not_found") }
        return annotated(r)
    }
    func getRecipes(_ household: String, filter: String) async throws -> [Recipe] {
        switch filter {
        case "saved", "favourites": return library.filter { saved.contains($0.id) } + extraRecipes.values.filter { saved.contains($0.id) }
        default: return history.compactMap { recipe($0.recipeId) }
        }
    }
    func getLibrary() async throws -> [Recipe] { library.map { var r = $0; r.steps = []; r.ingredients = []; return r } }
    func getGameDeck() async throws -> [Recipe] { library.map { var r = $0; r.steps = []; return r } }
    func saveRecipe(_ id: String, saved on: Bool) async throws { try online(); if on { saved.insert(id) } else { saved.remove(id) } }
    func rateMeal(_ recipeID: String, rating: MealRating, feedback: [String], notes: String?, household: String?) async throws {
        history.insert(MealHistoryEntry(id: nextID("hist"), recipeId: recipeID, recipeTitle: recipe(recipeID)?.title ?? "",
                                        cookedOn: Day.todayISO, rating: rating, feedback: feedback), at: 0)
    }
    func getHistory(_ household: String) async throws -> [MealHistoryEntry] { history.sorted { $0.cookedOn > $1.cookedOn } }

    // MARK: vote

    private var voters: [String] {
        (hh?.members ?? []).filter { $0.userId != nil && attendance[$0.id] != .away }.compactMap(\.userId)
    }
    func startVote(_ household: String, recipeIDs: [String]) async throws -> VoteSession {
        let v = VoteSession(id: nextID("v"), householdId: household, createdBy: Self.me, recipes: recipeIDs.compactMap { recipe($0) }.map(annotated))
        vote = v; emit(.vote)
        return v
    }
    func castVote(_ session: String, recipeID: String, choice: VoteChoice) async throws -> VoteSession {
        guard var v = vote, v.id == session else { throw BackendError.server("not_found") }
        v.votes.removeAll { $0.voter == Self.me && $0.recipeId == recipeID }
        v.votes.append(VoteTally(voter: Self.me, voterName: profile.displayName ?? "Anna", recipeId: recipeID, choice: choice))
        // Everyone who can vote said "want" to the same dish → matched.
        for r in v.recipes {
            let wants = Set(v.votes(for: r.id).filter { $0.choice == .want }.map(\.voter))
            if !voters.isEmpty && Set(voters).isSubset(of: wants) { v.status = "matched"; v.matchedRecipeId = r.id; setTonight(r) }
        }
        vote = v; emit(.vote)
        return v
    }
    private func setTonight(_ r: Recipe) { plan[Day.todayISO] = PlanEntry(planDate: Day.todayISO, recipeId: r.id, recipeTitle: r.title); emit(.plan) }
    func getVote(_ session: String) async throws -> VoteSession {
        guard let v = vote, v.id == session else { throw BackendError.server("not_found") }
        return v
    }
    func getActiveVote(_ household: String) async throws -> VoteSession? { vote?.isOpen == true ? vote : nil }
    func closeVote(_ session: String, recipeID: String?) async throws -> VoteSession {
        guard var v = vote, v.id == session else { throw BackendError.server("not_found") }
        v.status = "closed"; v.matchedRecipeId = recipeID ?? v.leaderID
        if let r = v.chosenRecipe { setTonight(r) }
        vote = v; emit(.vote)
        return v
    }

    // MARK: taste

    func aiTasteStart(_ household: String, slot: TasteSlot, questions: Int) async throws -> TasteTest {
        await pause()
        let qs = Array((Self.tasteQuestions + Self.tasteQuestions).prefix(max(5, min(20, questions))))
        let t = TasteTest(id: nextID("t"), householdId: household, createdBy: Self.me, createdByName: profile.displayName ?? "Anna",
                          slot: slot, questions: qs)
        taste = t; emit(.taste)
        return t
    }
    func submitTasteAnswers(_ test: String, answers: [Int]) async throws -> TasteTest {
        guard var t = taste, t.id == test else { throw BackendError.server("not_found") }
        t.answers.removeAll { $0.voter == Self.me }
        t.answers.append(TasteAnswerRow(voter: Self.me, voterName: profile.displayName ?? "Anna", answers: answers))
        taste = t; emit(.taste)
        return t
    }
    func getTasteTest(_ test: String) async throws -> TasteTest {
        guard let t = taste, t.id == test else { throw BackendError.server("not_found") }
        return t
    }
    func getActiveTasteTest(_ household: String) async throws -> TasteTest? { taste?.isRevealed == false ? taste : nil }
    func aiTasteResult(_ test: String) async throws -> TasteTest {
        await pause()
        guard var t = taste, t.id == test else { throw BackendError.server("not_found") }
        // Asked again, it picks another dish, like the real one.
        let r = library.count > 20 ? annotated(library[(20 + 7 * tasteAsked) % library.count]) : nil
        tasteAsked += 1
        t.status = "revealed"; t.resultRecipe = r; t.resultRecipeId = r?.id
        t.resultReason = "Visi gribēja kaut ko siltu un sātīgu, bet ne pārāk ilgi pie plīts. Šis ēdiens ir gatavs pusstundā, un lielākā daļa sastāvdaļu jau ir virtuvē."
        if let r, t.slot == .tonight { setTonight(r) }
        taste = t; emit(.taste)
        return t
    }

    // MARK: attendance / trips / requests

    func setAttendance(_ household: String, date: String, status: AttendanceStatus, member: String?) async throws {
        try online()
        let id = member ?? hh?.members.first { $0.userId == Self.me }?.id ?? ""
        attendance[id] = status; emit(.attendance)
    }
    func getAttendance(_ household: String, date: String) async throws -> [Attendance] {
        (hh?.members ?? []).map { m in Attendance(memberId: m.id, memberName: m.displayName, date: date,
                                                  status: attendance[m.id] ?? (m.eatsByDefault ? .home : .away)) }
    }
    func startShopping(_ household: String) async throws {
        shoppers.removeAll { $0.userId == Self.me }
        shoppers.append(Shopper(userId: Self.me, name: profile.displayName ?? "Anna", startedAt: nil)); emit(.shoppers)
    }
    func endShopping(_ household: String) async throws { shoppers.removeAll { $0.userId == Self.me }; emit(.shoppers) }
    func getShoppers(_ household: String) async throws -> [Shopper] { shoppers }
    func addRequest(_ household: String, text: String) async throws -> MealRequest {
        let r = MealRequest(id: nextID("w"), text: text, requesterName: profile.displayName, userId: Self.me)
        requests.append(r); emit(.requests)
        return r
    }
    func getRequests(_ household: String) async throws -> [MealRequest] { requests }
    func removeRequest(_ id: String) async throws { requests.removeAll { $0.id == id }; emit(.requests) }

    // MARK: shopping

    func getShoppingList(_ household: String) async throws -> [ShoppingItem] { try online(); return shopping }
    /// Like the server: always inserts, and answers with the WHOLE list, not just the new rows.
    func addShoppingItems(_ household: String, _ items: [ShoppingDraft]) async throws -> [ShoppingItem] {
        try online()
        for d in items {
            var it = ShoppingItem(id: nextID("p"), householdId: household, name: d.name, category: d.category, qtyText: d.qtyText)
            it.fromRecipeId = d.fromRecipeId
            shopping.append(it)
        }
        emit(.shopping)
        return shopping
    }
    func updateShoppingItem(_ id: String, _ patch: ShoppingPatch) async throws -> ShoppingItem {
        try online()
        guard let i = shopping.firstIndex(where: { $0.id == id }) else { throw BackendError.server("not_found") }
        if let c = patch.claim {
            shopping[i].status = c ? .claimed : .todo
            shopping[i].claimedBy = c ? Self.me : nil
            shopping[i].claimedByName = c ? (profile.displayName ?? "Anna") : nil
        }
        if let s = patch.status { shopping[i].status = s }
        if let q = patch.qtyText { shopping[i].qtyText = q.isEmpty ? nil : q }
        if let n = patch.name { shopping[i].name = n }
        if let c = patch.category { shopping[i].category = c }
        emit(.shopping)
        return shopping[i]
    }
    func removeShoppingItem(_ id: String) async throws { try online(); shopping.removeAll { $0.id == id }; emit(.shopping) }
    /// Like the server: library recipes have no stored `missing` list, so nothing is added for them.
    func addMissingFromRecipe(_ household: String, recipeID: String) async throws -> [ShoppingItem] {
        guard let r = recipe(recipeID) else { return shopping }
        return try await addShoppingItems(household, r.missing.map { ShoppingDraft(name: $0.name, category: ShoppingParse.category(for: $0.name), qtyText: $0.qty, fromRecipeId: recipeID) })
    }
    func clearBought(_ household: String) async throws { shopping.removeAll(where: \.isBought); emit(.shopping) }
    func stockBought(_ household: String) async throws {
        let bought = shopping.filter(\.isBought)
        _ = try await addInventoryItems(household, bought.map {
            InventoryDraft(name: $0.name, category: $0.category, location: $0.category.defaultLocation, qtyText: $0.qtyText,
                           expiresOn: $0.category == .meat || $0.category == .fish ? Day.isoPlus(3) : ($0.category == .dairy || $0.category == .produce ? Day.isoPlus(7) : nil),
                           source: "shopping")
        })
        shopping.removeAll(where: \.isBought); emit(.shopping)
    }

    // MARK: plan

    func getMealPlan(_ household: String, from: String, to: String) async throws -> [PlanEntry] {
        plan.values.filter { $0.planDate >= from && $0.planDate <= to }.sorted { $0.planDate < $1.planDate }
    }
    func setPlanEntry(_ household: String, date: String, patch: PlanPatch) async throws -> PlanEntry {
        var e = plan[date] ?? PlanEntry(planDate: date, status: .none)
        if let r = patch.recipeId { e.recipeId = r; e.recipeTitle = r.flatMap { recipe($0)?.title } }
        if let s = patch.status { e.status = s }
        plan[date] = e; emit(.plan)
        return e
    }

    // MARK: AI

    func aiRecipes(_ household: String, query: MealQuery) async throws -> [Recipe] {
        await pause(1.6)
        let pool = library.filter { query.maxTimeMin == nil || $0.timeTotalMin <= max(query.maxTimeMin!, 30) }
        let base = pool.count >= 3 ? pool : library
        let start = (counter * 3) % max(1, base.count - 3)
        counter += 1
        return base.dropFirst(start).prefix(3).map(annotated)
    }
    func aiRecipeImage(_ recipeID: String) async throws -> String? { recipe(recipeID)?.imageUrl }
    func aiPlanWeek(_ household: String, dates: [String]) async throws -> [PlanEntry] {
        await pause(1.4)
        var out: [PlanEntry] = []
        var k = 7
        for iso in dates {
            if let e = plan[iso], e.recipeId != nil || e.status == .eating_out || e.status == .not_cooking { continue }
            k += 5
            let r = library[k % max(1, library.count)]
            let e = PlanEntry(planDate: iso, recipeId: r.id, recipeTitle: r.title)
            plan[iso] = e; out.append(e)
        }
        emit(.plan)
        return out
    }
    func aiImportRecipe(_ household: String, kind: ImportKind, data: String) async throws -> Recipe {
        await pause(1.5)
        guard var r = library.last else { throw BackendError.server("ai_error") }
        r.id = nextID("imp"); r.householdId = household; r.source = "import"
        extraRecipes[r.id] = r
        return annotated(r)
    }
    func aiTransform(_ recipeID: String, transform: TransformKey) async throws -> Recipe {
        await pause(1.5)
        guard var r = recipe(recipeID) else { throw BackendError.server("not_found") }
        r.id = nextID("tr"); r.title = "\(r.title) (\(transform.title.lowercased()))"; r.source = "ai"
        if transform == .faster { r.timeTotalMin = max(15, r.timeTotalMin / 2) }
        if transform == .more_portions { r.servings *= 2 }
        extraRecipes[r.id] = r
        return annotated(r)
    }
    func aiCookHelp(question: String, recipeID: String?) async throws -> String {
        await pause()
        return "Nekas traks! Pievieno ēdamkaroti ūdens, samazini uguni un maisi vēl minūti. Ja mērce par biezu, vēl nedaudz ūdens vai buljona."
    }

    // MARK: realtime

    nonisolated func changes(household: String) -> AsyncStream<ChangeKind> {
        AsyncStream { continuation in
            let id = UUID()
            Task { await self.addListener(id, continuation) }
            continuation.onTermination = { _ in Task { await self.removeListener(id) } }
        }
    }
    private func addListener(_ id: UUID, _ c: AsyncStream<ChangeKind>.Continuation) { listeners[id] = c }
    private func removeListener(_ id: UUID) { listeners[id] = nil }
}
