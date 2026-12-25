//  Helpers.swift — pure helpers shared by every screen: dates (Latvian), plurals,
//  freshness, recipe tag decoding, quantity scaling, the swipe-deck dietary filter and the
//  shopping-name parser/categoriser. All pure → unit-tested in VirtuveTests.

import Foundation

// MARK: - Strings

extension String {
    /// "highProtein" → "high_protein"
    var snakeCased: String {
        var out = ""
        for ch in self {
            if ch.isUppercase { out += "_" + ch.lowercased() } else { out.append(ch) }
        }
        return out
    }
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Lowercased, diacritics folded (for search / matching).
    var folded: String { folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "lv_LV")).lowercased() }
    /// First letter uppercased, rest untouched.
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

// MARK: - Plurals (Latvian)

enum Plural {
    /// Latvian: 1, 21, 31… (not 11) take the singular; 0 and everything else the plural.
    static func lv(_ n: Int, _ one: String, _ many: String) -> String {
        (n % 10 == 1 && n % 100 != 11) ? one : many
    }
    /// "1 prece" / "3 preces"
    static func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(lv(n, one, many))" }
}

// MARK: - Dates

enum Day {
    static var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "lv_LV")
        c.firstWeekday = 2
        return c
    }()

    /// Injectable "now" (UI tests / demo pin the clock to 18:30).
    nonisolated(unsafe) static var now: () -> Date = { Date() }

    private static let isoFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Local calendar date "YYYY-MM-DD".
    static func iso(_ date: Date) -> String { isoFormatter.string(from: date) }
    static func date(_ iso: String) -> Date? { isoFormatter.date(from: String(iso.prefix(10))) }
    static var todayISO: String { iso(now()) }
    static func isoPlus(_ days: Int) -> String { iso(calendar.date(byAdding: .day, value: days, to: now()) ?? now()) }
    /// Whole days from today to `iso` (negative = past).
    static func daysFromToday(_ iso: String) -> Int? {
        guard let d = date(iso) else { return nil }
        let a = calendar.startOfDay(for: now()), b = calendar.startOfDay(for: d)
        return calendar.dateComponents([.day], from: a, to: b).day
    }

    /// Server timestamp ("2026-12-25T10:11:12.345678+00:00", always UTC) older than `hours`.
    /// Unknown or missing → false.
    static func isOlder(_ timestamp: String?, thanHours hours: Double) -> Bool {
        guard let timestamp, let d = stampFormatter.date(from: String(timestamp.prefix(19))) else { return false }
        return now().timeIntervalSince(d) > hours * 3600
    }
    private static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f
    }()

    static let months = ["janvāris", "februāris", "marts", "aprīlis", "maijs", "jūnijs", "jūlijs", "augusts", "septembris", "oktobris", "novembris", "decembris"]
    static let monthsGenitive = ["janvāra", "februāra", "marta", "aprīļa", "maija", "jūnija", "jūlija", "augusta", "septembra", "oktobra", "novembra", "decembra"]
    static let monthsShort = ["janv.", "febr.", "marts", "apr.", "maijs", "jūn.", "jūl.", "aug.", "sept.", "okt.", "nov.", "dec."]
    /// Index 1 = Sunday … 7 = Saturday (Calendar weekday).
    static let weekdays = ["", "svētdiena", "pirmdiena", "otrdiena", "trešdiena", "ceturtdiena", "piektdiena", "sestdiena"]
    static let weekdayInitials = ["", "Sv", "P", "O", "T", "C", "Pk", "S"]

    static func weekday(_ date: Date) -> String { weekdays[calendar.component(.weekday, from: date)] }
    static func weekdayInitial(_ date: Date) -> String { weekdayInitials[calendar.component(.weekday, from: date)] }
    static func dayNumber(_ date: Date) -> Int { calendar.component(.day, from: date) }

    /// "pirmdiena, 8. decembris"
    static func long(_ date: Date) -> String {
        "\(weekday(date)), \(dayNumber(date)). \(months[calendar.component(.month, from: date) - 1])"
    }
    /// "11. decembris"
    static func dayMonth(_ date: Date) -> String { "\(dayNumber(date)). \(months[calendar.component(.month, from: date) - 1])" }
    /// "4. dec."
    static func short(_ date: Date) -> String { "\(dayNumber(date)). \(monthsShort[calendar.component(.month, from: date) - 1])" }
    /// "Šodien", "Vakar", weekday within 7 days, else "4. dec." (06b).
    static func relative(_ iso: String) -> String {
        guard let d = date(iso), let diff = daysFromToday(iso) else { return iso }
        switch diff {
        case 0: return "Šodien"
        case -1: return "Vakar"
        case -6 ... -2: return weekday(d).capitalizedFirst
        default: return short(d)
        }
    }
    /// "8.–14. decembris" (same month) or "29. nov. – 5. dec."
    static func range(from a: Date, to b: Date) -> String {
        let ma = calendar.component(.month, from: a), mb = calendar.component(.month, from: b)
        if ma == mb { return "\(dayNumber(a)).–\(dayNumber(b)). \(months[mb - 1])" }
        return "\(short(a)) – \(short(b))"
    }

    enum Greeting { case morning, day, evening }
    /// 05–11 morning, 11–17 day, 17–05 evening (01a).
    static func greeting(_ date: Date = Day.now()) -> String {
        let h = calendar.component(.hour, from: date)
        if h >= 5 && h < 11 { return "Labrīt" }
        if h >= 11 && h < 17 { return "Labdien" }
        return "Labvakar"
    }
}

