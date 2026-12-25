//  Models.swift — domain types mirroring the Supabase contract (src/api/types.ts in the
//  Expo app and supabase/migrations). JSON is snake_case; we decode with
//  `.convertFromSnakeCase` and encode patches with `.convertToSnakeCase` (see `JSON`).
//  Everything the server might omit is optional or has a tolerant decoder, so a backend
//  tweak never crashes a screen.

import Foundation

// MARK: - JSON coding

enum JSON {
    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()
    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        return e
    }()
}

/// Decodes `[T]` and silently drops elements that fail (keeps lists alive if one row is odd).
struct Lossy<T: Decodable>: Decodable {
    var values: [T]
    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        var out: [T] = []
        while !c.isAtEnd {
            if let v = try? c.decode(T.self) { out.append(v) } else { _ = try? c.decode(Skip.self) }
        }
        values = out
    }
    private struct Skip: Decodable {}
}

extension KeyedDecodingContainer {
    func list<T: Decodable>(_ key: Key) -> [T] { (try? decodeIfPresent(Lossy<T>.self, forKey: key))?.values ?? [] }
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T { ((try? decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback }
    func opt<T: Decodable>(_ key: Key) -> T? { (try? decodeIfPresent(T.self, forKey: key)) ?? nil }
}

// MARK: - Identity & household

struct Profile: Codable, Hashable {
    var id: String
    var displayName: String?
}

enum MemberRole: String, Codable, CaseIterable, Hashable {
    case admin, member, child
    var title: String { switch self { case .admin: "Administrators"; case .member: "Dalībnieks"; case .child: "Bērns" } }
}

enum Portion: String, Codable, CaseIterable, Hashable {
    case small, normal, large
    /// Segmented-control label.
    var short: String { switch self { case .small: "Maza"; case .normal: "Vidēja"; case .large: "Liela" } }
    /// "vidēja porcija" style, lowercase, for subtitles.
    var phrase: String { switch self { case .small: "maza porcija"; case .normal: "vidēja porcija"; case .large: "liela porcija" } }
}

struct MemberPrefs: Codable, Hashable {
    var likes: [String] = []
    var dislikes: [String] = []
    var never: [String] = []
    var allergies: [String] = []
    var cuisines: [String] = []
    /// 'vegetarian' | 'vegan' | 'no_pork' | 'no_dairy' | 'gluten_free' | 'pescatarian'
    var diet: [String] = []

    init() {}

    /// My edit (`self`, made from `base`) applied to what is stored now: tags someone else added or
    /// removed meanwhile stay that way (an allergy must not vanish because two people were editing).
    func merged(base: MemberPrefs, theirs: MemberPrefs) -> MemberPrefs {
        func list(_ key: KeyPath<MemberPrefs, [String]>) -> [String] {
            let mine = self[keyPath: key], old = base[keyPath: key]
            var out = theirs[keyPath: key].filter { !old.contains($0) || mine.contains($0) }
            for tag in mine where !old.contains(tag) && !out.contains(tag) { out.append(tag) }
            return out
        }
        var p = theirs
        p.likes = list(\.likes); p.dislikes = list(\.dislikes); p.never = list(\.never)
        p.allergies = list(\.allergies); p.cuisines = list(\.cuisines); p.diet = list(\.diet)
        return p
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        likes = c.value(.likes, []); dislikes = c.value(.dislikes, []); never = c.value(.never, [])
        allergies = c.value(.allergies, []); cuisines = c.value(.cuisines, []); diet = c.value(.diet, [])
    }
}

struct Member: Codable, Identifiable, Hashable {
    var id: String
    var householdId: String
    /// nil for a child / virtual member with no login.
    var userId: String?
    var role: MemberRole
    var displayName: String
    var portion: Portion
    var eatsByDefault: Bool
    var prefs: MemberPrefs
    var createdAt: String?

    init(id: String, householdId: String, userId: String?, role: MemberRole, displayName: String,
         portion: Portion = .normal, eatsByDefault: Bool = true, prefs: MemberPrefs = MemberPrefs(), createdAt: String? = nil) {
        self.id = id; self.householdId = householdId; self.userId = userId; self.role = role
        self.displayName = displayName; self.portion = portion; self.eatsByDefault = eatsByDefault
        self.prefs = prefs; self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        householdId = c.value(.householdId, "")
        userId = c.opt(.userId)
        role = c.value(.role, .member)
        displayName = c.value(.displayName, "")
        portion = c.value(.portion, .normal)
        eatsByDefault = c.value(.eatsByDefault, true)
        prefs = c.value(.prefs, MemberPrefs())
        createdAt = c.opt(.createdAt)
    }

    var initial: String { String(displayName.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased() }
    var hasAllergies: Bool { !prefs.allergies.isEmpty }
}

enum CookingLove: String, Codable, CaseIterable, Hashable {
    case love, fine, duty, minimal
    var title: String {
        switch self {
        case .love: "Man patīk gatavot"
        case .fine: "Normāli, varu gatavot"
        case .duty: "Gatavoju, jo vajag"
        case .minimal: "Lūdzu, pēc iespējas vienkāršāk"
        }
    }
}

/// Priority keys, in display order. Stored as weights 0...3; the UI only writes 3 (selected) or 0.
enum PriorityKey: String, CaseIterable, Hashable, Identifiable {
    case fast, cheap, healthy, high_protein, tasty, low_effort, use_leftovers, reduce_waste
    var id: String { rawValue }
    var title: String {
        switch self {
        case .fast: "Ātrums"
        case .cheap: "Budžets"
        case .healthy: "Veselīgums"
        case .high_protein: "Olbaltumvielas"
        case .tasty: "Garša"
        case .low_effort: "Mazs darbs"
        case .use_leftovers: "Izmantot atlikumus"
        case .reduce_waste: "Mazāk atkritumu"
        }
    }
    var symbol: String {
        switch self {
        case .fast: "clock"
        case .cheap: "eurosign"
        case .healthy: "leaf"
        case .high_protein: "dumbbell"
        case .tasty: "heart"
        case .low_effort: "hourglass"
        case .use_leftovers: "takeoutbag.and.cup.and.straw"
        case .reduce_waste: "arrow.3.trianglepath"
        }
    }
    /// Onboarding (00c) shows 7 — "Izmantot atlikumus" is covered by "Mazāk atkritumu".
    static let onboarding: [PriorityKey] = [.fast, .cheap, .healthy, .high_protein, .tasty, .low_effort, .reduce_waste]
}

struct HouseholdSettings: Codable, Hashable {
    /// key → weight 0...3. Keys are `PriorityKey.rawValue` (snake_case on the wire).
    var priorities: [String: Int] = [:]
    var cookingLove: CookingLove = .fine
    /// 'stove','oven','microwave','air_fryer','blender','toaster','slow_cooker','rice_cooker','grill'
    var equipment: [String] = []
    var weeklyBudget: Double?
    var tone: String?

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // convertFromSnakeCase also rewrites dictionary keys ("high_protein" → "highProtein"); undo it.
        let raw: [String: Int] = c.value(.priorities, [:])
        priorities = raw.reduce(into: [:]) { $0[$1.key.snakeCased] = $1.value }
        cookingLove = c.value(.cookingLove, .fine)
        equipment = c.value(.equipment, [])
        weeklyBudget = c.opt(.weeklyBudget)
        tone = c.opt(.tone)
    }

    /// My edit (`self`, made from `base`) applied to what is stored now: only settings I changed win.
    func merged(base: HouseholdSettings, theirs: HouseholdSettings) -> HouseholdSettings {
        var s = theirs
        if priorities != base.priorities { s.priorities = priorities }
        if cookingLove != base.cookingLove { s.cookingLove = cookingLove }
        if equipment != base.equipment { s.equipment = equipment }
        if weeklyBudget != base.weeklyBudget { s.weeklyBudget = weeklyBudget }
        if tone != base.tone { s.tone = tone }
        return s
    }

    /// Selected priorities (weight ≥ 2), in display order.
    var selectedPriorities: [PriorityKey] { PriorityKey.allCases.filter { (priorities[$0.rawValue] ?? 0) >= 2 } }
    /// Writes "pick up to 3": selected = 3 (high), everything else 0 (off).
    mutating func setSelectedPriorities(_ keys: [PriorityKey]) {
        var p: [String: Int] = [:]
        for k in PriorityKey.allCases { p[k.rawValue] = keys.contains(k) ? 3 : 0 }
        priorities = p
    }
}

/// Note on the wire: `priorities` keys must stay snake_case. Our snake_case keys survive
/// JSON.encoder's convertToSnakeCase unchanged (no capitals to split).

struct Household: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var inviteCode: String
    var settings: HouseholdSettings
    var createdBy: String?
    var members: [Member]
    var myRole: MemberRole?

    init(id: String, name: String, inviteCode: String, settings: HouseholdSettings = HouseholdSettings(),
         createdBy: String? = nil, members: [Member] = [], myRole: MemberRole? = .admin) {
        self.id = id; self.name = name; self.inviteCode = inviteCode; self.settings = settings
        self.createdBy = createdBy; self.members = members; self.myRole = myRole
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.value(.name, "")
        inviteCode = c.value(.inviteCode, "")
        settings = c.value(.settings, HouseholdSettings())
        createdBy = c.opt(.createdBy)
        members = c.list(.members)
        myRole = c.opt(.myRole)
    }

    var isAdmin: Bool { myRole == .admin }
}

// MARK: - Kitchen inventory

enum StorageLocation: String, Codable, CaseIterable, Hashable, Identifiable {
    case fridge, freezer, pantry, staple
    var id: String { rawValue }
    var title: String { switch self { case .fridge: "Ledusskapis"; case .freezer: "Saldētava"; case .pantry: "Pieliekamais"; case .staple: "Vienmēr mājās" } }
    static let shelves: [StorageLocation] = [.fridge, .freezer, .pantry]
}

struct InventoryItem: Codable, Identifiable, Hashable {
    var id: String
    var householdId: String
    var name: String
    var category: FoodCategory
    var location: StorageLocation
    /// Legacy coarse amount ('little','some','lot','unknown'). No longer written by v2 except "some".
    var amount: String?
    /// Free-text quantity, e.g. "~300 g".
    var qtyText: String?
    /// Server-derived freshness: 'fresh','use_soon','use_today','expired','unknown'.
    var freshness: String
    /// "YYYY-MM-DD" or nil.
    var expiresOn: String?
    var state: String?
    var source: String?
    var portions: Int?
    var createdAt: String?
    var updatedAt: String?

