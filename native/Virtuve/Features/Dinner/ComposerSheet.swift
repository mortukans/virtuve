//  ComposerSheet.swift — 02 Ko ēdam? One sheet with its own NavigationStack:
//  composer (02a, 02b with a focus item) → dealing cards (02c) → "Tev ir 3 idejas!" hand of
//  cards (02d) → recipe detail (04) pushed inside the sheet.

import SwiftUI

// MARK: - Composer (02a / 02b)

struct ComposerSheet: View {
    let seed: ComposerSeed

    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    @State private var path = NavigationPath()
    @State private var didSetup = false
    @State private var eating: Set<String> = []
    @State private var guests = 0
    @State private var time: DinnerTimeChoice = .min30
    @State private var mood: Mood = .any
    @State private var useExpiring = false
    @State private var cheap = false
    @State private var focusID: String?

    var body: some View {
        NavigationStack(path: $path) {
            form
                .sheetToolbar("Ko ēdam?", onCancel: { dismiss() })
                .navigationDestination(for: DinnerIdeasRequest.self) { request in
                    DinnerIdeasView(request: request, onClose: { dismiss() })
                }
                .withRoutes()
        }
        .onAppear(perform: setup)
    }

    // MARK: layout

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                focusBanner
                sectionTitle("Kas ēd?").riseIn(1)
                eatersCard.riseIn(2)
                sectionTitle("Cik daudz laika?").riseIn(3)
                timePicker.riseIn(4)
                sectionTitle("Noskaņojums").riseIn(5)
                moodChips.riseIn(6)
                togglesCard.padding(.top, Space.xl).riseIn(7)
                emptyKitchenFooter.riseIn(8)
            }
            .padding(.bottom, Space.lg)
        }
        .scrollIndicators(.hidden)
        .background(Palette.bg)
        .safeAreaInset(edge: .bottom, spacing: 0) { ctaBar }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.vSection)
            .padding(.horizontal, Space.lg)
            .padding(.top, Space.xl)
            .padding(.bottom, Space.sm)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var focusBanner: some View {
        if let item = focusItem {
            HStack(spacing: Space.sm) {
                CategoryIcon(category: item.category, size: 40)
                Text("Izmantojam: \(Text(item.name).fontWeight(.black))")
                    .font(.vBody)
                    .lineLimit(2)
                    .accessibilityIdentifier("composer.focus")
                Spacer(minLength: Space.xxs)
                RoundButton(systemImage: "xmark", accessibilityLabel: "Noņemt produktu", size: 36) {
                    withAnimation(Motion.standard) { focusID = nil }
                }
                .accessibilityIdentifier("composer.focus.remove")
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
            .sticker(Palette.saffronSoft, radius: Radius.group)
            .padding(.horizontal, Space.md)
            .padding(.top, Space.sm)
            .transition(.scale(scale: 0.9).combined(with: .opacity))
            .riseIn(0)
        }
    }

    private var eatersCard: some View {
        HStack(alignment: .center, spacing: Space.sm) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.xs) {
                    ForEach(model.members) { m in
                        AttendanceToggle(name: m.displayName, initial: m.initial, color: model.color(for: m),
                                         isEating: eatingBinding(m.id))
                            .accessibilityIdentifier("composer.eater.\(m.displayName)")
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 6)
            }
            VStack(spacing: Space.xxs) {
                Text("Viesi").font(.vCaption).foregroundStyle(Palette.label2)
                StickerStepper(value: $guests, range: 0...10)
                    .accessibilityLabel(Text("Viesi"))
            }
            .fixedSize()
        }
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.md)
        .sticker(radius: Radius.group)
        .padding(.horizontal, Space.md)
    }

    private var timePicker: some View {
        StickerSegmented(options: DinnerTimeChoice.allCases.map { ($0, $0.title) }, selection: $time)
            .padding(.horizontal, Space.md)
    }

    private var moodChips: some View {
        FlowLayout(spacing: Space.xs) {
            ForEach(Mood.allCases) { m in
                Chip(title: m.title, systemImage: DinnerTimeChoice.symbol(for: m), isSelected: mood == m) {
                    withAnimation(Motion.pop) { mood = m }
                }
                .accessibilityIdentifier("composer.mood.\(m.rawValue)")
            }
        }
        .padding(.horizontal, Space.md)
        .padding(.bottom, 3)
    }

    private var togglesCard: some View {
        StickerGroup {
            StickerToggleRow(title: "Izlietot, kas drīz bojāsies", subtitle: expiringSubtitle, isOn: $useExpiring)
                .padding(.vertical, Space.xxs)
                .accessibilityIdentifier("composer.expiring")
            DashedDivider()
            StickerToggleRow(title: "Taupīgi", isOn: $cheap)
                .accessibilityIdentifier("composer.cheap")
        }
    }

    @ViewBuilder private var emptyKitchenFooter: some View {
        if model.kitchenItems.isEmpty {
            VStack(alignment: .leading, spacing: Space.sm) {
                Text("Virtuvē nav produktu — idejas būs no receptēm, trūkstošo varēsi pievienot pirkumiem.")
                    .font(.vSub)
                    .foregroundStyle(Palette.label2)
                    .fixedSize(horizontal: false, vertical: true)
                Chip(title: "Pievienot produktus", systemImage: "plus") { router.present(.addFood) }
                    .accessibilityIdentifier("composer.addFood")
            }
            .padding(.horizontal, Space.lg)
            .padding(.top, Space.md)
        }
    }

    private var ctaBar: some View {
        BottomActionBar {
            Button(action: deal) {
                VButtonLabel(title: "Dalīt kārtis!", systemImage: "sparkles")
            }
            .buttonStyle(.vPrimary)
            .disabled(!canDeal)
            .accessibilityIdentifier("composer.deal")
            .breathe(isActive: canDeal)
        }
    }

    // MARK: state

    private var focusItem: InventoryItem? {
        guard let focusID else { return nil }
        return model.inventory.first { $0.id == focusID }
    }

    private var expiringSubtitle: String? {
        let n = model.expiringSoon.count
        guard n > 0 else { return nil }
        return "\(Plural.count(n, "produkts", "produkti")) jāizlieto"
    }

    private var canDeal: Bool { !eating.isEmpty || guests > 0 }

    private func eatingBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { eating.contains(id) },
                set: { on in if on { eating.insert(id) } else { eating.remove(id) } })
    }

    private func setup() {
        guard !didSetup else { return }
        didSetup = true
        let q = model.defaultQuery()
        eating = Set(q.eaters)
        if eating.isEmpty, let me = model.me { eating = [me.id] }
        // ON only when something is actually expiring (≤ 2 days / today / expired), even when
        // opened from an item sheet or the kitchen with `preferExpiring`.
        useExpiring = !model.expiringSoon.isEmpty
        focusID = seed.focusItemID
        time = .min30
        mood = .any
    }

    private func buildQuery() -> MealQuery {
        var q = model.defaultQuery()
        q.eaters = model.members.filter { eating.contains($0.id) }.map(\.id)
        q.guests = guests
        q.maxTimeMin = time.minutes
        q.mood = mood.rawValue
        q.prioritiseExpiring = useExpiring
        q.cheap = cheap
        q.focus = focusItem?.name
        return q
    }

    private func deal() {
        guard canDeal else { return }
        path.append(DinnerIdeasRequest(query: buildQuery()))
    }
}