// MARK: - Freshness

enum FreshnessCalc {
    /// Expiry → display status. expired < 0, today = 0, soon = 1…2 days, else fresh.
    static func status(expiresOn: String?, server: String) -> Freshness {
        if let e = expiresOn, let d = Day.daysFromToday(e) {
            if d < 0 { return .expired }
            if d == 0 { return .today }
            if d <= 2 { return .soon(days: d) }
            return .fresh
        }
        switch server {
        case "expired": return .expired
        case "use_today": return .today
        case "use_soon": return .soon(days: 2)
        default: return .fresh
        }
    }
    /// Sort key (0 = most urgent).
    static func rank(_ f: Freshness) -> Int {
        switch f { case .expired: 0; case .today: 1; case .soon(let d): 1 + d; case .fresh: 9 }
    }
}

// MARK: - Recipes

enum RecipeInfo {
    /// Discovery category from the `cat:<key>` tag.
    static func category(_ r: Recipe) -> RecipeCategory? {
        r.tags.first { $0.hasPrefix("cat:") }.flatMap { RecipeCategory(rawValue: String($0.dropFirst(4))) }
    }
    /// Visible tags (drops encoded cat:/p:/c:/f:).
    static func visibleTags(_ r: Recipe) -> [String] {
        r.tags.filter { t in !["cat:", "p:", "c:", "f:", "src:", "lic:", "photo:", "photolic:"].contains { t.hasPrefix($0) } }
    }

    /// Open-licence credit encoded in tags: `src:<url>` + `lic:<licence>` (CC BY-SA requires it).
    static func attribution(_ r: Recipe) -> (url: URL?, license: String)? {
        guard let lic = r.tags.first(where: { $0.hasPrefix("lic:") }).map({ String($0.dropFirst(4)) }) else { return nil }
        let url = r.tags.first(where: { $0.hasPrefix("src:") }).flatMap { URL(string: String($0.dropFirst(4))) }
        return (url, lic)
    }

    /// Photo credit (Wikimedia Commons): `photo:<file page url>` + `photolic:<licence · author>`.
    static func photoCredit(_ r: Recipe) -> (url: URL?, text: String)? {
        guard let text = r.tags.first(where: { $0.hasPrefix("photolic:") }).map({ String($0.dropFirst(9)) }) else { return nil }
        let url = r.tags.first(where: { $0.hasPrefix("photo:") }).flatMap { URL(string: String($0.dropFirst(6))) }
        return (url, text)
    }
    /// Latvian chip label for a known tag, or nil to hide it.
    static func tagTitle(_ tag: String) -> String? {
        let map = ["fast": "Ātri", "healthy": "Veselīgi", "cheap": "Lēti", "high_protein": "Daudz olbaltumvielu",
                   "comfort": "Sātīgi", "air_fryer": "Air fryer", "one_pan": "Viena panna", "light": "Viegli",
                   "vegetarian": "Veģetāri", "vegan": "Vegāniski", "kids": "Bērniem", "spicy": "Ass"]
        return map[tag]
    }

    struct Nutrition: Hashable { var kcal: Int?; var protein: Int?; var carbs: Int?; var fat: Int?
        var isEmpty: Bool { kcal == nil && protein == nil && carbs == nil && fat == nil } }

    static func nutrition(_ r: Recipe) -> Nutrition {
        func macro(_ p: String) -> Int? {
            r.tags.first { $0.hasPrefix(p + ":") }.flatMap { Int($0.dropFirst(p.count + 1)) }.flatMap { $0 > 0 ? $0 : nil }
        }
        return Nutrition(kcal: (r.kcal ?? 0) > 0 ? r.kcal : nil, protein: macro("p"), carbs: macro("c"), fat: macro("f"))
    }