    init(id: String, householdId: String, name: String, category: FoodCategory, location: StorageLocation,
         qtyText: String? = nil, freshness: String = "fresh", expiresOn: String? = nil, createdAt: String? = nil) {
        self.id = id; self.householdId = householdId; self.name = name; self.category = category
        self.location = location; self.amount = "some"; self.qtyText = qtyText; self.freshness = freshness
        self.expiresOn = expiresOn; self.state = "sealed"; self.source = "manual"; self.portions = nil
        self.createdAt = createdAt; self.updatedAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        householdId = c.value(.householdId, "")
        name = c.value(.name, "")
        category = c.value(.category, .other)
        location = c.value(.location, .fridge)
        amount = c.opt(.amount)
        qtyText = c.opt(.qtyText)
        freshness = c.value(.freshness, "unknown")
        expiresOn = c.opt(.expiresOn)
        state = c.opt(.state); source = c.opt(.source); portions = c.opt(.portions)
        createdAt = c.opt(.createdAt); updatedAt = c.opt(.updatedAt)
    }

    /// Display freshness (design-system enum). Computed from `expiresOn` when present.
    var status: Freshness { FreshnessCalc.status(expiresOn: expiresOn, server: freshness) }
    var isStaple: Bool { location == .staple }
}

/// What the app sends to add_inventory_items.
struct InventoryDraft: Codable, Hashable {
    var name: String
    var category: FoodCategory
    var location: StorageLocation
    var amount: String = "some"
    var qtyText: String?
    var expiresOn: String?
    var source: String = "manual"
}

/// Patch for update_inventory_item (only non-nil keys are sent).
struct InventoryPatch: Encodable {
    var name: String?
    var category: FoodCategory?
    var location: StorageLocation?
    var qtyText: String??
    var expiresOn: String??

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(name, forKey: .name)
        try c.encodeIfPresent(category, forKey: .category)
        try c.encodeIfPresent(location, forKey: .location)
        if let q = qtyText { try c.encode(q, forKey: .qtyText) }        // .some(nil) → JSON null (clears)
        if let e = expiresOn { try c.encode(e, forKey: .expiresOn) }
    }
    enum CodingKeys: String, CodingKey { case name, category, location, qtyText, expiresOn }
}

