//  Backend.swift — THE contract between screens and the server. One method per Supabase
//  RPC / Edge Function the app uses (mirrors src/api/rpc.ts of the Expo app). Two
//  implementations: `LiveBackend` (Supabase) and `DemoBackend` (in-memory demo household,
//  used by UI tests, screenshots and `-demo`).
//
//  Screens normally go through `AppModel` (which keeps state + refreshes). Call
//  `model.backend` directly only for one-off reads that don't belong in shared state
//  (a single recipe, a vote session, a taste test).

import Foundation

enum BackendError: LocalizedError, Equatable {
    case server(String)        // RPC/edge error code, e.g. "invite_invalid", "ai_error"
    case notSignedIn
    case noHousehold
    case offline

    var errorDescription: String? {
        switch self {
        case .server(let code): code
        case .notSignedIn: "not_signed_in"
        case .noHousehold: "no_household"
        case .offline: "offline"
        }
    }
    var code: String { errorDescription ?? "" }
}

/// What changed on the household (realtime). AppModel reloads the matching slice.
enum ChangeKind: Hashable, CaseIterable {
    case inventory, shopping, shoppers, requests, members, plan, attendance, vote, taste
}

struct SessionInfo: Equatable {
    var userID: String
    var isAnonymous: Bool
    var isAppleLinked: Bool
}

protocol Backend: AnyObject, Sendable {
    // auth
    /// Restore the session or create an anonymous one. Returns nil only if offline + no session.
    func bootstrapSession() async throws -> SessionInfo
    func signInWithApple(idToken: String, nonce: String?) async throws -> SessionInfo
    func signOut() async throws -> SessionInfo

    // profile
    func getMyProfile() async throws -> Profile
    func setDisplayName(_ name: String) async throws -> Profile
    func deleteMe() async throws

    // household & members
    func createHousehold(name: String) async throws -> Household
    func joinHousehold(code: String) async throws -> Household
    func getMyHouseholds() async throws -> [Household]
    func getHousehold(_ id: String) async throws -> Household
    func updateHousehold(_ id: String, name: String?, settings: HouseholdSettings?) async throws -> Household
    func leaveHousehold(_ id: String) async throws
    func rotateInvite(_ id: String) async throws -> String
    func updateMember(_ memberID: String, patch: MemberPatch) async throws -> Member
    func addMember(household: String, name: String, role: MemberRole, portion: Portion) async throws -> Member
    func removeMember(_ memberID: String) async throws

    // kitchen
    func getInventory(_ household: String) async throws -> [InventoryItem]
    func addInventoryItems(_ household: String, _ items: [InventoryDraft]) async throws -> [InventoryItem]
    func updateInventoryItem(_ id: String, _ patch: InventoryPatch) async throws -> InventoryItem
    func removeInventoryItem(_ id: String) async throws
    func setStaples(_ household: String, names: [String]) async throws -> [InventoryItem]
    /// amount: "all" | "some"
    func markUsed(_ id: String, amount: String) async throws

    // recipes
    func getRecipe(_ id: String) async throws -> Recipe
    /// filter: "recent" | "saved" | "favourites"
    func getRecipes(_ household: String, filter: String) async throws -> [Recipe]
    /// Global library (light rows: no steps). 277 recipes.
    func getLibrary() async throws -> [Recipe]
    /// Global library WITH ingredients (swipe deck filtering).
    func getGameDeck() async throws -> [Recipe]
    func saveRecipe(_ id: String, saved: Bool) async throws
    /// household: needed for library recipes (they have no household of their own).
    func rateMeal(_ recipeID: String, rating: MealRating, feedback: [String], notes: String?, household: String?) async throws
    func getHistory(_ household: String) async throws -> [MealHistoryEntry]

    // vote
    func startVote(_ household: String, recipeIDs: [String]) async throws -> VoteSession
    func castVote(_ session: String, recipeID: String, choice: VoteChoice) async throws -> VoteSession
    func getVote(_ session: String) async throws -> VoteSession
    func getActiveVote(_ household: String) async throws -> VoteSession?
    /// recipeID nil = close with the leader / no pick.
    func closeVote(_ session: String, recipeID: String?) async throws -> VoteSession

    // taste test
    func aiTasteStart(_ household: String, slot: TasteSlot, questions: Int) async throws -> TasteTest
    func submitTasteAnswers(_ test: String, answers: [Int]) async throws -> TasteTest
    func getTasteTest(_ test: String) async throws -> TasteTest
    func getActiveTasteTest(_ household: String) async throws -> TasteTest?
    func aiTasteResult(_ test: String) async throws -> TasteTest

    // attendance / shopping trips / requests
    func setAttendance(_ household: String, date: String, status: AttendanceStatus, member: String?) async throws
    func getAttendance(_ household: String, date: String) async throws -> [Attendance]
    func startShopping(_ household: String) async throws
    func endShopping(_ household: String) async throws
    func getShoppers(_ household: String) async throws -> [Shopper]
    func addRequest(_ household: String, text: String) async throws -> MealRequest
    func getRequests(_ household: String) async throws -> [MealRequest]
    func removeRequest(_ id: String) async throws

    // shopping list
    func getShoppingList(_ household: String) async throws -> [ShoppingItem]
    func addShoppingItems(_ household: String, _ items: [ShoppingDraft]) async throws -> [ShoppingItem]
    func updateShoppingItem(_ id: String, _ patch: ShoppingPatch) async throws -> ShoppingItem
    func removeShoppingItem(_ id: String) async throws
    func addMissingFromRecipe(_ household: String, recipeID: String) async throws -> [ShoppingItem]
    func clearBought(_ household: String) async throws
    func stockBought(_ household: String) async throws

    // plan
    func getMealPlan(_ household: String, from: String, to: String) async throws -> [PlanEntry]
    func setPlanEntry(_ household: String, date: String, patch: PlanPatch) async throws -> PlanEntry

    // AI
    func aiRecipes(_ household: String, query: MealQuery) async throws -> [Recipe]
    func aiRecipeImage(_ recipeID: String) async throws -> String?
    /// Plans dinners for exactly these (empty) ISO dates; the server never touches decided days.
    func aiPlanWeek(_ household: String, dates: [String]) async throws -> [PlanEntry]
    func aiImportRecipe(_ household: String, kind: ImportKind, data: String) async throws -> Recipe
    func aiTransform(_ recipeID: String, transform: TransformKey) async throws -> Recipe
    func aiCookHelp(question: String, recipeID: String?) async throws -> String

    /// Live changes for a household. Ends when the task is cancelled.
    func changes(household: String) -> AsyncStream<ChangeKind>
}

/// Patch for update_member (only non-nil keys are sent).
struct MemberPatch: Encodable {
    var displayName: String?
    var portion: Portion?
    var eatsByDefault: Bool?
    var prefs: MemberPrefs?
    var role: MemberRole?
}
