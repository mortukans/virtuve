//  OnboardingPrioritiesStep.swift — 00c "Kas jums ir svarīgākais?"
//  3-column tile grid of `PriorityKey.onboarding`; pick up to 3. A selected tile fills with
//  its colour and gets a ✓ badge (popIn). A 4th pick shakes the tile + warning haptic.

import SwiftUI

struct OnboardingPrioritiesStep: View {
    let draft: OnboardingDraft
    let onBack: () -> Void
    let onNext: () -> Void

    @State private var shakes: [PriorityKey: Int] = [:]
    private let maxPicks = 3
    private let columns = Array(repeating: GridItem(.flexible(), spacing: Space.sm), count: 3)

    var body: some View {
        OnboardingStepScaffold(step: 2, onBack: onBack, onSkip: onNext) {
            OnboardingTitle(title: "Kas jums ir svarīgākais?",
                            subtitle: "Izvēlies līdz 3 — pēc tiem AI meklēs idejas.")
            grid
                .padding(.top, Space.xl)
            OnboardingPickCounter(count: draft.priorities.count, total: maxPicks)
                .frame(maxWidth: .infinity)
                .padding(.top, Space.xl)
                .riseIn(8)
        } bottom: {
            Button(action: onNext) {
                VButtonLabel(title: "Tālāk", systemImage: "arrow.right")
            }
            .buttonStyle(.vPrimary)
            .accessibilityIdentifier("onboarding.next.priorities")
        }
        .sensoryFeedback(.selection, trigger: draft.priorities)
    }

    private var grid: some View {
        LazyVGrid(columns: columns, spacing: Space.md) {
            ForEach(Array(PriorityKey.onboarding.enumerated()), id: \.element) { index, key in
                OnboardingPriorityTile(key: key, isSelected: draft.priorities.contains(key)) {
                    toggle(key)
                }
                .shake(shakes[key] ?? 0)
                .riseIn(index + 1)
                .accessibilityIdentifier("onboarding.priority.\(key.rawValue)")
            }
        }
        .padding(.bottom, 4)
    }

    private func toggle(_ key: PriorityKey) {
        if let i = draft.priorities.firstIndex(of: key) {
            withAnimation(Motion.pop) { _ = draft.priorities.remove(at: i) }
        } else if draft.priorities.count >= maxPicks {
            // 00c / H-04: a 4th pick is the one invalid tap that gets `.warning` (not `.error`).
            Haptics.warning()
            withAnimation(.linear(duration: 0.45)) { shakes[key, default: 0] += 1 }
        } else {
            withAnimation(Motion.pop) { draft.priorities.append(key) }
        }
    }
}

// MARK: - Tile

struct OnboardingPriorityTile: View {
    let key: PriorityKey
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: Space.xs) {
                Image(systemName: key.symbol)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 46, height: 46)
                    .background(Palette.surface, in: Circle())
                    .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Size.outline))
                Text(key.title)
                    .font(.vSub)
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, Space.md)
            .frame(maxWidth: .infinity, minHeight: 116)
            .sticker(isSelected ? Self.tint(for: key) : Palette.surface, radius: Radius.card, shadow: 4)
            .overlay(alignment: .topTrailing) { badge }
            .contentShape(Rectangle())
        }
        .buttonStyle(ChunkyPressStyle(shadow: 4))
        .accessibilityLabel(Text(key.title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var badge: some View {
        if isSelected {
            Image(systemName: "checkmark")
                .font(.system(size: 12, weight: .black))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(Palette.ink, in: Circle())
                .offset(x: 7, y: -7)
                .popIn()
                .accessibilityHidden(true)
        }
    }

    /// Each priority fills with its own game colour when picked (V2 mockup 00c).
    static func tint(for key: PriorityKey) -> Color {
        switch key {
        case .fast: Palette.lemon
        case .cheap: Palette.mint
        case .healthy: Palette.mint
        case .high_protein: Palette.tomato
        case .tasty: Palette.pink
        case .low_effort: Palette.sky
        case .use_leftovers: Palette.accent
        case .reduce_waste: Palette.grape
        }
    }
}

// MARK: - "Izvēlēti {n} no 3"

struct OnboardingPickCounter: View {
    let count: Int
    let total: Int

    var body: some View {
        HStack(spacing: Space.sm) {
            HStack(spacing: 6) {
                ForEach(0..<total, id: \.self) { i in
                    Capsule()
                        .fill(i < count ? Palette.accent : Palette.surface)
                        .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: Size.outline))
                        .frame(width: 30, height: 12)
                }
            }
            Text("Izvēlēti \(count) no \(total)")
                .font(.vBody)
                .monospacedDigit()
                .rollingNumber()
        }
        .animation(Motion.pop, value: count)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Izvēlēti \(count) no \(total)"))
        .accessibilityIdentifier("onboarding.priority.count")
    }
}
