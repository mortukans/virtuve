import XCTest
@testable import Virtuve

final class HelpersTests: XCTestCase {
    func testLatvianPlural() {
        XCTAssertEqual(Plural.count(1, "prece", "preces"), "1 prece")
        XCTAssertEqual(Plural.count(3, "prece", "preces"), "3 preces")
        XCTAssertEqual(Plural.count(11, "prece", "preces"), "11 preces")
        XCTAssertEqual(Plural.count(21, "prece", "preces"), "21 prece")
        XCTAssertEqual(Plural.count(0, "prece", "preces"), "0 preces")
    }

    func testScaleQty() {
        XCTAssertEqual(Quantity.scale("300 g", by: 2), "600 g")
        XCTAssertEqual(Quantity.scale("1/2 gab.", by: 2), "1 gab.")
        XCTAssertEqual(Quantity.scale("2-3 ēd.k.", by: 2), "4–6 ēd.k.")
        XCTAssertEqual(Quantity.scale("pēc garšas", by: 3), "pēc garšas")
        XCTAssertEqual(Quantity.scale("1,5 l", by: 2), "3 l")
        XCTAssertEqual(Quantity.scale("1 gab.", by: 1.5), "1,5 gab.")
    }

    func testShoppingParse() {
        XCTAssertEqual(ShoppingParse.parse("2 l piens").name, "Piens")
        XCTAssertEqual(ShoppingParse.parse("2 l piens").qty, "2 l")
        XCTAssertEqual(ShoppingParse.parse("piens 2l").qty, "2l")
        XCTAssertEqual(ShoppingParse.parse("maize").name, "Maize")
        XCTAssertNil(ShoppingParse.parse("maize").qty)
        XCTAssertEqual(ShoppingParse.category(for: "Vistas fileja"), .meat)
        XCTAssertEqual(ShoppingParse.category(for: "Piens"), .dairy)
        XCTAssertEqual(ShoppingParse.category(for: "Tomāti"), .produce)
        XCTAssertEqual(ShoppingParse.category(for: "Kaut kas"), .other)
        // Folded matching (no diacritics / case) without folded collisions.
        XCTAssertEqual(ShoppingParse.category(for: "Sals"), .condiments)
        XCTAssertEqual(ShoppingParse.category(for: "Galda sāls"), .condiments)
        XCTAssertEqual(ShoppingParse.category(for: "piens"), .dairy)
        XCTAssertEqual(ShoppingParse.category(for: "Maize"), .bakery)
        XCTAssertEqual(ShoppingParse.category(for: "Cukurs"), .pantry_dry)
        XCTAssertEqual(ShoppingParse.category(for: "Šokolāde"), .snacks)
        XCTAssertEqual(ShoppingParse.category(for: "Mencas fileja"), .fish)
        XCTAssertEqual(ShoppingParse.category(for: "Tomātu mērce"), .condiments)
        XCTAssertEqual(ShoppingParse.category(for: "Sals").defaultLocation, .pantry)
        XCTAssertEqual(ShoppingParse.category(for: "Maize").defaultLocation, .pantry)
    }

    func testFreshness() {
        Day.now = { Day.date("2026-12-08")!.addingTimeInterval(18 * 3600) }
        XCTAssertEqual(FreshnessCalc.status(expiresOn: "2026-12-07", server: "fresh"), .expired)
        XCTAssertEqual(FreshnessCalc.status(expiresOn: "2026-12-08", server: "fresh"), .today)
        XCTAssertEqual(FreshnessCalc.status(expiresOn: "2026-12-09", server: "fresh"), .soon(days: 1))
        XCTAssertEqual(FreshnessCalc.status(expiresOn: "2026-12-10", server: "fresh"), .soon(days: 2))
        XCTAssertEqual(FreshnessCalc.status(expiresOn: "2026-12-20", server: "fresh"), .fresh)
        XCTAssertEqual(FreshnessCalc.status(expiresOn: nil, server: "use_today"), .today)
        Day.now = { Date() }
    }

    func testStepTimerAndText() {
        let s = RecipeStep(n: 1, text: "1. Vāri makaronus 10 minūtes sālītā ūdenī.")
        XCTAssertEqual(s.cleanText, "Vāri makaronus 10 minūtes sālītā ūdenī.")
        XCTAssertEqual(s.effectiveTimerMin, 10)
        XCTAssertNil(RecipeStep(n: 2, text: "Sagriez sīpolu.").effectiveTimerMin)
    }

    func testSettingsPrioritiesRoundTrip() throws {
        let json = #"{"priorities":{"fast":3,"high_protein":3,"cheap":0},"cooking_love":"love","equipment":["oven"],"weekly_budget":null}"#
        var s = try JSON.decoder.decode(HouseholdSettings.self, from: Data(json.utf8))
        XCTAssertEqual(s.selectedPriorities, [.fast, .high_protein])
        XCTAssertEqual(s.cookingLove, .love)
        s.setSelectedPriorities([.tasty])
        let out = String(data: try JSON.encoder.encode(s), encoding: .utf8)!
        XCTAssertTrue(out.contains("\"high_protein\":0"))
        XCTAssertTrue(out.contains("\"cooking_love\""))
    }

