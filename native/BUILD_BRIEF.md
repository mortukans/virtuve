# Virtuve 2.0 native rebuild — brief for screen implementers

You are implementing one area of the native SwiftUI rebuild of **Virtuve** (Latvian-only household
"what's for dinner" app). The designer's V2 "Spēle" design is the target. The foundation (project,
data layer, navigation, design system) is DONE — you write screens on top of it.

## Read first (in this order)

1. Design package: `D:\VM Linux 2\PROJECTS\virtuve\design-in\ios-redesign\Virtuve-iOS-redesign\`
   - `README.md`, `02-Navigation-and-flows.md`, `03-Design-system.md`, `04-Motion.md`
   - `specs/README.md` (V1 spec id → V2 mockup mapping; **V2 mockups win where they differ**)
   - `specs/<your area>.md` and **look at every `mockups/v2-<your codes>*.png`** (Read tool shows images).
2. Foundation code: `D:\VM Linux 2\PROJECTS\virtuve\native\Virtuve\`
   - `Core/Models.swift` (domain types), `Core/AppModel.swift` (state + intent methods — USE THESE),
     `Core/Backend.swift` (server contract), `Core/Helpers.swift` (dates, plurals, freshness, scaling…),
     `App/Router.swift` (tabs, `Route`, `Sheet`, `Cover`, `router.open` deep links), `App/RootView.swift`.
   - `DesignSystem/*.swift`: Theme (Palette, Space, Radius, Size, fonts `.vTitle` etc, `.sticker()`,
     `StickerGroup`, `DashedDivider`), Buttons (`VButtonStyle` `.vPrimary/.vSecondary/.vDestructive/.vColored`,
     `VButtonLabel`, `RoundButton`, `BottomActionBar`), Chips (`Chip`, `TagChip`, `AddTagChip`, `ChipRow`,
     `FlowLayout`), Food (`Freshness`, `FreshnessLabel`, `FoodCategory`, `CategoryIcon`, `FoodRow`,
     `ShoppingRow`, `IngredientRow`, `Pill`, `ChunkyCheckbox`), People (`MemberAvatar`, `AttendanceToggle`,
     `MemberRow`), Recipes (`HaveLine`, `RecipeCard`, `RecipeTile`, `RecipeImage`, `HeartButton`,
     `VoteChoice`, `VoteOptionCard`), States (`EmptyState`, `ErrorState`, `SkeletonCard`, `SectionHeader`),
     Motion (`riseIn`, `popIn`, `dealIn`, `wiggle`, `pulseRing`, `bob`, `breathe`, `ChunkyPressStyle`,
     `ConfettiView`, `rollingNumber`), **Shared.swift** (`toastHost`, `NoHouseholdView`, `ScreenHeader`,
     `StickerSegmented`, `StickerStepper`, `StickerField`, `GroupCaption`, `StickerRow`,
     `StickerToggleRow`, `sheetToolbar`, `virtuveNavBar`, `Haptics`, `shake`).
   - Design-system components take plain `String`s (not LocalizedStringKey).

## Hard rules

- **No compiler here.** The code is compiled later on a CI Mac (Xcode 26, iOS 17 deployment target,
  Swift 5 language mode). Write conservative, correct SwiftUI. Only iOS 17 APIs — do NOT use iOS 18+
  APIs (`@Entry`, `Tab(…)` builder, `.onScrollGeometryChange`, `.presentationSizing`, `MeshGradient`,
  `.containerRelativeFrame` is fine (17), `.scrollTargetBehavior(.viewAligned)` is fine (17),
  `.sensoryFeedback` is fine (17), `ContentUnavailableView` fine (17)). No third-party packages.
  Double-check every initializer/modifier signature you use. Avoid ambiguous closures and very long
  single expressions (the type checker times out) — split big `body`s into small computed views.
- Edit/create ONLY the files listed for your area (you may add more files inside your own
  `Features/<Area>/` folder and your own UI test file). Never edit Core/, App/, DesignSystem/, or
  another area's files. If you need a foundation change, put it in your final report instead.
- **Name collisions**: all helper types you create must be `private`/`fileprivate` or prefixed with
  your area (e.g. `KitchenSlot`, `TonightWeekPath`). Other agents work in parallel in the same module.
- Screen entry views keep the EXACT names and initializers already stubbed in your files (other code
  references them).
- Latvian UI copy exactly as in the specs/mockups. Light appearance only. Use Palette/Font tokens,
  never hard-coded colours (except `.white`/`.clear`). One saffron (`.vPrimary`) action per screen.
- Access state: `@Environment(AppModel.self) private var model`; navigation:
  `@Environment(AppRouter.self) private var router`. Mutations go through AppModel intent methods
  (they handle optimistic updates, reloads and toasts). One-off reads: `try await model.backend.…`
  (e.g. `model.recipe(id)`, `model.backend.getVote(id)`).
- Pushed screens: use `NavigationLink(value: Route.…)` or `router.push(.…)`; every stack already has
  `.withRoutes()`. Sheets: `router.present(.…)`; dismiss a sheet with `@Environment(\.dismiss)` or
  `router.sheet = nil`. Cook mode: `router.startCooking(recipeID:servings:)`.
- Tab roots hide the system nav bar title and use `ScreenHeader` (large rounded title) like the
  mockups; keep a `.navigationTitle` set for back-button text where pushed screens follow. The floating
  GameTabBar sits in a bottom safe-area inset (≈ 90 pt) — scroll content must not hide under it
  (safeAreaInset already handles ScrollViews in tab roots; add bottom padding for overlays).
- When `model.household == nil` a tab root shows `NoHouseholdView(color: <tab colour>)`.
- Every list/detail has loading (skeleton/ProgressView on first load), empty (`EmptyState`) and
  error (`ErrorState` + retry; use `model.loadState`) states per spec 11.
- Motion per `04-Motion.md` (riseIn stagger for content, popIn, wiggle only for expiring, confetti on
  wins, haptics map). Respect Reduce Motion (the Motion modifiers already do).
- Accessibility: labels on icon-only buttons; `.accessibilityIdentifier("<area>.<thing>")` on primary
  actions, tabs-in-screen, list rows (use ids like `kitchen.add`, `kitchen.item.<name>`).
- Plurals: `Plural.count(n, "prece", "preces")`. Dates: `Day.*` helpers. Minutes: `RecipeInfo.minutes`.

## UI screenshot test (required)

Write `native/VirtuveUITests/<Area>Shots.swift` with `final class <Area>Shots: ShotCase` (see
`ShotCase.swift`: `launch(scenario, open:)`, `shot(app, "code-Name")`, `tap(app, id)`). Capture EVERY
screen/state of your area, named like the mockups (e.g. `07a-Virtuve`, `07c-Jauns-produkts`), using
demo scenarios (`default`, `live`, `decided`, `newhouse`, `nohouse`, `onboarding`) and internal deep
links (`virtuve://tab/kitchen`, `virtuve://sheet/addFood`, `virtuve://recipe/<id>`, see
`AppRouter.open`). Demo data is in `Core/DemoBackend.swift` (recipes from `Resources/DemoRecipes.json`;
e.g. the first recipe id is `b0000000-0000-4000-8000-000000053085`). Prefer one `launch` per test
method and keep tests independent. Don't fail tests on purely visual checks — they exist to produce
screenshots; use `XCTAssert` only for "screen appeared".

## Final report (your last message)

1. Files created/changed. 2. Screens/states implemented and any deviations from spec/mockup (and why).
3. Accessibility identifiers. 4. Foundation changes you need (exact signatures), if any.
5. Anything you're unsure compiles.
