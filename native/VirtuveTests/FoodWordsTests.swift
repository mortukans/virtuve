//  FoodWordsTests.swift — the allergy filter against the real recipe library: 416 recipes, title and
//  every ingredient as the server has them (2026-12-25). `contains` in the fixture lists, per food
//  family, the recipes with that food, gone through ingredient by ingredient (2136 names).

import XCTest
@testable import Virtuve

final class FoodWordsTests: XCTestCase {
    private struct Library: Decodable { var recipes: [[String]]; var contains: [String: [Int]] }
    private static let library: Library = {
        let url = Bundle(for: FoodWordsTests.self).url(forResource: "LibraryFoods", withExtension: "json")!
        return try! JSONDecoder().decode(Library.self, from: Data(contentsOf: url))
    }()
    private static let recipes = library.recipes.enumerated().map { i, names in
        Recipe(id: "\(i)", title: names[0], ingredients: names.dropFirst().map { RecipeIngredient(name: $0) })
    }

    private func blocked(allergies: [String] = [], never: [String] = [], diet: [String] = []) -> Set<Int> {
        var m = Member(id: "m", householdId: "h", userId: nil, role: .child, displayName: "Līva")
        m.prefs.allergies = allergies; m.prefs.never = never; m.prefs.diet = diet
        let check = DeckFilter.Checker(DeckFilter.rules(for: [m]))
        return Set(Self.recipes.indices.filter { !check.allows(Self.recipes[$0]) })
    }

    /// What people type → the food family. Singular, plural, cases, diminutives, everyday names.
    private let typed: [String: [String]] = [
        "dairy": ["piens", "piena", "pienu", "Pieniņš", "piena produkti", "laktoze", "laktozes nepanesība", "govs piens", "sviests", "pret pienu", "kazeīns"],
        "egg": ["olas", "ola", "olu", "oliņas", "vistas olas", "OLAS"],
        "gluten": ["glutēns", "glutēnu", "glutens", "celiakija", "lipeklis", "bez glutēna"],
        "wheat": ["kvieši", "kviešu milti", "milti", "maize", "maizīte"],
        "barley": ["mieži", "miežu", "grūbas"],
        "oats": ["auzas", "auzu pārslas"],
        "nuts": ["rieksti", "riekstu", "riekstiņi", "rieksts", "visi rieksti", "alerģija pret riekstiem"],
        "peanut": ["zemesrieksti", "zemesrieksts", "zemesriekstu", "arahis"],
        "almond": ["mandeles", "mandeļu"], "hazelnut": ["lazdu rieksti", "lazdurieksti"], "walnut": ["valrieksti"],
        "fish": ["zivis", "zivs", "zivju", "zivtiņas"],
        "crustacean": ["garneles", "garneļu", "vēžveidīgie", "krabji"], "mollusc": ["gliemenes", "mīdijas", "kalmāri"],
        "soy": ["soja", "sojas", "sojas pupiņas"], "sesame": ["sezams", "sezama sēklas", "tahini"],
        "celery": ["selerija", "selerijas"], "mustard": ["sinepes", "sinepju"], "cheese": ["siers", "sieriņš", "sieri"],
        "mushroom": ["sēnes", "sēnītes"], "pork": ["cūkgaļa"], "legume": ["pākšaugi", "pupas", "zirņi"],
        "citrus": ["citrusi", "citrusaugļi"], "tomato": ["tomāti", "tomātu"], "cocoa": ["šokolāde", "kakao"],
        "corn": ["kukurūza"], "berries": ["ogas"], "alcohol": ["alkohols", "vīns"],
    ]

    func testEveryWordFormFindsEveryRecipe() {
        XCTAssertEqual(Self.recipes.count, 416)
        for (family, words) in typed {
            let truth = Set(Self.library.contains[family]!)
            XCTAssertFalse(truth.isEmpty, family)
            for w in words {
                let hit = blocked(allergies: [w])
                let missed = truth.subtracting(hit).sorted().map { Self.recipes[$0].title }
                let extra = hit.subtracting(truth).sorted().map { Self.recipes[$0].title }
                XCTAssertTrue(missed.isEmpty, "\(w): let through \(missed.count): \(missed.prefix(3))")
                XCTAssertTrue(extra.isEmpty, "\(w): blocked for nothing \(extra.count): \(extra.prefix(3))")
            }
        }
    }