    /// Ingredient have/missing split against the kitchen + staples (names, folded "contains" match).
    static func split(_ r: Recipe, haveNames: Set<String>) -> (have: [RecipeIngredient], missing: [RecipeIngredient]) {
        var have: [RecipeIngredient] = [], missing: [RecipeIngredient] = []
        for ing in r.ingredients {
            let n = ing.name.folded
            let atHome = ing.have || haveNames.contains { h in !h.isEmpty && (n.contains(h) || h.contains(n)) }
            if atHome { have.append(ing) } else { missing.append(ing) }
        }
        return (have, missing)
    }

    /// Format a minute count: "25 min", "1 h 20 min".
    static func minutes(_ m: Int) -> String {
        guard m >= 60 else { return "\(max(m, 1)) min" }
        let h = m / 60, r = m % 60
        return r == 0 ? "\(h) h" : "\(h) h \(r) min"
    }
    /// "4 porcijas" / "1 porcija"
    static func servings(_ n: Int) -> String { Plural.count(n, "porcija", "porcijas") }
}

// MARK: - Quantity scaling (port of scaleQty)

enum Quantity {
    private static func fmt(_ v: Double) -> String {
        let r = v >= 10 ? v.rounded() : (v * 4).rounded() / 4
        if r == r.rounded() { return String(Int(r)) }
        return String(r).replacingOccurrences(of: ".", with: ",")
    }

    /// Scale the leading number of "300 g", "1/2 gab.", "2-3 ēd.k." by `factor`. Leaves
    /// "pēc garšas" etc. untouched.
    static func scale(_ qty: String, by factor: Double) -> String {
        guard !qty.isEmpty, factor.isFinite, factor != 1 else { return qty }
        let s: String = qty.trimmed
        func num(_ sub: Substring) -> Double? { Double(String(sub).trimmed.replacingOccurrences(of: ",", with: ".")) }
        func rest(after r: Range<String.Index>) -> String { String(s[r.upperBound...]).trimmed }
        // range a-b
        if let m = s.range(of: #"^\d+(?:[.,]\d+)?\s*-\s*\d+(?:[.,]\d+)?"#, options: .regularExpression) {
            let parts: [Substring] = s[m].split(separator: "-")
            guard parts.count == 2, let a = num(parts[0]), let b = num(parts[1]) else { return qty }
            return (fmt(a * factor) + "–" + fmt(b * factor) + " " + rest(after: m)).trimmed
        }
        // fraction a/b
        if let m = s.range(of: #"^\d+\s*/\s*\d+"#, options: .regularExpression) {
            let parts: [Substring] = s[m].split(separator: "/")
            guard parts.count == 2, let a = num(parts[0]), let b = num(parts[1]), b != 0 else { return qty }
            let v: Double = a / b * factor
            return (fmt(v) + " " + rest(after: m)).trimmed
        }
        if let m = s.range(of: #"^\d+(?:[.,]\d+)?"#, options: .regularExpression), let v = num(s[m]) {
            return (fmt(v * factor) + " " + rest(after: m)).trimmed
        }
        return qty
    }
}

// MARK: - Swipe-deck dietary filter (port of src/game/filter.ts)

enum DeckFilter {
    private static let meatCats: Set<RecipeCategory> = [.chicken, .beef, .pork, .fish]
    private static let meatTerms = ["gaļ", "vist", "cāl", "cūk", "liellop", "jēr", "speķ", "bekon", "šķiņķ", "desa",
                                    "kotlet", "frikadel", "malt", "zivs", "zivj", "lasi", "lasis", "tunz", "garnel", "vēž", "siļķ"]

    struct Rules: Hashable { var blocks: [String]; var veg: Bool }

    /// Allergies + never of the default eaters are hard blocks; any vegetarian/vegan drops meat.
    /// `everyone`: the caller already picked who eats, so nobody is left out.
    static func rules(for members: [Member], everyone: Bool = false) -> Rules {
        let eaters = everyone ? members : members.filter(\.eatsByDefault)
        let base = eaters.isEmpty ? members : eaters
        var blocks = Set<String>()
        for m in base { for t in m.prefs.allergies + m.prefs.never { let n = t.lowercased().trimmed; if !n.isEmpty { blocks.insert(n) } } }
        let veg = base.contains { $0.prefs.diet.contains("vegetarian") || $0.prefs.diet.contains("vegan") }
        return Rules(blocks: blocks.sorted(), veg: veg)
    }

