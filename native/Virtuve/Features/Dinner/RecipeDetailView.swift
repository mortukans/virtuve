//  RecipeDetailView.swift — 04 Recepte. Stretchy photo hero with round back / heart / ⋯
//  buttons, a title card overlapping the hero, Sastāvdaļas | Soļi, portions stepper that
//  rescales amounts, JĀPĒRK / IR MĀJĀS groups, nutrition card, "Pielāgot ar AI" sheet (04c)
//  and a bottom bar with the cart button + "Gatavot!".

import SwiftUI

private enum DinnerRecipeTab: Hashable { case ingredients, steps }

private enum DinnerRecipeLayout {
    static let heroHeight: CGFloat = 300
    static let space = NamedCoordinateSpace.named("dinner.recipe.scroll")
}

struct RecipeDetailView: View {
    let recipeID: String

    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var recipe: Recipe?
    @State private var failed = false
    @State private var retrying = false
    @State private var portions = 2
    @State private var tab: DinnerRecipeTab = .ingredients
    @State private var showTransform = false
    @State private var transforming = false
    @State private var addingMissing = false
    @State private var addedMissing = false
    @State private var collapsed = false
    @State private var flip: Double = 0

    var body: some View {
        ZStack {
            Palette.bg.ignoresSafeArea()
            if let r = recipe {
                content(r)
            } else if failed {
                errorView
            } else {
                loadingView
            }
            if transforming {
                transformOverlay
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationTitle(recipe?.title ?? "Recepte")
        .task(id: recipeID) { await load() }
        .sheet(isPresented: $showTransform) { transformSheet }
    }

    // MARK: loading

    private func load() async {
        if recipe == nil, let cached = model.recipeCache[recipeID] { show(cached) }
        do {
            let r = try await model.recipe(recipeID)
            if recipe == nil {
                show(r)
            } else if recipe?.id == r.id {
                recipe = r
            }
            failed = false
        } catch {
            if recipe == nil { failed = true }
        }
    }

    private func show(_ r: Recipe) {
        recipe = r
        portions = min(max(r.servings, 1), 12)
    }

    private func retry() {
        retrying = true
        Task {
            await load()
            retrying = false
        }
    }

    private var loadingView: some View {
        VStack(spacing: Space.md) {
            Rectangle().fill(Palette.fill).frame(height: DinnerRecipeLayout.heroHeight)
            SkeletonCard(imageHeight: 0).padding(.horizontal, Space.md).padding(.top, -60)
            Spacer()
        }
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .topLeading) {
            RoundButton(systemImage: "chevron.left", accessibilityLabel: "Atpakaļ") { dismiss() }
                .padding(.horizontal, Space.md)
                .padding(.top, Space.xs)
        }
    }

    private var errorView: some View {
        VStack(spacing: 0) {
            HStack {
                RoundButton(systemImage: "chevron.left", accessibilityLabel: "Atpakaļ") { dismiss() }
                    .accessibilityIdentifier("recipe.back")
                Spacer()
            }
            .padding(.horizontal, Space.md)
            .padding(.top, Space.xs)
            Spacer()
            EmptyState(title: "Recepte nav pieejama", systemImage: "fork.knife",
                       message: "Iespējams, tā ir dzēsta.", color: Palette.tomato) {
                Button { retry() } label: {
                    VButtonLabel(title: "Mēģināt vēlreiz", systemImage: "arrow.clockwise", isLoading: retrying)
                }
                .buttonStyle(.vSecondary)
                Button { dismiss() } label: { VButtonLabel(title: "Atpakaļ") }
                    .buttonStyle(.vSecondary)
            }
            Spacer()
        }
    }

    // MARK: content

    private func content(_ r: Recipe) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                hero(r)
                titleCard(r)
                    .padding(.top, -56)
                    .riseIn(0)
                StickerSegmented(options: [(DinnerRecipeTab.ingredients, "Sastāvdaļas"), (DinnerRecipeTab.steps, "Soļi")],
                                 selection: $tab)
                    .padding(.horizontal, Space.md)
                    .padding(.top, Space.xl)
                    .riseIn(1)
                if tab == .ingredients {
                    ingredientsTab(r)
                } else {
                    stepsTab(r)
                }
                nutritionCard(r)
                    .riseIn(6)
                DinnerAttribution(recipe: r)
            }
            .padding(.bottom, Space.lg)
        }
        .scrollIndicators(.hidden)
        .coordinateSpace(DinnerRecipeLayout.space)
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .top) { topBar(r) }
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar(r) }
    }

    private func hero(_ r: Recipe) -> some View {
        GeometryReader { geo in
            let minY = geo.frame(in: DinnerRecipeLayout.space).minY
            let stretch = max(0, minY)
            // AI tag only once the AI photo has loaded; bottom-right, above the title card
            // that overlaps the hero by 56 pt.
            RecipeImage(url: r.imageURL, title: r.title, aiBadge: r.imageIsAi,
                        aiBadgeAlignment: .bottomTrailing,
                        aiBadgeInsets: EdgeInsets(top: 0, leading: 0, bottom: 68, trailing: Space.lg))
                .frame(width: geo.size.width, height: DinnerRecipeLayout.heroHeight + stretch)
                .clipped()
                .offset(y: -stretch)
                .onChange(of: minY < -(DinnerRecipeLayout.heroHeight - 150)) { _, isCollapsed in
                    withAnimation(Motion.standard) { collapsed = isCollapsed }
                }
        }
        .frame(height: DinnerRecipeLayout.heroHeight)
        .accessibilityHidden(true)
    }

    private func titleCard(_ r: Recipe) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text(r.title)
                .font(.vTitle)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("recipe.title")
            if !r.summary.isEmpty {
                Text(r.summary)
                    .font(.vSub)
                    .foregroundStyle(Palette.label2)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            FlowLayout(spacing: Space.xs) {
                DinnerMetaPill(systemImage: "clock", text: RecipeInfo.minutes(r.timeTotalMin))
                    .accessibilityLabel(Text("\(RecipeInfo.minutes(r.timeTotalMin)) kopā, \(RecipeInfo.minutes(max(r.timeActiveMin, 1))) aktīvi"))
                DinnerMetaPill(systemImage: "person.2", text: "\(portions) porc.")
                    .rollingNumber()
                if let kcal = r.kcal, kcal > 0 {
                    DinnerMetaPill(systemImage: "flame", text: "\(kcal) kcal", fill: Palette.saffronSoft)
                }
                if let cost = DinnerRecipeMath.perPerson(r) {
                    DinnerMetaPill(systemImage: "eurosign", text: cost, fill: Palette.mintSoft)
                }
            }
            .padding(.top, Space.xxs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.lg)
        .sticker()
        .rotation3DEffect(.degrees(flip), axis: (x: 0, y: 1, z: 0))
        .padding(.horizontal, Space.md)
    }

    // MARK: 04a ingredients

    private func ingredientsTab(_ r: Recipe) -> some View {
        let split = DinnerRecipeMath.split(r, haveNames: model.haveNames)
        let factor = DinnerRecipeMath.factor(r, portions: portions)
        return VStack(spacing: 0) {
            HStack {
                Text(RecipeInfo.servings(portions))
                    .font(.vSection)
                    .rollingNumber()
                Spacer()
                StickerStepper(value: $portions, range: 1...12, label: "")
                    .accessibilityLabel(Text("Porcijas"))
                    .accessibilityIdentifier("recipe.portions")
            }
            .padding(.horizontal, Space.lg)
            .padding(.top, Space.lg)
            .riseIn(2)

            if r.ingredients.isEmpty && split.missing.isEmpty {
                Text("Sastāvdaļu saraksta nav.")
                    .font(.vSub)
                    .foregroundStyle(Palette.label2)
                    .padding(.top, Space.lg)
            }
            if !split.missing.isEmpty {
                GroupCaption(text: "Jāpērk · \(split.missing.count)")
                    .riseIn(3)
                StickerGroup { ingredientRows(split.missing, atHome: false, factor: factor) }
                    .rollingNumber()
                    .riseIn(3)
            }
            if !split.have.isEmpty {
                GroupCaption(text: "Ir mājās · \(split.have.count)")
                    .riseIn(4)
                StickerGroup { ingredientRows(split.have, atHome: true, factor: factor) }
                    .rollingNumber()
                    .riseIn(4)
            }
            tagsRow(r)
                .riseIn(5)
        }
    }

    private func ingredientRows(_ items: [RecipeIngredient], atHome: Bool, factor: Double) -> some View {
        ForEach(Array(items.enumerated()), id: \.offset) { i, ing in
            if i > 0 { DashedDivider() }
            IngredientRow(name: ing.name.capitalizedFirst, amount: Quantity.scale(ing.qty, by: factor), isAtHome: atHome)
                .font(.vBody)
                .padding(.horizontal, Space.md)
                .frame(minHeight: Size.rowMin)
        }
    }

    @ViewBuilder private func tagsRow(_ r: Recipe) -> some View {
        let titles = RecipeInfo.visibleTags(r).compactMap { RecipeInfo.tagTitle($0) }
        if !titles.isEmpty {
            FlowLayout(spacing: Space.xs) {
                ForEach(titles, id: \.self) { t in
                    Pill(text: t, fg: Palette.ink, bg: Palette.surface)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.md)
            .padding(.top, Space.lg)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: 04b steps

    @ViewBuilder private func stepsTab(_ r: Recipe) -> some View {
        if r.steps.isEmpty {
            Text("Soļu nav.")
                .font(.vSub)
                .foregroundStyle(Palette.label2)
                .padding(.top, Space.xl)
        } else {
            VStack(spacing: Space.md) {
                ForEach(Array(r.steps.enumerated()), id: \.offset) { i, step in
                    DinnerStepRow(number: i + 1, step: step)
                        .riseIn(i)
                }
            }
            .padding(.horizontal, Space.md)
            .padding(.top, Space.lg)
        }
    }

    // MARK: nutrition (end of both tabs)

    @ViewBuilder private func nutritionCard(_ r: Recipe) -> some View {
        let n = RecipeInfo.nutrition(r)
        if !n.isEmpty {
            let columns = nutritionColumns(n)
            VStack(alignment: .leading, spacing: Space.sm) {
                Text("UZTURVĒRTĪBA PORCIJĀ").font(.vCaption).tracking(0.4)
                HStack(alignment: .top, spacing: Space.xs) {
                    ForEach(columns.indices, id: \.self) { i in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(columns[i].0).font(.system(.title3, design: .rounded).weight(.bold)).monospacedDigit()
                            Text(columns[i].1).font(.vCaption).foregroundStyle(Palette.label2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                }
                if r.source == "ai" {
                    Text("Aptuvens aprēķins.").font(.vCaption).foregroundStyle(Palette.label3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.md)
            .sticker(Palette.lemonSoft, radius: Radius.group)
            .padding(.horizontal, Space.md)
            .padding(.top, Space.lg)
        }
    }

    private func nutritionColumns(_ n: RecipeInfo.Nutrition) -> [(String, String)] {
        var out: [(String, String)] = []
        if let v = n.kcal { out.append(("\(v)", "kcal")) }
        if let v = n.protein { out.append(("\(v) g", "olbalt.")) }
        if let v = n.carbs { out.append(("\(v) g", "ogļhidr.")) }
        if let v = n.fat { out.append(("\(v) g", "tauki")) }
        return out
    }

    // MARK: chrome

    private func topBar(_ r: Recipe) -> some View {
        let saved = model.isSaved(r.id)
        return HStack(spacing: Space.sm) {
            RoundButton(systemImage: "chevron.left", accessibilityLabel: "Atpakaļ") { dismiss() }
                .accessibilityIdentifier("recipe.back")
            Spacer(minLength: 0)
            if collapsed {
                Text(r.title)
                    .font(.vSection)
                    .lineLimit(1)
                    .transition(.opacity)
            }
            Spacer(minLength: 0)
            if !collapsed {
                RoundButton(systemImage: saved ? "heart.fill" : "heart",
                            accessibilityLabel: saved ? "Noņemt no saglabātajām" : "Saglabāt recepti",
                            iconColor: saved ? Palette.tomato : Palette.ink) {
                    Task { await model.toggleSaved(r) }
                }
                .sensoryFeedback(.impact(weight: .light), trigger: saved)
                .accessibilityIdentifier("recipe.save")
                .transition(.scale.combined(with: .opacity))
            }
            RoundButton(systemImage: "ellipsis", accessibilityLabel: "Pielāgot ar AI") { showTransform = true }
                .accessibilityIdentifier("recipe.more")
        }
        .padding(.horizontal, Space.md)
        .padding(.top, Space.xs)
        .padding(.bottom, Space.xs)
        .background {
            if collapsed {
                Palette.bg.ignoresSafeArea(edges: .top)
            }
        }
    }

    private func bottomBar(_ r: Recipe) -> some View {
        let missing = DinnerRecipeMath.split(r, haveNames: model.haveNames).missing
        return BottomActionBar(axis: .horizontal) {
            if !missing.isEmpty {
                cartButton(r, count: missing.count)
            }
            Button { router.startCooking(recipeID: r.id, servings: portions) } label: {
                VButtonLabel(title: "Gatavot!", systemImage: "flame")
            }
            .buttonStyle(.vPrimary)
            .accessibilityIdentifier("recipe.cook")
            .breathe()
        }
    }

    private func cartButton(_ r: Recipe, count: Int) -> some View {
        ZStack {
            RoundButton(systemImage: "cart", accessibilityLabel: "Pievienot trūkstošo pirkumiem",
                        fill: addedMissing ? Palette.surface : Palette.lemon, size: 56) { addMissing(r) }
                .opacity(addingMissing ? 0.4 : 1)
            if addingMissing { ProgressView().tint(Palette.ink) }
        }
        .overlay(alignment: .topTrailing) {
            if !addedMissing {
                Text("\(count)")
                    .font(.vCaption)
                    .foregroundStyle(.white)
                    .frame(minWidth: 26, minHeight: 26)
                    .background(Palette.tomato, in: Circle())
                    .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Size.outline))
                    .offset(x: 6, y: -6)
                    .transition(.scale.combined(with: .opacity))
                    .accessibilityHidden(true)
            }
        }
        .disabled(addedMissing || addingMissing)
        .accessibilityIdentifier("recipe.addMissing")
        .accessibilityValue(addedMissing ? Text("Pievienots") : Text("\(count) jāpērk"))
    }

    // MARK: 04c Pielāgot ar AI

    private var transformSheet: some View {
        DinnerTransformSheet(canAddMissing: canAddMissing,
                             onPick: { key in
                                 showTransform = false
                                 transform(key)
                             },
                             onAddMissing: {
                                 showTransform = false
                                 if let r = recipe { addMissing(r) }
                             })
            .presentationDetents([.medium, .large])
            .presentationBackground(Palette.bg)
            .presentationCornerRadius(Radius.sheet)
            .virtuveAppearance()
    }

    private var canAddMissing: Bool {
        guard let r = recipe, !addedMissing else { return false }
        return !DinnerRecipeMath.split(r, haveNames: model.haveNames).missing.isEmpty
    }

    private var transformOverlay: some View {
        ZStack {
            Palette.ink.opacity(0.45).ignoresSafeArea()
            VStack(spacing: Space.md) {
                ProgressView().controlSize(.large).tint(Palette.ink)
                Text("Pielāgoju recepti…").font(.vSection)
            }
            .padding(Space.xl)
            .sticker(radius: Radius.card)
            .popIn()
        }
        .transition(.opacity)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("recipe.transforming")
    }

    private func transform(_ key: TransformKey) {
        guard let r = recipe, !transforming else { return }
        Task {
            try? await Task.sleep(nanoseconds: 350_000_000)   // let the sheet slide away first
            withAnimation(Motion.standard) { transforming = true }
            do {
                let new = try await model.backend.aiTransform(r.id, transform: key)
                model.cache([new])
                withAnimation(Motion.standard) { transforming = false }
                // Reduce Motion: the card crossfades into the new version instead of flipping.
                withAnimation(reduceMotion ? .easeOut(duration: 0.2) : Motion.deal) {
                    recipe = new
                    portions = min(max(new.servings, 1), 12)
                    addedMissing = false
                    if !reduceMotion { flip += 360 }
                }
                Haptics.success()
            } catch {
                withAnimation(Motion.standard) { transforming = false }
                model.failToast("Neizdevās pielāgot recepti. Pamēģini vēlreiz.") { transform(key) }
            }
        }
    }

    private func addMissing(_ r: Recipe) {
        guard !addingMissing, !addedMissing else { return }
        addingMissing = true
        Task {
            await model.addMissingToShopping(r)
            addingMissing = false
            if model.toastMessage?.isError != true {
                withAnimation(Motion.pop) { addedMissing = true }
            }
        }
    }
}

// MARK: - Step row (04b)

private struct DinnerStepRow: View {
    let number: Int
    let step: RecipeStep

    var body: some View {
        HStack(alignment: .top, spacing: Space.md) {
            Text("\(number)")
                .font(.system(.title3, design: .rounded).weight(.bold))
                .frame(width: 40, height: 40)
                .background(Palette.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.ink, lineWidth: Size.outline))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.sm) {
                Text(step.cleanText)
                    .font(.vBody)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                if let minutes = step.effectiveTimerMin {
                    DinnerMetaPill(systemImage: "timer", text: "\(minutes) min", fill: Palette.saffronSoft)
                        .accessibilityLabel(Text("Taimeris \(minutes) min"))
                }
                if let url = step.imageURL {
                    DinnerStepPhoto(url: url, height: 170)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(Space.md)
        .sticker(radius: Radius.group)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(number). solis. \(step.cleanText)"))
    }
}

// MARK: - 04c sheet

private struct DinnerTransformSheet: View {
    let canAddMissing: Bool
    let onPick: (TransformKey) -> Void
    let onAddMissing: () -> Void

    @Environment(\.dismiss) private var dismiss
    private let columns = [GridItem(.flexible(), spacing: Space.sm), GridItem(.flexible(), spacing: Space.sm)]

    var body: some View {
        ScrollView {
            VStack(spacing: Space.md) {
                ZStack {
                    Text("Pielāgot ar AI").font(.vSection).accessibilityAddTraits(.isHeader)
                    HStack {
                        Spacer()
                        RoundButton(systemImage: "xmark", accessibilityLabel: "Aizvērt") { dismiss() }
                            .accessibilityIdentifier("recipe.transform.close")
                    }
                }
                Text("Izvēlies — AI pārtaisīs recepti dažās sekundēs.")
                    .font(.vSub)
                    .foregroundStyle(Palette.label2)
                    .multilineTextAlignment(.center)
                    .riseIn(0)
                LazyVGrid(columns: columns, spacing: Space.md) {
                    ForEach(Array(TransformKey.allCases.enumerated()), id: \.element) { i, key in
                        tile(key).riseIn(i + 1)
                    }
                }
                .padding(.top, Space.xs)
                if canAddMissing {
                    Button(action: onAddMissing) {
                        VButtonLabel(title: "Pievienot trūkstošo pirkumiem", systemImage: "cart")
                    }
                    .buttonStyle(.vSecondary)
                    .padding(.top, Space.xs)
                    .riseIn(7)
                    .accessibilityIdentifier("recipe.transform.addMissing")
                }
            }
            .padding(.horizontal, Space.md)
            .padding(.top, Space.lg)
            .padding(.bottom, Space.lg)
        }
        .scrollIndicators(.hidden)
    }

    private func tile(_ key: TransformKey) -> some View {
        Button { onPick(key) } label: {
            HStack(spacing: Space.sm) {
                Image(systemName: key.symbol)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 42, height: 42)
                    .background(Palette.surface, in: Circle())
                    .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Size.outline))
                Text(key.title)
                    .font(.vBody)
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.sm)
            .frame(maxWidth: .infinity, minHeight: 74, alignment: .leading)
            .sticker(tint(key), radius: Radius.button)
            .contentShape(Rectangle())
        }
        .buttonStyle(ChunkyPressStyle(shadow: 4))
        .accessibilityIdentifier("recipe.transform.\(key.rawValue)")
    }

    private func tint(_ key: TransformKey) -> Color {
        switch key {
        case .healthier: Palette.mintSoft
        case .cheaper: Palette.lemonSoft
        case .faster: Palette.saffronSoft
        case .vegetarian: Palette.mintSoft
        case .air_fryer: Palette.tomatoSoft
        case .more_portions: Palette.skySoft
        }
    }
}


// MARK: - Step photo + open-licence credit

/// Rounded sticker photo of a step ("how it should look now").
struct DinnerStepPhoto: View {
    let url: URL
    var height: CGFloat = 170
    var body: some View {
        // Shimmer while loading, then the photo crossfades in (never pops; fix list #18).
        AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.3))) { phase in
            switch phase {
            case .success(let image): image.resizable().scaledToFill().transition(.opacity)
            case .failure: Palette.fill
            default: RecipePhotoShimmer()
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.ink, lineWidth: Size.outline))
        .accessibilityHidden(true)
    }
}

/// "Pēc Wikibooks receptes (CC BY-SA 4.0), pielāgota" — required credit for open-licence recipes.
struct DinnerAttribution: View {
    let recipe: Recipe
    var body: some View {
        if let a = RecipeInfo.attribution(recipe) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Pēc Wikibooks receptes (\(a.license)), pielāgota latviski.")
                    .font(.vCaption).foregroundStyle(Palette.label2)
                if let url = a.url {
                    Link("Oriģinālā recepte un autori", destination: url)
                        .font(.vCaption).foregroundStyle(Palette.ink).underline()
                }
                if let p = RecipeInfo.photoCredit(recipe) {
                    if let url = p.url {
                        Link("Foto: \(p.text)", destination: url).font(.vCaption).foregroundStyle(Palette.label2)
                    } else {
                        Text("Foto: \(p.text)").font(.vCaption).foregroundStyle(Palette.label2)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.lg)
            .padding(.top, Space.md)
            .accessibilityElement(children: .combine)
        }
    }
}
