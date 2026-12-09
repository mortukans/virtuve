//  OnboardingCover.swift — 00a–00d "Ievads" (V2 "Spēle").
//  Full-screen cover shown while `model.needsOnboarding`. One NavigationStack with four
//  steps: 00a Sveiki (root) → 00b Neēdam → 00c Svarīgākais → 00d Mājas nosaukums.
//  Nothing is validated except the house name on the final "Sākt spēli!" (Izlaist on 00d
//  falls back to "Mūsu mājas"). 00d also asks "Kā tevi sauc?" (member name, else "Es").
//  The cover stays up through create/join AND the first household load: AppModel keeps
//  `needsOnboarding` true (`finishingOnboarding`) until the household is selected, and only
//  then RootView dismisses this cover — so no empty tab flashes behind it. The join sheet
//  (00e) is presented locally from here, because the router's sheets live underneath the cover.

import SwiftUI
import Observation

// MARK: - Draft shared by the steps

@Observable
final class OnboardingDraft {
    static let defaultName = "Mūsu mājas"
    /// Read by Šovakar (01) on its first load after onboarding → confetti, then cleared there.
    static let celebrateKey = "virtuve.celebrateFirstLoad"

    var diets: Set<DietKey> = []
    var never: [String] = []
    var priorities: [PriorityKey] = []
    var name: String = OnboardingDraft.defaultName
    /// "Kā tevi sauc?" (00d). Empty = the server's "Es" placeholder.
    var myName: String = ""
    private var didPrefillMyName = false

    /// Once per flow: the profile name (e.g. from an earlier Apple sign-in), never the "Es" placeholder.
    func prefillMyName(_ profileName: String?) {
        guard !didPrefillMyName else { return }
        didPrefillMyName = true
        if myName.trimmed.isEmpty, let n = profileName?.trimmed, !n.isEmpty, n != "Es" { myName = n }
    }

    func toggleDiet(_ d: DietKey) {
        if diets.contains(d) { diets.remove(d) } else { diets.insert(d) }
    }

    /// nil when nothing was picked, so the backend keeps its defaults.
    func makeSettings() -> HouseholdSettings? {
        guard !priorities.isEmpty else { return nil }
        var s = HouseholdSettings()
        s.setSelectedPriorities(priorities)
        return s
    }

    /// nil when nothing was chosen.
    func makePrefs() -> MemberPrefs? {
        guard !diets.isEmpty || !never.isEmpty else { return nil }
        var p = MemberPrefs()
        p.diet = DietKey.allCases.filter { diets.contains($0) }.map { $0.rawValue }
        p.never = never
        return p
    }
}

enum OnboardingStep: Hashable {
    case diet, priorities, name
}

struct OnboardingJoinRequest: Identifiable {
    let id = UUID()
    let code: String?
}

// MARK: - Cover

struct OnboardingCover: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @State private var draft = OnboardingDraft()
    @State private var path: [OnboardingStep] = []
    @State private var joinRequest: OnboardingJoinRequest?

    var body: some View {
        NavigationStack(path: $path) {
            OnboardingWelcomeStep(
                onStart: { path.append(.diet) },
                onJoin: { joinRequest = OnboardingJoinRequest(code: nil) }
            )
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: OnboardingStep.self) { step in
                stepView(step)
                    .toolbar(.hidden, for: .navigationBar)
            }
        }
        .background(Palette.bg.ignoresSafeArea())
        .sheet(item: $joinRequest) { request in
            JoinHouseholdSheet(code: request.code)
                .presentationBackground(Palette.bg)
                .presentationCornerRadius(Radius.sheet)
                .presentationDetents([.large])
                .toastHost(edge: .top)
                .environment(model)
                .environment(router)
                .virtuveAppearance()
        }
        // A `virtuve://join/<CODE>` link while onboarding: the router's sheet would sit under
        // this cover, so take it over and show the join sheet from here instead.
        .onAppear { takeOverJoin(router.sheet) }
        .onChange(of: router.sheet) { _, sheet in takeOverJoin(sheet) }
    }

    @ViewBuilder
    private func stepView(_ step: OnboardingStep) -> some View {
        switch step {
        case .diet:
            OnboardingDietStep(draft: draft, onBack: back, onNext: { path.append(.priorities) })
        case .priorities:
            OnboardingPrioritiesStep(draft: draft, onBack: back, onNext: { path.append(.name) })
        case .name:
            OnboardingNameStep(draft: draft, onBack: back)
        }
    }

    private func back() {
        if !path.isEmpty { path.removeLast() }
    }

    private func takeOverJoin(_ sheet: Sheet?) {
        guard let sheet else { return }
        if case .joinHousehold(let code) = sheet {
            router.sheet = nil
            joinRequest = OnboardingJoinRequest(code: code)
        }
    }
}