    func testSeveralFoodsInOneTag() {
        let all = ["dairy", "egg", "nuts"].reduce(into: Set<Int>()) { $0.formUnion(Self.library.contains[$1]!) }
        XCTAssertEqual(blocked(allergies: ["piens, olas un rieksti"]), all)
        XCTAssertEqual(blocked(allergies: ["piens", "olas/rieksti"]), all)
    }

    func testDietChips() {
        XCTAssertEqual(blocked(diet: ["gluten_free"]), Set(Self.library.contains["gluten"]!))
        XCTAssertEqual(blocked(diet: ["no_dairy"]), Set(Self.library.contains["dairy"]!))
        XCTAssertEqual(blocked(diet: ["no_pork"]), Set(Self.library.contains["pork"]!))
        XCTAssertTrue(blocked(diet: ["vegan"]).isSuperset(of: Self.library.contains["egg"]!))
        XCTAssertTrue(blocked().isEmpty)
    }

    func testFoodsHiddenInOtherNames() {
        for (text, term) in [("Parmezāns", "piens"), ("Kausēts sviests vai gī", "piens"), ("biezpiena jogurts", "laktoze"), ("halloumi", "piens"),
                             ("baltā šokolāde", "piens"), ("Kuskuss", "glutēns"), ("Mannas putraimi", "glutēns"), ("Pērļu grūbas", "glutēns"),
                             ("Sojas mērce", "glutēns"), ("tumšais alus (stouts)", "mieži"), ("Rupjmaize", "rudzi"), ("speltas milti", "kvieši"),
                             ("Majonēze", "olas"), ("tomātu pasta, olu nūdeles", "olas"), ("marcipāns", "rieksti"), ("malti mandeļi", "rieksti"),
                             ("Zemesriekstu sviests", "rieksti"), ("Vorčesteras mērce", "zivis"), ("tunča konservi", "zivis"), ("laša fileja", "lasis"),
                             ("tīģergarneles", "garneles"), ("humuss", "sezams"), ("tofu", "soja"), ("biešu zupa", "bietes"), ("brieža gaļa", "briedis"),
                             ("sīpoliņi", "sīpoli"), ("burkāns, sarīvēts", "burkāniņi"), ("vistas stilbiņi", "vistiņa")] {
            XCTAssertTrue(DeckFilter.mentions(text, term), "\(term) → \(text)")
        }
    }

    func testAbsurdHits() {
        for (text, term) in [("šokolāde", "ola"), ("granola", "ola"), ("olīvas", "ola"), ("kokosriekstu piens", "piens"), ("Mandeļu piens", "piens"),
                             ("zemesriekstu sviests", "piens"), ("kakao sviests", "piens"), ("sviesta ķirbis", "piens"), ("sierāboliņa lapas", "siers"),
                             ("rīsu milti", "glutēns"), ("rīsu nūdeles", "glutēns"), ("griķu milti", "kvieši"), ("tomātu pasta", "glutēns"),
                             ("miltainie kartupeļi", "milti"), ("maizeskoks", "maize"), ("muskatrieksts", "rieksts"), ("ūdenskastaņi", "rieksti"),
                             ("austersēnes", "austeres"), ("piparmētra", "pipari"), ("cukini", "cūkgaļa"), ("cukurs", "cūkgaļa"), ("rozīnes", "rozā"),
                             ("kerisik", "rīsi"), ("olīvas bez kauliņiem", "kauliņi"), ("ančo čili", "zivis"), ("krāsviela", "soja")] {
            XCTAssertFalse(DeckFilter.mentions(text, term), "\(term) ↛ \(text)")
        }
    }

    /// "Neēd nekad: piens" is about the drink; "zivis" or "sieri" there still mean the whole family.
    func testNeverIsNarrowerThanAnAllergy() {
        XCTAssertFalse(DeckFilter.mentions("Parmezāns", "piens", never: true))
        XCTAssertTrue(DeckFilter.mentions("Piens (mērcei)", "piens", never: true))
        XCTAssertFalse(DeckFilter.mentions("Majonēze", "olas", never: true))
        XCTAssertEqual(blocked(never: ["zivis"]), Set(Self.library.contains["fish"]!))
        XCTAssertEqual(blocked(never: ["sēnes"]), Set(Self.library.contains["mushroom"]!))
    }

    /// The whole library with many allergies is dealt in one go on the main thread.
    func testDeckIsFastEnough() {
        let start = Date()
        _ = blocked(allergies: ["piens", "olas", "rieksti", "zivis", "glutēns", "burkāni", "ķiploki"])
        XCTAssertLessThan(Date().timeIntervalSince(start), 1.5)
    }
}