// MARK: - Inputs

private enum DinnerTimeChoice: Hashable, CaseIterable {
    case min20, min30, hour, any

    var title: String {
        switch self {
        case .min20: "20 min"
        case .min30: "30 min"
        case .hour: "1 h"
        case .any: "Vienalga"
        }
    }
    var minutes: Int? {
        switch self {
        case .min20: 20
        case .min30: 30
        case .hour: 60
        case .any: nil
        }
    }

    static func symbol(for mood: Mood) -> String? {
        switch mood {
        case .any: nil
        case .fast: "bolt"
        case .healthy: "leaf"
        case .hungry: "flame"
        case .light: "sparkles"
        }
    }
}

/// Pushed onto the sheet's stack by "Dalīt kārtis!". `id` makes every deal a new screen.
private struct DinnerIdeasRequest: Hashable {
    let id = UUID()
    let query: MealQuery
}

private enum DinnerIdeasError: Error { case timeout }

private enum DinnerIdeasPhase: Equatable {
    case dealing
    case failed
    case ready([Recipe])
}

// MARK: - 02c dealing → 02d hand of cards

private struct DinnerIdeasView: View {
    let request: DinnerIdeasRequest
    let onClose: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    @State private var phase: DinnerIdeasPhase = .dealing
    @State private var round = 0
    @State private var currentID: String?
    @State private var isStarting = false
    @State private var isVoting = false