    func testRecipeDecodingTolerant() throws {
        let json = #"{"id":"r1","title":"Zupa","servings":null,"ingredients":[{"name":"Burkāns","qty":"2 gab.","have":true},{"bad":1}],"steps":[{"n":1,"text":"Vāri"}]}"#
        let r = try JSON.decoder.decode(Recipe.self, from: Data(json.utf8))
        XCTAssertEqual(r.servings, 2)
        XCTAssertEqual(r.ingredients.count, 2)
        XCTAssertEqual(r.steps.first?.text, "Vāri")
    }

    func testVoteLeader() {
        let a = Recipe(id: "a", title: "A"), b = Recipe(id: "b", title: "B")
        let v = VoteSession(id: "v", householdId: "h", createdBy: "u1", recipes: [a, b], votes: [
            VoteTally(voter: "u1", voterName: "Anna", recipeId: "a", choice: .ok),
            VoteTally(voter: "u1", voterName: "Anna", recipeId: "b", choice: .want),
            VoteTally(voter: "u2", voterName: "Jānis", recipeId: "a", choice: .want),
            VoteTally(voter: "u2", voterName: "Jānis", recipeId: "b", choice: .no),
        ])
        XCTAssertEqual(v.leaderID, "a")   // 1 want each; a has no "no"
    }

    func testAllergyMatchesEveryWordForm() {
        for (text, term) in [("ola, sakulta", "olas"), ("olu dzeltenumi", "Olas"), ("zemesriekstu sviests", "rieksti"),
                             ("Kviešu milti", "kvieši"), ("zivju buljons", "zivis"), ("Vistas pīrāgs ar sēnēm", "sēnes"),
                             ("sezama sēklas", "sezams"), ("piena pulveris", "piens"), ("burkāns, sarīvēts", "burkāni"),
                             ("sinepju pulveris", "Sinepes")] {
            XCTAssertTrue(DeckFilter.mentions(text, term), "\(term) → \(text)")
        }
        for (text, term) in [("olīvas", "olas"), ("olīveļļa", "olas"), ("muskatrieksts", "rieksti"), ("medījums", "medus"),
                             ("rīsi", "rieksti"), ("pienenes", "piparmētra"), ("kartupeļi", "sēnes")] {
            XCTAssertFalse(DeckFilter.mentions(text, term), "\(term) ↛ \(text)")
        }
    }

    func testWeekAcrossNewYear() {
        Day.now = { Day.date("2026-12-30")!.addingTimeInterval(19 * 3600) }
        defer { Day.now = { Date() } }
        XCTAssertEqual(TonightWeek.currentWeekDays().map(Day.iso),
                       ["2026-12-28", "2026-12-29", "2026-12-30", "2026-12-31", "2027-01-01", "2027-01-02", "2027-01-03"])
        let next = TonightWeek.nextSevenDays()
        XCTAssertEqual(next.map(Day.iso).last, "2027-01-05")
        XCTAssertEqual(Day.range(from: next[0], to: next[6]), "30. dec. – 5. janv.")
        XCTAssertEqual(Day.isoPlus(2), "2027-01-01")
        XCTAssertEqual(Day.daysFromToday("2027-01-02"), 3)
        XCTAssertEqual(FreshnessCalc.status(expiresOn: "2027-01-01", server: "fresh"), .soon(days: 2))
    }

    func testOldServerTimestamps() {
        Day.now = { ISO8601DateFormatter().date(from: "2026-12-25T12:00:00Z")! }
        defer { Day.now = { Date() } }
        XCTAssertFalse(Day.isOlder("2026-12-25T07:00:00.123456+00:00", thanHours: 6))
        XCTAssertTrue(Day.isOlder("2026-12-25T05:59:00.123456+00:00", thanHours: 6))
        XCTAssertFalse(Day.isOlder(nil, thanHours: 6))
        XCTAssertFalse(Day.isOlder("nav", thanHours: 6))
    }

    func testDeckFilterBlocksAllergy() {
        var liva = Member(id: "m", householdId: "h", userId: nil, role: .child, displayName: "Līva")
        liva.prefs.allergies = ["rieksti"]
        let rules = DeckFilter.rules(for: [liva])
        let r = Recipe(id: "r", title: "Salāti", ingredients: [RecipeIngredient(name: "Valrieksti")])
        XCTAssertFalse(DeckFilter.allows(r, rules))
        XCTAssertTrue(DeckFilter.allows(Recipe(id: "s", title: "Zupa", ingredients: [RecipeIngredient(name: "Burkāns")]), rules))
    }
}
