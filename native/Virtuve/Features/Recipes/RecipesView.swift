//  RecipesView.swift — 06 Receptes (tab 2 root): 06a library grid, 06b "Gatavotas" list with
//  stars + trophy summary, 06c no results / no saved. Spec: specs/06-Receptes.md,
//  mockups v2-06a…c (V2 wins: sticker header with dice + "+", sticker search field).
//
//  Data: `model.library` (loaded lazily) ∪ household saved recipes (imports), saved
//  (`model.savedRecipes` / `model.savedIDs`), cooked (`model.history`).

import SwiftUI

// MARK: - Filter

private enum RecipesFilter: Hashable {
    case all, saved, cooked
    case category(RecipeCategory)

    var key: String {
        switch self {
        case .all: "all"
        case .saved: "saved"
        case .cooked: "cooked"
        case .category(let c): c.rawValue
        }
    }
}

/// One row of the "Gatavotas" list (latest cook of each recipe).
private struct RecipesCookedRow: Identifiable {
    let id: String            // recipe id
    let title: String
    let imageURL: URL?
    let cookedOn: String
    let rating: MealRating?
}

// MARK: - Screen

struct RecipesView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router

    @State private var query = ""
    @State private var filter: RecipesFilter = .all
    @State private var diceTurns: Double = 0
    @FocusState private var searchFocused: Bool

    var body: some View {
        Group {
            if model.household == nil {
                NoHouseholdView(color: Palette.tomato)
            } else {
                content
            }
        }
        .background(Palette.bg.ignoresSafeArea())
        .navigationTitle("Receptes")
        .toolbar(.hidden, for: .navigationBar)
        .task { await model.loadLibraryIfNeeded() }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header.riseIn(0)
                searchField.riseIn(1)
                filterRow.riseIn(2)
                mainSection
            }
            .padding(.bottom, Space.xl)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .refreshable {
            await model.refreshAll()
            await model.loadLibraryIfNeeded()
        }
    }

    // MARK: Header

    private var header: some View {
        ScreenHeader(title: "Receptes") {
            HStack(spacing: Space.sm) {
                RecipesDiceButton(turns: diceTurns, action: surprise)
                    .accessibilityIdentifier("recipes.dice")
                RoundButton(systemImage: "plus", accessibilityLabel: "Importēt recepti", fill: Palette.tomato, size: 50) {
                    router.present(.importRecipe)
                }
                .accessibilityIdentifier("recipes.import")
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Palette.label2)
                .accessibilityHidden(true)
            TextField("Meklēt receptes…", text: $query)
                .font(.vBody)
                .focused($searchFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .accessibilityIdentifier("recipes.search")
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Palette.label3)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Notīrīt meklēšanu")
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: Size.field)
        .sticker(radius: Radius.card, shadow: 4)
        .padding(.horizontal, Space.md)
        .padding(.top, Space.xs)
    }

    private var filterRow: some View {
        ChipRow {
            Group {
                Chip(title: "Visas", isSelected: filter == .all) { select(.all) }
                    .accessibilityIdentifier("recipes.filter.all")
                Chip(title: "Saglabātās", systemImage: "heart.fill", isSelected: filter == .saved) { select(.saved) }
                    .accessibilityIdentifier("recipes.filter.saved")
                Chip(title: "Gatavotas", systemImage: "star.fill", isSelected: filter == .cooked) { select(.cooked) }
                    .accessibilityIdentifier("recipes.filter.cooked")
                ForEach(RecipeCategory.allCases) { c in
                    Chip(title: c.title, isSelected: filter == .category(c)) { select(.category(c)) }
                        .accessibilityIdentifier("recipes.filter.\(c.rawValue)")
                }
            }
            .padding(.vertical, 4)
        }
        .padding(.top, Space.md)
        .padding(.bottom, Space.xs)
    }

    // MARK: Main

    @ViewBuilder private var mainSection: some View {
        if filter == .cooked {
            cookedSection
        } else {
            gridSection
        }
    }

    @ViewBuilder private var gridSection: some View {
        let recipes = gridRecipes
        if filter != .saved && model.library.isEmpty && model.libraryState != .loaded {
            if model.libraryState == .failed {
                ErrorState { Task { await model.loadLibraryIfNeeded() } }
                    .frame(maxWidth: .infinity)
                    .padding(.top, Space.xxl)
            } else {
                RecipesLoadingGrid()
            }
        } else if recipes.isEmpty {
            gridEmptyState
        } else {
            Text(Plural.count(recipes.count, "recepte", "receptes"))
                .font(.vSub)
                .foregroundStyle(Palette.label2)
                .rollingNumber()
                .padding(.horizontal, Space.lg + 4)
                .padding(.top, Space.xs)
                .padding(.bottom, Space.sm)
                .accessibilityIdentifier("recipes.count")
                .riseIn(2)
            grid(recipes)
        }
    }

    private func grid(_ recipes: [Recipe]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12, alignment: .top),
                            GridItem(.flexible(), spacing: 12, alignment: .top)],
                  spacing: 18) {
            ForEach(Array(recipes.enumerated()), id: \.element.id) { index, recipe in
                tile(recipe)
                    .riseIn(index < 8 ? index + 3 : 0)
            }
        }
        .padding(.horizontal, Space.md)
        .padding(.bottom, Space.sm)
    }

    private func tile(_ recipe: Recipe) -> some View {
        let saved = model.isSaved(recipe.id)
        return ZStack(alignment: .topTrailing) {
            NavigationLink(value: Route.recipe(id: recipe.id)) {
                RecipesGridCard(recipe: recipe)
            }
            .buttonStyle(ChunkyPressStyle(shadow: 4))
            .accessibilityIdentifier("recipes.tile.\(recipe.id)")

            if saved {
                HeartButton(isSaved: savedBinding(recipe))
                    .padding(6)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
        }
        .animation(Motion.pop, value: saved)
        .contextMenu {
            Button {
                toggleSaved(recipe)
            } label: {
                Label(saved ? "Noņemt" : "Saglabāt", systemImage: saved ? "heart.slash" : "heart")
            }
            Button {
                router.startCooking(recipeID: recipe.id)
            } label: {
                Label("Gatavot", systemImage: "flame")
            }
        }
    }

    @ViewBuilder private var gridEmptyState: some View {
        if filter == .saved && query.trimmed.isEmpty {
            EmptyState(title: "Vēl nav saglabātu receptu", systemImage: "heart",
                       message: "Pieskaries ♥ jebkurai receptei.", color: Palette.pink) {
                EmptyView()
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 56)
        } else {
            noResultsState
        }
    }

    private var noResultsState: some View {
        EmptyState(title: "Nekas netika atrasts", systemImage: "magnifyingglass",
                   message: "Pamēģini citu vārdu vai noņem filtru.", color: Palette.grape) {
            Button {
                clearSearch()
            } label: {
                VButtonLabel(title: "Notīrīt meklēšanu")
            }
            .buttonStyle(.vSecondary)
            .accessibilityIdentifier("recipes.clearSearch")
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 56)
    }

    // MARK: Gatavotas (06b)

    @ViewBuilder private var cookedSection: some View {
        let rows = cookedRows
        if model.history.isEmpty {
            EmptyState(title: "Vēl nekas nav gatavots", systemImage: "trophy",
                       message: "Pagatavo kādu recepti — te krāsies zvaigznes.", color: Palette.lemon) {
                EmptyView()
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 56)
        } else {
            VStack(spacing: Space.lg) {
                RecipesTrophyCard(total: model.history.count, newThisMonth: newThisMonth)
                    .popIn()
                if rows.isEmpty {
                    noResultsState
                } else {
                    cookedList(rows)
                }
            }
            .padding(.top, Space.xs)
        }
    }

    private func cookedList(_ rows: [RecipesCookedRow]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 { DashedDivider() }
                NavigationLink(value: Route.recipe(id: row.id)) {
                    RecipesCookedRowView(row: row)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("recipes.cooked.\(row.id)")
                .riseIn(min(index + 1, 10))
            }
        }
        .sticker(radius: Radius.group)
        .padding(.horizontal, Space.md)
    }

    // MARK: Data

    /// Library plus household recipes not in the library (imports/AI that were saved).
    private var allRecipes: [Recipe] {
        var seen = Set(model.library.map(\.id))
        var out = model.library
        for r in model.savedRecipes where !seen.contains(r.id) {
            out.append(r)
            seen.insert(r.id)
        }
        return out
    }

    private func matches(_ title: String) -> Bool {
        let q = query.trimmed.folded
        return q.isEmpty || title.folded.contains(q)
    }

    private var gridRecipes: [Recipe] {
        switch filter {
        case .all:
            return allRecipes.filter { matches($0.title) }
        case .saved:
            return savedSorted.filter { matches($0.title) }
        case .category(let c):
            return allRecipes.filter { RecipeInfo.category($0) == c && matches($0.title) }
        case .cooked:
            return []
        }
    }

    /// Saved, household favourites first: rating (stars), then times cooked, then title.
    private var savedSorted: [Recipe] {
        let ids = model.savedIDs
        var list = model.savedRecipes.filter { ids.contains($0.id) }
        let have = Set(list.map(\.id))
        list += model.library.filter { ids.contains($0.id) && !have.contains($0.id) }   // optimistic saves
        var counts: [String: Int] = [:]
        for e in model.history { counts[e.recipeId, default: 0] += 1 }
        return list.sorted { a, b in
            let ra = model.rating(for: a.id)?.stars ?? 0
            let rb = model.rating(for: b.id)?.stars ?? 0
            if ra != rb { return ra > rb }
            let ca = counts[a.id] ?? 0
            let cb = counts[b.id] ?? 0
            if ca != cb { return ca > cb }
            return a.title.localizedCompare(b.title) == .orderedAscending
        }
    }

    private var cookedRows: [RecipesCookedRow] {
        var lookup: [String: Recipe] = [:]
        for r in allRecipes { lookup[r.id] = r }
        var seen = Set<String>()
        var rows: [RecipesCookedRow] = []
        let sorted = model.history.sorted { $0.cookedOn > $1.cookedOn }
        for e in sorted where !seen.contains(e.recipeId) {
            seen.insert(e.recipeId)
            let r = model.recipeCache[e.recipeId] ?? lookup[e.recipeId]
            let title = r?.title ?? e.recipeTitle
            guard matches(title) else { continue }
            rows.append(RecipesCookedRow(id: e.recipeId, title: title, imageURL: r?.imageURL, cookedOn: e.cookedOn,
                                         rating: e.rating ?? model.rating(for: e.recipeId)))
        }
        return rows
    }

    /// Distinct recipes cooked for the first time this month.
    private var newThisMonth: Int {
        var first: [String: String] = [:]
        for e in model.history {
            if let f = first[e.recipeId], f <= e.cookedOn { continue }
            first[e.recipeId] = e.cookedOn
        }
        let cal = Day.calendar
        let now = Day.now()
        return first.values.filter { iso in
            guard let d = Day.date(iso) else { return false }
            return cal.isDate(d, equalTo: now, toGranularity: .month)
        }.count
    }

    // MARK: Actions

    private func select(_ f: RecipesFilter) {
        withAnimation(Motion.standard) { filter = f }
    }

    private func clearSearch() {
        searchFocused = false
        withAnimation(Motion.standard) {
            query = ""
            filter = .all
        }
    }

    private func savedBinding(_ recipe: Recipe) -> Binding<Bool> {
        Binding(get: { model.isSaved(recipe.id) }, set: { _ in toggleSaved(recipe) })
    }

    private func toggleSaved(_ recipe: Recipe) {
        Task { @MainActor in await model.toggleSaved(recipe) }
    }

    /// "Pārsteidz mani": random recipe from the current filter; the dice spins, then push.
    private func surprise() {
        let pool: [String] = filter == .cooked ? cookedRows.map(\.id) : gridRecipes.map(\.id)
        guard let id = pool.randomElement() else {
            Haptics.error()
            return
        }
        Haptics.selection()
        withAnimation(Motion.rise) { diceTurns += 1 }
        let r = router
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            r.push(.recipe(id: id), on: .recipes)
        }
    }
}