    var body: some View {
        ZStack {
            Palette.bg.ignoresSafeArea()
            switch phase {
            case .dealing:
                DinnerDealingView(images: shuffleImages, onBack: { dismiss() })
                    .id(round)
                    .transition(.opacity)
            case .failed:
                failedView.transition(.opacity)
            case .ready(let recipes):
                hand(recipes).transition(.opacity)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationTitle("Idejas")
        .task(id: round) { await generate() }
    }

    // MARK: generation (30 s timeout; leaving the screen cancels it)

    private func generate() async {
        withAnimation(Motion.standard) { phase = .dealing }
        currentID = nil
        let query = request.query
        let m = model
        do {
            let recipes = try await withThrowingTaskGroup(of: [Recipe].self, returning: [Recipe].self) { group in
                group.addTask { try await m.generateIdeas(query) }
                group.addTask {
                    try await Task.sleep(nanoseconds: 60_000_000_000)
                    throw DinnerIdeasError.timeout
                }
                do {
                    let first = try await group.next() ?? []
                    group.cancelAll()
                    return first
                } catch {
                    group.cancelAll()
                    throw error
                }
            }
            if Task.isCancelled { return }
            let hand = Array(recipes.prefix(3))
            currentID = hand.first?.id
            withAnimation(Motion.deal) { phase = hand.isEmpty ? .failed : .ready(hand) }
        } catch {
            if Task.isCancelled { return }
            withAnimation(Motion.standard) { phase = .failed }
        }
    }

    private var shuffleImages: [URL?] {
        let urls = (model.savedRecipes + model.library).compactMap(\.imageURL)
        let picked: [URL?] = Array(urls.prefix(3))
        return picked + Array(repeating: nil, count: max(0, 3 - picked.count))
    }

    // MARK: error

    private var failedView: some View {
        VStack(spacing: 0) {
            HStack {
                RoundButton(systemImage: "chevron.left", accessibilityLabel: "Atpakaļ") { dismiss() }
                    .accessibilityIdentifier("ideas.back")
                Spacer()
            }
            .padding(.horizontal, Space.md)
            .padding(.top, Space.xs)
            Spacer()
            ErrorState(title: "Neizdevās izdomāt", message: "Pamēģini vēlreiz pēc brīža.") { round += 1 }
                .accessibilityIdentifier("ideas.error")
            Spacer()
        }
    }

    // MARK: 02d

    private func hand(_ recipes: [Recipe]) -> some View {
        let index = recipes.firstIndex { $0.id == currentID } ?? 0
        // Actions sit right under the card (no empty gap above a pinned bar); on small
        // screens the whole hand scrolls.
        return VStack(spacing: 0) {
            handHeader(count: recipes.count, index: index)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    cards(recipes)
                    dots(count: recipes.count, index: index)
                    handActions(recipes, index: index)
                        .padding(.top, Space.md)
                }
                .padding(.bottom, Space.md)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func handHeader(count: Int, index: Int) -> some View {
        HStack(spacing: Space.sm) {
            RoundButton(systemImage: "xmark", accessibilityLabel: "Aizvērt", action: onClose)
                .accessibilityIdentifier("ideas.close")
            Spacer(minLength: 0)
            Text(count == 1 ? "Tev ir 1 ideja!" : "Tev ir \(count) idejas!")
                .font(.vTitle)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Text("\(index + 1) / \(count)")
                .font(.vBody)
                .monospacedDigit()
                .rollingNumber()
                .animation(Motion.standard, value: index)
                .padding(.horizontal, 14)
                .frame(height: 38)
                .background(Palette.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
                .accessibilityLabel(Text("\(index + 1). no \(count)"))
        }
        .padding(.horizontal, Space.md)
        .padding(.top, Space.xs)
        .padding(.bottom, Space.xs)
    }

    private func cards(_ recipes: [Recipe]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: Space.sm) {
                ForEach(Array(recipes.enumerated()), id: \.element.id) { i, r in
                    NavigationLink(value: Route.recipe(id: r.id)) {
                        DinnerIdeaCard(recipe: r, isBest: i == 0)
                    }
                    .buttonStyle(ChunkyPressStyle(shadow: 4))
                    .accessibilityIdentifier("ideas.card.\(i)")
                    .containerRelativeFrame(.horizontal)
                    .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                        content
                            .scaleEffect(phase.isIdentity ? 1 : 0.92)
                            .rotationEffect(.degrees(phase.value * 4))
                    }
                    // Side cards are dealt first, the main (best) card lands last (~0.2 s).
                    .dealIn(i == 0 ? 2 : i - 1)
                }
            }
            .scrollTargetLayout()
            .padding(.vertical, Space.md)
        }
        .contentMargins(.horizontal, 32, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $currentID)
    }

    private func dots(count: Int, index: Int) -> some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(i == index ? Palette.ink : Palette.fillStrong)
                    .frame(width: i == index ? 24 : 10, height: 10)
            }
        }
        .animation(Motion.standard, value: index)
        .padding(.top, Space.xs)
        .accessibilityHidden(true)
    }

    private func handActions(_ recipes: [Recipe], index: Int) -> some View {
        let r = recipes[min(max(index, 0), recipes.count - 1)]
        let canVote = request.query.eaters.count > 1
        return BottomActionBar(axis: .horizontal) {
            DinnerCaptionedRoundButton(systemImage: "arrow.clockwise", title: "Citas") { round += 1 }
                .accessibilityIdentifier("ideas.again")
            // While starting: spinner inside the button, text kept, full colour (not greyed out).
            Button { cook(r) } label: {
                VButtonLabel(title: "Gatavojam šo!", systemImage: "flame", isLoading: isStarting)
            }
            .buttonStyle(.vPrimary)
            .allowsHitTesting(!isStarting)
            .accessibilityIdentifier("ideas.cook")
            .breathe(isActive: !isStarting)
            .padding(.bottom, 22)
            if canVote {
                DinnerCaptionedRoundButton(systemImage: "person.2", title: "Balsot", fill: Palette.sky, isLoading: isVoting) {
                    vote(recipes)
                }
                .accessibilityIdentifier("ideas.vote")
            }
        }
    }

    // MARK: actions

    private func cook(_ r: Recipe) {
        guard !isStarting else { return }
        isStarting = true
        Task {
            await model.setTonightDish(r)
            isStarting = false
            router.startCooking(recipeID: r.id, servings: nil)
        }
    }

    private func vote(_ recipes: [Recipe]) {
        guard !isVoting else { return }
        isVoting = true
        Task {
            do {
                let v = try await model.startVote(recipes)
                isVoting = false
                router.present(.vote(sessionID: v.id))
            } catch {
                isVoting = false
                model.failToast("Neizdevās sākt balsojumu. Pamēģini vēlreiz.") { vote(recipes) }
            }
        }
    }
}