    /// Latvian case endings, diacritics folded, longest first.
    private static let endings = ["iem", "am", "em", "im", "um", "as", "es", "is", "us", "os", "ju", "a", "e", "i", "u", "s", "o"]

    /// Folded text plus its words, so a deck of 400 recipes is folded once, not once per allergy.
    private struct Text {
        let folded: String, words: [String]
        init(_ s: String) {
            folded = s.folded.trimmed
            words = folded.split(whereSeparator: { !$0.isLetter }).map(String.init)
        }
    }

    /// Does `text` name the food `term` in ANY word form? People type "olas" or "rieksti"; recipes
    /// say "ola", "olu dzeltenumi", "zemesriekstu sviests" — a plain `contains` let those through.
    static func mentions(_ text: String, _ term: String) -> Bool { mentions(Text(text), Text(term)) }

    private static func mentions(_ text: Text, _ term: Text) -> Bool {
        guard !term.words.isEmpty else { return false }
        if text.folded.contains(term.folded) { return true }
        return term.words.allSatisfy { t in
            let ending = endings.first { t.hasSuffix($0) && t.count - $0.count >= 2 } ?? ""
            let stem = String(t.dropLast(ending.count))
            return text.words.contains { w in
                // Nutmeg ("muskatrieksts") is not a nut.
                if w.hasPrefix("muskat") && !t.hasPrefix("muskat") { return false }
                if w.hasPrefix(stem) {
                    let rest = String(w.dropFirst(stem.count))
                    if rest.isEmpty || endings.contains(rest) { return true }
                }
                return stem.count >= 5 && w.contains(stem)
            }
        }
    }

    static func allows(_ r: Recipe, _ rules: Rules) -> Bool {
        let ings = r.ingredients.map { $0.name.lowercased().trimmed }
        let title = r.title.lowercased()
        if !rules.blocks.isEmpty {
            let texts = (ings + [title]).map { Text($0) }
            let blocks = rules.blocks.map { Text($0) }
            if blocks.contains(where: { b in texts.contains { mentions($0, b) } }) { return false }
        }
        if rules.veg {
            if let c = RecipeInfo.category(r), meatCats.contains(c) { return false }
            let hit = meatTerms.contains { t in ings.contains { $0.contains(t) } || title.contains(t) }
            if hit && !RecipeInfo.visibleTags(r).contains("vegetarian") { return false }
        }
        return true
    }
}

// MARK: - Shopping input parsing + category guess

enum ShoppingParse {
    private static let units = ["g", "kg", "l", "ml", "gab", "gab.", "pak", "pak.", "paka", "pakas", "iep", "iep.", "bundž", "kārba", "kārbas", "pudele", "pudeles", "šķ", "šķēles", "dl", "cl"]

