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
            NotificationRouter.shared.onOpen = { url in router.open(url) }
            await model.start()
            if let url = launchURL { router.open(url) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, model.phase == .ready { Task { await model.refreshAll() } }
        }
        .onChange(of: model.needsOnboarding) { _, needs in syncOnboarding(needs) }
        .onChange(of: model.phase) { _, _ in syncOnboarding(model.needsOnboarding) }
        .onOpenURL { url in
            if model.phase == .ready { router.open(url) } else { pendingURL = url }
        }
        .onChange(of: model.phase) { _, phase in
            if phase == .ready, let url = pendingURL { pendingURL = nil; router.open(url) }
        }
    }

    private var launchURL: URL? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-open"), i + 1 < args.count else { return nil }
        return URL(string: args[i + 1])
    }

    private func syncOnboarding(_ needs: Bool) {
        if needs, router.cover == nil { router.cover = .onboarding }
        if !needs, router.cover == .onboarding {
            router.cover = nil
            // A fresh household always starts on Šovakar, whatever tab was open before.
            router.tab = .tonight
            for t in AppTab.allCases { router.popToRoot(t) }
        }
    }

    @ViewBuilder private var shell: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            ForEach(AppTab.allCases) { tab in
                NavigationStack(path: router.path(for: tab)) {
                    tabRoot(tab)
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
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // Only on tab roots: pushed screens own the bottom edge (Gatavot!, Iesniegt…).
            if (router.paths[router.tab]?.count ?? 0) == 0 {
                GameTabBar(selection: Binding(get: { router.tab }, set: { router.select($0) }),
                           badges: [.shopping: model.shoppingOpenCount])
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.standard, value: router.paths[router.tab]?.count ?? 0)
        .toastHost(active: router.sheet == nil && router.cover == nil, bottomPadding: (router.paths[router.tab]?.count ?? 0) == 0 ? 96 : 84)
        .sheet(item: $router.sheet) { sheet in
            sheetView(sheet)
                .presentationBackground(Palette.bg)
                .presentationCornerRadius(Radius.sheet)
                .presentationDetents(sheet.isMedium ? [.medium, .large] : [.large])
                .toastHost()
                .environment(model)
                .environment(router)
                .virtuveAppearance()
        }
        .fullScreenCover(item: $router.cover) { cover in
            coverView(cover)
                .toastHost()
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