// MARK: - Recipes

struct RecipeIngredient: Codable, Hashable {
    var name: String
    var qty: String
    var have: Bool
    var category: String?

    init(name: String, qty: String = "", have: Bool = false, category: String? = nil) {
        self.name = name; self.qty = qty; self.have = have; self.category = category
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.value(.name, ""); qty = c.value(.qty, ""); have = c.value(.have, false); category = c.opt(.category)
    }
}

struct RecipeStep: Codable, Hashable {
    var n: Int
    var text: String
    var timerMin: Int?
    /// Optional photo of "how it should look now" (open-licence library recipes).
    var imageUrl: String?

    init(n: Int, text: String, timerMin: Int? = nil, imageUrl: String? = nil) {
        self.n = n; self.text = text; self.timerMin = timerMin; self.imageUrl = imageUrl
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        n = c.value(.n, 0); text = c.value(.text, ""); timerMin = c.opt(.timerMin); imageUrl = c.opt(.imageUrl)
    }
    var imageURL: URL? { imageUrl.flatMap { URL(string: $0) } }
}

enum MealRating: String, Codable, CaseIterable, Hashable {
    case love, ok, never
    var title: String { switch self { case .love: "Super"; case .ok: "Normāli"; case .never: "Vairs ne" } }
    var stars: Int { switch self { case .love: 3; case .ok: 2; case .never: 1 } }
    var symbol: String { switch self { case .love: "heart.fill"; case .ok: "hand.thumbsup"; case .never: "xmark" } }
}