    /// "2 l piens" → ("piens", "2 l"); "piens 2 l" → ("piens", "2 l"); "maize" → ("maize", nil).
    static func parse(_ input: String) -> (name: String, qty: String?) {
        let words = input.trimmed.split(separator: " ").map(String.init)
        guard words.count >= 2 else { return (input.trimmed.capitalizedFirst, nil) }
        func isNum(_ w: String) -> Bool { w.range(of: #"^\d+(?:[.,/]\d+)?[a-zA-Zā-ž.]*$"#, options: .regularExpression) != nil }
        func isUnit(_ w: String) -> Bool { units.contains(w.lowercased()) }
        if isNum(words[0]) {
            let take = words.count > 2 && isUnit(words[1]) ? 2 : 1
            return (words.dropFirst(take).joined(separator: " ").capitalizedFirst, words.prefix(take).joined(separator: " "))
        }
        if let last = words.last, isNum(last) {
            return (words.dropLast().joined(separator: " ").capitalizedFirst, last)
        }
        if words.count > 2, isNum(words[words.count - 2]), isUnit(words[words.count - 1]) {
            return (words.dropLast(2).joined(separator: " ").capitalizedFirst, words.suffix(2).joined(separator: " "))
        }
        return (input.trimmed.capitalizedFirst, nil)
    }

    /// Checked in order, first hit wins. Matching is on FOLDED text (no case, no diacritics),
    /// so roots must not collide once folded: "cūk" would hit "cukurs", "gaļ" "galda sāls",
    /// "kūk" "kukurūza", "ola" "šokolāde" — hence the longer roots and "=word" (whole word only).
    /// The first rows catch compound heads ("Tomātu mērce", "Kartupeļu čipsi") before the
    /// modifier word decides.
    private static let keywords: [(FoodCategory, [String])] = [
        (.frozen, ["saldēt", "saldējum", "pelmeņ"]),
        (.pantry_dry, ["konserv"]),
        (.condiments, ["mērce", "mērci", "kečup", "ketčup"]),
        (.snacks, ["čips", "šokolād"]),
        (.dairy, ["=ola", "=olas"]),
        (.fish, ["zivs", "zivj", "lasis", "laša", "laši", "tunc", "tunz", "garnel", "siļķ", "menc", "šprot", "forel", "skumbr", "kalmār", "mīdij", "krab", "sardīn"]),
        (.meat, ["gaļa", "gaļas", "gaļu", "vist", "cūkgaļ", "cūkas", "liellop", "malt", "desa", "desiņ", "cīsiņ", "sardel", "šķiņķ", "bekon", "speķ", "fileja", "karbonād", "jēr", "tītar", "kotlet", "frikadel", "ribiņ", "pastēt"]),
        (.dairy, ["piens", "piena", "jogurt", "kefīr", "krējum", "sier", "biezpien", "sviest", "mocarell", "feta", "rjaženk", "paniņ"]),
        (.bakery, ["maize", "maizīt", "bulciņ", "batons", "bagete", "kūka", "kūkas", "kūciņ", "croissant", "kruasān", "lavaš", "tortilj", "pīrāg", "grauzdiņ", "kliņģer"]),
        (.produce, ["tomāt", "gurķ", "kartup", "burkān", "sīpol", "ķiplok", "ābol", "banān", "citron", "apelsīn", "salāt", "kāpost", "paprik", "sēnes", "spināt", "brokoļ", "ogas", "zemen", "avok", "dill", "pētersīļ", "bietes", "ķirbi", "cukini", "baklažān", "redīs", "bumbier", "vīnog", "laim", "ingver", "puravs", "selerij", "rukol", "kukurūz", "=kivi", "mango", "ananās", "plūm", "persik", "ķirš", "avenes", "melleņ", "dzērveņ", "jāņog", "rabarber"]),
        (.pantry_dry, ["makaron", "pasta", "spageti", "rīs", "griķ", "milti", "auzu", "pārslas", "cukurs", "putraimi", "kuskus", "lēcas", "pupiņ", "zirņ", "nūdeles", "musli"]),
        (.condiments, ["mērc", "majonēz", "sinep", "eļļ", "etiķ", "garšvi", "pipar", "sāls", "=sāli", "medus", "ievārījum", "soja", "pesto", "buljon", "kanēl", "vaniļ", "kurkum", "oregan", "timiān", "rozmarīn", "lauru lap", "krustnagl", "karij", "čili"]),
        (.drinks, ["sula", "ūdens", "kafij", "tēja", "tējas", "alus", "vīns", "limonād", "kokteil", "kvas", "=kola", "=cola"]),
        (.snacks, ["cepum", "konfekt", "rieksti", "krekeri", "popkorn"]),
    ]

    /// Keyword categoriser (Latvian roots). Ignores case and diacritics ("Sals" = "Sāls",
    /// "piens" = "Piens"). Fallback `.other`.
    static func category(for name: String) -> FoodCategory {
        let n = name.folded
        guard !n.trimmed.isEmpty else { return .other }
        let words = Set(n.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
        for (cat, keys) in keywords where keys.contains(where: { matches($0, text: n, words: words) }) { return cat }
        return .other
    }

    private static func matches(_ key: String, text: String, words: Set<String>) -> Bool {
        if key.hasPrefix("=") { return words.contains(String(key.dropFirst()).folded) }
        return text.contains(key.folded)
    }
}

// MARK: - Steps

extension RecipeStep {
    /// Text without a leading "1. " (library steps carry their own numbers).
    var cleanText: String {
        text.replacingOccurrences(of: #"^\s*\d+[.)]\s*"#, with: "", options: .regularExpression)
    }
    /// Timer minutes: explicit `timer_min`, else the first "10 min"/"10 minūtes" in the text (1…240).
    var effectiveTimerMin: Int? {
        if let t = timerMin, t > 0 { return t }
        guard let r = text.range(of: #"(\d{1,3})\s*(min|minūt)"#, options: .regularExpression) else { return nil }
        let digits = text[r].prefix { $0.isNumber }
        guard let n = Int(digits), (1...240).contains(n) else { return nil }
        return n
    }
    /// First sentence, for the timer notification body.
    var short: String {
        let t = cleanText
        let end = t.firstIndex(where: { ".!?".contains($0) }) ?? t.endIndex
        return String(t[..<end]).prefix(60).trimmingCharacters(in: .whitespaces)
    }
}
