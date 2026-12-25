//  LiveBackend.swift — Backend over Supabase (supabase-swift). RPC names and p_* args
//  match supabase/migrations exactly (same contract as the Expo app's src/api/rpc.ts).

import Foundation
import Supabase

enum Config {
    static let supabaseURL = URL(string: "https://cjbpnwalracygrbgmoaf.supabase.co")!
    /// Publishable (anon) key — public by design; RLS + security-definer RPCs guard the data.
    static let supabaseKey = "sb_publishable_4TE3vNz71E854YPRzg07wA_7lUf2I7k"
    static let projectRef = "cjbpnwalracygrbgmoaf"
}

final class LiveBackend: Backend, @unchecked Sendable {
    let client: SupabaseClient

    init() {
        client = SupabaseClient(supabaseURL: Config.supabaseURL, supabaseKey: Config.supabaseKey)
    }

    #if DEBUG
    /// Unit tests: a stand-in server behind `session`, and the sign-in kept in memory instead of the keychain.
    init(testing session: URLSession) {
        client = SupabaseClient(supabaseURL: Config.supabaseURL, supabaseKey: Config.supabaseKey,
                                options: SupabaseClientOptions(auth: .init(storage: MemoryStorage(), autoRefreshToken: false),
                                                               global: .init(session: session)))
    }

    private final class MemoryStorage: AuthLocalStorage, @unchecked Sendable {
        private let lock = NSLock()
        private var items: [String: Data] = [:]
        func store(key: String, value: Data) throws { lock.withLock { items[key] = value } }
        func retrieve(key: String) throws -> Data? { lock.withLock { items[key] } }
        func remove(key: String) throws { lock.withLock { items[key] = nil } }
    }
    #endif

    // MARK: plumbing

    /// Any Encodable → AnyJSON (so it can travel inside an RPC params dictionary).
    private func j<T: Encodable>(_ value: T) throws -> AnyJSON {
        let data = try JSON.encoder.encode(value)
        return try JSONDecoder().decode(AnyJSON.self, from: data)
    }

    private func s(_ v: String?) -> AnyJSON { v.map { .string($0) } ?? .null }

    @discardableResult
    private func call(_ fn: String, _ params: [String: AnyJSON] = [:]) async throws -> Data {
        do {
            let res = try await client.rpc(fn, params: params).execute()
            return res.data
        } catch let e as PostgrestError {
            throw BackendError.server(e.message)
        } catch let e as URLError {
            throw Self.map(e)
        }
    }

    private func rpc<T: Decodable>(_ fn: String, _ params: [String: AnyJSON] = [:], as: T.Type = T.self) async throws -> T {
        let data = try await call(fn, params)
        return try JSON.decoder.decode(T.self, from: data)
    }

    /// Edge function → decoded response. Errors carry the function's `{ error }` code.
    private func invoke<T: Decodable>(_ fn: String, _ body: [String: AnyJSON], as: T.Type = T.self) async throws -> T {
        do {
            let data: Data = try await client.functions.invoke(fn, options: FunctionInvokeOptions(body: body)) { data, _ in data }
            return try JSON.decoder.decode(T.self, from: data)
        } catch let FunctionsError.httpError(_, data) {
            let code = (try? JSONDecoder().decode([String: String].self, from: data))?["error"] ?? "fn_error"
            throw BackendError.server(code)
        } catch let e as URLError {
            throw Self.map(e)
        }
    }

    /// "Can't reach the server" in all its forms → .offline, so screens say so instead of e.g.
    /// calling a good invite code invalid.
    private static func map(_ e: URLError) -> BackendError {
        switch e.code {
        case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost,
             .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff: .offline
        default: .server(e.localizedDescription)
        }
    }

    private struct RecipeEnvelope: Decodable { var recipe: Recipe }
    private struct RecipesEnvelope: Decodable { var recipes: Lossy<Recipe> }
    private struct TestEnvelope: Decodable { var test: TasteTest }
    private struct EntriesEnvelope: Decodable { var entries: Lossy<PlanEntry> }
    private struct ImageEnvelope: Decodable { var imageUrl: String? }
    private struct AnswerEnvelope: Decodable { var answer: String }
    private struct InviteEnvelope: Decodable { var inviteCode: String }

