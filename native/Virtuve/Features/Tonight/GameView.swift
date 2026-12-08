//  GameView.swift — 12 Švīko! (dinner swipe game): 12a card deck, 12b drag with stamps,
//  12c "Manas izvēles" (GamePicksView), 12d daily-reminder bell toast.
//  Spec: specs/12-Pusdienu-spele.md, mockups v2-12a…d.
//
//  Deck = library recipes with ingredients (`getGameDeck`), filtered with the household's
//  allergies / never / diet (`DeckFilter`), minus "Vairs ne" recipes, minus existing likes,
//  shuffled. Likes persist in UserDefaults (`virtuve.game.likes`) so 12c survives navigation
//  and relaunch. Everything is local — no server state.

import SwiftUI

// MARK: - Shared deck state (12a ↔ 12c)

@MainActor @Observable
final class TonightGameStore {
    static let shared = TonightGameStore()

    private static let likesKey = "virtuve.game.likes"
    private static let swipesKey = "virtuve.game.swipes"

    /// Every game-deck recipe by id (to show picks even after they left the deck).
    var all: [String: Recipe] = [:]
    var deck: [Recipe] = []
    var index = 0
    /// Liked recipe ids, oldest first.
    var likes: [String]
    /// Total swipes ever (the hint hides after the 3rd).
    var swipes: Int
    var state: LoadState = .idle
    private var loadedFor: String?

    init() {
        let d = UserDefaults.standard
        likes = d.stringArray(forKey: Self.likesKey) ?? []
        swipes = d.integer(forKey: Self.swipesKey)
    }

    var current: Recipe? { index < deck.count ? deck[index] : nil }
    var next: Recipe? { index + 1 < deck.count ? deck[index + 1] : nil }
    var picks: [Recipe] { likes.compactMap { all[$0] } }
    var showsHint: Bool { swipes < 3 }

    func load(_ model: AppModel, force: Bool = false) async {
        if !force, state == .loaded, loadedFor == model.householdID { return }
        if state != .loaded { state = .loading }
        do {
            let full = try await model.backend.getGameDeck()
            var map: [String: Recipe] = [:]
            for r in full { map[r.id] = r }
            all = map
            loadedFor = model.householdID
            reshuffle(model)
            state = .loaded
        } catch {
            if state != .loaded { state = .failed }
        }
    }

    /// Filtered + shuffled deck from `all` (no network).
    func reshuffle(_ model: AppModel) {
        let rules = DeckFilter.rules(for: model.members)
        let never = model.neverAgainIDs
        let liked = Set(likes)
        deck = all.values
            .filter { DeckFilter.allows($0, rules) && !never.contains($0.id) && !liked.contains($0.id) }
            .shuffled()
        index = 0
    }

    func decide(like: Bool) {
        guard let r = current else { return }
        if like, !likes.contains(r.id) {
            likes.append(r.id)
            UserDefaults.standard.set(likes, forKey: Self.likesKey)
        }
        index += 1
        swipes += 1
        UserDefaults.standard.set(swipes, forKey: Self.swipesKey)
    }

    func remove(_ id: String) {
        likes.removeAll { $0 == id }
        UserDefaults.standard.set(likes, forKey: Self.likesKey)
    }

    /// "Sākt no jauna": clears likes and reshuffles.
    func restart(_ model: AppModel) {
        likes = []
        UserDefaults.standard.set(likes, forKey: Self.likesKey)
        reshuffle(model)
    }
}

// MARK: - 12a Švīko!