/// Recipe transformations ("Pielāgot ar AI", 04c).
enum TransformKey: String, Codable, CaseIterable, Hashable, Identifiable {
    case healthier, cheaper, faster, vegetarian, air_fryer, more_portions
    var id: String { rawValue }
    var title: String {
        switch self {
        case .healthier: "Veselīgāk"
        case .cheaper: "Lētāk"
        case .faster: "Ātrāk"
        case .vegetarian: "Veģetāri"
        case .air_fryer: "Air fryer"
        case .more_portions: "Lielāka porcija"
        }
    }
    var symbol: String {
        switch self {
        case .healthier: "leaf"
        case .cheaper: "eurosign"
        case .faster: "clock"
        case .vegetarian: "carrot"
        case .air_fryer: "fan"
        case .more_portions: "person.3"
        }
    }
}

struct Recipe: Codable, Identifiable, Hashable {
    var id: String
    var householdId: String?
    var title: String
    var summary: String
    var timeActiveMin: Int
    var timeTotalMin: Int
    var servings: Int
    var kcal: Int?
    var tags: [String]
    var ingredients: [RecipeIngredient]
    var steps: [RecipeStep]
    var usesItemIds: [String]
    var missing: [RecipeIngredient]
    var estCostEur: Double?
    var imageUrl: String?
    var imageIsAi: Bool
    var source: String?
    var createdAt: String?