    // MARK: auth

    private func info(_ user: User) -> SessionInfo {
        SessionInfo(userID: user.id.uuidString.lowercased(),
                    isAnonymous: user.isAnonymous,
                    isAppleLinked: (user.identities ?? []).contains { $0.provider == "apple" })
    }

    func bootstrapSession() async throws -> SessionInfo {
        do {
            let user = try await client.auth.session.user
            await finishPendingMerge(user)
            return info(user)
        } catch {
            // A stored sign-in that could not be refreshed is only given up when the server refused
            // it. On a bad connection it must be kept: a new anonymous account here would lose the
            // user's household for good.
            if client.auth.currentSession != nil {
                guard Self.isRefusal(error) else { throw BackendError.offline }
                try? await client.auth.signOut(scope: .local)
            }
        }
        // Users updating from the Expo build: reuse their stored session (keeps an anonymous
        // household). Refused → fresh anonymous account; no answer → try again later.
        if let token = LegacySession.refreshToken(projectRef: Config.projectRef) {
            do {
                let session = try await client.auth.refreshSession(refreshToken: token)
                LegacySession.clear(projectRef: Config.projectRef)
                return info(session.user)
            } catch let e as URLError {
                throw Self.map(e)
            } catch let e as AuthError where !Self.isRefusal(e) {
                throw BackendError.offline
            } catch {}
        }
        do {
            let session = try await client.auth.signInAnonymously()
            return info(session.user)
        } catch let e as URLError {
            throw Self.map(e)
        }
    }

    /// The auth server itself said this sign-in is over. Any other answer (5xx, rate limit, a hotel
    /// Wi-Fi's own 403 page, a gateway's "invalid key") says nothing about the account, so it is kept.
    private static func isRefusal(_ error: Error) -> Bool {
        guard let e = error as? AuthError else { return false }
        if case .sessionMissing = e { return true }
        guard case .api(_, _, let data, let response) = e, (400..<500).contains(response.statusCode) else { return false }
        let said = String(decoding: data, as: UTF8.self).lowercased()
        return ["refresh_token_not_found", "refresh_token_already_used", "session_not_found", "session_expired",
                "user_not_found", "user_banned", "invalid refresh token"].contains { said.contains($0) }
    }