// MARK: - Pieces

/// Grape round button whose dice icon spins a full turn per tap.
private struct RecipesDiceButton: View {
    let turns: Double
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        Button(action: action) {
            Image(systemName: "dice")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.ink)
                .rotationEffect(.degrees(reduce ? 0 : turns * 360))
                .frame(width: 50, height: 50)
                .background(Palette.grape, in: Circle())
                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Size.outline))
                .background(Circle().fill(Palette.ink).offset(y: 3))
                .contentShape(Circle())
        }
        .buttonStyle(ChunkyPressStyle(shadow: 3))
        .accessibilityLabel("Pārsteidz mani")
    }
}

/// Library tile as in v2-06a: photo on top, ink rule, title (2 lines reserved) + meta.
private struct RecipesGridCard: View {
    let recipe: Recipe

    private var minutes: Int {
        recipe.timeTotalMin > 0 ? recipe.timeTotalMin : max(recipe.timeActiveMin, 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .aspectRatio(1 / 0.85, contentMode: .fit)
                .overlay { RecipeImage(url: recipe.imageURL, title: recipe.title) }
                .clipped()
            Rectangle().fill(Palette.ink).frame(height: Size.outline)
            VStack(alignment: .leading, spacing: 4) {
                Text(recipe.title)
                    .font(.vBody)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                Text("\(RecipeInfo.minutes(minutes)) · \(recipe.servings) porc.")
                    .font(.vSub)
                    .foregroundStyle(Palette.label2)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .sticker(radius: Radius.card, shadow: 4)
        .accessibilityElement(children: .combine)
    }
}

private struct RecipesLoadingGrid: View {
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 18) {
            ForEach(0..<6, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    Palette.fill.aspectRatio(1 / 0.85, contentMode: .fit)
                    RoundedRectangle(cornerRadius: 6).fill(Palette.fillStrong).frame(height: 14).padding(.horizontal, 12)
                    RoundedRectangle(cornerRadius: 6).fill(Palette.fill).frame(width: 80, height: 12).padding(.horizontal, 12).padding(.bottom, 12)
                }
                .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .sticker(radius: Radius.card)
            }
        }
        .padding(.horizontal, Space.md)
        .padding(.top, Space.md)
        .accessibilityHidden(true)
    }
}