// MARK: - 02c shuffling cards

private struct DinnerDealingView: View {
    let images: [URL?]
    let onBack: () -> Void

    @State private var statusIndex = 0
    @State private var progress: Double = 0.06
    private let statuses = ["Skatos, kas ir virtuvē…", "Meklēju labāko kombināciju…", "Gandrīz gatavs…"]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                RoundButton(systemImage: "chevron.left", accessibilityLabel: "Atpakaļ", action: onBack)
                    .accessibilityIdentifier("ideas.back")
                Spacer()
            }
            .padding(.horizontal, Space.md)
            .padding(.top, Space.xs)

            Spacer(minLength: Space.md)
            DinnerShufflingCards(images: images)
                .frame(height: 270)
            Spacer(minLength: Space.md)

            ProgressView()
                .controlSize(.large)
                .tint(Palette.accent)
            Text("Jaucam kārtis…")
                .font(.vTitle)
                .padding(.top, Space.lg)
            Text(statuses[statusIndex])
                .font(.vSub)
                .foregroundStyle(Palette.label2)
                .id(statusIndex)
                .transition(.opacity)
                .padding(.top, Space.xs)
                .accessibilityAddTraits(.updatesFrequently)
            DinnerProgressBar(value: progress, fill: Palette.accent)
                .frame(width: 240)
                .padding(.top, Space.lg)
            Spacer(minLength: Space.xl)
        }
        .accessibilityIdentifier("ideas.dealing")
        .onAppear {
            withAnimation(.easeOut(duration: 14)) { progress = 0.92 }
        }
        .task {
            for i in 1..<statuses.count {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                if Task.isCancelled { return }
                withAnimation(Motion.standard) { statusIndex = i }
            }
        }
    }
}

