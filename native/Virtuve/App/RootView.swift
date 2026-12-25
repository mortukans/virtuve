//  RootView.swift — launch gate + the 5-tab shell with the floating GameTabBar, global
//  sheets and covers, deep links and the toast host.

import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSpinner = false
    @State private var pendingURL: URL?

    var body: some View {
        Group {
            switch model.phase {
            case .launching:
                ZStack { Palette.bg.ignoresSafeArea(); if showSpinner { ProgressView().controlSize(.large) } }
                    .task { try? await Task.sleep(nanoseconds: 300_000_000); showSpinner = true }
            case .offline:
                ZStack {
                    Palette.bg.ignoresSafeArea()
                    ErrorState { Task { model.phase = .launching; await model.start() } }
                }
            case .ready:
                shell
            }
        }
        .virtuveAppearance()
        .task {
            NotificationRouter.shared.onOpen = { url in open(url) }
            await model.start()
            if let url = launchURL { router.open(url) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.resume() } }
        }
        // Open over midnight: "Šodien", tonight's dish and who eats belong to the new day.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            Task { await model.resume() }
        }
        .onChange(of: model.needsOnboarding) { _, needs in syncOnboarding(needs) }
        .onChange(of: model.phase) { _, _ in syncOnboarding(model.needsOnboarding) }
        .onOpenURL { url in open(url) }
        .onChange(of: router.cover) { _, cover in
            guard cover == nil, let url = pendingURL else { return }
            pendingURL = nil
            Task { try? await Task.sleep(nanoseconds: 600_000_000); open(url) }   // after the cover slid away
        }
        .onChange(of: model.phase) { _, phase in
            if phase == .ready, let url = pendingURL { pendingURL = nil; router.open(url) }
        }
    }

    /// Links and notification taps. While the app is starting, or cook mode covers the screen, the
    /// target can't be shown: open it as soon as it can.
    private func open(_ url: URL) {
        var cooking = false
        if case .cook? = router.cover { cooking = true }
        if model.phase == .ready && !cooking { router.open(url) } else { pendingURL = url }
    }

    private var launchURL: URL? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-open"), i + 1 < args.count else { return nil }
        return URL(string: args[i + 1])
    }

    private func syncOnboarding(_ needs: Bool) {
        if needs, router.cover == nil {
            router.sheet = nil
            router.tab = .tonight
            for t in AppTab.allCases { router.popToRoot(t) }
            router.cover = .onboarding
        }
        if !needs, router.cover == .onboarding {
            // A sheet shown from the onboarding cover (Pievienoties) closes in the same instant
            // onboarding ends; dismissing both at once makes UIKit drop one. Let the sheet go first.
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 450_000_000)
                guard !model.needsOnboarding, router.cover == .onboarding else { return }
                finishOnboardingCover()
            }
        }
    }

    private func finishOnboardingCover() {
        router.cover = nil
        // A fresh household always starts on Šovakar, whatever tab was open before.
        router.tab = .tonight
        for t in AppTab.allCases { router.popToRoot(t) }
    }

    @ViewBuilder private var shell: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            ForEach(AppTab.allCases) { tab in
                NavigationStack(path: router.path(for: tab)) {
                    tabRoot(tab)
                        // The floating tab bar overlays the tab roots: reserve its height + 16 pt
                        // so the last card can scroll fully clear of it.
                        .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: GameTabBar.height + 16) }
                        // Tab roots hide the nav bar; keep scrolled content out from under the clock.
                        .overlay(alignment: .top) {
                            StatusBarShield(color: tab == .shopping && model.isShoppingNow ? Palette.sky : Palette.bg)
                        }
                        .withRoutes()
                }
                .toolbar(.hidden, for: .tabBar)
                .tag(tab)
            }
        }
        .overlay(alignment: .bottom) {
            // Only on tab roots: pushed screens own the bottom edge (Gatavot!, Iesniegt…).
            if (router.paths[router.tab]?.count ?? 0) == 0 {
                ZStack(alignment: .bottom) {
                    // Soft cream fade from above the bar down through the home-indicator strip, so
                    // cards dissolve under the bar instead of showing beneath it.
                    VStack(spacing: 0) {
                        LinearGradient(colors: [Palette.bg.opacity(0), Palette.bg.opacity(0.92)],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: 40)
                        // Touches the bottom safe-area edge, so its background can run into the strip.
                        Color.clear.frame(height: GameTabBar.height / 2)
                            .background(Palette.bg.ignoresSafeArea(edges: .bottom))
                    }
                    .frame(maxWidth: .infinity)
                    .allowsHitTesting(false)
                    GameTabBar(selection: Binding(get: { router.tab }, set: { router.select($0) }),
                               badges: [.shopping: model.shoppingOpenCount])
                }
                .transition(.slideIn(from: .bottom))
            }
        }
        .animation(Motion.standard, value: router.paths[router.tab]?.count ?? 0)
        // While onboarding is due, nothing of the shell may show — not even during the cover's
        // slide (the empty Mēs page used to flash behind it).
        .overlay { if model.needsOnboarding { Palette.bg.ignoresSafeArea().allowsHitTesting(false) } }
        // Toasts sit above the tab bar, or above a pushed screen's bottom action bar — measured, so
        // two-button bars (12c, 13c, 13d) are never covered (A-16, fix list #4).
        .toastHost(active: router.sheet == nil && router.cover == nil,
                   inset: (router.paths[router.tab]?.count ?? 0) == 0
                       ? GameTabBar.height + 16
                       : max(96, BottomBarMetrics.shared.tallest + 12))
        .sheet(item: $router.sheet) { sheet in
            sheetView(sheet)
                .presentationBackground(Palette.bg)
                .presentationCornerRadius(Radius.sheet)
                .presentationDetents(sheet.isMedium ? [.medium, .large] : [.large])
                .toastHost(edge: .top)
                .environment(model)
                .environment(router)
                .virtuveAppearance()
        }
        .fullScreenCover(item: $router.cover) { cover in
            coverView(cover)
                .toastHost(edge: .top)
                .environment(model)
                .environment(router)
                .virtuveAppearance()
        }
    }

    @ViewBuilder private func tabRoot(_ tab: AppTab) -> some View {
        switch tab {
        case .tonight: TonightView()
        case .recipes: RecipesView()
        case .kitchen: KitchenView()
        case .shopping: ShoppingView()
        case .household: HouseholdView()
        }
    }

    @ViewBuilder private func sheetView(_ sheet: Sheet) -> some View {
        switch sheet {
        case .composer(let seed): ComposerSheet(seed: seed)
        case .vote(let id): VoteSheet(sessionID: id)
        case .importRecipe: ImportRecipeSheet()
        case .addFood: AddFoodSheet()
        case .foodItem(let id): FoodItemSheet(itemID: id)
        case .invite: InviteSheet()
        case .addChild: AddChildSheet()
        case .joinHousehold(let code): JoinHouseholdSheet(code: code)
        case .createHousehold: CreateHouseholdSheet()
        }
    }

    @ViewBuilder private func coverView(_ cover: Cover) -> some View {
        switch cover {
        case .cook(let id, let servings): CookCover(recipeID: id, servings: servings)
        case .onboarding: OnboardingCover()
        }
    }
}