/// "12 ēdieni pagatavoti · Šomēnes · 4 jauni" (v2-06b).
private struct RecipesTrophyCard: View {
    let total: Int
    let newThisMonth: Int

    var body: some View {
        HStack(spacing: Space.md) {
            Image(systemName: "trophy.fill")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Palette.ink)
                .frame(width: 60, height: 60)
                .sticker(Palette.lemon, radius: 18, shadow: 0)
                .rotationEffect(.degrees(-5))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(total) \(Plural.lv(total, "ēdiens pagatavots", "ēdieni pagatavoti"))")
                    .font(.vCardTitle)
                    .rollingNumber()
                Text("Šomēnes · \(Plural.count(newThisMonth, "jauns", "jauni"))")
                    .font(.vSub)
                    .foregroundStyle(Palette.label2)
            }
            Spacer(minLength: 0)
        }
        .padding(Space.md)
        .sticker(Palette.lemonSoft)
        .padding(.horizontal, Space.md)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("recipes.trophy")
    }
}

private struct RecipesCookedRowView: View {
    let row: RecipesCookedRow

    var body: some View {
        HStack(spacing: Space.md) {
            RecipeImage(url: row.imageURL, title: "")
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.ink, lineWidth: Size.outline))
                .rotationEffect(.degrees(-3))
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title).font(.vBody).lineLimit(2).multilineTextAlignment(.leading)
                Text(Day.relative(row.cookedOn)).font(.vSub).foregroundStyle(Palette.label2)
            }
            Spacer(minLength: Space.xs)
            VStack(alignment: .trailing, spacing: 3) {
                RecipesStars(count: row.rating?.stars ?? 0)
                if let rating = row.rating {
                    Text(rating.title).font(.vCaption).foregroundStyle(wordColor(rating))
                }
            }
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func wordColor(_ r: MealRating) -> Color {
        switch r {
        case .love: Palette.soonText
        case .ok: Palette.label2
        case .never: Palette.dangerText
        }
    }
}

/// 3 stars, `count` filled; they pop in one after another.
private struct RecipesStars: View {
    let count: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { i in
                Image(systemName: i < count ? "star.fill" : "star")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(i < count ? Palette.accent : Palette.label3)
                    .popIn(delay: 0.2 + Double(i) * 0.08)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) no 3 zvaigznēm")
    }
}