private struct DinnerShufflingCards: View {
    let images: [URL?]
    @Environment(\.accessibilityReduceMotion) private var reduce
    private let fills: [Color] = [Palette.mintSoft, Palette.saffronSoft, Palette.skySoft]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduce)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    card(i)
                        .rotationEffect(.degrees(Double(i - 1) * 13))
                        .offset(x: CGFloat(i - 1) * 104,
                                y: (i == 1 ? 0 : 22) + (reduce ? 0 : CGFloat(sin(t * 2.2 + Double(i) * 2.1)) * 7))
                        .zIndex(i == 1 ? 1 : 0)
                        .dealIn(i == 1 ? 2 : i)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func card(_ i: Int) -> some View {
        VStack(spacing: 0) {
            ZStack {
                fills[i % fills.count]
                if let url = images.indices.contains(i) ? images[i] : nil {
                    RecipeImage(url: url, title: "")
                } else {
                    Image(systemName: "fork.knife").font(.system(size: 34, weight: .bold)).foregroundStyle(Palette.ink)
                }
            }
            .frame(width: 150, height: 126)
            .clipped()
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.ink).frame(height: 2) }
            VStack(alignment: .leading, spacing: 8) {
                RoundedRectangle(cornerRadius: 6).fill(Palette.fill).frame(width: 118, height: 12)
                RoundedRectangle(cornerRadius: 6).fill(Palette.fill).frame(width: 72, height: 12)
            }
            .frame(width: 150, height: 74, alignment: .topLeading)
            .padding(.top, 14)
            .padding(.leading, 28)
        }
        .frame(width: 150, height: 214, alignment: .top)
        .background(Palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .sticker(Palette.surface, radius: Radius.card)
    }
}

// MARK: - 02d idea card

private struct DinnerIdeaCard: View {
    let recipe: Recipe
    let isBest: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            photo
            info
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .sticker()
        .overlay(alignment: .topLeading) {
            if isBest { bestStamp }
        }
        .accessibilityElement(children: .contain)
    }

    private var photo: some View {
        // Shimmer → photo crossfade (RecipeImage); the AI tag shows only on a loaded AI photo,
        // inside the photo, so it never meets the title below.
        ZStack(alignment: .topTrailing) {
            RecipeImage(url: recipe.imageURL, title: recipe.title, aiBadge: recipe.imageIsAi)
                .frame(height: 270)
                .frame(maxWidth: .infinity)
                .clipped()
            HeartButton(isSaved: savedBinding).padding(Space.xs)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.ink).frame(height: 2) }
    }

    private var info: some View {
        let split = DinnerRecipeMath.split(recipe, haveNames: model.haveNames)
        let total = split.have.count + split.missing.count
        return VStack(alignment: .leading, spacing: Space.sm) {
            Text(recipe.title)
                .font(.vCardTitle)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            FlowLayout(spacing: Space.xs) {
                DinnerMetaPill(systemImage: "clock", text: RecipeInfo.minutes(recipe.timeTotalMin))
                DinnerMetaPill(systemImage: "person.2", text: "\(recipe.servings) porc.")
                if total > 0 {
                    DinnerMetaPill(systemImage: "checkmark", text: "Ir \(split.have.count) no \(total)", fill: Palette.mintSoft)
                }
                if !split.missing.isEmpty {
                    DinnerMetaPill(systemImage: "cart", text: DinnerRecipeMath.buyText(split.missing), fill: Palette.lemonSoft)
                }
            }
            if !recipe.summary.isEmpty {
                Text(recipe.summary)
                    .font(.vSub)
                    .foregroundStyle(Palette.label2)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Space.md)
    }

    private var bestStamp: some View {
        Label("Labākā sakritība", systemImage: "trophy.fill")
            .font(.vCaption)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(Palette.lemon, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
            .rotationEffect(.degrees(-6))
            .padding(Space.sm)
            .dinnerStampSlam(delay: 0.45)
    }

    private var savedBinding: Binding<Bool> {
        Binding(get: { model.isSaved(recipe.id) },
                set: { _ in Task { await model.toggleSaved(recipe) } })
    }
}