// MARK: - Shared step chrome

/// Back (round) · "Izlaist" · 3 progress capsules. Pinned above each step's scroll content.
struct OnboardingStepHeader: View {
    let step: Int
    let onBack: () -> Void
    let onSkip: () -> Void

    var body: some View {
        VStack(spacing: Space.md) {
            HStack {
                RoundButton(systemImage: "chevron.left", accessibilityLabel: "Atpakaļ", action: onBack)
                    .accessibilityIdentifier("onboarding.back.\(step)")
                Spacer()
                Button(action: onSkip) {
                    Text("Izlaist").font(.vBody).foregroundStyle(Palette.label2)
                        .frame(minHeight: Size.minTouch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("onboarding.skip.\(step)")
            }
            OnboardingProgress(current: step)
        }
        .padding(.horizontal, Space.lg)
        .padding(.top, Space.xs)
        .padding(.bottom, Space.sm)
        .background(Palette.bg)
    }
}

/// Three chunky capsules; the current one fills in on appear.
struct OnboardingProgress: View {
    let current: Int
    @State private var filled = false

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...3, id: \.self) { i in
                capsule(fraction: fraction(for: i))
            }
        }
        .onAppear { withAnimation(Motion.fill.delay(0.15)) { filled = true } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(current). solis no 3"))
    }

    private func fraction(for i: Int) -> CGFloat {
        if i < current { return 1 }
        if i == current { return filled ? 1 : 0 }
        return 0
    }

    private func capsule(fraction: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Palette.surface)
            GeometryReader { geo in
                Capsule().fill(Palette.accent).frame(width: geo.size.width * fraction)
            }
        }
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
        .frame(height: 12)
    }
}

/// Header + scrolling content + pinned bottom button, used by 00b–00d.
struct OnboardingStepScaffold<Content: View, Bottom: View>: View {
    let step: Int
    let onBack: () -> Void
    let onSkip: () -> Void
    @ViewBuilder var content: Content
    @ViewBuilder var bottom: Bottom

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .padding(.horizontal, Space.lg)
            .padding(.top, Space.md)
            .padding(.bottom, Space.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.bg.ignoresSafeArea())
        .safeAreaInset(edge: .top, spacing: 0) {
            OnboardingStepHeader(step: step, onBack: onBack, onSkip: onSkip)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BottomActionBar { bottom }
        }
    }
}

/// Step title with an optional tilted icon sticker and subtitle.
struct OnboardingTitle: View {
    let title: String
    var subtitle: String? = nil
    var symbol: String? = nil
    var tint: Color = Palette.accent

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.md) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 58, height: 58)
                        .sticker(tint, radius: 18, shadow: 3)
                        .rotationEffect(.degrees(-7))
                        .popIn(delay: 0.1)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.vLargeTitle)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            if let subtitle {
                Text(subtitle)
                    .font(.vSub)
                    .foregroundStyle(Palette.label2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Space.xs)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .riseIn(0)
    }
}

/// "Uzturs" / "Neēdam" section heading (V2: title case, bold).
struct OnboardingSectionTitle: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.vSection)
            .foregroundStyle(Palette.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}