struct GameView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var drag: CGSize = .zero
    @State private var flying = false
    @State private var pastThreshold = false
    @State private var deckWidth: CGFloat = 360
    @State private var reminderOn = LocalNotifications.reminderEnabled
    @State private var reminderBusy = false
    @State private var banner: GameBanner?
    @State private var decisions = 0

    private var store: TonightGameStore { TonightGameStore.shared }

    var body: some View {
        VStack(spacing: 0) {
            main
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.bg.ignoresSafeArea())
        .overlay(alignment: .top) { bannerView }
        .navigationTitle("Švīko!")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .virtuveNavBar()
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Švīko!").font(.vSection).accessibilityAddTraits(.isHeader)
            }
            ToolbarItem(placement: .topBarTrailing) { bellButton }
        }
        .task(id: model.householdID) { await store.load(model) }
        .sensoryFeedback(.impact(weight: .light), trigger: pastThreshold) { _, now in now }
        .sensoryFeedback(.selection, trigger: decisions)
    }

    @ViewBuilder private var main: some View {
        if model.household == nil {
            NoHouseholdView(color: Palette.pink)
        } else {
            switch store.state {
            case .failed:
                ErrorState { Task { await store.load(model, force: true) } }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .idle, .loading:
                ProgressView().controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded:
                if store.current == nil {
                    emptyDeck
                } else {
                    playing
                }
            }
        }
    }

    // MARK: playing

    private var playing: some View {
        VStack(spacing: Space.sm) {
            if store.showsHint {
                Text("Pa labi — garšo. Pa kreisi — nē.")
                    .font(.vSub).foregroundStyle(Palette.label2)
                    .padding(.top, Space.xxs)
                    .transition(.opacity)
            }
            deckArea
            controls
        }
        .padding(.bottom, Space.md)
        .animation(Motion.standard, value: store.showsHint)
    }

    private var progress: CGFloat { min(1, abs(drag.width) / max(1, deckWidth * 0.35)) }

    private var deckArea: some View {
        GeometryReader { geo in
            let w = max(200, geo.size.width - 2 * Space.lg)
            let h = max(260, geo.size.height - Space.sm)
            ZStack {
                if let next = store.next {
                    GameCard(recipe: next, have: TonightHave(next, haveNames: model.haveNames))
                        .frame(width: w, height: h)
                        .scaleEffect(0.95 + 0.05 * progress)
                        .offset(y: 12 * (1 - progress))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .id("back-\(next.id)")
                }
                if let current = store.current {
                    frontCard(current, width: w, height: h)
                        .id("front-\(current.id)")
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .dealIn(0)
            .onAppear { deckWidth = geo.size.width }
            .onChange(of: geo.size.width) { _, new in deckWidth = new }
        }
        .padding(.top, Space.xs)
    }

    private func frontCard(_ recipe: Recipe, width: CGFloat, height: CGFloat) -> some View {
        GameCard(recipe: recipe, have: TonightHave(recipe, haveNames: model.haveNames))
            .frame(width: width, height: height)
            .overlay(alignment: .topLeading) {
                GameStamp(text: "GARŠO!", color: Palette.freshText, angle: -12)
                    .opacity(drag.width > 0 ? Double(progress) : 0)
                    .padding(Space.lg)
            }
            .overlay(alignment: .topTrailing) {
                GameStamp(text: "NĒ!", color: Palette.dangerText, angle: 12)
                    .opacity(drag.width < 0 ? Double(progress) : 0)
                    .padding(Space.lg)
            }
            .offset(drag)
            .rotationEffect(.degrees(Double(drag.width / max(1, deckWidth)) * 12), anchor: .bottom)
            .gesture(dragGesture)
            .onTapGesture { if !flying { router.push(.recipe(id: recipe.id)) } }
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text("Pieskaries, lai apskatītu recepti"))
            .accessibilityAction(named: Text("Garšo")) { fly(like: true) }
            .accessibilityAction(named: Text("Negaršo")) { fly(like: false) }
            .accessibilityIdentifier("game.card")
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard !flying else { return }
                drag = value.translation
                let past = abs(value.translation.width) > deckWidth * 0.35
                if past != pastThreshold { pastThreshold = past }
            }
            .onEnded { value in
                guard !flying else { return }
                let dx = value.translation.width
                let vx = value.velocity.width
                if abs(dx) > deckWidth * 0.35 {
                    fly(like: dx > 0)
                } else if abs(vx) > 800 {
                    fly(like: vx > 0)
                } else {
                    withAnimation(Motion.standard) { drag = .zero }
                    pastThreshold = false
                }
            }
    }

    /// Card flies off (0.42 s ease-in), then the deck advances. Buttons + VoiceOver use this too.
    private func fly(like: Bool) {
        guard !flying, store.current != nil else { return }
        flying = true
        let target = CGSize(width: (like ? 1 : -1) * max(deckWidth, 320) * 1.5, height: drag.height + 80)
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .easeIn(duration: 0.42)) { drag = target }
        Task {
            try? await Task.sleep(nanoseconds: reduceMotion ? 200_000_000 : 420_000_000)
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) {
                store.decide(like: like)
                drag = .zero
                pastThreshold = false
            }
            decisions += 1
            flying = false
        }
    }

    private var controls: some View {
        VStack(spacing: Space.md) {
            HStack(spacing: 44) {
                GameRoundButton(systemImage: "xmark", fill: Palette.tomato, label: "Negaršo") { fly(like: false) }
                    .accessibilityIdentifier("game.nope")
                GameRoundButton(systemImage: "heart.fill", fill: Palette.mint, label: "Garšo") { fly(like: true) }
                    .accessibilityIdentifier("game.like")
            }
            picksButton
        }
    }

    private var picksButton: some View {
        Button { router.push(.gamePicks) } label: {
            HStack(spacing: 8) {
                Image(systemName: "heart.fill").foregroundStyle(Palette.tomato)
                Text("Manas izvēles · \(store.likes.count)").monospacedDigit().rollingNumber()
            }
            .font(.vBody)
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 20)
            .frame(minHeight: 46)
            .background(Palette.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
            .background(Capsule().fill(Palette.ink).offset(y: 3))
        }
        .buttonStyle(ChunkyPressStyle(shadow: 3))
        .accessibilityIdentifier("game.picks")
    }

    // MARK: empty deck

    private var emptyDeck: some View {
        EmptyState(title: "Receptes beidzās", systemImage: "fork.knife",
                   message: "Apskati izvēlētās vai sāc no jauna.", color: Palette.pink) {
            Button { router.push(.gamePicks) } label: { VButtonLabel(title: "Manas izvēles", systemImage: "heart.fill") }
                .buttonStyle(.vPrimary)
                .accessibilityIdentifier("game.empty.picks")
            Button { withAnimation(Motion.deal) { store.restart(model) } } label: { VButtonLabel(title: "Sākt no jauna") }
                .buttonStyle(.vSecondary)
                .accessibilityIdentifier("game.restart")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: 12d reminder

    private var bellButton: some View {
        Button { toggleReminder() } label: {
            Image(systemName: reminderOn ? "bell.fill" : "bell")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Palette.ink)
                .wiggle(isActive: reminderOn && banner != nil)
        }
        .disabled(reminderBusy)
        .accessibilityLabel(reminderOn ? Text("Izslēgt atgādinājumu 12:00") : Text("Ieslēgt atgādinājumu 12:00"))
        .accessibilityIdentifier("game.bell")
    }

    private func toggleReminder() {
        let want = !reminderOn
        reminderBusy = true
        Task {
            let outcome = await TonightReminder.set(want)
            reminderBusy = false
            withAnimation(Motion.standard) {
                switch outcome {
                case .on:
                    reminderOn = true
                    banner = GameBanner(text: TonightReminder.onText, symbol: "bell", denied: false)
                case .off:
                    reminderOn = false
                    banner = GameBanner(text: TonightReminder.offText, symbol: "bell.slash", denied: false)
                case .denied:
                    reminderOn = false
                    banner = GameBanner(text: TonightReminder.deniedText, symbol: "bell.slash", denied: true)
                }
            }
            if outcome == .on { Haptics.success() } else if outcome == .denied { Haptics.warning() }
        }
    }

    @ViewBuilder private var bannerView: some View {
        if let banner {
            HStack(spacing: Space.sm) {
                TonightIconSticker(systemImage: banner.symbol, fill: Palette.lemon, size: 44)
                Text(banner.text).font(.vBody).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if banner.denied {
                    Button("Atvērt") { LocalNotifications.openSettings() }
                        .font(.vBody.weight(.black))
                        .foregroundStyle(Palette.soonText)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .sticker(Palette.lemonSoft, radius: Radius.card, shadow: 4)
            .padding(.horizontal, Space.md)
            .padding(.top, Space.xs)
            .id(banner.id)
            .transition(.move(edge: .trailing).combined(with: .opacity))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("game.banner")
            .task(id: banner.id) {
                UIAccessibility.post(notification: .announcement, argument: banner.text)
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                if self.banner?.id == banner.id { withAnimation(Motion.standard) { self.banner = nil } }
            }
        }
    }
}

private struct GameBanner: Equatable {
    let id = UUID()
    let text: String
    let symbol: String
    let denied: Bool
}

// MARK: - Card, stamp, round buttons

private struct GameCard: View {
    let recipe: Recipe
    let have: TonightHave

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay { RecipeImage(url: recipe.imageURL, title: recipe.title) }
                .clipped()
            Rectangle().fill(Palette.ink).frame(height: Size.outline)
            panel
        }
        .background(Palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .sticker(radius: 26, shadow: 6)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(recipe.title).font(.vTitle).lineLimit(2).minimumScaleFactor(0.75)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.xs) {
                TonightChip(text: "\(RecipeInfo.minutes(recipe.timeTotalMin)) · \(recipe.servings) porc.", systemImage: "clock")
                if have.total > 0 {
                    TonightChip(text: have.haveText, systemImage: "checkmark", fill: Palette.mintSoft)
                }
            }
            if !recipe.summary.isEmpty {
                Text(recipe.summary).font(.vSub).foregroundStyle(Palette.label2).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface)
    }
}

