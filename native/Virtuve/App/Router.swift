//  Router.swift — navigation state (02-Navigation-and-flows.md).
//  Tabs → NavigationStack per tab (push `Route`s), task sheets (`Sheet`), full-screen
//  covers (`Cover`: cook mode, onboarding). Screens use:
//    @Environment(AppRouter.self) private var router
//    router.push(.recipe(id: r.id))        // or NavigationLink(value: Route.recipe(id:))
//    router.present(.addFood)
//    router.startCooking(recipeID: r.id, servings: 4)

import SwiftUI
import Observation

enum AppTab: String, Hashable, CaseIterable, Identifiable {
    case tonight, recipes, kitchen, shopping, household
    var id: String { rawValue }

    var title: String {
        switch self {
        case .tonight: "Šovakar"
        case .recipes: "Receptes"
        case .kitchen: "Virtuve"
        case .shopping: "Pirkumi"
        case .household: "Mēs"
        }
    }
    var symbol: String {
        switch self {
        case .tonight: "fork.knife"
        case .recipes: "book"
        case .kitchen: "refrigerator"
        case .shopping: "cart"
        case .household: "person.2"
        }
    }
}

/// Pushed destinations. Every NavigationStack (tabs AND sheets) registers `.withRoutes()`.
enum Route: Hashable {
    case recipe(id: String)            // 04a/04b
    case weekPlan                      // 09a
    case staples                       // 07e
    case member(id: String)            // 10d
    case settings                      // 10e
    case settingsPriorities            // 10f
    case settingsCookingLove
    case settingsEquipment
    case game                          // 12a
    case gamePicks                     // 12c
    case tasteQuiz(id: String?)        // 13a (nil = new) / 13b–13d
}

struct ComposerSeed: Hashable {
    var focusItemID: String? = nil
    var preferExpiring = false
}

enum Sheet: Identifiable, Hashable {
    case composer(ComposerSeed)        // 02a/02b → 02c → 02d (own NavigationStack)
    case vote(sessionID: String)       // 03a/03b
    case importRecipe                  // 06d
    case addFood                       // 07c
    case foodItem(id: String)          // 07d (medium)
    case invite                        // 10c (medium)
    case addChild                      // 10b child form
    case joinHousehold(code: String?)  // 00e
    case createHousehold               // 10g

    var id: String { String(describing: self) }
    var isMedium: Bool { switch self { case .foodItem, .invite, .addChild: true; default: false } }
}

enum Cover: Identifiable, Hashable {
    case cook(recipeID: String, servings: Int?)   // 05a → 05b → 05d
    case onboarding                               // 00a–00d
    var id: String { String(describing: self) }
}

@MainActor @Observable
final class AppRouter {
    var tab: AppTab = .tonight
    var paths: [AppTab: NavigationPath] = [:]
    var sheet: Sheet?
    var cover: Cover?
    /// Set when the user taps the active tab again (screens may scroll to top).
    var reselected: AppTab?

    func path(for tab: AppTab) -> Binding<NavigationPath> {
        Binding(get: { self.paths[tab] ?? NavigationPath() }, set: { self.paths[tab] = $0 })
    }

    func select(_ t: AppTab) {
        if t == tab { paths[t] = NavigationPath(); reselected = t } else { tab = t }
    }

    func push(_ route: Route, on t: AppTab? = nil) {
        let target = t ?? tab
        paths[target, default: NavigationPath()].append(route)
    }

    func popToRoot(_ t: AppTab? = nil) { paths[t ?? tab] = NavigationPath() }

    /// Present a sheet; if one is already up, swap after it dismisses.
    func present(_ s: Sheet) {
        guard sheet != nil else { sheet = s; return }
        sheet = nil
        Task { try? await Task.sleep(nanoseconds: 450_000_000); sheet = s }
    }

    /// Cook mode from anywhere (also from inside a sheet: dismisses it first).
    func startCooking(recipeID: String, servings: Int? = nil) {
        let c = Cover.cook(recipeID: recipeID, servings: servings)
        guard sheet != nil else { cover = c; return }
        sheet = nil
        Task { try? await Task.sleep(nanoseconds: 450_000_000); cover = c }
    }

    /// After an import: switch to Receptes and push the new recipe.
    func showRecipeInLibrary(_ id: String) {
        sheet = nil
        tab = .recipes
        paths[.recipes] = NavigationPath()
        Task { try? await Task.sleep(nanoseconds: 350_000_000); push(.recipe(id: id), on: .recipes) }
    }

    /// Deep links, notifications and screenshot routes:
    ///   virtuve://vote/<id> · taste/<id> · game · join/<CODE>
    ///   (internal) tab/<tab> · recipe/<id> · plan · staples · settings · member/<id> · picks
    ///   sheet/<composer|expiring|addFood|import|invite|addChild|join|create|food/<id>> · cook/<id>
    func open(_ url: URL) {
        let parts = url.pathComponents.filter { $0 != "/" }
        let first = parts.first
        switch url.host {
        case "vote": if let id = first { present(.vote(sessionID: id)) }
        case "taste": sheet = nil; tab = .tonight; popToRoot(.tonight); push(.tasteQuiz(id: first), on: .tonight)
        case "game": sheet = nil; tab = .tonight; popToRoot(.tonight); push(.game, on: .tonight)
        case "join": present(.joinHousehold(code: first))
        case "tab": if let t = first.flatMap(AppTab.init(rawValue:)) { tab = t }
        case "recipe": if let id = first { push(.recipe(id: id)) }
        case "plan": tab = .tonight; push(.weekPlan, on: .tonight)
        case "staples": tab = .kitchen; push(.staples, on: .kitchen)
        case "settings": tab = .household; push(.settings, on: .household)
        case "priorities": tab = .household; push(.settings, on: .household); push(.settingsPriorities, on: .household)
        case "member": if let id = first { tab = .household; push(.member(id: id), on: .household) }
        case "picks": tab = .tonight; push(.game, on: .tonight); push(.gamePicks, on: .tonight)
        case "cook": if let id = first { startCooking(recipeID: id) }
        case "sheet":
            switch first {
            case "composer": present(.composer(ComposerSeed()))
            case "expiring": present(.composer(ComposerSeed(preferExpiring: true)))
            case "focus": present(.composer(ComposerSeed(focusItemID: parts.dropFirst().first, preferExpiring: true)))
            case "addFood": present(.addFood)
            case "import": present(.importRecipe)
            case "invite": present(.invite)
            case "addChild": present(.addChild)
            case "join": present(.joinHousehold(code: nil))
            case "create": present(.createHousehold)
            case "food": if let id = parts.dropFirst().first { present(.foodItem(id: id)) }
            default: break
            }
        default: break
        }
    }
}

// MARK: - Route → screen

struct RouteView: View {
    let route: Route
    var body: some View {
        switch route {
        case .recipe(let id): RecipeDetailView(recipeID: id)
        case .weekPlan: WeekPlanView()
        case .staples: StaplesView()
        case .member(let id): MemberView(memberID: id)
        case .settings: SettingsView()
        case .settingsPriorities: PrioritiesView()
        case .settingsCookingLove: CookingLoveView()
        case .settingsEquipment: EquipmentView()
        case .game: GameView()
        case .gamePicks: GamePicksView()
        case .tasteQuiz(let id): TasteQuizView(testID: id)
        }
    }
}

extension View {
    /// Register every `Route` on a NavigationStack (tabs and sheet stacks alike).
    func withRoutes() -> some View {
        navigationDestination(for: Route.self) { RouteView(route: $0) }
    }
}