    func signInWithApple(idToken: String, nonce: String?) async throws -> SessionInfo {
        let prev = client.auth.currentUser
        let session = try await client.auth.signInWithIdToken(
            credentials: OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: nonce))
        if let prev, prev.isAnonymous, prev.id != session.user.id {
            // Carry the anonymous profile + households over to the Apple account. Remembered until
            // it worked: one lost request here used to leave the household behind for good.
            UserDefaults.standard.set("\(prev.id.uuidString.lowercased())|\(session.user.id.uuidString.lowercased())", forKey: Self.mergeKey)
            await finishPendingMerge(session.user)
        }
        return info(session.user)
    }

    private static let mergeKey = "virtuve.pendingMerge"

    /// The old anonymous account still waiting to be moved over to `user`.
    private func pendingMerge(_ user: User?) -> String? {
        let parts = (UserDefaults.standard.string(forKey: Self.mergeKey) ?? "").split(separator: "|").map(String.init)
        guard let user, parts.count == 2, parts[1] == user.id.uuidString.lowercased() else { return nil }
        return parts[0]
    }

    private func finishPendingMerge(_ user: User) async {
        guard let prev = pendingMerge(user) else { return }
        for attempt in 0..<3 {
            do {
                try await call("claim_merge", ["p_prev_user": .string(prev)])
                UserDefaults.standard.removeObject(forKey: Self.mergeKey)
                return
            } catch BackendError.server(let code) where ["prev_not_anonymous", "merge_not_allowed"].contains(code) {   // already merged, or never will be
                UserDefaults.standard.removeObject(forKey: Self.mergeKey)
                return
            } catch {
                if attempt < 2 { try? await Task.sleep(nanoseconds: 800_000_000) }
            }
        }
    }

    func signOut() async throws -> SessionInfo {
        try? await client.auth.signOut()
        let session = try await client.auth.signInAnonymously()
        return info(session.user)
    }

    // MARK: profile

    func getMyProfile() async throws -> Profile { try await rpc("get_my_profile") }
    func setDisplayName(_ name: String) async throws -> Profile { try await rpc("set_display_name", ["p_name": .string(name)]) }
    func deleteMe() async throws { try await call("delete_me"); try? await client.auth.signOut() }

    // MARK: household

    func createHousehold(name: String) async throws -> Household { try await rpc("create_household", ["p_name": .string(name)]) }
    func joinHousehold(code: String) async throws -> Household { try await rpc("join_household", ["p_code": .string(code)]) }
    func getMyHouseholds() async throws -> [Household] {
        // The home may still belong to the account from before the Apple sign-in. Until it has moved,
        // an empty list means "not yet", not "you have no home, create one".
        if let user = client.auth.currentUser, pendingMerge(user) != nil { await finishPendingMerge(user) }
        let mine = try await rpc("get_my_households", as: Lossy<Household>.self).values
        if mine.isEmpty, pendingMerge(client.auth.currentUser) != nil { throw BackendError.offline }
        return mine
    }
    func getHousehold(_ id: String) async throws -> Household { try await rpc("get_household", ["p_household": .string(id)]) }

    func updateHousehold(_ id: String, name: String?, settings: HouseholdSettings?) async throws -> Household {
        var patch: [String: AnyJSON] = [:]
        if let name { patch["name"] = .string(name) }
        if let settings { patch["settings"] = try j(settings) }
        return try await rpc("update_household", ["p_household": .string(id), "p_patch": .object(patch)])
    }

    func leaveHousehold(_ id: String) async throws { try await call("leave_household", ["p_household": .string(id)]) }
    func rotateInvite(_ id: String) async throws -> String {
        try await rpc("rotate_invite", ["p_household": .string(id)], as: InviteEnvelope.self).inviteCode
    }
    func updateMember(_ memberID: String, patch: MemberPatch) async throws -> Member {
        try await rpc("update_member", ["p_member": .string(memberID), "p_patch": j(patch)])
    }
    func addMember(household: String, name: String, role: MemberRole, portion: Portion) async throws -> Member {
        let m: Member = try await rpc("add_member", ["p_household": .string(household), "p_name": .string(name),
                                                    "p_role": .string(role.rawValue), "p_prefs": .null])
        guard portion != m.portion else { return m }
        return try await updateMember(m.id, patch: MemberPatch(portion: portion))
    }
    func removeMember(_ memberID: String) async throws { try await call("remove_member", ["p_member": .string(memberID)]) }

    // MARK: kitchen

    func getInventory(_ household: String) async throws -> [InventoryItem] {
        try await rpc("get_inventory", ["p_household": .string(household)], as: Lossy<InventoryItem>.self).values
    }
    func addInventoryItems(_ household: String, _ items: [InventoryDraft]) async throws -> [InventoryItem] {
        try await rpc("add_inventory_items", ["p_household": .string(household), "p_items": j(items)], as: Lossy<InventoryItem>.self).values
    }
    func updateInventoryItem(_ id: String, _ patch: InventoryPatch) async throws -> InventoryItem {
        try await rpc("update_inventory_item", ["p_item": .string(id), "p_patch": j(patch)])
    }
    func removeInventoryItem(_ id: String) async throws { try await call("remove_inventory_item", ["p_item": .string(id)]) }
    func setStaples(_ household: String, names: [String]) async throws -> [InventoryItem] {
        try await rpc("set_staples", ["p_household": .string(household), "p_names": .array(names.map { .string($0) })],
                      as: Lossy<InventoryItem>.self).values
    }
    func markUsed(_ id: String, amount: String) async throws { try await call("mark_used", ["p_item": .string(id), "p_amount": .string(amount)]) }

    // MARK: recipes

    private static let libraryCols = "id,household_id,title,summary,time_active_min,time_total_min,servings,kcal,tags,image_url,image_is_ai,source"

    func getRecipe(_ id: String) async throws -> Recipe { try await rpc("get_recipe", ["p_recipe": .string(id)]) }
    func getRecipes(_ household: String, filter: String) async throws -> [Recipe] {
        try await rpc("get_recipes", ["p_household": .string(household), "p_filter": .string(filter)], as: Lossy<Recipe>.self).values
    }
    private func selectLibrary(_ cols: String) async throws -> [Recipe] {
        do {
            let res = try await client.from("recipes").select(cols)
                .filter("household_id", operator: "is", value: "null")
                .order("id", ascending: true).limit(500).execute()
            return try JSON.decoder.decode(Lossy<Recipe>.self, from: res.data).values
        } catch let e as PostgrestError { throw BackendError.server(e.message) }
    }
    func getLibrary() async throws -> [Recipe] { try await selectLibrary(Self.libraryCols) }
    func getGameDeck() async throws -> [Recipe] { try await selectLibrary(Self.libraryCols + ",ingredients") }
    func saveRecipe(_ id: String, saved: Bool) async throws { try await call("save_recipe", ["p_recipe": .string(id), "p_saved": .bool(saved)]) }
    func rateMeal(_ recipeID: String, rating: MealRating, feedback: [String], notes: String?, household: String?) async throws {
        var params: [String: AnyJSON] = ["p_recipe": .string(recipeID), "p_rating": .string(rating.rawValue),
                                         "p_feedback": .array(feedback.map { .string($0) }), "p_notes": s(notes)]
        params["p_household"] = s(household)
        do {
            try await call("rate_meal", params)
        } catch BackendError.server(let msg) where msg.contains("p_household") || msg.contains("Could not find the function") {
            // Server without migration 20261209000000 yet: old 4-argument signature.
            params.removeValue(forKey: "p_household")
            try await call("rate_meal", params)
        }
    }
    func getHistory(_ household: String) async throws -> [MealHistoryEntry] {
        try await rpc("get_history", ["p_household": .string(household)], as: Lossy<MealHistoryEntry>.self).values
    }

    // MARK: vote

    func startVote(_ household: String, recipeIDs: [String]) async throws -> VoteSession {
        try await rpc("start_vote", ["p_household": .string(household), "p_recipe_ids": .array(recipeIDs.map { .string($0) }), "p_deadline": .null])
    }
    func castVote(_ session: String, recipeID: String, choice: VoteChoice) async throws -> VoteSession {
        try await rpc("cast_vote", ["p_session": .string(session), "p_recipe": .string(recipeID), "p_choice": .string(choice.rawValue)])
    }
    func getVote(_ session: String) async throws -> VoteSession { try await rpc("get_vote", ["p_session": .string(session)]) }
    func getActiveVote(_ household: String) async throws -> VoteSession? {
        let data = try await call("get_active_vote", ["p_household": .string(household)])
        return try? JSON.decoder.decode(VoteSession.self, from: data)   // JSON null → nil
    }
    func closeVote(_ session: String, recipeID: String?) async throws -> VoteSession {
        try await rpc("close_vote", ["p_session": .string(session), "p_recipe": s(recipeID)])
    }

    // MARK: taste

    func aiTasteStart(_ household: String, slot: TasteSlot, questions: Int) async throws -> TasteTest {
        try await invoke("ai-taste-questions", ["household": .string(household), "slot": .string(slot.rawValue),
                                                "num_questions": .integer(questions)], as: TestEnvelope.self).test
    }
    func submitTasteAnswers(_ test: String, answers: [Int]) async throws -> TasteTest {
        try await rpc("submit_taste_answers", ["p_test": .string(test), "p_answers": .array(answers.map { .integer($0) })])
    }
    func getTasteTest(_ test: String) async throws -> TasteTest { try await rpc("get_taste_test", ["p_test": .string(test)]) }
    func getActiveTasteTest(_ household: String) async throws -> TasteTest? {
        let data = try await call("get_active_taste_test", ["p_household": .string(household)])
        return try? JSON.decoder.decode(TasteTest.self, from: data)
    }
    func aiTasteResult(_ test: String) async throws -> TasteTest {
        try await invoke("ai-taste-result", ["test": .string(test)], as: TestEnvelope.self).test
    }

    // MARK: attendance / trips / requests

    func setAttendance(_ household: String, date: String, status: AttendanceStatus, member: String?) async throws {
        try await call("set_attendance", ["p_household": .string(household), "p_date": .string(date),
                                          "p_status": .string(status.rawValue), "p_member": s(member)])
    }
    func getAttendance(_ household: String, date: String) async throws -> [Attendance] {
        try await rpc("get_attendance", ["p_household": .string(household), "p_date": .string(date)], as: Lossy<Attendance>.self).values
    }
    func startShopping(_ household: String) async throws { try await call("start_shopping", ["p_household": .string(household)]) }
    func endShopping(_ household: String) async throws { try await call("end_shopping", ["p_household": .string(household)]) }
    func getShoppers(_ household: String) async throws -> [Shopper] {
        try await rpc("get_shoppers", ["p_household": .string(household)], as: Lossy<Shopper>.self).values
    }
    func addRequest(_ household: String, text: String) async throws -> MealRequest {
        try await rpc("add_request", ["p_household": .string(household), "p_text": .string(text)])
    }
    func getRequests(_ household: String) async throws -> [MealRequest] {
        try await rpc("get_requests", ["p_household": .string(household)], as: Lossy<MealRequest>.self).values
    }
    func removeRequest(_ id: String) async throws { try await call("remove_request", ["p_request": .string(id)]) }

    // MARK: shopping

    func getShoppingList(_ household: String) async throws -> [ShoppingItem] {
        try await rpc("get_shopping_list", ["p_household": .string(household)], as: Lossy<ShoppingItem>.self).values
    }
    func addShoppingItems(_ household: String, _ items: [ShoppingDraft]) async throws -> [ShoppingItem] {
        try await rpc("add_shopping_items", ["p_household": .string(household), "p_items": j(items)], as: Lossy<ShoppingItem>.self).values
    }
    func updateShoppingItem(_ id: String, _ patch: ShoppingPatch) async throws -> ShoppingItem {
        try await rpc("update_shopping_item", ["p_item": .string(id), "p_patch": j(patch)])
    }
    func removeShoppingItem(_ id: String) async throws { try await call("remove_shopping_item", ["p_item": .string(id)]) }
    func addMissingFromRecipe(_ household: String, recipeID: String) async throws -> [ShoppingItem] {
        try await rpc("add_missing_from_recipe", ["p_household": .string(household), "p_recipe": .string(recipeID)], as: Lossy<ShoppingItem>.self).values
    }
    func clearBought(_ household: String) async throws { try await call("clear_bought", ["p_household": .string(household)]) }
    func stockBought(_ household: String) async throws { try await call("stock_bought", ["p_household": .string(household)]) }

    // MARK: plan

    func getMealPlan(_ household: String, from: String, to: String) async throws -> [PlanEntry] {
        try await rpc("get_meal_plan", ["p_household": .string(household), "p_from": .string(from), "p_to": .string(to)], as: Lossy<PlanEntry>.self).values
    }
    func setPlanEntry(_ household: String, date: String, patch: PlanPatch) async throws -> PlanEntry {
        try await rpc("set_plan_entry", ["p_household": .string(household), "p_date": .string(date), "p_patch": j(patch)])
    }

    // MARK: AI

    func aiRecipes(_ household: String, query: MealQuery) async throws -> [Recipe] {
        try await invoke("ai-recipes", ["household": .string(household), "query": j(query)], as: RecipesEnvelope.self).recipes.values
    }
    func aiRecipeImage(_ recipeID: String) async throws -> String? {
        try await invoke("ai-image", ["recipe": .string(recipeID)], as: ImageEnvelope.self).imageUrl
    }
    func aiPlanWeek(_ household: String, dates: [String]) async throws -> [PlanEntry] {
        try await invoke("ai-plan", ["household": .string(household), "days": .integer(dates.count),
                                     "dates": .array(dates.map { .string($0) })], as: EntriesEnvelope.self).entries.values
    }
    func aiImportRecipe(_ household: String, kind: ImportKind, data: String) async throws -> Recipe {
        try await invoke("ai-import", ["household": .string(household),
                                       "payload": .object(["kind": .string(kind.rawValue), "data": .string(data)])], as: RecipeEnvelope.self).recipe
    }
    func aiTransform(_ recipeID: String, transform: TransformKey) async throws -> Recipe {
        try await invoke("ai-transform", ["recipe": .string(recipeID), "transform": .string(transform.rawValue)], as: RecipeEnvelope.self).recipe
    }
    func aiCookHelp(question: String, recipeID: String?) async throws -> String {
        try await invoke("ai-cook-help", ["recipe": s(recipeID), "question": .string(question)], as: AnswerEnvelope.self).answer
    }

    // MARK: realtime

    func changes(household id: String) -> AsyncStream<ChangeKind> {
        let client = self.client
        return AsyncStream { continuation in
            let task = Task {
                // A name of its own per subscription: asking for a topic that is still open returns the
                // OLD channel, which the previous task then closes — live updates stopped after
                // signing in with Apple or re-selecting the same household.
                let channel = client.channel("hh:\(id):\(UUID().uuidString)")
                let filter = "household_id=eq.\(id)"
                let scoped: [(String, ChangeKind)] = [
                    ("inventory_items", .inventory), ("shopping_items", .shopping), ("shoppers", .shoppers),
                    ("meal_requests", .requests), ("household_members", .members), ("plan_entries", .plan),
                    ("attendance", .attendance), ("vote_sessions", .vote), ("taste_tests", .taste),
                ]
                var streams: [(ChangeKind, AsyncStream<AnyAction>)] = scoped.map { table, kind in
                    (kind, channel.postgresChange(AnyAction.self, schema: "public", table: table, filter: filter))
                }
                // No household_id column on these → unfiltered (RLS still scopes them).
                streams.append((.vote, channel.postgresChange(AnyAction.self, schema: "public", table: "vote_choices")))
                streams.append((.taste, channel.postgresChange(AnyAction.self, schema: "public", table: "taste_answers")))
                await channel.subscribe()
                await withTaskGroup(of: Void.self) { group in
                    for (kind, stream) in streams {
                        group.addTask { for await _ in stream { continuation.yield(kind) } }
                    }
                }
                await client.removeChannel(channel)
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

// MARK: - Session left by the Expo build (expo-secure-store keychain item)

enum LegacySession {
    private static func key(_ ref: String) -> String { "sb-\(ref)-auth-token" }

    private static func query(_ ref: String, service: String) -> [String: Any] {
        let k = Data(key(ref).utf8)
        return [kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrGeneric as String: k,
                kSecAttrAccount as String: k]
    }

    /// The Expo app stored the supabase-js session JSON under service "app:no-auth" (or "app").
    static func refreshToken(projectRef: String) -> String? {
        for service in ["app:no-auth", "app"] {
            var q = query(projectRef, service: service)
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var out: CFTypeRef?
            guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            if let t = obj["refresh_token"] as? String, !t.isEmpty { return t }
            if let s = obj["currentSession"] as? [String: Any], let t = s["refresh_token"] as? String { return t }
        }
        return nil
    }

    static func clear(projectRef: String) {
        for service in ["app:no-auth", "app"] { SecItemDelete(query(projectRef, service: service) as CFDictionary) }
    }
}