    init(id: String, title: String, summary: String = "", timeActiveMin: Int = 0, timeTotalMin: Int = 30,
         servings: Int = 4, kcal: Int? = nil, tags: [String] = [], ingredients: [RecipeIngredient] = [],
         steps: [RecipeStep] = [], missing: [RecipeIngredient] = [], estCostEur: Double? = nil,
         imageUrl: String? = nil, imageIsAi: Bool = false, householdId: String? = nil, source: String? = "family") {
        self.id = id; self.householdId = householdId; self.title = title; self.summary = summary
        self.timeActiveMin = timeActiveMin; self.timeTotalMin = timeTotalMin; self.servings = servings
        self.kcal = kcal; self.tags = tags; self.ingredients = ingredients; self.steps = steps
        self.usesItemIds = []; self.missing = missing; self.estCostEur = estCostEur
        self.imageUrl = imageUrl; self.imageIsAi = imageIsAi; self.source = source; self.createdAt = nil
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        householdId = c.opt(.householdId)
        title = c.value(.title, "")
        summary = c.value(.summary, "")
        timeActiveMin = c.value(.timeActiveMin, 0)
        timeTotalMin = c.value(.timeTotalMin, 0)
        servings = max(1, c.value(.servings, 2))
        kcal = c.opt(.kcal)
        tags = c.value(.tags, [])
        ingredients = c.list(.ingredients)
        steps = c.list(.steps)
        usesItemIds = c.value(.usesItemIds, [])
        missing = c.list(.missing)
        estCostEur = c.opt(.estCostEur)
        imageUrl = c.opt(.imageUrl)
        imageIsAi = c.value(.imageIsAi, false)
        source = c.opt(.source)
        createdAt = c.opt(.createdAt)
    }

    var imageURL: URL? { imageUrl.flatMap { URL(string: $0) } }
    /// Has the full body (ingredients/steps). Library list rows don't.
    var isComplete: Bool { !steps.isEmpty || !ingredients.isEmpty }
}

struct MealHistoryEntry: Codable, Identifiable, Hashable {
    var id: String
    var householdId: String?
    var recipeId: String
    var recipeTitle: String
    /// "YYYY-MM-DD"
    var cookedOn: String
    var cookedBy: String?
    var rating: MealRating?
    var feedback: [String]
    var notes: String?

    init(id: String, recipeId: String, recipeTitle: String, cookedOn: String, rating: MealRating?, feedback: [String] = []) {
        self.id = id; self.householdId = nil; self.recipeId = recipeId; self.recipeTitle = recipeTitle
        self.cookedOn = cookedOn; self.cookedBy = nil; self.rating = rating; self.feedback = feedback; self.notes = nil
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        householdId = c.opt(.householdId)
        recipeId = c.value(.recipeId, "")
        recipeTitle = c.value(.recipeTitle, "")
        cookedOn = c.value(.cookedOn, "")
        cookedBy = c.opt(.cookedBy)
        rating = c.opt(.rating)
        feedback = c.value(.feedback, [])
        notes = c.opt(.notes)
    }
}

/// Cook-finish feedback chips (05d). key → label.
enum FeedbackKey: String, CaseIterable, Identifiable {
    case loved, kids_liked, too_salty, too_spicy, too_long, too_hard, too_heavy
    var id: String { rawValue }
    var title: String {
        switch self {
        case .loved: "Ļoti garšīgi"
        case .kids_liked: "Bērniem patika"
        case .too_salty: "Par sāļu"
        case .too_spicy: "Par asu"
        case .too_long: "Pārāk ilgi"
        case .too_hard: "Par sarežģītu"
        case .too_heavy: "Par treknu"
        }
    }
}

// MARK: - Voting

struct VoteTally: Codable, Hashable {
    /// user id
    var voter: String
    var voterName: String
    var recipeId: String
    var choice: VoteChoice

    init(voter: String, voterName: String, recipeId: String, choice: VoteChoice) {
        self.voter = voter; self.voterName = voterName; self.recipeId = recipeId; self.choice = choice
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        voter = c.value(.voter, ""); voterName = c.value(.voterName, "")
        recipeId = c.value(.recipeId, ""); choice = c.value(.choice, .ok)
    }
}

struct VoteSession: Codable, Identifiable, Hashable {
    var id: String
    var householdId: String
    var createdBy: String
    /// 'open' | 'matched' | 'closed'
    var status: String
    var recipeIds: [String]
    var recipes: [Recipe]
    var votes: [VoteTally]
    var matchedRecipeId: String?
    var createdAt: String?