private struct GameStamp: View {
    let text: String
    let color: Color
    let angle: Double

    var body: some View {
        Text(text)
            .font(.system(size: 40, weight: .black, design: .rounded))
            .foregroundStyle(color)
            .padding(.horizontal, 18).padding(.vertical, 6)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(color, lineWidth: 4))
            .rotationEffect(.degrees(angle))
            .accessibilityHidden(true)
    }
}

private struct GameRoundButton: View {
    let systemImage: String
    let fill: Color
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 30, weight: .black))
                .foregroundStyle(.white)
                .frame(width: 72, height: 72)
                .background(fill, in: Circle())
                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Size.outline))
                .background(Circle().fill(Palette.ink).offset(y: 5))
                .contentShape(Circle())
        }
        .buttonStyle(ChunkyPressStyle(shadow: 5))
        .accessibilityLabel(Text(label))
    }
}

// MARK: - 12c Manas izvēles

struct GamePicksView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss

    private var store: TonightGameStore { TonightGameStore.shared }

    var body: some View {
        content
            .background(Palette.bg.ignoresSafeArea())
            .navigationTitle("Manas izvēles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .virtuveNavBar()
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Manas izvēles").font(.vSection).accessibilityAddTraits(.isHeader)
                }
            }
            .task(id: model.householdID) { await store.load(model) }
    }

    @ViewBuilder private var content: some View {
        let picks = store.picks
        if model.household == nil {
            NoHouseholdView(color: Palette.pink)
        } else if store.state == .failed && store.all.isEmpty {
            ErrorState { Task { await store.load(model, force: true) } }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if store.all.isEmpty && !store.likes.isEmpty {
            ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if picks.isEmpty {
            EmptyState(title: "Tu vēl neko neizvēlējies", systemImage: "fork.knife",
                       message: "Pašķirsti vēl vai sāc no jauna.", color: Palette.pink) {
                Button { dismissOrPlay() } label: { VButtonLabel(title: "Turpināt šķirstīt", systemImage: "heart.fill") }
                    .buttonStyle(.vPrimary)
                    .accessibilityIdentifier("game.picks.continue")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            list(picks)
                .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        }
    }

    private func list(_ picks: [Recipe]) -> some View {
        List {
            VStack(spacing: 4) {
                Text("Tev garšo \(picks.count)!").font(.vTitle).monospacedDigit().rollingNumber()
                Text("Pieskaries receptei, lai gatavotu.").font(.vSub).foregroundStyle(Palette.label2)
            }
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
            .padding(.vertical, Space.sm)
            .listRowInsets(EdgeInsets(top: 0, leading: Space.md, bottom: 0, trailing: Space.md))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            ForEach(Array(picks.enumerated()), id: \.element.id) { i, recipe in
                pickRow(recipe)
                    .dealIn(i)
                    .listRowInsets(EdgeInsets(top: 7, leading: Space.md, bottom: 9, trailing: Space.md))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) { withAnimation(Motion.standard) { store.remove(recipe.id) } } label: {
                            Label("Noņemt", systemImage: "trash")
                        }
                    }
                    .contextMenu {
                        Button(role: .destructive) { withAnimation(Motion.standard) { store.remove(recipe.id) } } label: {
                            Label("Noņemt", systemImage: "trash")
                        }
                    }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Palette.bg)
    }

    private func pickRow(_ recipe: Recipe) -> some View {
        let have = TonightHave(recipe, haveNames: model.haveNames)
        return Button { router.push(.recipe(id: recipe.id)) } label: {
            HStack(spacing: Space.sm) {
                Color.clear
                    .frame(width: 72, height: 72)
                    .overlay { RecipeImage(url: recipe.imageURL, title: "") }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.ink, lineWidth: Size.outline))
                    .rotationEffect(.degrees(-3))
                VStack(alignment: .leading, spacing: 6) {
                    Text(recipe.title).font(.vBody).lineLimit(2).multilineTextAlignment(.leading)
                    HStack(spacing: 6) {
                        TonightChip(text: RecipeInfo.minutes(recipe.timeTotalMin), systemImage: "clock")
                        if have.total > 0 {
                            TonightChip(text: have.shortText, fill: Palette.mintSoft)
                        }
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.headline.weight(.bold))
            }
            .foregroundStyle(Palette.ink)
            .padding(Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sticker(radius: Radius.card, shadow: 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(ChunkyPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("game.pick.\(recipe.id)")
    }

    private var bottomBar: some View {
        BottomActionBar {
            Button { dismissOrPlay() } label: { VButtonLabel(title: "Spēlēt tālāk", systemImage: "heart.fill") }
                .buttonStyle(.vPrimary)
                .accessibilityIdentifier("game.picks.continue")
            Button {
                withAnimation(Motion.standard) { store.restart(model) }
                dismissOrPlay()
            } label: { VButtonLabel(title: "Sākt no jauna") }
                .buttonStyle(.vSecondary)
                .accessibilityIdentifier("game.picks.restart")
        }
    }

    /// Back to 12a (pop). 12c is always pushed on top of 12a (also via virtuve://picks).
    private func dismissOrPlay() { dismiss() }
}