    init(id: String, householdId: String, createdBy: String, status: String = "open", recipes: [Recipe],
         votes: [VoteTally] = [], matchedRecipeId: String? = nil) {
        self.id = id; self.householdId = householdId; self.createdBy = createdBy; self.status = status
        self.recipeIds = recipes.map(\.id); self.recipes = recipes; self.votes = votes
        self.matchedRecipeId = matchedRecipeId; self.createdAt = nil
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        householdId = c.value(.householdId, "")
        createdBy = c.value(.createdBy, "")
        status = c.value(.status, "open")
        recipeIds = c.value(.recipeIds, [])
        recipes = c.list(.recipes)
        votes = c.list(.votes)
        matchedRecipeId = c.opt(.matchedRecipeId)
        createdAt = c.opt(.createdAt)
    }

    var isOpen: Bool { status == "open" }
    /// 'matched' = everyone wanted the same dish; 'closed' = someone picked manually.
    var isMatch: Bool { status == "matched" }
    var chosenRecipe: Recipe? { matchedRecipeId.flatMap { id in recipes.first { $0.id == id } } }
    func votes(for recipeID: String) -> [VoteTally] { votes.filter { $0.recipeId == recipeID } }
    func myChoice(_ userID: String?, recipeID: String) -> VoteChoice? {
        votes.first { $0.voter == userID && $0.recipeId == recipeID }?.choice
    }
    var voterIDs: Set<String> { Set(votes.map(\.voter)) }
    /// Most "want", then fewest "no". nil while nobody has voted.
    var leaderID: String? {
        guard !votes.isEmpty else { return nil }
        return recipes.map(\.id).max { a, b in
            let wa = votes(for: a).filter { $0.choice == .want }.count, wb = votes(for: b).filter { $0.choice == .want }.count
            if wa != wb { return wa < wb }
            let na = votes(for: a).filter { $0.choice == .no }.count, nb = votes(for: b).filter { $0.choice == .no }.count
            return na > nb
        }
    }
}

// MARK: - Garšas tests

enum TasteSlot: String, Codable, CaseIterable, Hashable {
    case tonight, tomorrow
    var title: String { self == .tonight ? "Šovakar" : "Rīt" }
}

struct TasteQuestion: Codable, Hashable {
    var text: String
    var axis: String?
}

struct TasteAnswerRow: Codable, Hashable {
    var voter: String
    var voterName: String
    /// −2...+2 per question.
    var answers: [Int]
}

struct TasteTest: Codable, Identifiable, Hashable {
    var id: String
    var householdId: String
    var createdBy: String
    var createdByName: String
    /// 'open' | 'revealed' | 'closed'
    var status: String
    var slot: TasteSlot
    var numQuestions: Int
    var questions: [TasteQuestion]
    var answers: [TasteAnswerRow]
    var resultRecipeId: String?
    var resultReason: String?
    var resultRecipe: Recipe?
    var createdAt: String?
    var revealedAt: String?

    init(id: String, householdId: String, createdBy: String, createdByName: String, status: String = "open",
         slot: TasteSlot = .tonight, questions: [TasteQuestion], answers: [TasteAnswerRow] = [],
         resultRecipe: Recipe? = nil, resultReason: String? = nil) {
        self.id = id; self.householdId = householdId; self.createdBy = createdBy; self.createdByName = createdByName
        self.status = status; self.slot = slot; self.numQuestions = questions.count; self.questions = questions
        self.answers = answers; self.resultRecipeId = resultRecipe?.id; self.resultReason = resultReason
        self.resultRecipe = resultRecipe; self.createdAt = nil; self.revealedAt = nil
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        householdId = c.value(.householdId, "")
        createdBy = c.value(.createdBy, "")
        createdByName = c.value(.createdByName, "")
        status = c.value(.status, "open")
        slot = c.value(.slot, .tonight)
        numQuestions = c.value(.numQuestions, 0)
        questions = c.list(.questions)
        answers = c.list(.answers)
        resultRecipeId = c.opt(.resultRecipeId)
        resultReason = c.opt(.resultReason)
        resultRecipe = c.opt(.resultRecipe)
        createdAt = c.opt(.createdAt)
        revealedAt = c.opt(.revealedAt)
    }

    var isRevealed: Bool { status == "revealed" || resultRecipeId != nil }
    func answered(by userID: String?) -> Bool { answers.contains { $0.voter == userID } }
    func myAnswers(_ userID: String?) -> [Int]? { answers.first { $0.voter == userID }?.answers }
}

// MARK: - Attendance, shoppers, requests

enum AttendanceStatus: String, Codable, Hashable { case home, away, unknown }

struct Attendance: Codable, Hashable {
    var memberId: String
    var memberName: String
    var date: String
    var status: AttendanceStatus

    init(memberId: String, memberName: String, date: String, status: AttendanceStatus) {
        self.memberId = memberId; self.memberName = memberName; self.date = date; self.status = status
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        memberId = c.value(.memberId, ""); memberName = c.value(.memberName, "")
        date = c.value(.date, ""); status = c.value(.status, .unknown)
    }
}

struct Shopper: Codable, Hashable {
    var userId: String
    var name: String
    var startedAt: String?
}

struct MealRequest: Codable, Identifiable, Hashable {
    var id: String
    var text: String
    var requesterName: String?
    var userId: String?
}

// MARK: - Shopping list

enum ShoppingStatus: String, Codable, Hashable { case todo, claimed, bought, unavailable }

struct ShoppingItem: Codable, Identifiable, Hashable {
    var id: String
    var householdId: String
    var name: String
    var category: FoodCategory
    var qtyText: String?
    var status: ShoppingStatus
    /// user id
    var claimedBy: String?
    var claimedByName: String?
    var fromRecipeId: String?
    var createdAt: String?

    init(id: String, householdId: String, name: String, category: FoodCategory, qtyText: String? = nil,
         status: ShoppingStatus = .todo, claimedBy: String? = nil, claimedByName: String? = nil) {
        self.id = id; self.householdId = householdId; self.name = name; self.category = category
        self.qtyText = qtyText; self.status = status; self.claimedBy = claimedBy; self.claimedByName = claimedByName
        self.fromRecipeId = nil; self.createdAt = nil
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        householdId = c.value(.householdId, "")
        name = c.value(.name, "")
        category = c.value(.category, .other)
        qtyText = c.opt(.qtyText)
        status = c.value(.status, .todo)
        claimedBy = c.opt(.claimedBy)
        claimedByName = c.opt(.claimedByName)
        fromRecipeId = c.opt(.fromRecipeId)
        createdAt = c.opt(.createdAt)
    }

    var isBought: Bool { status == .bought }
}

struct ShoppingDraft: Codable, Hashable {
    var name: String
    var category: FoodCategory
    var qtyText: String?
    var fromRecipeId: String?
}

/// Patch for update_shopping_item. `claim: true/false` claims/unclaims for the caller.
struct ShoppingPatch: Encodable {
    var status: ShoppingStatus?
    var qtyText: String?
    var name: String?
    var claim: Bool?
    var category: FoodCategory?
}

// MARK: - Meal plan

enum PlanStatus: String, Codable, Hashable { case planned, none, eating_out, not_cooking }

struct PlanEntry: Codable, Hashable {
    /// "YYYY-MM-DD"
    var planDate: String
    var recipeId: String?
    var recipeTitle: String?
    var status: PlanStatus
    var whoEats: [String]
    var note: String?

    init(planDate: String, recipeId: String? = nil, recipeTitle: String? = nil, status: PlanStatus = .planned) {
        self.planDate = planDate; self.recipeId = recipeId; self.recipeTitle = recipeTitle
        self.status = status; self.whoEats = []; self.note = nil
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        planDate = c.value(.planDate, "")
        recipeId = c.opt(.recipeId)
        recipeTitle = c.opt(.recipeTitle)
        status = c.value(.status, .none)
        whoEats = c.value(.whoEats, [])
        note = c.opt(.note)
    }
    var hasRecipe: Bool { recipeId != nil && status == .planned }
}

/// Patch for set_plan_entry. Use `.clearRecipe` to null the recipe.
struct PlanPatch: Encodable {
    var recipeId: String??
    var status: PlanStatus?

    static let eatingOut = PlanPatch(recipeId: .some(nil), status: .eating_out)
    static let notCooking = PlanPatch(recipeId: .some(nil), status: .not_cooking)
    static let clear = PlanPatch(recipeId: .some(nil), status: PlanStatus.none)
    static func recipe(_ id: String) -> PlanPatch { PlanPatch(recipeId: .some(id), status: .planned) }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let r = recipeId { try c.encode(r, forKey: .recipeId) }
        try c.encodeIfPresent(status, forKey: .status)
    }
    enum CodingKeys: String, CodingKey { case recipeId, status }
}

// MARK: - "Ko ēdam?" request

/// Composer mood chip (02a). Wire values match the ai-recipes edge function.
enum Mood: String, CaseIterable, Hashable, Identifiable {
    case any, fast, healthy, hungry, light
    var id: String { rawValue }
    var title: String {
        switch self {
        case .any: "Vienalga"
        case .fast: "Ātri"
        case .healthy: "Veselīgi"
        case .hungry: "Sātīgi"
        case .light: "Viegli"
        }
    }
}

struct MealQuery: Encodable, Hashable {
    var mood: String = Mood.any.rawValue
    /// Effort is no longer asked: it follows the household "cooking love" (01-Audit).
    var effort: String = "normal"
    var maxTimeMin: Int? = 30
    /// member ids eating
    var eaters: [String] = []
    var prioritiseExpiring: Bool = false
    var cheap: Bool = false
    /// inventory item NAME the recipes must use
    var focus: String?
    var guests: Int = 0

    static func effort(for love: CookingLove) -> String {
        switch love { case .love: "can_cook"; case .fine: "normal"; case .duty, .minimal: "minimal" }
    }
}

// MARK: - Recipe library discovery categories (encoded in tags as `cat:<key>`)

enum RecipeCategory: String, CaseIterable, Identifiable, Hashable {
    case chicken, beef, pork, fish, pasta, vegetarian, breakfast, dessert, side
    var id: String { rawValue }
    var title: String {
        switch self {
        case .chicken: "Vista"
        case .beef: "Gaļa"
        case .pork: "Cūkgaļa"
        case .fish: "Zivis"
        case .pasta: "Pasta"
        case .vegetarian: "Veģetāri"
        case .breakfast: "Brokastis"
        case .dessert: "Deserti"
        case .side: "Piedevas"
        }
    }
}

/// Diet tags for member profiles and onboarding (00b / 10d).
enum DietKey: String, CaseIterable, Identifiable, Hashable {
    case vegetarian, vegan, no_pork, no_dairy, gluten_free, pescatarian
    var id: String { rawValue }
    /// Household-level wording (onboarding 00b).
    var plural: String {
        switch self {
        case .vegetarian: "Veģetārieši"
        case .vegan: "Vegāni"
        case .no_pork: "Bez cūkgaļas"
        case .no_dairy: "Bez piena"
        case .gluten_free: "Bez glutēna"
        case .pescatarian: "Zivis, ne gaļa"
        }
    }
    /// Member-level wording (10d).
    var single: String {
        switch self {
        case .vegetarian: "Veģetārietis"
        case .vegan: "Vegāns"
        case .no_pork: "Bez cūkgaļas"
        case .no_dairy: "Bez piena"
        case .gluten_free: "Bez glutēna"
        case .pescatarian: "Zivis, ne gaļa"
        }
    }
}

enum EquipmentKey: String, CaseIterable, Identifiable, Hashable {
    case stove, oven, microwave, air_fryer, blender, toaster, slow_cooker, rice_cooker, grill
    var id: String { rawValue }
    var title: String {
        switch self {
        case .stove: "Plīts"
        case .oven: "Cepeškrāsns"
        case .microwave: "Mikroviļņu krāsns"
        case .air_fryer: "Air fryer"
        case .blender: "Blenderis"
        case .toaster: "Tosteris"
        case .slow_cooker: "Lēnvāres katls"
        case .rice_cooker: "Rīsu vārītājs"
        case .grill: "Grils"
        }
    }
}

/// Import payload for ai-import.
enum ImportKind: String { case url, text, image }
